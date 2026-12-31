import 'dart:async';
import 'dart:convert';
import 'dart:io' hide BytesBuilder;

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_framework/http2.dart';
import 'package:http/http.dart' as http;

import 'forwarded_request.dart';
import 'forwarding_client.dart';
import 'headers.dart';
import 'raw_cookie.dart';
import 'request_body.dart';

final RegExp _leadingSlashes = RegExp('^/+');
final RegExp _trailingSlashes = RegExp(r'/+$');
final RegExp _straySlashes = RegExp(r'(^/+)|(/+$)');
final RegExp _encodedSlash = RegExp('%2f|%5c', caseSensitive: false);
final RegExp _notAscii = RegExp(r'[^\x00-\x7f]');

/// A middleware class that forwards requests (reverse proxies) to an upstream server.
///
/// Supports WebSockets, in addition to regular HTTP requests.
///
/// Redirects of the server are sent to the client, not followed. A `Location`
/// under [baseUrl] is changed to the path that this proxy serves it at.
class Proxy {
  final String _prefix;

  /// The underlying `Client` to use.
  ///
  /// One that you pass must decode gzip responses, as those of `package:http`
  /// do. As such a client joins the `Set-Cookie` headers of a response, a
  /// cookie with a value like `a=1,b=2` is taken for two; with the default
  /// one, it is not.
  ///
  /// It is not used for WebSockets: see [webSocketClient].
  final http.Client httpClient;

  /// The client that connects WebSockets to the other server, as to trust a
  /// certificate of its own.
  ///
  /// Its [HttpClient.userAgent] is sent instead of that of the request, unless
  /// it is `null`, as that of the default one is.
  final HttpClient webSocketClient;

  /// Whether the handlers after the proxy run if the other server cannot be
  /// reached, does not answer within [timeout], or accepts no WebSockets. The default is `true`;
  /// otherwise, the client gets a `502` or a `504`.
  ///
  /// The client gets one too if part of the request's body was already sent,
  /// as the next handlers could not read all of it.
  final bool recoverFromDead;

  /// Whether a `404` of the other server is ignored, so that the handlers after
  /// the proxy run. The default is `true`.
  final bool recoverFrom404;

  /// Whether the `X-Forwarded-Host`, `X-Forwarded-Port` and
  /// `X-Forwarded-Proto` of a request are sent on as they are. The default is
  /// `false`, which replaces them, as any client can send them, and leaves out
  /// `Forwarded`, `X-Real-IP` and any other `X-Forwarded-*` header but
  /// `X-Forwarded-For`.
  ///
  /// Only use `true` if every request comes through another proxy that sets
  /// them, such as one that ends TLS.
  final bool trustForwardedHeaders;

  /// The URL of the server to forward requests to. A `ws` or `wss` one is the
  /// same as the `http` or `https` one.
  final Uri baseUrl;

  /// The path of the app that is forwarded. It is removed from the path of a
  /// request before that is sent on.
  final String publicPath;

  /// How long to wait for the other server to connect and answer. While the
  /// body of the request is sent, it starts again with each part of it.
  ///
  /// If `null` then no timeout is added for requests
  final Duration? timeout;

  /// Creates a proxy of the server at [baseUrl], a [Uri] or a [String].
  Proxy(
    Object baseUrl, {
    http.Client? httpClient,
    HttpClient? webSocketClient,
    this.publicPath = '/',
    this.recoverFromDead = true,
    this.recoverFrom404 = true,
    this.trustForwardedHeaders = false,
    this.timeout,
  }) : baseUrl = baseUrl is Uri ? baseUrl : Uri.parse(baseUrl.toString()),
       httpClient = httpClient ?? ForwardingClient(),
       webSocketClient = webSocketClient ?? (HttpClient()..userAgent = null),
       // Encoded, as the path of a request is.
       _prefix = _resolveDots(publicPath).replaceFirst(_trailingSlashes, '') {
    if (!this.baseUrl.hasScheme || !this.baseUrl.hasAuthority) {
      throw ArgumentError(
        'Invalid `baseUrl`. URI must have both a scheme and authority.',
      );
    }
  }

  /// Closes the [httpClient] and the [webSocketClient].
  void close() {
    httpClient.close();
    webSocketClient.close();
  }

  /// A handler that serves the file at the given path, unless the user has requested that path.
  ///
  /// [path] is one of the other server, without the [publicPath].
  ///
  /// You can also limit this functionality to specific values of the `Accept` header, ex. `text/html`.
  /// If [accepts] is `null`, OR at least one of the content types in [accepts] is present,
  /// the view will be served.
  RequestHandler pushState(String path, {Iterable? accepts}) {
    var filePath = path.replaceAll(_straySlashes, '');
    var publicFilePath = _resolveDots('$_prefix/$filePath');

    return (RequestContext req, ResponseContext res) {
      var requested = _resolveDots(req.path).replaceFirst(_trailingSlashes, '');
      if (requested == publicFilePath) return Future<bool>.value(true);

      if (accepts?.isNotEmpty == true) {
        if (!accepts!.any((x) => req.accepts(x, strict: true))) {
          return Future<bool>.value(true);
        }
      }

      return servePath(filePath, req, res);
    };
  }

  /// Handles an incoming HTTP request.
  Future<bool> handleRequest(RequestContext req, ResponseContext res) {
    // Not `req.path`, which has lost its trailing slash.
    var path = _resolveDots(req.uri?.path ?? req.path);

    if (_prefix.isNotEmpty) {
      if (path != _prefix && !path.startsWith('$_prefix/')) {
        return Future<bool>.value(true);
      }
      path = path.substring(_prefix.length);
    }

    return servePath(path, req, res);
  }

  /// [path] without its leading slashes, and with its `.` and `..` resolved,
  /// so that it cannot leave the path that it is added to.
  static String _resolveDots(String path) => Uri(
    scheme: 'http',
    host: 'localhost',
    path: '/${path.replaceFirst(_leadingSlashes, '')}',
  ).path.replaceFirst(_leadingSlashes, '');

  /// The path of [baseUrl], without a trailing slash.
  String get _basePath => baseUrl.path.replaceFirst(_trailingSlashes, '');

  /// The URL of [path] on the other server, with the [query] of the request.
  Uri _targetOf(String path, String? query) {
    // Joined as text: `path.join` drops the base for a path like `http://x`.
    var relative = _resolveDots(path);
    // `Uri` does not take an encoded slash for one, but the server may.
    if (_basePath.isNotEmpty &&
        relative.replaceAll(_encodedSlash, '/').split('/').contains('..')) {
      throw AngelHttpException.badRequest(message: 'Invalid path.');
    }
    var targetPath = relative.isEmpty && !path.startsWith('/')
        ? baseUrl.path
        : '$_basePath/$relative';
    var queries = [
      baseUrl.query,
      ?query,
    ].where((query) => query.isNotEmpty).join('&');

    return Uri(
      scheme: switch (baseUrl.scheme) {
        'ws' => 'http',
        'wss' => 'https',
        var scheme => scheme,
      },
      host: baseUrl.host,
      port: baseUrl.hasPort ? baseUrl.port : null,
      path: targetPath.isEmpty ? '/' : targetPath,
      query: queries.isEmpty ? null : queries,
    );
  }

  /// The `Authorization` for the user of [baseUrl], if it has one.
  late final String? _authorization = () {
    var userInfo = baseUrl.userInfo;
    if (userInfo.isEmpty) return null;
    try {
      userInfo = Uri.decodeComponent(userInfo);
    } catch (_) {
      // Not of UTF-8: sent as it is.
    }
    return 'Basic ${base64.encode(utf8.encode(userInfo))}';
  }();

  /// The headers of [req] to send to the other server.
  Map<String, String> _headersOf(RequestContext req) {
    var headers = forwardedHeaders(req, trustForwarded: trustForwardedHeaders);
    if (_authorization case var authorization?) {
      headers.putIfAbsent(HttpHeaders.authorizationHeader, () => authorization);
    }
    return headers;
  }

  /// The [location] of a redirect of the server at [target], as this proxy
  /// serves it. It is not changed if it is not under [baseUrl].
  ///
  /// A relative one is changed too, as the client may have asked for another
  /// path than that of [target].
  String _publicLocationOf(String location, Uri target) {
    // Each is a byte of a header that is not encoded, as it must be.
    location = location.replaceAllMapped(
      _notAscii,
      (match) => switch (match[0]!.codeUnitAt(0)) {
        < 256 && var byte => '%${byte.toRadixString(16).toUpperCase()}',
        _ => match[0]!,
      },
    );
    var uri = Uri.tryParse(location);
    if (uri == null) return location;

    var absolute = target.resolveUri(uri);
    if (absolute.scheme != target.scheme ||
        absolute.host != target.host ||
        absolute.port != target.port) {
      return location;
    }

    bool isUnder(String path, String parent) =>
        path == parent || path.startsWith('$parent/');

    var path = absolute.path;
    if (!isUnder(path, _basePath)) return location;
    // A server that knows of the prefix has added it itself. That cannot be
    // told if its own path has the prefix.
    if (!uri.hasAuthority &&
        location.startsWith('/') &&
        _prefix.isNotEmpty &&
        !isUnder(_basePath, '/$_prefix') &&
        isUnder(path, '/$_prefix')) {
      return location;
    }

    var publicPath = path.substring(_basePath.length);
    if (_prefix.isNotEmpty) publicPath = '/$_prefix$publicPath';
    if (publicPath.isEmpty) publicPath = '/';
    // It would name another host.
    if (publicPath.startsWith('//')) return location;

    return Uri(
      path: publicPath,
      query: absolute.hasQuery ? absolute.query : null,
      fragment: absolute.hasFragment ? absolute.fragment : null,
    ).toString();
  }

  /// Proxies a request to the given path on the remote server, with the query
  /// of the request.
  Future<bool> servePath(
    String path,
    RequestContext req,
    ResponseContext res,
  ) async {
    // Of a request without a prefix, `/` is the root of the server.
    if (_prefix.isEmpty && path == '/') path = '';
    var uri = _targetOf(path, req.uri?.query);

    if (req is HttpRequestContext &&
        WebSocketTransformer.isUpgradeRequest(req.rawRequest!)) {
      return _serveWebSocket(uri, req, res);
    }
    return _serveHttp(uri, req, res);
  }

  /// Logs that the server failed at [uri], which the client is not told, as it
  /// is that of an internal server. Its query, which may be private, is left
  /// out.
  static void _logFailure(RequestContext req, Uri uri, String what) {
    var address = Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
    );
    req.app?.logger.warning('The proxied server at "$address" $what');
  }

  static AngelHttpException _timedOut(StackTrace st) => AngelHttpException(
    stackTrace: st,
    statusCode: 504,
    message: 'The remote host did not answer in time.',
  );

  String get _didNotAnswer =>
      'did not answer within ${timeout?.inMilliseconds} ms';

  Future<bool> _serveHttp(
    Uri uri,
    RequestContext req,
    ResponseContext res,
  ) async {
    var body = RequestBody(req, keep: recoverFromDead || recoverFrom404);
    var headers = _headersOf(req);
    // Of a part of a gzip body, no one could decode a part.
    if (headers.containsKey(HttpHeaders.rangeHeader)) {
      if (httpClient is ForwardingClient) {
        headers.putIfAbsent(HttpHeaders.acceptEncodingHeader, () => 'identity');
      } else {
        headers[HttpHeaders.acceptEncodingHeader] = 'identity';
      }
    }
    if (body.contentType case var type?) headers['content-type'] = type;

    /// Runs the next handlers, or fails with [failure] if they cannot, and
    /// logs [what] the server did.
    Future<bool> recover(AngelHttpException failure, String what) async {
      body.abandon();
      if (!recoverFromDead || !body.canRestore) {
        _logFailure(req, uri, what);
        throw failure;
      }
      await body.restore();
      return true;
    }

    var abort = Completer<void>();
    Future<http.StreamedResponse> send() async {
      await body.prepare();
      return await httpClient.send(
        ForwardedRequest(
          req.method,
          uri,
          body: body,
          abortTrigger: abort.future,
        )..headers.addAll(headers),
      );
    }

    http.StreamedResponse rs;
    var sending = send();
    try {
      rs = await _withTimeout(sending, body);
    } on TimeoutException catch (_, st) {
      abort.complete();
      // A client that cannot abort may still answer.
      unawaited(sending.then((rs) => _discard(rs.stream), onError: (_) {}));
      return recover(_timedOut(st), _didNotAnswer);
    } catch (e, st) {
      // Of the client, not of the server, which may well be alive.
      body.throwIfFailed();
      if (e is AngelHttpException) rethrow;
      return recover(
        AngelHttpException(
          error: e,
          stackTrace: st,
          statusCode: 502,
          message: 'Could not connect to the remote host.',
        ),
        'could not be reached',
      );
    }

    if (rs.statusCode == 404 && recoverFrom404 && body.canRestore) {
      _discard(rs.stream);
      await body.restore();
      return true;
    }

    var rsHeaders = {
      for (var MapEntry(:key, :value) in rs.headers.entries)
        key.toLowerCase(): value,
    };

    removeHopByHopHeaders(rsHeaders);

    // Neither status has a body, not even an empty one that is chunked.
    var hasBody =
        rs.statusCode != HttpStatus.noContent &&
        rs.statusCode != HttpStatus.notModified;

    // dart:io decodes gzip only, by this exact name. Any other encoding is
    // still that of the body.
    var isDecoded = rs is ForwardedResponse
        ? rs.isDecoded
        : rsHeaders[HttpHeaders.contentEncodingHeader] == 'gzip';
    if (isDecoded) rsHeaders.remove(HttpHeaders.contentEncodingHeader);

    // The length is left out if it is not known ('-1' is not a valid value;
    // dart:io throws on it), or is that of the body before it was decoded.
    var length = isDecoded || !hasBody ? null : rs.contentLength;
    rsHeaders.remove(HttpHeaders.contentLengthHeader);
    if (length != null) {
      rsHeaders[HttpHeaders.contentLengthHeader] = '$length';
    }

    if (rsHeaders[HttpHeaders.locationHeader] case var location?) {
      rsHeaders[HttpHeaders.locationHeader] = _publicLocationOf(location, uri);
    }

    var joinedCookies = rsHeaders.remove(HttpHeaders.setCookieHeader);
    _addCookies(
      rs is ForwardedResponse
          ? rs.setCookies
          : joinedCookies == null
          ? const []
          : _splitCookies(joinedCookies),
      req,
      res,
    );

    // Left out if the server gave none, as the browser then finds it out.
    var mediaType = switch (rsHeaders.remove(HttpHeaders.contentTypeHeader)) {
      var value? => parseContentType(value),
      null => null,
    };
    if (mediaType == null) {
      res.headers.remove(HttpHeaders.contentTypeHeader);
    } else {
      res.contentType = mediaType;
    }

    res.statusCode = rs.statusCode;
    rsHeaders.forEach((name, value) {
      // Neither dart:io nor the framework sends a value that is not ASCII.
      if (ResponseContext.isValidHeaderValue(value)) {
        res.headers[name] = value;
      } else if (name == 'content-disposition') {
        res.headers[name] = encodeContentDisposition(value);
      } else {
        req.app?.logger.warning(
          'Left out the proxied header "$name", which is not ASCII',
        );
      }
    });

    // Events are sent as they come, which compression would hold back.
    if (mediaType?.mimeType == 'text/event-stream') res.encoders.clear();
    if (length == null &&
        hasBody &&
        res is HttpResponseContext &&
        !res.isBuffered) {
      res.rawResponse.bufferOutput = false;
    }

    if (hasBody) {
      await _untilGone(rs.stream, req, res).pipe(res);
    } else {
      _discard(rs.stream);
      await res.close();
    }

    return false;
  }

  /// [sending], or a [TimeoutException] once neither [body] nor the server
  /// has made progress for [timeout].
  Future<http.StreamedResponse> _withTimeout(
    Future<http.StreamedResponse> sending,
    RequestBody body,
  ) {
    var timeout = this.timeout;
    if (timeout == null) return sending;

    var result = Completer<http.StreamedResponse>();
    Timer? timer;
    void restart() {
      timer?.cancel();
      if (result.isCompleted) return;
      timer = Timer(
        timeout,
        () => result.completeError(
          TimeoutException(null, timeout),
          StackTrace.current,
        ),
      );
    }

    body.onProgress = restart;
    restart();
    sending.then(
      (rs) {
        timer?.cancel();
        if (!result.isCompleted) result.complete(rs);
      },
      onError: (Object e, StackTrace st) {
        timer?.cancel();
        if (!result.isCompleted) result.completeError(e, st);
      },
    );
    return result.future;
  }

  /// [body] for [res], which ends once the client has left, so that the other
  /// server need not send the rest.
  ///
  /// Over HTTP/1, `dart:io` only tells after it failed to send something.
  static Stream<List<int>> _untilGone(
    Stream<List<int>> body,
    RequestContext req,
    ResponseContext res,
  ) {
    if (req is HttpRequestContext) {
      var raw = req.rawRequest;
      return raw == null
          ? body
          : body.takeWhile((_) => raw.connectionInfo != null);
    }
    if (res is! Http2ResponseContext) return body;

    // Kept once it is cancelled, as [body] can only be read once.
    StreamSubscription<List<int>>? sub;
    late StreamController<List<int>> controller;
    controller = StreamController(
      sync: true,
      onListen: () => sub = body.listen(
        controller.add,
        onError: controller.addError,
        onDone: controller.close,
      ),
      onPause: () => sub!.pause(),
      onResume: () => sub!.resume(),
      onCancel: () => sub!.cancel(),
    );
    res.stream.onTerminated = (_) {
      if (controller.isClosed) return;
      if (sub case var sub?) {
        sub.cancel().ignore();
      } else {
        _discard(body);
      }
      controller.close();
    };
    return controller.stream;
  }

  /// The values of several `Set-Cookie` headers that a client has joined.
  static List<String> _splitCookies(String joined) => http.Response(
    '',
    200,
    headers: {HttpHeaders.setCookieHeader: joined},
  ).headersSplitValues[HttpHeaders.setCookieHeader]!;

  /// Adds the cookies of the `Set-Cookie` headers [values] to [res].
  static void _addCookies(
    List<String> values,
    RequestContext req,
    ResponseContext res,
  ) {
    for (var value in values) {
      // As it is: a parsed `Cookie` rejects some values that browsers accept,
      // and loses the attributes that dart:io does not know.
      if (!ResponseContext.isValidHeaderValue(value)) {
        // The whole response would fail.
        req.app?.logger.warning('Left out a proxied cookie that is not ASCII');
      } else {
        // Not to the raw response: finalizers must see it, as that of a cache,
        // which must not give it to others.
        var cookie = RawCookie(value);
        if (cookie.name.toUpperCase() == 'DARTSESSID' &&
            !res.headers.containsKey(HttpHeaders.setCookieHeader)) {
          // As a cookie, it would be taken for that of this app's session,
          // which would replace it, or be left out. A header is sent too.
          res.headers[HttpHeaders.setCookieHeader] = value;
        } else {
          res.cookies.add(cookie);
        }
      }
    }
  }

  /// Frees the connection of a response that is not used: reads a short
  /// [body], so that the connection can be used again, or else cancels it.
  static void _discard(Stream<List<int>> body) {
    var length = 0;
    late StreamSubscription<List<int>> sub;
    var timer = Timer(const Duration(seconds: 5), () => sub.cancel().ignore());
    sub = body.listen(
      (chunk) {
        length += chunk.length;
        if (length > 65536) {
          timer.cancel();
          sub.cancel().ignore();
        }
      },
      onDone: timer.cancel,
      onError: (_) => timer.cancel(),
      cancelOnError: true,
    );
  }

  Future<bool> _serveWebSocket(
    Uri uri,
    HttpRequestContext req,
    ResponseContext res,
  ) async {
    var rawRequest = req.rawRequest!;
    var headers = _headersOf(req)
      // Of this connection, not of the client's messages.
      ..removeWhere((name, _) => name.startsWith('sec-websocket-'))
      // dart:io adds its own.
      ..remove(HttpHeaders.acceptEncodingHeader)
      ..remove(HttpHeaders.cacheControlHeader);
    var protocols = <String>[
      for (var value
          in rawRequest.headers['sec-websocket-protocol'] ?? <String>[])
        for (var protocol in value.split(','))
          if (protocol.trim().isNotEmpty) protocol.trim(),
    ];

    // Else there would be two values.
    if (webSocketClient.userAgent != null) {
      headers.remove(HttpHeaders.userAgentHeader);
    }

    uri = uri.replace(scheme: uri.scheme == 'https' ? 'wss' : 'ws');

    // The remote socket is connected before the response is detached, so
    // that a failure is answered as any other of the proxy is.
    var connecting = WebSocket.connect(
      uri.toString(),
      protocols: protocols.isEmpty ? null : protocols,
      headers: headers,
      customClient: webSocketClient,
    );
    WebSocket remote;
    try {
      remote = await (timeout == null
          ? connecting
          : connecting.timeout(timeout!));
    } on TimeoutException catch (_, st) {
      // It may still connect.
      unawaited(
        connecting
            .then<void>((late) async {
              late.listen(null, onError: (_) {});
              await late.close(WebSocketStatus.goingAway);
            })
            .catchError((_) {}),
      );
      if (recoverFromDead) return true;
      _logFailure(req, uri, _didNotAnswer);
      throw _timedOut(st);
    } catch (e, st) {
      // A server that refuses the request is not dead. One that answers it as
      // a request for a page accepts no WebSockets.
      var refused = e is WebSocketException ? e.httpStatusCode ?? 0 : 0;
      if (refused < 400) refused = 0;
      if (refused == 404 ? recoverFrom404 : refused == 0 && recoverFromDead) {
        return true;
      }
      if (refused == 0) _logFailure(req, uri, 'accepted no WebSocket');
      throw AngelHttpException(
        error: e,
        stackTrace: st,
        statusCode: refused == 0 ? 502 : refused,
        message: refused == 0
            ? 'Could not connect WebSocket'
            : 'The remote host refused the WebSocket',
      );
    }

    await res.detach();
    await _pipeWebSockets(rawRequest, remote, req);
    return false;
  }

  /// Upgrades [rawRequest] to a WebSocket, and pipes it and [remote] into
  /// each other until both are closed. The response of [req] is detached, so
  /// [req] is closed then, which runs its `shutdownHooks`, or once the upgrade
  /// fails.
  Future<void> _pipeWebSockets(
    HttpRequest rawRequest,
    WebSocket remote,
    RequestContext req,
  ) async {
    WebSocket local;
    try {
      var protocol = remote.protocol;
      local = await WebSocketTransformer.upgrade(
        rawRequest,
        protocolSelector: protocol == null || protocol.isEmpty
            ? null
            : (_) => protocol,
      );
    } catch (e, st) {
      req.app?.logger.warning('Could not upgrade a proxied WebSocket', e, st);
      await remote.close(WebSocketStatus.goingAway);
      await req.close();
      return;
    }

    unawaited(
      // Eager, so that a socket that fails closes the other, whose pipe
      // would otherwise wait for it.
      Future.wait([
            _pipeWebSocket(local, remote),
            _pipeWebSocket(remote, local),
          ], eagerError: true)
          .then<void>((_) {})
          .catchError((Object e, StackTrace st) {
            req.app?.logger.warning('A proxied WebSocket failed', e, st);
            return Future.wait([local.close(), remote.close()]);
          })
          .whenComplete(req.close),
    );
  }

  /// Sends the messages of [from] to [to], and closes that as [from] was.
  static Future<void> _pipeWebSocket(WebSocket from, WebSocket to) async {
    await to.addStream(from);
    var code = from.closeCode;
    if (code != null && _canSendCloseCode(code)) {
      await to.close(code, from.closeReason);
    } else {
      await to.close();
    }
  }

  /// Whether a close frame may have [code]. Others, such as 1006 for a lost
  /// connection, only tell an application how the socket closed.
  static bool _canSendCloseCode(int code) =>
      (code >= WebSocketStatus.normalClosure &&
          code <= WebSocketStatus.internalServerError &&
          code != WebSocketStatus.reserved1004 &&
          code != WebSocketStatus.noStatusReceived &&
          code != WebSocketStatus.abnormalClosure) ||
      (code >= 3000 && code <= 4999);
}
