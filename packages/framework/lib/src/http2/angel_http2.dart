import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart' hide Header;
import 'package:angel3_framework/http.dart';
import 'package:http2/transport.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';

import '../http/connections.dart';
import '../http/headers.dart';
import 'body_pump.dart';
import 'default_headers.dart';
import 'http2_request_context.dart';
import 'http2_response_context.dart';
import 'http2_session.dart';

import 'package:uuid/uuid.dart';

/// Boots a shared server instance. Use this if launching multiple isolates.
///
/// [requestClientCertificate] and [requireClientCertificate] are as of
/// [AngelHttp2.new].
Future<SecureServerSocket> startSharedHttp2(
  Object? address,
  int port,
  SecurityContext ctx, {
  bool requestClientCertificate = false,
  bool requireClientCertificate = false,
}) {
  return SecureServerSocket.bind(
    address,
    port,
    ctx,
    shared: true,
    requestClientCertificate: requestClientCertificate,
    requireClientCertificate: requireClientCertificate,
  );
}

/// Adapts `package:http2`'s [ServerTransportConnection] to serve Angel.
class AngelHttp2
    extends
        Driver<
          Socket,
          ServerTransportStream,
          SecureServerSocket,
          Http2RequestContext,
          Http2ResponseContext
        > {
  /// The HTTP/2 settings sent to each client, or `null` for the defaults of
  /// `package:http2`.
  final ServerSettings? settings;
  AngelHttp? _http;
  final StreamController<HttpRequest> _onHttp1 = StreamController();
  final Map<String, MockHttpSession> _sessions = {};
  final Map<String, DateTime> _sessionLastSeen = {};
  DateTime _lastSessionPrune = DateTime.now();
  final Uuid _uuid = Uuid();
  _AngelHttp2ServerSocket? _artificial;

  /// The open HTTP/2 connections, which [drain] lets finish.
  final Set<ServerTransportConnection> _connections = {};

  /// The status, headers and cookies the driver sets on a stream (for a
  /// buffered response, or an error fallback). HTTP/2 needs them in one
  /// HEADERS frame that starts with `:status`, so they are collected here and
  /// sent before the first DATA frame, or on [closeResponse].
  final Expando<_PendingHeaders> _pending = Expando();

  /// How long a session may go unused before it is discarded.
  ///
  /// Expired sessions are pruned periodically (at least every minute, or
  /// every [sessionTimeout] if shorter), so the session store does not grow
  /// without bound. Defaults to 20 minutes, like `dart:io`'s `HttpServer`.
  final Duration sessionTimeout;

  /// How long a client may take nothing of a response that waits for it, before
  /// its stream is reset, so that it cannot keep the request open, and what its
  /// `shutdownHooks` release in use. `null` waits for as long as it is connected.
  ///
  /// The time that a handler, or a stream that it sends, has nothing to send does
  /// not count. Each 64 KB that the client takes starts it again, so the default
  /// of a minute is enough at about 1 KB per second. A client may have a much
  /// larger flow control window, which it may open again only once half of it is
  /// read: raise this if such clients are slow.
  ///
  /// It is that of the HTTP/1 connections of `allowHttp1` too: see
  /// [AngelHttp.stallTimeout].
  Duration? get stallTimeout => _stallTimeout;

  set stallTimeout(Duration? value) {
    _stallTimeout = value;
    _http?.stallTimeout = value;
  }

  Duration? _stallTimeout = const Duration(seconds: 60);

  static const Duration _maxPruneInterval = Duration(minutes: 1);

  /// The socket the server listens on, or `null` before it has started.
  SecureServerSocket? get socket => _artificial;

  AngelHttp2._(
    Angel app,
    Future<SecureServerSocket> Function(dynamic, int) serverGenerator,
    bool useZone,
    bool allowHttp1,
    this.settings,
    this.sessionTimeout,
  ) : super(app, serverGenerator, useZone: useZone) {
    if (allowHttp1) {
      final http = _http = AngelHttp(app, useZone: useZone);
      Angel.runOutsideStart(() => onHttp1.listen(http.handleRequest));
    }
  }

  /// An HTTP/2 server of [securityContext].
  ///
  /// If [requestClientCertificate], the server asks each client for a
  /// certificate (mutual TLS), which [RequestContext.clientCertificate]
  /// gives, for HTTP/2 requests and the HTTP/1 ones of [allowHttp1] alike.
  /// A client may still connect without one. Trust the certificates that
  /// may sign one with [SecurityContext.setClientAuthorities] and
  /// [SecurityContext.setTrustedCertificates]: a client whose certificate
  /// does not verify fails the handshake.
  ///
  /// If [requireClientCertificate], the server asks for one too, and a
  /// client that presents none fails the handshake.
  factory AngelHttp2(
    Angel app,
    SecurityContext securityContext, {
    bool useZone = true,
    bool allowHttp1 = false,
    ServerSettings? settings,
    Duration sessionTimeout = const Duration(minutes: 20),
    bool requestClientCertificate = false,
    bool requireClientCertificate = false,
  }) {
    return AngelHttp2.custom(
      app,
      securityContext,
      (address, port, ctx) => SecureServerSocket.bind(
        address,
        port,
        ctx,
        requestClientCertificate: requestClientCertificate,
        requireClientCertificate: requireClientCertificate,
      ),
      useZone: useZone,
      allowHttp1: allowHttp1,
      settings: settings,
      sessionTimeout: sessionTimeout,
    );
  }

  /// An HTTP/2 server on the socket that the given function binds, with [ctx].
  factory AngelHttp2.custom(
    Angel app,
    SecurityContext ctx,
    Future<SecureServerSocket> Function(
      InternetAddress? address,
      int port,
      SecurityContext ctx,
    )
    serverGenerator, {
    bool useZone = true,
    bool allowHttp1 = false,
    ServerSettings? settings,
    Duration sessionTimeout = const Duration(minutes: 20),
  }) {
    return AngelHttp2._(
      app,
      (address, port) async {
        var addr = address is InternetAddress
            ? address
            : InternetAddress.tryParse('$address') ??
                  // As `HttpServer.bind` does with a name, such as `localhost`.
                  (await InternetAddress.lookup('$address')).first;
        return serverGenerator(addr, port, ctx);
      },
      useZone,
      allowHttp1,
      settings,
      sessionTimeout,
    );
  }

  /// Fires when an HTTP/1.x request is received.
  ///
  /// It is of every server that [startServer] binds, as when a start that
  /// failed is tried again, and ends once the driver is closed, or drained.
  Stream<HttpRequest> get onHttp1 => _onHttp1.stream;

  /// The default headers of HTTP/2 responses.
  final DefaultResponseHeaders _http2Defaults = DefaultResponseHeaders();

  /// The changes to the default headers, which the server of the HTTP/1
  /// requests that `allowHttp1` serves gets as it starts.
  final List<void Function(HttpHeaders)> _http1Defaults = [];

  /// Adds default headers to the responses, HTTP/2 ones and those of the
  /// HTTP/1 requests that `allowHttp1` serves, by the rules of
  /// [AngelHttp.addResponseHeader]: a header that a handler sets replaces one
  /// of the same name. Unlike that one, it may be called before
  /// [startServer] too.
  ///
  /// A header that cannot be sent throws an [ArgumentError], and none of
  /// [headers] is added.
  void addResponseHeader(Map<String, Object?> headers) {
    var copy = copyHeaders(headers);
    checkHeaders(copy);
    _changeHttp1Defaults((d) => d.addValues(copy));
    _http2Defaults.add(copy);
  }

  /// Removes default headers of the responses, by the rules of
  /// [AngelHttp.removeResponseHeader], including those that `dart:io` adds
  /// to the HTTP/1 ones. Like [addResponseHeader], it may be called before
  /// [startServer] too.
  void removeResponseHeader(Map<String, Object?> headers) {
    var copy = copyHeaders(headers);
    copy.keys.forEach(checkHeaderName);
    _changeHttp1Defaults((d) => d.removeValues(copy));
    _http2Defaults.remove(copy);
  }

  /// Applies [change] to the HTTP/1 server running, if any, and keeps it for
  /// the server started next. The running server changes first, so that a
  /// change it does not take changes nothing.
  void _changeHttp1Defaults(void Function(HttpHeaders) change) {
    var defaults = _artificial?.http1.defaultResponseHeaders;
    if (defaults != null) change(defaults);
    _http1Defaults.add(change);
  }

  @override
  Future<SecureServerSocket> generateServer([
    Object? address,
    int? port,
  ]) async {
    var s = await serverGenerator(address ?? '127.0.0.1', port ?? 0);
    try {
      var artificial = _AngelHttp2ServerSocket(s, this);
      for (var change in _http1Defaults) {
        change(artificial.http1.defaultResponseHeaders);
      }
      return _artificial = artificial;
    } catch (_) {
      // Bound already, and no one else has it to close.
      await s.close();
      rethrow;
    }
  }

  /// Gives [request], of an HTTP/1 server of this driver, to [onHttp1]. With
  /// no one to answer it, as once its listener has cancelled, its connection
  /// is closed, rather than left waiting.
  void _forwardHttp1(HttpRequest request) {
    if (_onHttp1.hasListener && !_onHttp1.isClosed) {
      _onHttp1.add(request);
    } else {
      request.response.deadline = Duration.zero;
    }
  }

  /// Ends [onHttp1]. Not waited for, as it completes only once listened to.
  void _endHttp1() => unawaited(_onHttp1.close());

  bool _closeCalled = false;

  @override
  Future<void> close() {
    var closing = super.close();
    // A later call completes at once, while the first still drains.
    if (_closeCalled) return closing;
    _closeCalled = true;
    return closing.whenComplete(_endHttp1);
  }

  Future<void>? _drainingHttp2;

  /// Drains HTTP/1 requests too, which `allowHttp1` serves. Calling it again
  /// returns the same future.
  @override
  Future<void> drain() =>
      _drainingHttp2 ??= _drainHttp2().whenComplete(_endHttp1);

  Future<void> _drainHttp2() async {
    await _artificial?.close();
    var http = _http?..closeTimeout = closeTimeout;
    await Future.wait([super.drain(), ?http?.drain()]);
  }

  /// The headers of [pending], with the defaults it has none of.
  List<Header> _headersOf(_PendingHeaders pending) =>
      pending.toHeaders(_http2Defaults);

  _PendingHeaders _pendingFor(ServerTransportStream response) =>
      _pending[response] ??= _PendingHeaders();

  @override
  void addCookies(ServerTransportStream response, Iterable<Cookie> cookies) {
    _pendingFor(response).cookies.addAll(cookies);
  }

  /// Also closes the connections still open, HTTP/2 and HTTP/1.
  @override
  Future<void> closeServer(SecureServerSocket server) async {
    await server.close();
    await _artificial?.http1.close(force: true);
    await Future.wait([
      for (var connection in _connections.toList())
        connection.terminate().catchError((_) {}),
    ]);
  }

  /// Ends each HTTP/2 connection once its streams are done (with a GOAWAY),
  /// and waits for the HTTP/1 connections to close too.
  @override
  Future<void> connectionsClosed() async {
    var http1 = _artificial?.http1;
    await Future.wait([
      for (var connection in _connections.toList())
        connection.finish().catchError((_) {}),
      if (http1 != null) allConnectionsClosed(http1),
    ]);
  }

  /// Ends a stream the driver wrote to (see [_pending]). A stream it never
  /// wrote to is reset instead, since no valid response can be sent on it, as
  /// is one whose [Http2ResponseContext] sent its own headers but not those of
  /// the driver (e.g. an error fallback after a response started streaming).
  @override
  Future closeResponse(ServerTransportStream response) {
    if (Http2ResponseContext.clientLeft(response)) return Future.value();
    var pending = _pending[response];
    if (pending == null ||
        (!pending.sent && Http2ResponseContext.sentHeaders(response))) {
      response.terminate();
    } else if (!pending.closed) {
      pending.closed = true;
      if (pending.sent) {
        return _endBody(response, pending.pump);
      }
      pending.sent = true;
      response.sendHeaders(_headersOf(pending), endStream: true);
    }
    return Future.value();
  }

  /// Resets the stream, as no response can be known to be valid on it, but
  /// one the handler ended, through the stream of its response, which is
  /// left to finish sending: a reset would drop the data still queued, as
  /// under flow control.
  @override
  Future<void> endFailedDetachedResponse(
    ServerTransportStream response,
    Object error,
  ) async {
    if (Http2ResponseContext.endedByHandler(response)) return;
    try {
      response.terminate();
    } catch (_) {
      // Already ended.
    }
  }

  @override
  Future sendResponse(
    Socket request,
    ServerTransportStream response,
    RequestContext req,
    ResponseContext res, {
    bool ignoreFinalizers = false,
  }) {
    // An unbuffered Http2ResponseContext adds this itself when it sends its
    // headers; a buffered one is sent by the driver. The cookie goes on after
    // the response finalizers, which may be the first to read `req.session`.
    // Of one its handler detached, nothing is run or sent (see super).
    if (res.isDetached || !res.isBuffered || res is! Http2ResponseContext) {
      return super.sendResponse(
        request,
        response,
        req,
        res,
        ignoreFinalizers: ignoreFinalizers,
      );
    }
    var finalizers = ignoreFinalizers ? Future.value() : res.runFinalizers(req);
    return finalizers.then((_) {
      res.addSessionCookie();
      if (req is Http2RequestContext) req.markHeadersSent();
      return super.sendResponse(
        request,
        response,
        req,
        res,
        ignoreFinalizers: true,
      );
    });
  }

  @override
  Future<Http2RequestContext> createRequestContext(
    Socket request,
    ServerTransportStream response,
  ) async {
    _pruneSessions();
    var req = await Http2RequestContext.from(
      response,
      request,
      app,
      _sessions,
      _uuid,
      onSessionCreated: (session) =>
          _sessionLastSeen[session.id] = DateTime.now(),
      onSessionDestroyed: (session) => _sessionLastSeen.remove(session.id),
    );
    // Reading `req.session` here would create a session for every request.
    if (req.hasSession) _sessionLastSeen[req.session!.id] = DateTime.now();
    return req;
  }

  /// Discards sessions unused for longer than [sessionTimeout].
  void _pruneSessions() {
    var now = DateTime.now();
    var interval = sessionTimeout < _maxPruneInterval
        ? sessionTimeout
        : _maxPruneInterval;
    if (now.difference(_lastSessionPrune) < interval) return;
    _lastSessionPrune = now;

    var expired = [
      for (var MapEntry(key: id, value: lastSeen) in _sessionLastSeen.entries)
        if (now.difference(lastSeen) > sessionTimeout) id,
    ];
    for (var id in expired) {
      _sessionLastSeen.remove(id);
      var session = _sessions.remove(id);
      try {
        if (session is Http2Session) session.timeOut();
      } catch (e, st) {
        // Of the app's callback, not of the request that this is run for.
        app.logger.severe('The onTimeout of a session failed', e, st);
      }
    }
  }

  @override
  Future<Http2ResponseContext> createResponseContext(
    Socket request,
    ServerTransportStream response, [
    Http2RequestContext? correspondingRequest,
  ]) async {
    return Http2ResponseContext(
        app,
        response,
        correspondingRequest,
        defaultHeaders: _http2Defaults,
        stallTimeout: stallTimeout,
      )
      ..serializer = (app.serializer ?? json.encode)
      ..encoders.addAll(app.encoders);
  }

  @override
  Stream<ServerTransportStream> createResponseStreamFromRawRequest(
    Socket request,
  ) {
    var connection = ServerTransportConnection.viaSocket(
      request,
      settings: settings,
    );
    _connections.add(connection);
    request.done
        .then((_) {}, onError: (_) {})
        .whenComplete(() => _connections.remove(connection));
    return connection.incomingStreams;
  }

  @override
  void setChunkedEncoding(ServerTransportStream response, bool value) {
    // Do nothing in HTTP/2
  }

  @override
  void setContentLength(ServerTransportStream response, int length) {
    setHeader(response, 'content-length', length.toString());
  }

  @override
  void setHeader(ServerTransportStream response, String key, String? value) {
    // HTTP/2 header names must be lowercase.
    _pendingFor(response).headers[key.toLowerCase()] = value!;
  }

  @override
  void removeHeader(ServerTransportStream response, String key) {
    _pendingFor(response).headers.remove(key.toLowerCase());
  }

  @override
  void setStatusCode(ServerTransportStream response, int value) {
    _pendingFor(response).statusCode = value;
  }

  /// A request that every handler continued past without answering it is a
  /// `404`, as one of no route is.
  @override
  bool get notFoundIfUnanswered => true;

  @override
  Uri get uri => Uri(
    scheme: 'https',
    host: server?.address.address,
    port: server?.port != 443 ? server?.port : null,
  );

  @override
  void writeStringToResponse(ServerTransportStream response, String value) {
    writeToResponse(response, utf8.encode(value));
  }

  @override
  void writeToResponse(ServerTransportStream response, List<int> data) {
    if (Http2ResponseContext.clientLeft(response)) return;
    var pending = _pendingFor(response);
    if (!pending.sent) {
      pending.sent = true;
      response.sendHeaders(_headersOf(pending));
    }
    var pump = pending.pump;
    if (pump == null && data.length > BodyPump.threshold) {
      pump = pending.pump = BodyPump(response, stallTimeout);
    }
    pump == null ? response.sendData(data) : pump.add(data);
  }

  Future<void> _endBody(ServerTransportStream response, BodyPump? pump) async {
    await pump?.finish();
    await BodyPump.end(response, stallTimeout);
  }
}

class _PendingHeaders {
  int statusCode = 200;
  final Map<String, String> headers = {};
  final List<Cookie> cookies = [];
  bool sent = false, closed = false;

  /// What sends the body, if that is large.
  BodyPump? pump;

  List<Header> toHeaders(DefaultResponseHeaders defaults) => [
    Header.ascii(':status', statusCode.toString()),
    for (var entry in headers.entries)
      if (DefaultResponseHeaders.isAllowed(entry.key))
        Header.ascii(entry.key, entry.value),
    ...defaults.headersFor({for (var name in headers.keys) name.toLowerCase()}),
    for (var cookie in cookies) Header.ascii('set-cookie', cookie.toString()),
  ];
}

class _FakeServerSocket extends Stream<Socket> implements ServerSocket {
  final _AngelHttp2ServerSocket angel;
  final _ctrl = StreamController<Socket>();

  _FakeServerSocket(this.angel);

  @override
  InternetAddress get address => angel.address;

  @override
  Future<ServerSocket> close() async {
    await (_ctrl.close());
    return this;
  }

  @override
  int get port => angel.port;

  @override
  StreamSubscription<Socket> listen(
    void Function(Socket event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return _ctrl.stream.listen(
      onData,
      cancelOnError: cancelOnError,
      onError: onError,
      onDone: onDone,
    );
  }
}

class _AngelHttp2ServerSocket extends Stream<SecureSocket>
    implements SecureServerSocket {
  final SecureServerSocket socket;
  final AngelHttp2 driver;
  final _ctrl = StreamController<SecureSocket>();
  late _FakeServerSocket _fake;
  StreamSubscription? _sub;

  /// The server of the HTTP/1 connections.
  late final HttpServer http1;

  _AngelHttp2ServerSocket(this.socket, this.driver) {
    _fake = _FakeServerSocket(this);
    http1 = HttpServer.listenOn(_fake);
    // Not piped, which would close `onHttp1` with this server, where a start
    // that failed may be tried again with another.
    http1.listen(driver._forwardHttp1);
    _sub = socket.listen(
      (socket) {
        var protocol = socket.selectedProtocol;
        if (protocol == null ||
            protocol == 'http/1.0' ||
            protocol == 'http/1.1') {
          // Without allowHttp1 (or a listener on onHttp1), nothing would
          // ever answer the connection, and it would be buffered forever.
          if (driver._onHttp1.hasListener) {
            _fake._ctrl.add(socket);
          } else {
            socket.destroy();
          }
        } else if (protocol == 'h2' || protocol == 'h2-14') {
          _ctrl.add(socket);
        } else {
          socket.destroy();
          // Not thrown: nothing would catch it, which ends the process.
          driver.app.logger.warning(
            'AngelHttp2 does not support $protocol as an ALPN protocol.',
          );
        }
      },
      onDone: _ctrl.close,
      onError: (e, st) {
        driver.app.logger.warning(
          'HTTP/2 incoming connection failure: ',
          e,
          st as StackTrace,
        );
      },
    );
  }

  @override
  InternetAddress get address => socket.address;

  @override
  int get port => socket.port;

  @override
  Future<SecureServerSocket> close() {
    _sub?.cancel();
    _fake.close();
    _ctrl.close();
    return socket.close();
  }

  @override
  StreamSubscription<SecureSocket> listen(
    void Function(SecureSocket event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return _ctrl.stream.listen(
      onData,
      cancelOnError: cancelOnError,
      onError: onError,
      onDone: onDone,
    );
  }
}
