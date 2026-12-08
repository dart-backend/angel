import 'dart:convert';
import 'dart:io';

import 'package:angel3_auth_saml2/angel3_auth_saml2.dart';
import 'package:xml_crypto/xml_crypto.dart';

const spEntityId = 'https://sp.example.com/saml';
const idpEntityId = 'https://idp.example.com/saml';
final acsUrl = Uri.parse('https://sp.example.com/auth/saml/acs');
final ssoUrl = Uri.parse('https://idp.example.com/sso?tenant=acme');

/// The tests' time of day.
final now = DateTime.utc(2026, 12, 7, 12);

String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

Saml2Options testOptions({
  List<String>? certificates,
  bool wantAssertionsSigned = false,
  bool wantResponseSigned = false,
  bool allowIdpInitiated = false,
  Set<String> signatureAlgorithms = SignatureAlgorithms.secure,
  Set<String> digestAlgorithms = DigestAlgorithms.secure,
}) => Saml2Options(
  spEntityId: spEntityId,
  acsUrl: acsUrl,
  idp: IdentityProvider(
    entityId: idpEntityId,
    ssoUrl: ssoUrl,
    signingCertificates: certificates ?? [fixture('idp.crt')],
  ),
  nameIdFormat: NameIdFormats.emailAddress,
  wantAssertionsSigned: wantAssertionsSigned,
  wantResponseSigned: wantResponseSigned,
  allowIdpInitiated: allowIdpInitiated,
  allowedSignatureAlgorithms: signatureAlgorithms,
  allowedDigestAlgorithms: digestAlgorithms,
);

String _time(DateTime t) => t.toUtc().toIso8601String();

/// An IdP's response, unsigned, as Okta or Keycloak would send it. Each
/// argument changes one part, for the tests of what is refused.
String responseXml({
  String responseId = '_response1',
  String assertionId = '_assertion1',
  String? inResponseTo = '_request1',
  String? destination,
  String issuer = idpEntityId,
  String assertionIssuer = idpEntityId,
  String? audience = spEntityId,
  String? recipient,
  String method = 'urn:oasis:names:tc:SAML:2.0:cm:bearer',
  Duration validFor = const Duration(minutes: 5),
  DateTime? notBefore,
  String nameId = 'alice@example.com',
  String status = 'urn:oasis:names:tc:SAML:2.0:status:Success',
  String version = '2.0',
}) {
  final until = _time(now.add(validFor));
  final from = _time(notBefore ?? now.subtract(const Duration(minutes: 1)));
  final irt = inResponseTo == null ? '' : ' InResponseTo="$inResponseTo"';
  return '<samlp:Response xmlns:samlp="urn:oasis:names:tc:SAML:2.0:protocol" '
      'xmlns:saml="urn:oasis:names:tc:SAML:2.0:assertion" ID="$responseId" '
      'Version="2.0" IssueInstant="${_time(now)}" '
      'Destination="${destination ?? acsUrl}"$irt>'
      '<saml:Issuer>$issuer</saml:Issuer>'
      '<samlp:Status><samlp:StatusCode Value="$status"/></samlp:Status>'
      '<saml:Assertion ID="$assertionId" Version="$version" '
      'IssueInstant="${_time(now)}">'
      '<saml:Issuer>$assertionIssuer</saml:Issuer>'
      '<saml:Subject>'
      '<saml:NameID Format="urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress">'
      '$nameId</saml:NameID>'
      '<saml:SubjectConfirmation Method="$method">'
      '<saml:SubjectConfirmationData NotOnOrAfter="$until" '
      'Recipient="${recipient ?? acsUrl}"$irt/>'
      '</saml:SubjectConfirmation>'
      '</saml:Subject>'
      '<saml:Conditions NotBefore="$from" NotOnOrAfter="$until">'
      '${audience == null ? '' : '<saml:AudienceRestriction><saml:Audience>$audience</saml:Audience></saml:AudienceRestriction>'}'
      '</saml:Conditions>'
      '<saml:AuthnStatement AuthnInstant="${_time(now)}" SessionIndex="_session1">'
      '<saml:AuthnContext><saml:AuthnContextClassRef>'
      'urn:oasis:names:tc:SAML:2.0:ac:classes:PasswordProtectedTransport'
      '</saml:AuthnContextClassRef></saml:AuthnContext>'
      '</saml:AuthnStatement>'
      '<saml:AttributeStatement>'
      '<saml:Attribute Name="email"><saml:AttributeValue>alice@example.com</saml:AttributeValue></saml:Attribute>'
      '<saml:Attribute Name="groups"><saml:AttributeValue>admins</saml:AttributeValue>'
      '<saml:AttributeValue>staff</saml:AttributeValue></saml:Attribute>'
      '</saml:AttributeStatement>'
      '</saml:Assertion>'
      '</samlp:Response>';
}

/// Signs the element [localName] (`Assertion` or `Response`) of [xml], as
/// IdPs do: an enveloped signature after its `<Issuer>`.
///
/// [prefixList] is the `PrefixList` of the `<InclusiveNamespaces>` of the
/// canonicalization of its `<SignedInfo>`, as some IdPs send.
String sign(
  String xml,
  String localName, {
  String key = 'idp.key',
  String algorithm = SignatureAlgorithms.rsaSha256,
  String digest = DigestAlgorithms.sha256,
  String? prefixList,
}) {
  final issuer = localName == 'Response'
      ? "/*/*[local-name()='Issuer']"
      : "//*[local-name()='$localName']/*[local-name()='Issuer']";
  final signer = SignedXml('', {'inclusiveNamespacesPrefixList': ?prefixList})
    ..signingKey = utf8.encode(fixture(key))
    ..signatureAlgorithm = algorithm
    ..addReference("//*[local-name()='$localName']", [
      'http://www.w3.org/2000/09/xmldsig#enveloped-signature',
      'http://www.w3.org/2001/10/xml-exc-c14n#',
    ], digest);
  signer.computeSignature(
    xml,
    opts: {
      'prefix': 'ds',
      'location': {'reference': issuer, 'action': 'after'},
    },
  );
  return signer.signedXml;
}

String encode(String xml) => base64.encode(utf8.encode(xml));
