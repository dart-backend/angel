import 'dart:async';
import 'dart:convert';
import 'dart:io'
    show
        ContentType,
        Cookie,
        HttpRequest,
        HttpResponse,
        HttpException,
        HttpHeaders,
        HttpServer,
        HttpStatus,
        Platform,
        SecurityContext;

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';

import 'package:path/path.dart' as p;

import '../core/abort.dart';
import '../util.dart';
import 'bind_secure.dart';
import 'connections.dart';
import 'headers.dart';
import 'http_request_context.dart';
import 'http_response_context.dart';
import 'http_response_sink.dart';

/// Binds an [HttpServer] to an address and a port, as [HttpServer.bind] does.
typedef ServerGeneratorType = Future<HttpServer> Function(dynamic, int);

/// Adapts `dart:io`'s [HttpServer] to serve Angel.
class AngelHttp
    extends
        Driver<
          HttpRequest,
          HttpResponse,
          HttpServer,
          HttpRequestContext,
          HttpResponseContext
        > {
  @override
  Uri get uri {
    return Uri(
      scheme: _secure ? 'https' : 'http',
      host: server?.address.address,
      port: server?.port,
    );
  }

  final bool _secure;

  /// How long a client may take nothing of a response that waits for it, before
  /// its connection is closed, so that it cannot keep the request open, and what
  /// its `shutdownHooks` release in use. `null` waits for as long as it is
  /// connected.
  ///
  /// The time that a handler, or a stream that it sends, has nothing to send does
  /// not count. The system buffers up to several megabytes for a client, and
  /// takes more only once it has read a part of that: raise this if clients that
  /// are slow download much.
  Duration? stallTimeout = const Duration(seconds: 60);

  /// The default headers that [AngelHttp.custom] was given.
  final Map<String, String> _headers;

  AngelHttp._(
    super.app,
    super.serverGenerator,
    bool useZone, [
    this._secure = false,
    this._headers = const {},
  ]) : super(useZone: useZone);

  /// Serves [app] over HTTP/1.1.
  factory AngelHttp(Angel app, {bool useZone = true}) {
    return AngelHttp._(app, HttpServer.bind, useZone);
  }

  /// An instance mounted on a server started by the [serverGenerator].
  ///
  /// The [headers] are default headers of the server's responses, in place of
  /// those of the same names, `Server: Angel3` included. A header that a
  /// handler sets replaces one of the same name. One that cannot be sent
  /// throws an [ArgumentError].
  ///
  /// A `content-type` has no effect on the responses of handlers: each has
  /// its own, [ResponseContext.contentType], of its body.
  factory AngelHttp.custom(
    Angel app,
    ServerGeneratorType serverGenerator, {
    bool useZone = true,
    Map<String, String> headers = const {},
  }) {
    checkHeaders(headers);
    return AngelHttp._(app, serverGenerator, useZone, false, {...headers});
  }

  @override
  Future<HttpServer> generateServer(Object? address, int port) async {
    var server = await super.generateServer(address, port);
    if (_headers.isNotEmpty) {
      _headers.forEach(server.defaultResponseHeaders.set);
    }
    return server;
  }

  /// An HTTPS server of [context].
  ///
  /// If [requestClientCertificate], the server asks each client for a
  /// certificate (mutual TLS), which [RequestContext.clientCertificate]
  /// gives. A client may still connect without one. Trust the
  /// certificates that may sign one with [SecurityContext.setClientAuthorities]
  /// and [SecurityContext.setTrustedCertificates]: a client whose certificate
  /// does not verify fails the handshake.
  ///
  /// If [requireClientCertificate], the server asks for one too, and a
  /// client that presents none fails the handshake: every request then has
  /// a [RequestContext.clientCertificate].
  factory AngelHttp.fromSecurityContext(
    Angel app,
    SecurityContext context, {
    bool useZone = true,
    bool requestClientCertificate = false,
    bool requireClientCertificate = false,
  }) {
    return AngelHttp._(
      app,
      (address, int port) {
        return bindSecure(
          address,
          port,
          context,
          requestClientCertificate: requestClientCertificate,
          requireClientCertificate: requireClientCertificate,
        );
      },
      useZone,
      true,
    );
  }

  /// Creates an HTTPS server.
  ///
  /// Provide paths to a certificate chain and server key (both .pem).
  /// If no password is provided, a random one will be generated upon running
  /// the server.
  ///
  /// [requestClientCertificate] and [requireClientCertificate] are as of
  /// [AngelHttp.fromSecurityContext]:
  /// give [clientAuthoritiesPath], a .pem of the certificates that may sign
  /// a client's, to trust them.
  ///
  /// Each path is of a file, as [resolveFilePath] reads it: an absolute one,
  /// as `C:\certs\server.pem` on Windows, as it is, and a relative one of the
  /// directory of the script.
  factory AngelHttp.secure(
    Angel app,
    String certificateChainPath,
    String serverKeyPath, {
    String? password,
    bool useZone = true,
    bool requestClientCertificate = false,
    bool requireClientCertificate = false,
    String? clientAuthoritiesPath,
  }) {
    var certificateChain = resolveFilePath(certificateChainPath);
    var serverKey = resolveFilePath(serverKeyPath);
    var serverContext = SecurityContext();
    serverContext.useCertificateChain(certificateChain, password: password);
    serverContext.usePrivateKey(serverKey, password: password);
    if (clientAuthoritiesPath != null) {
      var authorities = resolveFilePath(clientAuthoritiesPath);
      serverContext
        ..setClientAuthorities(authorities)
        ..setTrustedCertificates(authorities);
    }

    return AngelHttp.fromSecurityContext(
      app,
      serverContext,
      useZone: useZone,
      requestClientCertificate: requestClientCertificate,
      requireClientCertificate: requireClientCertificate,
    );
  }

  /// The file of [path], as [AngelHttp.secure] reads its paths:
  ///
  /// * an absolute path, as `C:\certs\server.pem` on Windows or
  ///   `/etc/certs/server.pem`, as it is;
  /// * a `file:` URI, as `file:///etc/certs/server.pem`, as its path;
  /// * a relative path, of either separator on Windows, of the directory of
  ///   [Platform.script] if it is a file, as of `dart run`, and else of the
  ///   current directory.
  ///
  /// The path was resolved as a URI of the script, where a Windows path is
  /// not one: `C:\certs\server.pem` was of a scheme `c`, which failed.
  static String resolveFilePath(String path) {
    if (path.startsWith('file:')) return Uri.parse(path).toFilePath();
    if (p.isAbsolute(path)) return path;
    var script = Platform.script;
    if (script.isScheme('file')) {
      return p.normalize(p.join(p.dirname(script.toFilePath()), path));
    }
    return p.absolute(path);
  }

  /// Handles [request], for use with a server created outside of
  /// [startServer]. Like [handleRawRequestSafely], the returned future never
  /// fails: a malformed request gets `400 Bad Request`, and an error in the
  /// server `500 Internal Server Error`; both are logged.
  Future handleRequest(HttpRequest request) =>
      handleRawRequestSafely(request, request.response);

  @override
  void addCookies(HttpResponse response, Iterable<Cookie> cookies) =>
      response.cookies.addAll(cookies);

  @override
  Future<void> close() async {
    return await super.close();
  }

  /// Removes the given default headers of the server's responses, as
  /// [HttpHeadersValues.removeValues] does: a list removes each of its
  /// values, a value matches exactly, or ignoring case if nothing matches
  /// exactly, and a `null` value removes the header, whatever its values.
  void removeResponseHeader(Map<String, Object?> headers) {
    headers.keys.forEach(checkHeaderName);
    server?.defaultResponseHeaders.removeValues(headers);
  }

  /// Adds default headers to the server's responses, as
  /// [HttpHeadersValues.addValues] does: each value of a list, skipping a
  /// `null`. A header that a handler sets replaces one of the same name.
  /// A `server` is sent in place of `Angel3`, and a `content-type` has no
  /// effect on the responses of handlers, as of [AngelHttp.custom].
  ///
  /// A header that cannot be sent throws an [ArgumentError], and none of
  /// [headers] is added.
  void addResponseHeader(Map<String, Object?> headers) {
    checkHeaders(headers);
    server?.defaultResponseHeaders.addValues(headers);
  }

  @override
  Future<void> closeServer(HttpServer server) => server.close(force: true);

  /// Waits until `dart:io` has closed every connection, as it does once its
  /// response is sent.
  @override
  Future<void> connectionsClosed() async {
    var server = this.server;
    if (server != null) await allConnectionsClosed(server);
  }

  @override
  Future closeResponse(HttpResponse response) {
    var sending = _sending[response];
    if (sending == null) return response.close();
    return sending.then<void>((sink) async {
      if (!sink.isDropped) await response.close();
    });
  }

  /// What sends a large body of a buffered response, once it has.
  final Expando<Future<HttpResponseSink>> _sending = Expando();

  /// The headers of each response before its handler runs: the
  /// [HttpServer.defaultResponseHeaders], at the time, of the server it is
  /// of, which may not be this driver's, as the HTTP/1 one of an
  /// `AngelHttp2`.
  final Expando<List<(String, List<String>)>> _defaultHeaders = Expando();

  /// Those of a response's framing and connection are left out: `dart:io`
  /// sets them for each, and refuses `transfer-encoding` over HTTP/1.0.
  static List<(String, List<String>)> _headersOf(HttpHeaders headers) {
    const own = {
      HttpHeaders.connectionHeader,
      HttpHeaders.contentLengthHeader,
      HttpHeaders.transferEncodingHeader,
    };
    var all = <(String, List<String>)>[];
    headers.forEach((name, values) {
      if (!own.contains(name.toLowerCase())) all.add((name, List.of(values)));
    });
    return all;
  }

  /// `dart:io` refuses a status code once the headers are sent, and an error
  /// once the response is closed or its socket detached, or while a stream is
  /// added to it or it is flushed: each says what the handler did with the
  /// response.
  ///
  /// The `500` is a response of its own: what the handler set of the one it
  /// did not send, its headers, as a `content-length` or a
  /// `content-encoding` of the body it meant, and its cookies, is cleared,
  /// and the server's default headers are set again, with `cache-control:
  /// no-store`, so that no cache keeps the error.
  @override
  Future<void> endFailedDetachedResponse(
    HttpResponse response,
    Object error,
  ) async {
    var unsent = true;
    try {
      response.statusCode = HttpStatus.internalServerError;
    } on StateError {
      // The headers are sent.
      unsent = false;
    } catch (_) {
      return;
    }
    if (unsent) {
      try {
        var defaults = _defaultHeaders[response] ?? const [];
        response.cookies.clear();
        var headers = response.headers..clear();
        for (var (name, values) in defaults) {
          for (var value in values) {
            headers.add(name, value);
          }
        }
        // Of its own length, as clearing the headers ends chunking.
        var body = utf8.encode('500 Internal Server Error');
        headers
          ..contentLength = body.length
          ..contentType = ContentType.text
          ..set(HttpHeaders.cacheControlHeader, 'no-store');
        response.add(body);
        await response.close();
      } catch (e, st) {
        // The connection is closed, so that the client does not wait, unless
        // dart:io did, as it does if it could not end the response.
        response.deadline = Duration.zero;
        app.logger.warning(
          'Could not answer a detached response whose handler failed',
          e,
          st,
        );
      }
      return;
    }
    try {
      response.addError(abortErrorOf(error));
      await response.done.then((_) {}, onError: (_) {});
    } on StateError {
      // Closed, its socket taken, or still busy with an `addStream` or a
      // `flush` of the handler's: a close does nothing to the first two, and
      // is refused by the last.
      try {
        response.close().ignore();
      } on StateError {
        // Nothing would end it, and no error can be added to it, so its
        // connection is closed, which cancels the stream.
        response.deadline = Duration.zero;
      }
    } catch (_) {
      // Already ended.
    }
  }

  @override
  Future<HttpRequestContext> createRequestContext(
    HttpRequest request,
    HttpResponse response,
  ) {
    var uri = HttpRequestContext.uriOf(request);
    // The URI of a mock one was not parsed from a target.
    if (request is! MockHttpRequest && !isValidTarget(uri, request.method)) {
      throw AngelHttpException.badRequest(message: 'Invalid request target.');
    }
    var path = routedPath(uri.path);
    return HttpRequestContext.from(request, app, path);
  }

  @override
  Future<HttpResponseContext> createResponseContext(
    HttpRequest request,
    HttpResponse response, [
    HttpRequestContext? correspondingRequest,
  ]) {
    var defaults = _defaultHeaders[response] = _headersOf(response.headers);
    var context = HttpResponseContext(response, app, correspondingRequest)
      ..defaultHeaders = defaults
      ..stallTimeout = stallTimeout;
    context.serializer = (app.serializer ?? json.encode);
    context.encoders.addAll(app.encoders);
    return Future<HttpResponseContext>.value(context);
  }

  @override
  Stream<HttpResponse> createResponseStreamFromRawRequest(
    HttpRequest request,
  ) => Stream.fromIterable([request.response]);

  /// Asking for chunked encoding on an HTTP/1.0 response is ignored, as
  /// those clients cannot receive it (see [supportsChunkedEncoding]); any
  /// other failure is thrown.
  @override
  void setChunkedEncoding(HttpResponse response, bool value) {
    try {
      response.headers.chunkedTransferEncoding = value;
    } on HttpException catch (e) {
      // dart:io reports HTTP/1.0 only through this message.
      if (!value || !e.message.contains('HTTP 1.0')) rethrow;
    }
  }

  /// A request that every handler continued past without answering it is a
  /// `404`, as one of no route is.
  @override
  bool get notFoundIfUnanswered => true;

  /// HTTP/1.0 has no chunked encoding; Content-Length is sent instead.
  @override
  bool supportsChunkedEncoding(HttpRequest request) =>
      request.protocolVersion != '1.0';

  @override
  void setContentLength(HttpResponse response, int length) =>
      response.headers.contentLength = length;

  @override
  void setHeader(HttpResponse response, String key, String value) =>
      response.headers.set(key, value);

  @override
  void removeHeader(HttpResponse response, String key) =>
      response.headers.removeAll(key);

  @override
  void resetHeader(HttpResponse response, String key) =>
      HttpResponseContext.resetHeader(
        response.headers,
        key,
        _defaultHeaders[response] ?? const [],
      );

  @override
  void setStatusCode(HttpResponse response, int value) =>
      response.statusCode = value;

  @override
  void writeStringToResponse(HttpResponse response, String value) =>
      response.write(value);

  @override
  void writeToResponse(HttpResponse response, List<int> data) {
    // What is less, the system takes at once.
    if (data.length <= 65536) return response.add(data);
    var sink = HttpResponseSink(response, () => stallTimeout);
    _sending[response] = sink
        .addStream(Stream.value(data), null)
        // If the client left, closing the response tells.
        .then((_) => sink, onError: (_) => sink);
  }
}
