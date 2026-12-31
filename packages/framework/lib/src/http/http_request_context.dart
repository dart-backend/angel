import 'dart:async';
import 'dart:io';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:http_parser/http_parser.dart';
import 'package:meta/meta.dart';

import '../core/core.dart';
import '../util.dart';

/// An implementation of [RequestContext] that wraps a [HttpRequest].
class HttpRequestContext extends RequestContext<HttpRequest?> {
  Container? _container;
  MediaType _contentType = MediaType('text', 'plain');
  HttpRequest? _io;
  String? _override;
  String _path = '';
  Uri? _uri;

  @override
  Container? get container => _container;

  @override
  MediaType get contentType {
    return _contentType;
  }

  @override
  List<Cookie> get cookies {
    return rawRequest?.cookies ?? [];
  }

  @override
  HttpHeaders? get headers {
    return rawRequest?.headers;
  }

  /// The host, and the port if it is given, that the request is for: that of its
  /// target, if that is a full URL, whatever its `Host` header is (RFC 9112,
  /// section 3.2.2), as a proxy in front of the app may have checked it.
  @override
  String get hostname {
    var request = _io;
    if (request == null) return 'localhost';
    if (request is! MockHttpRequest && uri.host.isNotEmpty) {
      return uri.hasPort ? '${_hostOf(uri)}:${uri.port}' : _hostOf(uri);
    }
    return request.headers.value('host') ?? 'localhost';
  }

  /// The host of [uri] as in a `Host` header: an IPv6 address is in brackets.
  static String _hostOf(Uri uri) =>
      uri.host.contains(':') ? '[${uri.host}]' : uri.host;

  /// The underlying [HttpRequest] instance underneath this context.
  @override
  HttpRequest? get rawRequest => _io;

  @override
  Stream<List<int>>? get body => _io;

  @override
  String get method {
    return _override ?? originalMethod;
  }

  @override
  String get originalMethod {
    return rawRequest?.method ?? '';
  }

  @override
  String get path {
    return _path;
  }

  @override
  InternetAddress get remoteAddress {
    return _remoteAddress;
  }

  // Read once, in [from]: dart:io no longer tells it once the connection is
  // closed. Not a local address if it is not known, which checks may trust.
  InternetAddress _remoteAddress = InternetAddress.anyIPv4;

  X509Certificate? _clientCertificate;

  // Read once, in [from]: dart:io throws for a connection that is closed.
  @override
  X509Certificate? get clientCertificate => _clientCertificate;

  @override
  HttpSession? get session {
    return rawRequest?.session;
  }

  @override
  Uri get uri {
    var request = _io;
    return request == null ? Uri() : _uri ??= uriOf(request);
  }

  /// The URI of [request], but that a target such as `//a/b` is a path (see
  /// [originUri]). Of a mock request, whose URI was not parsed from a target,
  /// it is as given.
  @internal
  static Uri uriOf(HttpRequest request) =>
      request is MockHttpRequest ? request.uri : originUri(request.uri);

  /// Magically transforms an [HttpRequest] into a [RequestContext].
  static Future<HttpRequestContext> from(
    HttpRequest request,
    Angel app,
    String path,
  ) {
    var ctx = HttpRequestContext().._container = app.container.createChild();

    var override = request.method;

    if (app.allowMethodOverrides == true) {
      override =
          request.headers.value('x-http-method-override')?.toUpperCase() ??
          request.method;
    }

    ctx.app = app;
    if (request.headers.contentType != null) {
      try {
        ctx._contentType = MediaType.parse(
          request.headers.contentType.toString(),
        );
      } on FormatException catch (e) {
        // Keep the text/plain default, as RequestContext.contentType does.
        app.logger.warning(
          'Invalid media type [${request.headers.contentType}]',
          e,
        );
      }
    }
    ctx._override = override;
    ctx._path = path;
    ctx._io = request;
    ctx._remoteAddress =
        request.connectionInfo?.remoteAddress ?? ctx._remoteAddress;
    try {
      ctx._clientCertificate = request.certificate;
    } catch (_) {
      // The connection closed already, so the request has no one to answer:
      // dart:io throws a StateError once the socket is destroyed, and a
      // TypeError once it is only closed.
    }

    return Future.value(ctx);
  }

  @override
  Future close() {
    //_contentType = null;
    _io = null;
    _override = null;
    //_path = null;
    return super.close();
  }
}
