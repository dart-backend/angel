import 'dart:convert';
import 'dart:typed_data';

import 'package:xml/xml.dart';
import 'package:xml_crypto/xml_crypto.dart';

import 'constants.dart';
import 'exception.dart';
import 'xml_util.dart';

const _idAttributes = {'ID', 'Id', 'id'};

/// Checks the enveloped XML signatures of SAML elements, with the IdP's
/// certificates only.
///
/// `xml_crypto` checks the digest and the signature value. This class makes
/// the checks it leaves to its caller, which signature wrapping attacks rely
/// on: that the signature is a child of the element it signs, and signs that
/// element only, by its `ID`, which no other element has, with allowed
/// algorithms.
class SignatureChecker {
  /// The certificates that may have signed an element, as PEM.
  final List<String> certificates;

  /// The URIs of the signature algorithms allowed.
  final Set<String> signatureAlgorithms;

  /// The URIs of the digest algorithms allowed.
  final Set<String> digestAlgorithms;

  /// Creates a checker that trusts [certificates].
  SignatureChecker(
    this.certificates, {
    required this.signatureAlgorithms,
    required this.digestAlgorithms,
  });

  /// Whether [element] of [document], parsed from [text], carries a valid
  /// signature of itself.
  ///
  /// Returns `false` if it has no `<Signature>` child, and throws a
  /// [Saml2Exception] if it has one that is not valid.
  bool verify(String text, XmlDocument document, XmlElement element) {
    final signatures = childrenNamed(
      element,
      'Signature',
      Saml2Namespaces.xmlDsig,
    ).toList();
    if (signatures.isEmpty) return false;
    final name = '<${element.name.local}>';
    if (signatures.length > 1) {
      throw Saml2Exception('$name has several signatures.');
    }
    final signature = signatures.single;

    final id = element.getAttribute('ID');
    if (id == null || id.isEmpty) {
      throw Saml2Exception('$name is signed but has no ID.');
    }
    final sameId = document.descendantElements.where(
      (e) => e.attributes.any(
        (a) => _idAttributes.contains(a.name.local) && a.value == id,
      ),
    );
    if (sameId.length != 1) {
      throw Saml2Exception('Several elements have the ID of $name.');
    }

    _checkSignedInfo(signature, id, name);

    // xml_crypto takes the namespaces above a <SignedInfo>, for a PrefixList,
    // from the first <SignedInfo> of the document, which is the response's
    // when it is signed too: check an inner element on a copy of it alone,
    // where its <SignedInfo> is the first.
    final source = element == document.rootElement
        ? text
        : _standalone(element);

    // Why each certificate failed, when it was more than not matching.
    final errors = <int, Object>{};
    for (final (index, certificate) in certificates.indexed) {
      try {
        final signed = SignedXml()
          ..keyInfoProvider = _TrustedKey(certificate)
          ..loadSignature(signature);
        if (signed.checkSignature(source)) return true;
        // xml_crypto checks the digests before the signature value, and they
        // do not depend on the certificate: no other one can do better.
        if (signed.validationErrors.any((e) => e.contains('digest'))) {
          throw Saml2Exception(
            'The signature of $name is not valid: what it signs was changed '
            'after it was signed.',
          );
        }
      } on Saml2Exception {
        rethrow;
      } on Object catch (e) {
        // A key of another type, or a malformed signature value.
        errors[index] = e;
      }
    }
    final details = certificates.length == 1
        ? errors.values.map((e) => ': $e')
        : errors.entries.map((e) => '; certificate ${e.key + 1}: ${e.value}');
    throw Saml2Exception(
      'The signature of $name is not valid with the IdP\'s '
      '${certificates.length == 1 ? 'certificate' : 'certificates'}'
      '${details.join()}.',
    );
  }

  void _checkSignedInfo(XmlElement signature, String id, String name) {
    final signedInfo = requiredChild(
      signature,
      'SignedInfo',
      Saml2Namespaces.xmlDsig,
    );

    final c14n = attributeOf(
      requiredChild(
        signedInfo,
        'CanonicalizationMethod',
        Saml2Namespaces.xmlDsig,
      ),
      'Algorithm',
    );
    if (c14n != TransformAlgorithms.exclusiveC14n) {
      throw Saml2Exception('$name is canonicalized with $c14n.');
    }

    final method = attributeOf(
      requiredChild(signedInfo, 'SignatureMethod', Saml2Namespaces.xmlDsig),
      'Algorithm',
    );
    if (!signatureAlgorithms.contains(method)) {
      throw Saml2Exception('$name is signed with $method.');
    }

    final references = childrenNamed(
      signedInfo,
      'Reference',
      Saml2Namespaces.xmlDsig,
    ).toList();
    if (references.length != 1) {
      throw Saml2Exception('The signature of $name must sign one element.');
    }
    final reference = references.single;
    if (attributeOf(reference, 'URI') != '#$id') {
      throw Saml2Exception('The signature of $name signs another element.');
    }

    final digest = attributeOf(
      requiredChild(reference, 'DigestMethod', Saml2Namespaces.xmlDsig),
      'Algorithm',
    );
    if (!digestAlgorithms.contains(digest)) {
      throw Saml2Exception('$name is digested with $digest.');
    }

    final transforms = onlyChild(
      reference,
      'Transforms',
      Saml2Namespaces.xmlDsig,
    );
    for (final transform
        in transforms == null
            ? const <XmlElement>[]
            : childrenNamed(transforms, 'Transform', Saml2Namespaces.xmlDsig)) {
      final algorithm = attributeOf(transform, 'Algorithm');
      if (algorithm != TransformAlgorithms.envelopedSignature &&
          algorithm != TransformAlgorithms.exclusiveC14n) {
        throw Saml2Exception('$name is transformed with $algorithm.');
      }
    }
  }
}

/// [element] alone, as XML, with the namespaces it inherits declared on it.
///
/// Its exclusive canonicalization, and so its signature, is the same as in
/// its document: a declaration is rendered only where it is used, or named by
/// a PrefixList, whether it is inherited or on the element.
String _standalone(XmlElement element) {
  final declared = <String, String>{};
  for (XmlNode? node = element; node is XmlElement; node = node.parent) {
    for (final attribute in node.attributes) {
      final name = attribute.name;
      final prefix = name.prefix == 'xmlns'
          ? name.local
          : (name.qualified == 'xmlns' ? '' : null);
      if (prefix != null) declared.putIfAbsent(prefix, () => attribute.value);
    }
  }
  final copy = element.copy();
  for (final MapEntry(key: prefix, value: uri) in declared.entries) {
    final qualified = prefix.isEmpty ? 'xmlns' : 'xmlns:$prefix';
    if (copy.getAttributeNode(qualified) == null) {
      copy.attributes.add(XmlAttribute(XmlName(qualified), uri));
    }
  }
  return copy.toXmlString();
}

/// Gives `xml_crypto` one trusted certificate, whatever the signature's
/// `<KeyInfo>` says.
class _TrustedKey implements KeyInfoProvider {
  final Uint8List _pem;

  _TrustedKey(String pem) : _pem = Uint8List.fromList(utf8.encode(pem));

  @override
  Uint8List? getKey(String? keyInfo) => _pem;

  @override
  String getKeyInfo(Uint8List? signingKey, String? prefix) => '';

  @override
  Map<String, dynamic>? get attrs => null;
}
