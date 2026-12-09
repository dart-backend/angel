import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:xml/xml.dart';

import 'constants.dart';
import 'credentials.dart';
import 'exception.dart';
import 'xml_util.dart';

const _dataKeyLengths = {
  EncryptionAlgorithms.aes128Cbc: 16,
  EncryptionAlgorithms.aes192Cbc: 24,
  EncryptionAlgorithms.aes256Cbc: 32,
  EncryptionAlgorithms.aes128Gcm: 16,
  EncryptionAlgorithms.aes192Gcm: 24,
  EncryptionAlgorithms.aes256Gcm: 32,
};

const _gcm = {
  EncryptionAlgorithms.aes128Gcm,
  EncryptionAlgorithms.aes192Gcm,
  EncryptionAlgorithms.aes256Gcm,
};

/// The digests of RSA-OAEP, by the URI of a `<DigestMethod>`.
final _oaepDigests = <String, Digest Function()>{
  DigestAlgorithms.sha1: SHA1Digest.new,
  DigestAlgorithms.sha256: SHA256Digest.new,
  'http://www.w3.org/2001/04/xmldsig-more#sha384': SHA384Digest.new,
  DigestAlgorithms.sha512: SHA512Digest.new,
};

/// The MGF1 digests of `xmlenc11#rsa-oaep`, by the URI of an `<MGF>`.
final _mgf1Digests = <String, Digest Function()>{
  '${Saml2Namespaces.xmlEnc11}mgf1sha1': SHA1Digest.new,
  '${Saml2Namespaces.xmlEnc11}mgf1sha224': SHA224Digest.new,
  '${Saml2Namespaces.xmlEnc11}mgf1sha256': SHA256Digest.new,
  '${Saml2Namespaces.xmlEnc11}mgf1sha384': SHA384Digest.new,
  '${Saml2Namespaces.xmlEnc11}mgf1sha512': SHA512Digest.new,
};

/// Decrypts the `<EncryptedData>` of [container], as an
/// `<EncryptedAssertion>`, with [key], and returns the element it holds, on
/// its own, with the namespaces it inherits at [container] declared on it.
///
/// The `<EncryptedKey>` may be in the `<KeyInfo>` of the `<EncryptedData>`
/// or beside it, in [container]; one of another `Recipient` than
/// [recipient] is skipped. Only [algorithms] are accepted.
///
/// A failure of the decryption itself throws one error, whatever went wrong,
/// so that it tells an attacker nothing, as of the padding of AES-CBC.
XmlElement decryptElement(
  XmlElement container, {
  required SpCredentials key,
  required String recipient,
  required Set<String> algorithms,
}) {
  final name = '<${container.name.local}>';
  final data = requiredChild(
    container,
    'EncryptedData',
    Saml2Namespaces.xmlEnc,
  );
  final type = attributeOf(data, 'Type');
  if (type != null && type != '${Saml2Namespaces.xmlEnc}Element') {
    throw Saml2Exception('$name encrypts content of the type $type.');
  }
  final dataAlgorithm = _algorithmOf(data, name, algorithms);
  final keyLength = _dataKeyLengths[dataAlgorithm];
  if (keyLength == null) {
    throw Saml2Exception('$name is encrypted with $dataAlgorithm.');
  }
  final cipherText = _cipherValue(data, name);

  final keyInfo = onlyChild(data, 'KeyInfo', Saml2Namespaces.xmlDsig);
  final encryptedKeys =
      [
        if (keyInfo != null)
          ...childrenNamed(keyInfo, 'EncryptedKey', Saml2Namespaces.xmlEnc),
        ...childrenNamed(container, 'EncryptedKey', Saml2Namespaces.xmlEnc),
      ].where((k) {
        final to = attributeOf(k, 'Recipient');
        return to == null || to == recipient;
      }).toList();
  if (encryptedKeys.isEmpty) {
    throw Saml2Exception('$name has no <EncryptedKey> for this SP.');
  }

  for (final encryptedKey in encryptedKeys) {
    final transport = _keyTransport(encryptedKey, name, algorithms);
    final wrapped = _cipherValue(encryptedKey, name);
    Uint8List plain;
    try {
      final sessionKey = transport(key.rsaKey, wrapped);
      if (sessionKey.length != keyLength) continue;
      plain = _gcm.contains(dataAlgorithm)
          ? _decryptGcm(sessionKey, cipherText)
          : _decryptCbc(sessionKey, cipherText);
    } on Object {
      // Of another key, or changed: told apart from no other failure.
      continue;
    }
    // Text that is not one well-formed element fails as the decryption
    // does, so that it tells nothing of the padding either.
    try {
      return _parseInContext(utf8.decode(plain), container, name);
    } on Object {
      continue;
    }
  }
  throw Saml2Exception('$name could not be decrypted with the SP\'s key.');
}

/// The `Algorithm` of the `<EncryptionMethod>` of [element], if allowed.
String _algorithmOf(XmlElement element, String name, Set<String> algorithms) {
  final method = requiredChild(
    element,
    'EncryptionMethod',
    Saml2Namespaces.xmlEnc,
  );
  final algorithm = attributeOf(method, 'Algorithm');
  if (algorithm == null || !algorithms.contains(algorithm)) {
    throw Saml2Exception('$name is encrypted with $algorithm.');
  }
  return algorithm;
}

Uint8List _cipherValue(XmlElement element, String name) {
  final cipherData = requiredChild(
    element,
    'CipherData',
    Saml2Namespaces.xmlEnc,
  );
  final value = onlyChild(cipherData, 'CipherValue', Saml2Namespaces.xmlEnc);
  if (value == null) {
    throw Saml2Exception('$name gives its cipher text by reference.');
  }
  try {
    return base64.decode(value.innerText.replaceAll(RegExp(r'\s'), ''));
  } on FormatException {
    throw Saml2Exception('$name has a <CipherValue> that is not base64.');
  }
}

/// How the `<EncryptedKey>` [element] is decrypted: RSA-OAEP, with the
/// digests it names.
Uint8List Function(RSAPrivateKey, Uint8List) _keyTransport(
  XmlElement element,
  String name,
  Set<String> algorithms,
) {
  final algorithm = _algorithmOf(element, name, algorithms);
  if (algorithm != EncryptionAlgorithms.rsaOaepMgf1p &&
      algorithm != EncryptionAlgorithms.rsaOaep) {
    throw Saml2Exception('The key of $name is encrypted with $algorithm.');
  }
  final method = requiredChild(
    element,
    'EncryptionMethod',
    Saml2Namespaces.xmlEnc,
  );

  final digestMethod = onlyChild(
    method,
    'DigestMethod',
    Saml2Namespaces.xmlDsig,
  );
  final digestUri = digestMethod == null
      ? DigestAlgorithms.sha1
      : attributeOf(digestMethod, 'Algorithm');
  final digest = _oaepDigests[digestUri];
  if (digest == null) {
    throw Saml2Exception('The key of $name is digested with $digestUri.');
  }

  Digest Function() mgf1 = SHA1Digest.new;
  if (algorithm == EncryptionAlgorithms.rsaOaep) {
    final mgf = onlyChild(method, 'MGF', Saml2Namespaces.xmlEnc11);
    if (mgf != null) {
      final mgfUri = attributeOf(mgf, 'Algorithm');
      mgf1 =
          _mgf1Digests[mgfUri] ??
          (throw Saml2Exception('The key of $name uses the MGF $mgfUri.'));
    }
  }

  final paramsElement = onlyChild(method, 'OAEPparams', Saml2Namespaces.xmlEnc);
  Uint8List? label;
  if (paramsElement != null) {
    try {
      label = base64.decode(
        paramsElement.innerText.replaceAll(RegExp(r'\s'), ''),
      );
    } on FormatException {
      throw Saml2Exception('The <OAEPparams> of $name are not base64.');
    }
  }

  return (key, wrapped) {
    final oaep = OAEPEncoding.withCustomDigest(digest, RSAEngine(), label)
      ..init(false, PrivateKeyParameter<RSAPrivateKey>(key));
    // init sets MGF1 to the digest: XML Encryption gives it apart.
    oaep.mgf1Hash = mgf1();
    return oaep.process(wrapped);
  };
}

/// AES-CBC as XML Encryption uses it: the IV first, and a padding whose last
/// byte is its length, the others being arbitrary.
Uint8List _decryptCbc(Uint8List key, Uint8List input) {
  if (input.length < 32 || input.length % 16 != 0) {
    throw const FormatException('length');
  }
  final cipher = CBCBlockCipher(AESEngine())
    ..init(
      false,
      ParametersWithIV(KeyParameter(key), Uint8List.sublistView(input, 0, 16)),
    );
  final out = Uint8List(input.length - 16);
  for (var offset = 16; offset < input.length; offset += 16) {
    cipher.processBlock(input, offset, out, offset - 16);
  }
  final padding = out.last;
  if (padding < 1 || padding > 16) throw const FormatException('padding');
  return Uint8List.sublistView(out, 0, out.length - padding);
}

/// AES-GCM as XML Encryption 1.1 uses it: a 96-bit IV first, and a 128-bit
/// tag last.
Uint8List _decryptGcm(Uint8List key, Uint8List input) {
  if (input.length < 12 + 16) throw const FormatException('length');
  final cipher = GCMBlockCipher(AESEngine())
    ..init(
      false,
      AEADParameters(
        KeyParameter(key),
        128,
        Uint8List.sublistView(input, 0, 12),
        Uint8List(0),
      ),
    );
  return cipher.process(Uint8List.sublistView(input, 12));
}

final _xmlDeclaration = RegExp(r'^\s*<\?xml[^>]*\?>');

/// Parses the decrypted [text], an element, with the namespaces in scope at
/// [container], and returns it with them declared on it.
XmlElement _parseInContext(String text, XmlElement container, String name) {
  final declared = <String, String>{};
  for (XmlNode? node = container; node is XmlElement; node = node.parent) {
    for (final attribute in node.attributes) {
      final attributeName = attribute.name;
      final prefix = attributeName.prefix == 'xmlns'
          ? attributeName.local
          : (attributeName.qualified == 'xmlns' ? '' : null);
      if (prefix != null) declared.putIfAbsent(prefix, () => attribute.value);
    }
  }
  String quote(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll('<', '&lt;');
  final declarations = [
    for (final MapEntry(key: prefix, value: uri) in declared.entries)
      '${prefix.isEmpty ? 'xmlns' : 'xmlns:$prefix'}="${quote(uri)}"',
  ].join(' ');
  final wrapper = parseSamlXml(
    '<w $declarations>${text.replaceFirst(_xmlDeclaration, '')}</w>',
  ).rootElement;
  final elements = wrapper.childElements.toList();
  if (elements.length != 1 ||
      wrapper.children.any(
        (n) => n is! XmlElement && n.value?.trim().isNotEmpty == true,
      )) {
    throw Saml2Exception('$name does not encrypt one element.');
  }
  final element = elements.single.copy();
  for (final MapEntry(key: prefix, value: uri) in declared.entries) {
    final qualified = prefix.isEmpty ? 'xmlns' : 'xmlns:$prefix';
    if (element.getAttributeNode(qualified) == null) {
      element.attributes.add(XmlAttribute(XmlName(qualified), uri));
    }
  }
  return element;
}
