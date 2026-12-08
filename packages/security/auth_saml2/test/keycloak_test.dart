import 'package:angel3_auth_saml2/angel3_auth_saml2.dart';
import 'package:test/test.dart';

import 'common.dart';

/// A real response of Keycloak 26.4, which signs the response and the
/// assertion with RSA-SHA256 (Apache Santuario), for a request of this
/// package, with its metadata: they check that `xml_crypto` agrees with a
/// real IdP's canonicalization. See `test/fixtures/README.md`.
void main() {
  const requestId = '_7e13d2313bea3b801a0863d1acfd1d7d51f7483f';
  final issued = DateTime.utc(2026, 12, 7, 7, 57, 35);

  late MemorySaml2Store store;
  late Saml2Options options;

  setUp(() {
    store = MemorySaml2Store(clock: () => issued);
    options = Saml2Options(
      spEntityId: 'https://sp.example.com/saml',
      acsUrl: Uri.parse('https://sp.example.com/auth/saml/acs'),
      idp: IdentityProvider.fromMetadata(fixture('keycloak_metadata.xml')),
      wantAssertionsSigned: true,
      wantResponseSigned: true,
    );
  });

  Future<Saml2Assertion> validate(String xml) => ResponseValidator(
    options,
    store,
    clock: () => issued,
  ).validate(encode(xml), requestIds: {requestId});

  test('reads Keycloak\'s metadata', () {
    expect(options.idp.entityId, 'http://127.0.0.1:8180/realms/saml-test');
    expect(
      options.idp.ssoUrl,
      Uri.parse('http://127.0.0.1:8180/realms/saml-test/protocol/saml'),
    );
    expect(options.idp.signingCertificates, hasLength(1));
  });

  test('accepts Keycloak\'s signed response and assertion', () async {
    final a = await validate(fixture('keycloak_response.xml'));
    expect(a.nameId, 'alice@example.com');
    expect(a.nameIdFormat, NameIdFormats.emailAddress);
    expect(a.issuer, 'http://127.0.0.1:8180/realms/saml-test');
    expect(a.inResponseTo, requestId);
    expect(a.attribute('email'), 'alice@example.com');
    expect(a.sessionIndex, isNotNull);
  });

  test('refuses it changed', () {
    final xml = fixture('keycloak_response.xml').replaceFirst(
      '>alice@example.com</saml:NameID>',
      '>mallory@example.com</saml:NameID>',
    );
    expect(validate(xml), throwsA(isA<Saml2Exception>()));
  });

  test('refuses it once it has expired', () {
    expect(
      ResponseValidator(
        options,
        store,
        clock: () => issued.add(const Duration(minutes: 10)),
      ).validate(
        encode(fixture('keycloak_response.xml')),
        requestIds: {requestId},
      ),
      throwsA(isA<Saml2Exception>()),
    );
  });
}
