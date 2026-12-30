import 'dart:async';
import 'dart:io' hide BytesBuilder;

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'forwarded_request.dart';
import 'headers.dart';
import 'raw_cookie.dart';
import 'request_body.dart';

final RegExp _leadingSlashes = RegExp('^/+');
final RegExp _trailingSlashes = RegExp(r'/+$');
final RegExp _straySlashes = RegExp(r'(^/+)|(/+$)');
final MediaType _fallbackMediaType = MediaType('application', 'octet-stream');

/// A middleware class that forwards requests (reverse proxies) to an upstream server.
///
/// Supports WebSockets, in addition to regular HTTP requests.
///
/// Redirects of the server are sent to the client, not followed. A `Location`
/// under [baseUrl] is changed to the path that this proxy serves it at.
class Proxy {
  final String _prefix;

  HttpClient? _webSocketClient;

  /// The underlying `Client` to use.
  ///
  /// It must decode gzip responses, as the default one does.
  final http.Client httpClient;

  /// Whether the handlers after the proxy run if the other server cannot be
  /// reached, or does not answer within [timeout]. The default is `true`;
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

  /// If `null` then no timeout is added for requests
  final Duration? timeout;

  /// Creates a proxy of the server at [baseUrl], a [Uri] or a [String].
  Proxy(
    Object baseUrl, {
    http.Client? httpClient,
    this.publicPath = '/',
    this.recoverFromDead = true,
    this.recoverFrom404 = true,
    this.trustForwardedHeaders = false,
    this.timeout,
  }) : baseUrl = baseUrl is Uri ? baseUrl : Uri.parse(baseUrl.toString()),
       httpClient = httpClient ?? http.Client(),
       _prefix = publicPath.replaceAll(_straySlashes, '') {
    if (!this.baseUrl.hasScheme || !this.baseUrl.hasAuthority) {
      throw ArgumentError(
        'Invalid `baseUrl`. URI must have both a scheme and authority.',
      );
    }
  }

  /// Closes the [httpClient].
  void close() {
    httpClient.close();
    _webSocketClient?.close();
    _webSocketClient = null;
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
    var publicFilePath = _prefix.isEmpty ? filePath : '$_prefix/$filePath';

    return (RequestContext req, ResponseContext res) {
      var requested = req.path.replaceAll(_straySlashes, '');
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
      userInfo: baseUrl.userInfo,
      host: baseUrl.host,
      port: baseUrl.hasPort ? baseUrl.port : null,
      path: targetPath.isEmpty ? '/' : targetPath,
      query: queries.isEmpty ? null : queries,
    );
  }

  /// The [location] of a redirect of the server at [target], as this proxy
  /// serves it. It is not changed if it is not under [baseUrl].
  String _publicLocationOf(String location, Uri target) {
    var uri = Uri.tryParse(location);
    if (uri == null || (!uri.hasAuthority && !location.startsWith('/'))) {
      return location;
    }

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
    // A server that knows of the prefix has added it itself.
    if (!uri.hasAuthority && _prefix.isNotEmpty && isUnder(path, '/$_prefix')) {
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

  /// [uri] for an error message, which the client may see: without a password
  /// of [baseUrl], or the query.
  static String _describe(Uri uri) => Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: uri.path,
  ).toString();

  AngelHttpException _timedOut(Uri uri, StackTrace st) => AngelHttpException(
    stackTrace: st,
    statusCode: 504,
    message:
        'Connection to remote host "${_describe(uri)}" timed out'
        '${timeout == null ? '' : ' after ${timeout!.inMilliseconds}ms'}.',
  );

  Future<bool> _serveHttp(
    Uri uri,
    RequestContext req,
    ResponseContext res,
  ) async {
    var body = RequestBody(req, keep: recoverFromDead || recoverFrom404);
    var headers = forwardedHeaders(req, trustForwarded: trustForwardedHeaders);
    if (body.contentType case var type?) headers['content-type'] = type;

    /// Runs the next handlers, or fails with [failure] if they cannot.
    Future<bool> recover(AngelHttpException failure) async {
      body.abandon();
      if (!recoverFromDead || !body.canRestore) throw failure;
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
      rs = await (timeout == null ? sending : sending.timeout(timeout!));
    } on TimeoutException catch (_, st) {
      abort.complete();
      // A client that cannot abort may still answer.
      unawaited(sending.then((rs) => _discard(rs.stream), onError: (_) {}));
      return recover(_timedOut(uri, st));
    } catch (e, st) {
      // Of the client, not of the server, which may well be alive.
      body.throwIfFailed();
      if (e is AngelHttpException) rethrow;
      return recover(
        AngelHttpException(
          error: e,
          stackTrace: st,
          statusCode: 502,
          message: 'Could not connect to remote host "${_describe(uri)}"',
        ),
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

    var mediaType = _fallbackMediaType;
    if (rsHeaders[HttpHeaders.contentTypeHeader] case var value?) {
      try {
        mediaType = MediaType.parse(value);
      } on FormatException catch (_, st) {
        _discard(rs.stream);
        return recover(
          AngelHttpException(
            stackTrace: st,
            statusCode: 504,
            message:
                'Host "${_describe(uri)}" returned a malformed content-type',
          ),
        );
      }
    }

    removeHopByHopHeaders(rsHeaders);

    // Neither status has a body, not even an empty one that is chunked.
    var hasBody =
        rs.statusCode != HttpStatus.noContent &&
        rs.statusCode != HttpStatus.notModified;

    // dart:io decodes gzip only, by this exact name. Any other encoding is
    // still that of the body.
    var isDecoded = rsHeaders[HttpHeaders.contentEncodingHeader] == 'gzip';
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

    if (rsHeaders.remove(HttpHeaders.setCookieHeader) case var cookies?) {
      _addCookies(cookies, req, res);
    }

    res
      ..contentType = mediaType
      ..statusCode = rs.statusCode
      ..headers.addAll(rsHeaders);

    // Events are sent as they come, which compression would hold back.
    if (mediaType.mimeType == 'text/event-stream') res.encoders.clear();
    if (length == null &&
        hasBody &&
        res is HttpResponseContext &&
        !res.isBuffered) {
      res.rawResponse.bufferOutput = false;
    }

    if (hasBody) {
      await rs.stream.pipe(res);
    } else {
      _discard(rs.stream);
      await res.close();
    }

    return false;
  }

  /// Adds the cookies of [setCookie], the `Set-Cookie` headers of a response
  /// that its client joined, to [res].
  static void _addCookies(
    String setCookie,
    RequestContext req,
    ResponseContext res,
  ) {
    var values = http.Response(
      '',
      200,
      headers: {HttpHeaders.setCookieHeader: setCookie},
    ).headersSplitValues[HttpHeaders.setCookieHeader]!;

    for (var value in values) {
      // As it is: a parsed `Cookie` rejects some values that browsers accept,
      // and loses the attributes that dart:io does not know.
      if (res is HttpResponseContext) {
        res.rawResponse.headers.add(HttpHeaders.setCookieHeader, value);
      } else if (value.codeUnits.every((unit) => unit >= 32 && unit < 127)) {
        res.cookies.add(RawCookie(value));
      } else {
        // The whole response would fail.
        req.app?.logger.warning('Left out a proxied cookie that is not ASCII');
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
    var headers = forwardedHeaders(req, trustForwarded: trustForwardedHeaders)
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

    uri = uri.replace(
      scheme: uri.scheme == 'https' ? 'wss' : 'ws',
      // Else there would be two values, as dart:io adds that of the URL.
      userInfo: headers.containsKey(HttpHeaders.authorizationHeader)
          ? ''
          : null,
    );

    // The remote socket is connected before the response is detached, so
    // that a failure is answered as any other of the proxy is.
    var connecting = WebSocket.connect(
      uri.toString(),
      protocols: protocols.isEmpty ? null : protocols,
      headers: headers,
      customClient: _webSocketClient ??= HttpClient()..userAgent = null,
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
      throw _timedOut(uri, st);
    } catch (e, st) {
      if (recoverFromDead) return true;
      throw AngelHttpException(
        error: e,
        stackTrace: st,
        statusCode: 502,
        message: 'Could not connect WebSocket',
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
