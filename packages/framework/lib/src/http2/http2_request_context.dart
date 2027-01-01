import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_framework/angel3_framework.dart' hide Header;
import 'package:collection/collection.dart' show IterableExtension;
import 'package:http2/transport.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:uuid/uuid.dart';
import 'package:meta/meta.dart';

import '../util.dart';
import 'http2_response_context.dart';
import 'http2_session.dart';

/// A request received over HTTP/2.
class Http2RequestContext extends RequestContext<ServerTransportStream?> {
  final StreamController<List<int>> _body = StreamController();
  @override
  final Container container;
  List<Cookie> _cookies = <Cookie>[];
  HttpHeaders? _headers;
  String? _method, _override, _path;
  ServerTransportStream? _stream;
  Uri? _uri;
  HttpSession? _session;
  HttpSession Function({bool store})? _createSession;
  void Function()? _onClose;

  Http2RequestContext._(this.container);

  @override
  Stream<List<int>> get body => _body.stream;

  /// Reads a request from [stream], whose session is one of [sessions].
  ///
  /// [onSessionCreated] is called with a session added to them, and
  /// [onSessionDestroyed] with one that was destroyed, and so removed.
  static Future<Http2RequestContext> from(
    ServerTransportStream stream,
    Socket socket,
    Angel app,
    Map<String, MockHttpSession> sessions,
    Uuid uuid, {
    void Function(MockHttpSession session)? onSessionCreated,
    void Function(MockHttpSession session)? onSessionDestroyed,
  }) {
    var c = Completer<Http2RequestContext>();
    var req = Http2RequestContext._(app.container.createChild())
      ..app = app
      .._stream = Http2ResponseContext.endNoting(stream);
    try {
      req._remoteAddress = socket.remoteAddress;
    } catch (_) {
      // The connection closed already.
    }
    if (socket is SecureSocket) {
      try {
        req._clientCertificate = socket.peerCertificate;
      } catch (_) {
        // The connection closed already, so the request has no one to answer:
        // dart:io throws a StateError once the socket is destroyed, and a
        // TypeError once it is only closed.
      }
    }

    var headers = req._headers = MockHttpHeaders();
    // String scheme = 'https', host = socket.address.address, path = '';
    var uri = Uri(
      scheme: 'https',
      host: socket.address.address,
      port: socket.port,
    );
    var cookies = <Cookie>[];
    // Whether the path is that of the server as a whole, not of `/*`.
    var isAsterisk = false;

    void finalize() {
      if (c.isCompleted) return;
      if (req._method == null || req._path == null) {
        throw AngelHttpException.badRequest(
          message: 'Missing :method or :path pseudo-header.',
        );
      }
      if (isAsterisk && req._method != 'OPTIONS') {
        throw AngelHttpException.badRequest(message: 'Invalid :path.');
      }
      if (app.allowMethodOverrides) {
        var overrides = headers['x-http-method-override'];
        if (overrides != null && overrides.length > 1) {
          throw AngelHttpException.badRequest(
            message: 'Several X-HTTP-Method-Override headers.',
          );
        }
        req._override = overrides?.first.toUpperCase();
      }
      try {
        // Which parses it, and fails as dart:io does for an HTTP/1 request.
        headers.contentType;
      } on HttpException {
        throw AngelHttpException.badRequest(message: 'Invalid Content-Type.');
      }
      req
        .._cookies = List.unmodifiable(cookies)
        .._uri = uri;

      // Apply the session only now that the cookie headers have been read.
      // An unknown id gets a fresh session rather than adopting the
      // client-chosen id, which would allow session fixation.
      // A browser may send several, as one of an older version for a path such
      // as `/auth`, which comes first: the first of a session counts.
      var session = cookies
          .where((c) => c.name == 'DARTSESSID')
          .map((c) => sessions[c.value])
          .firstWhereOrNull((session) => session != null);
      if (session is Http2Session) session.markKnown();
      req._session = session;
      // A new session is only created once `session` is read, like dart:io:
      // creating one per cookie-less request would let any client fill the
      // session store until the sessions expire.
      req._createSession = ({bool store = true}) {
        var id = uuid.v4();
        var session = Http2Session(
          id: id,
          onDestroy: (session) {
            if (!identical(sessions[id], session)) return;
            sessions.remove(id);
            onSessionDestroyed?.call(session);
          },
        );
        if (store) {
          sessions[id] = session;
          onSessionCreated?.call(session);
        }
        return session;
      };

      c.complete(req);
    }

    void parseHost(String value) {
      // Parse as an authority ("host[:port]"), not as a full URI, where
      // "example.com:8443" would be read as a scheme.
      var inUri = Uri.tryParse('//$value');
      if (inUri == null || inUri.host.isEmpty) return;
      uri = uri.replace(host: inUri.host);
      if (inUri.hasPort) uri = uri.replace(port: inUri.port);
    }

    var hasAuthority = false;
    void handleHeader(Header header) {
      // Header bytes come straight from the client: decode them without
      // throwing (Latin-1 accepts every byte, matching dart:io), and do not
      // percent-decode or comma-split values, which would corrupt them.
      var name = latin1.decode(header.name).toLowerCase();
      var value = latin1.decode(header.value);

      switch (name) {
        case ':method':
          req._method = value;
          break;
        case ':path':
          // Of a host, so that a path of `//a/b` is not taken for one. Nor is
          // `admin` one of `/admin`, past what a proxy allows or denies.
          // An empty one, which some clients send, is the root.
          var inUri =
              value.isEmpty || value.startsWith('/') || value.startsWith('?')
              ? Uri.tryParse('https://localhost$value')
              : value == '*'
              ? Uri(path: '*')
              : null;
          if (inUri == null) {
            throw AngelHttpException.badRequest(message: 'Invalid :path.');
          }
          isAsterisk = value == '*';
          uri = uri.replace(path: inUri.path);
          if (inUri.hasQuery) uri = uri.replace(query: inUri.query);
          req._path = routedPath(uri.path);
          break;
        case ':scheme':
          uri = uri.replace(scheme: value);
          break;
        case ':authority':
          // HTTP/2 clients send :authority instead of Host.
          if (value.isEmpty) break;
          hasAuthority = true;
          parseHost(value);
          headers.set('host', value);
          break;
        case 'cookie':
          // One value, as HTTP/1 has: a client may split it into several
          // headers (RFC 9113, section 8.2.3).
          var previous = headers.value('cookie');
          headers.set('cookie', previous == null ? value : '$previous; $value');
          var cookieStrings = value.split(';').map((s) => s.trim());

          for (var cookieString in cookieStrings) {
            try {
              cookies.add(Cookie.fromSetCookieValue(cookieString));
            } catch (_) {
              // Ignore malformed cookies, and just don't add them to the container.
            }
          }
          break;
        case 'host':
          // Not the target of the request then (RFC 9113, section 8.3.1), which
          // a proxy in front of the app may have checked.
          if (hasAuthority) break;
          parseHost(value);
          headers.set('host', value);
          break;
        default:
          headers.add(name, value);
          break;
      }
    }

    // Body data is read only as fast as the handler consumes it, so an
    // unread or slowly read body is held back by HTTP/2 flow control rather
    // than buffered in memory. Once nobody can read it any more, it is
    // drained and discarded.
    late StreamSubscription<StreamMessage> sub;
    var waitingForReader = false, pausedByReader = false;
    void stopWaiting() {
      if (waitingForReader) {
        waitingForReader = false;
        sub.resume();
      }
    }

    void readerResumed() {
      if (pausedByReader) {
        pausedByReader = false;
        sub.resume();
      }
    }

    // A reader that cancels while paused (e.g. a body rejected mid-parse)
    // never resumes, so cancelling and closing release its pause too.
    void stopReading() {
      stopWaiting();
      readerResumed();
    }

    req._body
      ..onListen = stopWaiting
      ..onPause = () {
        if (!pausedByReader) {
          pausedByReader = true;
          sub.pause();
        }
      }
      ..onResume = readerResumed
      ..onCancel = stopReading;

    void fail(Object error, StackTrace stackTrace) {
      if (!c.isCompleted) {
        c.completeError(error, stackTrace);
        // No request context will read or close the body, so discard the
        // rest of it; holding it back would stall the stream's flow control.
        req._body.close();
        stopReading();
      } else if (!req._body.isClosed) {
        // The subscription is cancelled, so nothing else ends it.
        req._body
          ..addError(error, stackTrace)
          ..close();
      }
    }

    sub = stream.incomingMessages.listen(
      (msg) {
        // Nothing may throw out of this listener: it runs outside the
        // request's error zone, so an exception here would be unhandled
        // and terminate the whole server.
        try {
          if (msg is DataStreamMessage) {
            finalize();
            if (!req._body.isClosed) {
              // Kept even while waiting, so no body bytes are ever lost.
              req._body.add(msg.bytes);
              if (!req._body.hasListener && !waitingForReader) {
                // Wait for the handler to read the body (or close the request).
                waitingForReader = true;
                sub.pause();
              }
            }
          } else if (msg is HeadersStreamMessage) {
            if (c.isCompleted) {
              // Trailers: they must not change the request, which is already
              // being handled, and are not exposed.
              return;
            }
            msg.headers.forEach(handleHeader);
            // Without waiting for the body, as over HTTP/1: the client may wait
            // for an answer before it sends any.
            finalize();
          }
        } catch (e, st) {
          fail(e, st);
        }
      },
      onDone: () {
        try {
          finalize();
        } catch (e, st) {
          fail(e, st);
        }
        req._body.close();
      },
      cancelOnError: true,
      onError: fail,
    );
    req._onClose = stopReading;

    return c.future;
  }

  @override
  List<Cookie> get cookies => _cookies;

  /// The underlying HTTP/2 [ServerTransportStream], the same as the
  /// [Http2ResponseContext.stream] of the response.
  ServerTransportStream? get stream => _stream;

  @override
  Uri? get uri => _uri;

  /// The user's HTTP session, created on first access if the client did not
  /// send the id of an existing one.
  ///
  /// A new session's id reaches the client in a `DARTSESSID` cookie, which
  /// can only go out with the response headers: read this before an
  /// unbuffered response starts its body, or the session is lost.
  ///
  /// Once a session is destroyed, as to log a user out, this is a new one.
  @override
  HttpSession? get session {
    if (_isDestroyed(_session)) _session = null;
    if (_session == null && _createSession != null && _headersSent) {
      app?.logger.warning(
        'A session was created after the response headers were sent, so the '
        'client will not get its DARTSESSID cookie. Read req.session before '
        'writing the response body.',
      );
      // Usable for the rest of this request, but not kept: no client can
      // send its id back, so storing it would only fill the session store.
      return _session = _createSession!(store: false);
    }
    return _session ??= _createSession?.call();
  }

  bool _headersSent = false;

  /// Called when the response's headers are sent (or, for a buffered
  /// response, once its session cookie has been decided).
  @internal
  void markHeadersSent() => _headersSent = true;

  /// Whether this request has a session, without creating one.
  bool get hasSession => _session != null && !_isDestroyed(_session);

  static bool _isDestroyed(HttpSession? session) =>
      session is Http2Session && session.isDestroyed;

  @override
  InternetAddress get remoteAddress => _remoteAddress;

  // Read once, in [from], as over HTTP/1: a closed socket throws.
  InternetAddress _remoteAddress = InternetAddress.anyIPv4;

  X509Certificate? _clientCertificate;

  // Read once, in [from]: dart:io throws for a connection that is closed.
  @override
  X509Certificate? get clientCertificate => _clientCertificate;

  @override
  String get path {
    return _path ?? '';
  }

  @override
  String get originalMethod {
    return _method ?? 'GET';
  }

  @override
  String get method {
    return _override ?? _method ?? 'GET';
  }

  @override
  String get hostname => _headers?.value('host') ?? 'localhost';

  @override
  HttpHeaders? get headers => _headers;

  @override
  Future close() {
    _body.close();
    _onClose?.call();
    return super.close();
  }

  @override
  ServerTransportStream? get rawRequest => _stream;
}
