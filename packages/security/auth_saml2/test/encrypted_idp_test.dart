import 'package:angel3_auth_saml2/angel3_auth_saml2.dart';
import 'package:test/test.dart';

import 'common.dart';
import 'encrypt.dart';

/// Real encrypted responses of Keycloak 26.4 and SimpleSAMLphp 1.19.9, for
/// signed requests of this package, encrypted for `test/fixtures/sp.crt`.
/// Keycloak encrypts with AES-256-GCM and XML Encryption 1.1 RSA-OAEP
/// (SHA-256, MGF1-SHA256), SimpleSAMLphp with AES-128-CBC and RSA-OAEP
/// (MGF1-SHA1). See `test/fixtures/README.md`.
void main() {
  group('Keycloak', () {
    const requestId = '_8c99e637620299599e7072cd00a2728eb9ccb068';
    final issued = DateTime.utc(2026, 12, 8, 23, 39, 39, 980);

    Saml2Options options({bool credentials = true}) => Saml2Options(
      spEntityId: 'https://localhost:8443/saml',
      acsUrl: Uri.parse('https://localhost:8443/auth/saml/acs'),
      idp: IdentityProvider.fromMetadata(fixture('keycloak_slo_metadata.xml')),
      spCredentials: credentials ? spCredentials() : null,
      wantAssertionsEncrypted: credentials,
      wantResponseSigned: true,
    );

    Future<Saml2Assertion> validate(Saml2Options options, String xml) =>
        ResponseValidator(
          options,
          MemorySaml2Store(clock: () => issued),
          clock: () => issued,
        ).validate(encode(xml), requestIds: {requestId});

    test('decrypts Keycloak\'s encrypted assertion', () async {
      final a = await validate(
        options(),
        fixture('keycloak_encrypted_response.xml'),
      );
      expect(a.issuer, 'http://127.0.0.1:8180/realms/saml-test');
      expect(a.inResponseTo, requestId);
      expect(a.nameId, isNotEmpty);
      expect(a.sessionIndex, isNotNull);
    });

    test('refuses it without the SP\'s key', () {
      expect(
        validate(
          options(credentials: false),
          fixture('keycloak_encrypted_response.xml'),
        ),
        throwsA(isA<Saml2Exception>()),
      );
    });

    test('refuses it with another key', () {
      final o = Saml2Options(
        spEntityId: 'https://localhost:8443/saml',
        acsUrl: Uri.parse('https://localhost:8443/auth/saml/acs'),
        idp: IdentityProvider.fromMetadata(
          fixture('keycloak_slo_metadata.xml'),
        ),
        spCredentials: spCredentials(key: 'idp.key'),
        wantResponseSigned: true,
      );
      expect(
        validate(o, fixture('keycloak_encrypted_response.xml')),
        throwsA(
          isA<Saml2Exception>().having(
            (e) => e.message,
            'message',
            contains('could not be decrypted'),
          ),
        ),
      );
    });
  });

  group('SimpleSAMLphp', () {
    const requestId = '_424854916aec29047b8963b3cf4acbf80e28244e';
    final issued = DateTime.utc(2026, 12, 8, 23, 40, 31);

    Future<Saml2Assertion> validate(String xml) => ResponseValidator(
      Saml2Options(
        spEntityId: 'https://localhost:8443/saml',
        acsUrl: Uri.parse('https://localhost:8443/auth/saml/acs'),
        idp: IdentityProvider.fromMetadata(
          fixture('simplesamlphp_metadata.xml'),
        ),
        spCredentials: spCredentials(),
        wantAssertionsEncrypted: true,
        wantResponseSigned: true,
      ),
      MemorySaml2Store(clock: () => issued),
      clock: () => issued,
    ).validate(encode(xml), requestIds: {requestId});

    test('decrypts SimpleSAMLphp\'s encrypted assertion', () async {
      final a = await validate(fixture('simplesamlphp_encrypted_response.xml'));
      expect(
        a.issuer,
        'http://127.0.0.1:8280/simplesaml/saml2/idp/metadata.php',
      );
      expect(a.inResponseTo, requestId);
      expect(
        a.nameIdFormat,
        'urn:oasis:names:tc:SAML:2.0:nameid-format:transient',
      );
      expect(a.attribute('email'), 'user1@example.com');
    });

    test('refuses it changed', () {
      final original = fixture('simplesamlphp_encrypted_response.xml');
      final xml = original.replaceFirstMapped(
        RegExp(r'(<xenc:CipherValue>)([A-Za-z0-9+/])'),
        (m) => '${m[1]}${m[2] == 'A' ? 'B' : 'A'}',
      );
      expect(xml, isNot(original));
      expect(validate(xml), throwsA(isA<Saml2Exception>()));
    });
  });
}
