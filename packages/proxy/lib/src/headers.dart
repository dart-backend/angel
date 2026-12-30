import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';

/// Headers of one connection, not of the message, which a proxy does not
/// send on (RFC 9110, section 7.6.1).
const _hopByHop = [
  'connection',
  'keep-alive',
  'proxy-authenticate',
  'proxy-authorization',
  'proxy-connection',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
];

/// Removes the headers that are of one connection only from [headers], whose
/// names are in lower case: also those that `Connection` names.
void removeHopByHopHeaders(Map<String, String> headers) {
  var named = headers['connection']?.split(',') ?? const [];
  for (var name in named) {
    headers.remove(name.trim().toLowerCase());
  }
  _hopByHop.forEach(headers.remove);
}

/// The headers of [req] for another server, by their names in lower case,
/// with the `X-Forwarded-*` ones. Those that the HTTP client sets itself are
/// left out: `Host` and `Content-Length`.
Map<String, String> forwardedHeaders(
  RequestContext req, {
  required bool trustForwarded,
}) {
  var headers = <String, String>{};
  req.headers?.forEach((name, values) {
    name = name.toLowerCase();
    headers[name] = values.join(name == 'cookie' ? '; ' : ',');
  });

  // The context of an HTTP/2 request only has them parsed.
  if (req is! HttpRequestContext && req.cookies.isNotEmpty) {
    headers['cookie'] = [
      for (var cookie in req.cookies) '${cookie.name}=${cookie.value}',
    ].join('; ');
  }

  var host = headers['host'];
  removeHopByHopHeaders(headers);
  headers
    ..remove('host')
    ..remove('content-length')
    ..remove('http2-settings')
    // This server has already asked for the body.
    ..remove('expect');

  var proto = _schemeOf(req);
  if (trustForwarded) {
    host = headers['x-forwarded-host'] ?? host;
    proto = headers['x-forwarded-proto'] ?? proto;
  } else {
    // Any client can send these, which tell the same as those set below.
    headers.removeWhere(
      (name, _) =>
          name == 'forwarded' ||
          name == 'x-real-ip' ||
          (name.startsWith('x-forwarded-') && name != 'x-forwarded-for'),
    );
  }
  var port = trustForwarded ? headers['x-forwarded-port'] : null;
  port ??= _portOf(host, proto);

  void set(String name, String? value) {
    if (value == null) {
      headers.remove(name);
    } else {
      headers[name] = value;
    }
  }

  set(
    'x-forwarded-for',
    [
      ?headers['x-forwarded-for'],
      req.remoteAddress.address,
    ].where((address) => address.trim().isNotEmpty).join(', '),
  );
  set('x-forwarded-host', host);
  set('x-forwarded-port', port);
  set('x-forwarded-proto', proto);

  return headers;
}

/// The scheme that [req] was sent with, or `null` if it is not known.
String? _schemeOf(RequestContext req) {
  // HTTP/2 is only served over TLS.
  if (req is! HttpRequestContext) return 'https';
  var raw = req.rawRequest;
  // dart:io takes the scheme from this header if the client sends it, and has
  // no other way to tell that of the connection.
  if (raw == null || raw.headers['x-forwarded-proto'] != null) return null;
  var scheme = raw.requestedUri.scheme;
  return scheme.isEmpty ? null : scheme;
}

/// The port of the `Host` header [host], or else of the scheme [proto].
String? _portOf(String? host, String? proto) {
  var uri = host == null ? null : Uri.tryParse('//$host');
  if (uri != null && uri.hasPort) return '${uri.port}';
  return switch (proto) {
    'http' => '${HttpClient.defaultHttpPort}',
    'https' => '${HttpClient.defaultHttpsPort}',
    _ => null,
  };
}
