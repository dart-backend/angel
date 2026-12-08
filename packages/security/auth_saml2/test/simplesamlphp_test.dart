import 'package:angel3_auth_saml2/angel3_auth_saml2.dart';
import 'package:test/test.dart';

import 'common.dart';

/// A real response of SimpleSAMLphp 1.19, which signs the response and the
/// assertion with RSA-SHA256 (xmlseclibs), for a request of this package, with
/// its metadata. It sends a transient name ID, whatever format the request
/// asks for, and the user's email as an attribute. See
/// `test/fixtures/README.md`.
void main() {
  const requestId = '_2f01432610400593248a9823b5af746f969138c3';
  const idp = 'http://127.0.0.1:8280/simplesaml/saml2/idp/metadata.php';
  final issued = DateTime.utc(2026, 12, 8, 16, 7, 40);

  late MemorySaml2Store store;
  late Saml2Options options;

  setUp(() {
    store = MemorySaml2Store(clock: () => issued);
    options = Saml2Options(
      spEntityId: 'https://localhost:8443/saml',
      acsUrl: Uri.parse('https://localhost:8443/auth/saml/acs'),
      idp: IdentityProvider.fromMetadata(fixture('simplesamlphp_metadata.xml')),
      nameIdFormat: NameIdFormats.emailAddress,
      wantAssertionsSigned: true,
      wantResponseSigned: true,
    );
  });

  Future<Saml2Assertion> validate(String xml, {DateTime? at}) =>
      ResponseValidator(
        options,
        store,
        clock: () => at ?? issued,
      ).validate(encode(xml), requestIds: {requestId});

  test('reads SimpleSAMLphp\'s metadata', () {
    expect(options.idp.entityId, idp);
    expect(
      options.idp.ssoUrl,
      Uri.parse('http://127.0.0.1:8280/simplesaml/saml2/idp/SSOService.php'),
    );
    // Its signing certificate, which has expired: SAML trusts the keys of
    // the metadata, whatever the dates of their certificates.
    expect(options.idp.signingCertificates, hasLength(1));
  });

  test('accepts SimpleSAMLphp\'s signed response and assertion', () async {
    final a = await validate(fixture('simplesamlphp_response.xml'));
    expect(a.nameId, '_27793eeacb9d705e9571937f93ea3f0d52254d6940');
    expect(
      a.nameIdFormat,
      'urn:oasis:names:tc:SAML:2.0:nameid-format:transient',
    );
    expect(a.issuer, idp);
    expect(a.inResponseTo, requestId);
    expect(a.attribute('email'), 'user1@example.com');
    expect(a.sessionIndex, isNotNull);
  });

  test('refuses it changed', () {
    final xml = fixture('simplesamlphp_response.xml').replaceFirst(
      '<saml:AttributeValue xsi:type="xs:string">user1@example.com<',
      '<saml:AttributeValue xsi:type="xs:string">admin@example.com<',
    );
    expect(xml, isNot(fixture('simplesamlphp_response.xml')));
    expect(
      validate(xml),
      throwsA(
        isA<Saml2Exception>().having(
          (e) => e.message,
          'message',
          contains('changed after it was signed'),
        ),
      ),
    );
  });

  test('refuses it once it has expired', () {
    expect(
      validate(
        fixture('simplesamlphp_response.xml'),
        at: issued.add(const Duration(minutes: 10)),
      ),
      throwsA(isA<Saml2Exception>()),
    );
  });
}
