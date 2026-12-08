import 'package:xml/xml.dart';

import 'exception.dart';

final _dtd = RegExp(r'<!\s*(DOCTYPE|ENTITY)', caseSensitive: false);

/// Parses [text], refusing a document type declaration: SAML messages have
/// none, and one could declare entities that expand without limit.
XmlDocument parseSamlXml(String text) {
  if (_dtd.hasMatch(text)) {
    throw Saml2Exception('The document has a document type declaration.');
  }
  try {
    return XmlDocument.parse(text);
  } on XmlException catch (e) {
    throw Saml2Exception('The document is not well-formed XML: ${e.message}');
  }
}

/// Whether [element] is `{namespace}local`.
bool isElement(XmlElement element, String local, String namespace) =>
    element.name.local == local && element.name.namespaceUri == namespace;

/// The child elements of [parent] that are `{namespace}local`.
Iterable<XmlElement> childrenNamed(
  XmlElement parent,
  String local,
  String namespace,
) => parent.childElements.where((e) => isElement(e, local, namespace));

/// The only child element of [parent] that is `{namespace}local`, or `null`
/// if there is none. Throws if there are several.
XmlElement? onlyChild(XmlElement parent, String local, String namespace) {
  final found = childrenNamed(parent, local, namespace).toList();
  if (found.length > 1) {
    throw Saml2Exception('<${parent.name.local}> has several <$local>.');
  }
  return found.isEmpty ? null : found.single;
}

/// Like [onlyChild], but throws if there is none.
XmlElement requiredChild(XmlElement parent, String local, String namespace) =>
    onlyChild(parent, local, namespace) ??
    (throw Saml2Exception('<${parent.name.local}> has no <$local>.'));

/// The value of the attribute [name], without a namespace, or `null`.
String? attributeOf(XmlElement element, String name) =>
    element.getAttribute(name);

/// Parses an `xs:dateTime` attribute of [element], or returns `null` if it is
/// absent.
///
/// SAML's times are UTC. One without a time zone, as some IdPs send, is read
/// as UTC too, not as the server's local time, which would move it by the
/// server's offset from UTC.
DateTime? dateTimeOf(XmlElement element, String name) {
  final value = element.getAttribute(name);
  if (value == null) return null;
  final trimmed = value.trim();
  try {
    return DateTime.parse(_timeZone.hasMatch(trimmed) ? trimmed : '${trimmed}Z')
        .toUtc();
  } on FormatException {
    throw Saml2Exception('$name="$value" is not a date and time.');
  }
}

/// A certificate as PEM, from PEM or from the base64 of an
/// `<X509Certificate>`.
String certificateToPem(String certificate) {
  final body = certificate
      .replaceAll(RegExp(r'-----(BEGIN|END) CERTIFICATE-----'), '')
      .replaceAll(RegExp(r'\s'), '');
  if (body.isEmpty || !RegExp(r'^[A-Za-z0-9+/]+=*$').hasMatch(body)) {
    throw Saml2Exception('The certificate is not PEM or base64.');
  }
  final lines = [
    for (var i = 0; i < body.length; i += 64)
      body.substring(i, i + 64 > body.length ? body.length : i + 64),
  ];
  return '-----BEGIN CERTIFICATE-----\n${lines.join('\n')}\n'
      '-----END CERTIFICATE-----\n';
}

/// The time zone at the end of a date and time: `Z`, or an offset.
final _timeZone = RegExp(r'(Z|[+-]\d\d(:?\d\d)?)$', caseSensitive: false);
