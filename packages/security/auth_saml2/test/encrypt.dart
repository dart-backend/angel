import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:angel3_auth_saml2/angel3_auth_saml2.dart';
import 'package:pointycastle/export.dart';

import 'common.dart';

final _random = Random.secure();

Uint8List _bytes(int n) =>
    Uint8List.fromList(List.generate(n, (_) => _random.nextInt(256)));

const _xenc = 'http://www.w3.org/2001/04/xmlenc#';

final _digests = <String, Digest Function()>{
  DigestAlgorithms.sha1: SHA1Digest.new,
  DigestAlgorithms.sha256: SHA256Digest.new,
  DigestAlgorithms.sha512: SHA512Digest.new,
};

final _mgfs = <String, Digest Function()>{
  'http://www.w3.org/2009/xmlenc11#mgf1sha1': SHA1Digest.new,
  'http://www.w3.org/2009/xmlenc11#mgf1sha256': SHA256Digest.new,
};

/// The SP's credentials of the tests.
SpCredentials spCredentials({String key = 'sp.key'}) =>
    SpCredentials(privateKey: fixture(key), certificate: fixture('sp.crt'));

/// Encrypts the `<saml:Assertion>` of [xml], as is, for the public half of
/// [key], as an IdP does: the assertion with [data], and its key with
/// [transport], [digest] and [mgf], in the `<KeyInfo>` of the
/// `<EncryptedData>`, or beside it if [keyBeside].
///
/// [tamper] changes the cipher text of the assertion. [element] and
/// [container] encrypt another element, as a `<saml:NameID>` in a
/// `<saml:EncryptedID>`.
String encryptAssertion(
  String xml, {
  String element = 'saml:Assertion',
  String container = 'saml:EncryptedAssertion',
  String data = EncryptionAlgorithms.aes256Cbc,
  String transport = EncryptionAlgorithms.rsaOaepMgf1p,
  String? digest,
  String? mgf,
  String key = 'sp.key',
  bool keyBeside = false,
  String? recipient,
  void Function(Uint8List cipherText)? tamper,
}) {
  final start = xml.indexOf('<$element');
  final end = xml.indexOf('</$element>') + '</$element>'.length;
  final plain = Uint8List.fromList(utf8.encode(xml.substring(start, end)));

  final keyLength = data.contains('128')
      ? 16
      : data.contains('192')
      ? 24
      : 32;
  final sessionKey = _bytes(keyLength);
  final Uint8List cipherText;
  if (data.contains('gcm')) {
    final iv = _bytes(12);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        true,
        AEADParameters(KeyParameter(sessionKey), 128, iv, Uint8List(0)),
      );
    cipherText = Uint8List.fromList([...iv, ...cipher.process(plain)]);
  } else {
    final iv = _bytes(16);
    final padding = 16 - plain.length % 16;
    final padded = Uint8List.fromList([
      ...plain,
      ..._bytes(padding - 1),
      padding,
    ]);
    final cipher = CBCBlockCipher(AESEngine())
      ..init(true, ParametersWithIV(KeyParameter(sessionKey), iv));
    final out = Uint8List(padded.length);
    for (var offset = 0; offset < padded.length; offset += 16) {
      cipher.processBlock(padded, offset, out, offset);
    }
    cipherText = Uint8List.fromList([...iv, ...out]);
  }
  tamper?.call(cipherText);

  final rsa = spCredentials(key: key).rsaKey;
  final oaep =
      OAEPEncoding.withCustomDigest(
        _digests[digest ?? DigestAlgorithms.sha1]!,
        RSAEngine(),
      )..init(
        true,
        PublicKeyParameter<RSAPublicKey>(
          RSAPublicKey(rsa.modulus!, rsa.publicExponent!),
        ),
      );
  oaep.mgf1Hash = (mgf == null ? SHA1Digest.new : _mgfs[mgf]!)();
  final wrapped = oaep.process(sessionKey);

  final encryptedKey =
      '<xenc:EncryptedKey xmlns:xenc="$_xenc"'
      '${recipient == null ? '' : ' Recipient="$recipient"'}>'
      '<xenc:EncryptionMethod Algorithm="$transport">'
      '${digest == null ? '' : '<ds:DigestMethod xmlns:ds="http://www.w3.org/2000/09/xmldsig#" Algorithm="$digest"/>'}'
      '${mgf == null ? '' : '<xenc11:MGF xmlns:xenc11="http://www.w3.org/2009/xmlenc11#" Algorithm="$mgf"/>'}'
      '</xenc:EncryptionMethod>'
      '<xenc:CipherData><xenc:CipherValue>${base64.encode(wrapped)}'
      '</xenc:CipherValue></xenc:CipherData></xenc:EncryptedKey>';
  final encrypted =
      '<$container>'
      '<xenc:EncryptedData xmlns:xenc="$_xenc" Type="${_xenc}Element">'
      '<xenc:EncryptionMethod Algorithm="$data"/>'
      '<ds:KeyInfo xmlns:ds="http://www.w3.org/2000/09/xmldsig#">'
      '${keyBeside ? '' : encryptedKey}</ds:KeyInfo>'
      '<xenc:CipherData><xenc:CipherValue>${base64.encode(cipherText)}'
      '</xenc:CipherValue></xenc:CipherData></xenc:EncryptedData>'
      '${keyBeside ? encryptedKey : ''}'
      '</$container>';
  return xml.replaceRange(start, end, encrypted);
}
