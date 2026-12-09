import 'dart:convert';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart' show CryptoUtils;
import 'package:pointycastle/export.dart' show RSAPrivateKey;

import 'xml_util.dart';

/// This application's key pair, as the service provider: an RSA private key
/// and its certificate, as PEM.
///
/// It signs the requests this application sends, when
/// `Saml2Options.signRequests` is set, and decrypts the assertions the IdP
/// encrypts for it. Its certificate is in the SP metadata, for the IdP.
///
/// A self-signed certificate is enough: SAML trusts the certificate the
/// metadata gives, not a certificate authority. To make one:
///
/// ```sh
/// openssl req -x509 -newkey rsa:3072 -nodes -days 3650 \
///   -keyout sp.key -out sp.crt -subj "/CN=app.example.com"
/// ```
///
/// Keep the private key out of the repository, as in a secret store.
class SpCredentials {
  /// The certificate, as PEM.
  final String certificate;

  final String _privateKeyPem;

  /// The private key, read once.
  final RSAPrivateKey rsaKey;

  /// [privateKey] is an RSA key, as PKCS#8 (`BEGIN PRIVATE KEY`) or PKCS#1
  /// (`BEGIN RSA PRIVATE KEY`), unencrypted; [certificate] is its
  /// certificate, as PEM or the base64 of its DER.
  factory SpCredentials({
    required String privateKey,
    required String certificate,
  }) {
    final RSAPrivateKey key;
    try {
      key = privateKey.contains('BEGIN RSA PRIVATE KEY')
          ? CryptoUtils.rsaPrivateKeyFromPemPkcs1(privateKey)
          : CryptoUtils.rsaPrivateKeyFromPem(privateKey);
    } on Object {
      throw ArgumentError.value(
        '(hidden)',
        'privateKey',
        'is not an unencrypted RSA private key, as PEM',
      );
    }
    if (key.modulus!.bitLength < 2048) {
      throw ArgumentError.value(
        '(hidden)',
        'privateKey',
        'is shorter than 2048 bits',
      );
    }
    return SpCredentials._(certificateToPem(certificate), privateKey, key);
  }

  SpCredentials._(this.certificate, this._privateKeyPem, this.rsaKey);

  /// The private key as the PEM bytes that `xml_crypto` signs with.
  Uint8List get privateKeyPemBytes =>
      Uint8List.fromList(utf8.encode(_privateKeyPem));

  /// The base64 of the certificate's DER, as in an `<X509Certificate>`.
  String get certificateBase64 => certificate
      .replaceAll(RegExp(r'-----(BEGIN|END) CERTIFICATE-----'), '')
      .replaceAll(RegExp(r'\s'), '');

  @override
  String toString() => 'SpCredentials(private key hidden)';
}
