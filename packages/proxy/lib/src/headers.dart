import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_framework/http2.dart';
import 'package:http_parser/http_parser.dart';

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
///
/// Throws a `400` for a name that is not valid, which only HTTP/2 lets
/// through, or if the address of the client is not known.
Map<String, String> forwardedHeaders(
  RequestContext req, {
  required bool trustForwarded,
}) {
  var address = req.remoteAddress;
  // The client has left. Its request must not pass for that of another.
  if (address == InternetAddress.anyIPv4) {
    throw AngelHttpException.badRequest(message: 'Unknown client address.');
  }

  var headers = <String, String>{};
  req.headers?.forEach((name, values) {
    name = name.toLowerCase();
    if (!ResponseContext.isValidHeaderName(name)) {
      throw AngelHttpException.badRequest(message: 'Invalid header name.');
    }
    headers[name] = values.join(name == 'cookie' ? '; ' : ',');
  });

  // The HTTP client refuses the whole request for one of these.
  headers.removeWhere((name, value) {
    if (ResponseContext.isValidHeaderValue(value)) return false;
    req.app?.logger.warning(
      'The header "$name" is not ASCII, so it is not forwarded as it came',
    );
    return name != 'cookie';
  });
  if (headers['cookie'] case var cookies?) {
    headers['cookie'] = [
      for (var cookie in cookies.split(';'))
        if (ResponseContext.isValidHeaderValue(cookie)) cookie,
    ].join(';').trim();
    if (headers['cookie']!.isEmpty) headers.remove('cookie');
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
      address.address,
    ].where((address) => address.trim().isNotEmpty).join(', '),
  );
  set('x-forwarded-host', host);
  set('x-forwarded-port', port);
  set('x-forwarded-proto', proto);

  return headers;
}

final RegExp _notAscii = RegExp(r'[^\x20-\x7e]');
final RegExp _filename = RegExp(
  r'filename\s*=\s*(?:"((?:[^"\\]|\\.)*)"|([^;\s]+))',
  caseSensitive: false,
);

/// The `Content-Disposition` [value], whose file name is not ASCII, with the
/// name encoded as RFC 6266 has it: dart:io sends no other.
String encodeContentDisposition(String value) {
  // Each character is a byte, of UTF-8 as a rule.
  String text;
  try {
    text = utf8.decode(latin1.encode(value));
  } on FormatException {
    text = value;
  } on ArgumentError {
    text = value;
  }

  var match = _filename.firstMatch(text);
  var encoded = '';
  if (match != null && !text.toLowerCase().contains('filename*')) {
    var name =
        match[1]?.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!) ?? match[2]!;
    // `encodeComponent` leaves these, which the RFC does not allow.
    var component = Uri.encodeComponent(name).replaceAllMapped(
      RegExp("['()*]"),
      (m) => '%${m[0]!.codeUnitAt(0).toRadixString(16).toUpperCase()}',
    );
    encoded = "; filename*=UTF-8''$component";
  }
  return text.replaceAll(_notAscii, '_') + encoded;
}

/// The type of the `Content-Type` header [value], or `null` if it has none.
/// What cannot be parsed or sent is left out, such as the empty parameter of
/// `text/html;`.
MediaType? parseContentType(String value) {
  MediaType? parse(String value) {
    if (!ResponseContext.isValidHeaderValue(value)) return null;
    try {
      return MediaType.parse(value);
    } on FormatException {
      return null;
    }
  }

  if (parse(value) case var type?) return type;

  // The first, if there are several headers.
  var parts = value.split(',').first.split(';');
  var type = parse(parts.first.trim());
  if (type == null) return null;
  return type.change(
    parameters: {
      for (var part in parts.skip(1))
        ...?parse('${type.mimeType};${part.trim()}')?.parameters,
    },
  );
}

/// The scheme that [req] was sent with, or `null` if it is not known.
String? _schemeOf(RequestContext req) {
  // HTTP/2 is only served over TLS.
  if (req is Http2RequestContext) return 'https';
  // Others, such as that of `angel3_shelf`, cannot tell.
  if (req is! HttpRequestContext) return null;
  var raw = req.rawRequest;
  // dart:io takes the scheme from this header, or from the request line, if
  // the client sends it, and has no other way to tell that of the connection.
  if (raw == null ||
      raw.uri.hasScheme ||
      raw.headers['x-forwarded-proto'] != null) {
    return null;
  }
  try {
    var scheme = raw.requestedUri.scheme;
    return scheme.isEmpty ? null : scheme;
  } on FormatException {
    // It has the host too, which the client can send malformed.
    return null;
  }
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
