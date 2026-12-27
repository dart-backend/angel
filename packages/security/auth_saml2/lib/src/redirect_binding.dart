import 'dart:convert';
import 'dart:io' show ZLibCodec, ZLibDecoder;
import 'dart:typed_data';

import 'package:xml_crypto/xml_crypto.dart' show SignedXml;

import 'credentials.dart';
import 'exception.dart';

/// [target] with the message [xml] in the HTTP-Redirect binding, as the
/// query parameter [parameter] (`SAMLRequest` or `SAMLResponse`): deflated
/// and base64-encoded, with [relayState], and signed with [signingKey] and
/// [signatureAlgorithm], if given, as `SigAlg` and `Signature`.
///
/// The signature covers the query as sent: `SAMLRequest=…&RelayState=…&
/// SigAlg=…`, each value URL-encoded. The query parameters [target] has are
/// kept, before them, and not signed.
Uri redirectUrl(
  Uri target,
  String parameter,
  String xml, {
  String? relayState,
  SpCredentials? signingKey,
  String? signatureAlgorithm,
}) {
  final deflated = ZLibCodec(raw: true, level: 9).encode(utf8.encode(xml));
  final signed = [
    '$parameter=${Uri.encodeQueryComponent(base64.encode(deflated))}',
    if (relayState != null)
      'RelayState=${Uri.encodeQueryComponent(relayState)}',
    if (signingKey != null)
      'SigAlg=${Uri.encodeQueryComponent(signatureAlgorithm!)}',
  ].join('&');
  final parts = [if (target.query.isNotEmpty) target.query, signed];
  if (signingKey != null) {
    final signature = SignedXml.signatureAlgorithms[signatureAlgorithm]!
        .getSignature(signed, signingKey.privateKeyPemBytes);
    parts.add('Signature=${Uri.encodeQueryComponent(signature)}');
  }
  return target.replace(query: parts.join('&'));
}

/// A message received in the HTTP-Redirect binding.
class RedirectMessage {
  /// The message, inflated.
  final String xml;

  /// The `RelayState` sent with the message, if any.
  final String? relayState;

  /// The `SigAlg` and `Signature`, if it is signed.
  final String? signatureAlgorithm;

  /// The signature in base64, or `null` if the message is not signed.
  final String? signature;

  /// What the signature covers: the parameters as received.
  final String signedOctets;

  RedirectMessage._(
    this.xml,
    this.relayState,
    this.signatureAlgorithm,
    this.signature,
    this.signedOctets,
  );

  /// Reads the message [parameter] of [rawQuery], the query of the request's
  /// URL as received, not decoded: the signature covers it as it was sent.
  ///
  /// [maxLength] limits the message, in bytes, both as received and
  /// inflated, so that a small message cannot inflate without limit.
  factory RedirectMessage.read(
    String rawQuery,
    String parameter, {
    required int maxLength,
  }) {
    if (rawQuery.length > maxLength) {
      throw Saml2Exception('The message is too long.');
    }
    String decode(String value) {
      try {
        return Uri.decodeQueryComponent(value);
      } on ArgumentError {
        throw Saml2Exception('The query is not URL-encoded.');
      } on FormatException {
        throw Saml2Exception('The query is not UTF-8.');
      }
    }

    final raw = <String, String>{};
    for (final pair in rawQuery.split('&')) {
      if (pair.isEmpty) continue;
      final equals = pair.indexOf('=');
      final key = decode(equals < 0 ? pair : pair.substring(0, equals));
      if (const {
            'SAMLRequest',
            'SAMLResponse',
            'RelayState',
            'SigAlg',
            'Signature',
          }.contains(key) &&
          raw.containsKey(key)) {
        throw Saml2Exception('The message gives $key twice.');
      }
      raw[key] = equals < 0 ? '' : pair.substring(equals + 1);
    }
    final encoded = raw[parameter];
    if (encoded == null) throw Saml2Exception('The query has no $parameter.');

    final Uint8List deflated;
    try {
      deflated = base64.decode(decode(encoded).replaceAll(RegExp(r'\s'), ''));
    } on FormatException {
      throw Saml2Exception('The $parameter is not base64.');
    }
    final String xml;
    try {
      xml = utf8.decode(_inflate(deflated, maxLength));
    } on Saml2Exception {
      rethrow;
    } on Object {
      throw Saml2Exception('The $parameter is not deflated UTF-8.');
    }

    final relayState = raw['RelayState'];
    final sigAlg = raw['SigAlg'];
    return RedirectMessage._(
      xml,
      relayState == null ? null : decode(relayState),
      sigAlg == null ? null : decode(sigAlg),
      raw['Signature'] == null ? null : decode(raw['Signature']!),
      [
        '$parameter=$encoded',
        if (relayState != null) 'RelayState=$relayState',
        if (sigAlg != null) 'SigAlg=$sigAlg',
      ].join('&'),
    );
  }

  /// Checks the signature with one of [certificates], and an algorithm of
  /// [algorithms]. [name] names the message in errors.
  void verify({
    required List<String> certificates,
    required Set<String> algorithms,
    required String name,
  }) {
    final algorithm = signatureAlgorithm;
    final value = signature;
    if (algorithm == null || value == null) {
      throw Saml2Exception('The $name is not signed.');
    }
    final verifier = SignedXml.signatureAlgorithms[algorithm];
    if (!algorithms.contains(algorithm) || verifier == null) {
      throw Saml2Exception('The $name is signed with $algorithm.');
    }
    for (final certificate in certificates) {
      try {
        if (verifier.verifySignature(
          signedOctets,
          Uint8List.fromList(utf8.encode(certificate)),
          value,
        )) {
          return;
        }
      } on Object {
        // A key of another type, or a malformed signature.
      }
    }
    throw Saml2Exception(
      'The signature of the $name is not valid with the IdP\'s '
      '${certificates.length == 1 ? 'certificate' : 'certificates'}.',
    );
  }
}

/// Inflates [input], raw deflate, refusing more than [max] bytes.
List<int> _inflate(Uint8List input, int max) {
  final sink = _LimitedSink(max);
  final conversion = ZLibDecoder(raw: true).startChunkedConversion(sink);
  for (var offset = 0; offset < input.length; offset += 16384) {
    final end = offset + 16384 < input.length ? offset + 16384 : input.length;
    conversion.add(Uint8List.sublistView(input, offset, end));
  }
  conversion.close();
  return sink.bytes.takeBytes();
}

class _LimitedSink implements Sink<List<int>> {
  final int max;
  final bytes = BytesBuilder(copy: false);

  _LimitedSink(this.max);

  @override
  void add(List<int> chunk) {
    if (bytes.length + chunk.length > max) {
      throw Saml2Exception('The message inflates to more than $max bytes.');
    }
    bytes.add(chunk);
  }

  @override
  void close() {}
}
