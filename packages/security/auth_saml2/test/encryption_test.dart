import 'package:angel3_auth_saml2/angel3_auth_saml2.dart';
import 'package:test/test.dart';

import 'common.dart';
import 'encrypt.dart';

void main() {
  Saml2Options options({
    SpCredentials? credentials,
    bool noCredentials = false,
    bool wantAssertionsEncrypted = false,
    bool wantResponseSigned = false,
    Set<String> encryptionAlgorithms = EncryptionAlgorithms.secure,
  }) => Saml2Options(
    spEntityId: spEntityId,
    acsUrl: acsUrl,
    idp: IdentityProvider(
      entityId: idpEntityId,
      ssoUrl: ssoUrl,
      signingCertificates: [fixture('idp.crt')],
    ),
    spCredentials: noCredentials ? null : (credentials ?? spCredentials()),
    wantAssertionsEncrypted: wantAssertionsEncrypted,
    wantResponseSigned: wantResponseSigned,
    allowedEncryptionAlgorithms: encryptionAlgorithms,
  );

  Future<Saml2Assertion> validate(String xml, [Saml2Options? given]) =>
      ResponseValidator(
        given ?? options(),
        MemorySaml2Store(clock: () => now),
        clock: () => now,
      ).validate(encode(xml), requestIds: {'_request1'});

  Matcher refusedWith(String reason) => throwsA(
    isA<Saml2Exception>().having((e) => e.message, 'message', contains(reason)),
  );

  /// A response whose assertion is signed, then encrypted, as IdPs do.
  String signedThenEncrypted({
    String data = EncryptionAlgorithms.aes256Cbc,
    String transport = EncryptionAlgorithms.rsaOaepMgf1p,
    String? digest,
    String? mgf,
    bool keyBeside = false,
  }) => encryptAssertion(
    sign(responseXml(), 'Assertion'),
    data: data,
    transport: transport,
    digest: digest,
    mgf: mgf,
    keyBeside: keyBeside,
  );

  group('accepts an encrypted assertion', () {
    for (final data in [
      EncryptionAlgorithms.aes128Cbc,
      EncryptionAlgorithms.aes192Cbc,
      EncryptionAlgorithms.aes256Cbc,
      EncryptionAlgorithms.aes128Gcm,
      EncryptionAlgorithms.aes192Gcm,
      EncryptionAlgorithms.aes256Gcm,
    ]) {
      test('with ${data.split('#').last}', () async {
        final a = await validate(signedThenEncrypted(data: data));
        expect(a.nameId, 'alice@example.com');
        expect(a.attributes['groups'], ['admins', 'staff']);
      });
    }

    test('with a key of RSA-OAEP of SHA-256, MGF1 of SHA-1', () async {
      final a = await validate(
        signedThenEncrypted(digest: DigestAlgorithms.sha256),
      );
      expect(a.nameId, 'alice@example.com');
    });

    test(
      'with a key of XML Encryption 1.1 RSA-OAEP, MGF1 of SHA-256',
      () async {
        final a = await validate(
          signedThenEncrypted(
            transport: EncryptionAlgorithms.rsaOaep,
            digest: DigestAlgorithms.sha256,
            mgf: 'http://www.w3.org/2009/xmlenc11#mgf1sha256',
          ),
        );
        expect(a.nameId, 'alice@example.com');
      },
    );

    test('with its key beside the encrypted data', () async {
      final a = await validate(signedThenEncrypted(keyBeside: true));
      expect(a.nameId, 'alice@example.com');
    });

    test('with a PKCS#1 private key', () async {
      final a = await validate(
        signedThenEncrypted(),
        options(credentials: spCredentials(key: 'sp_pkcs1.key')),
      );
      expect(a.nameId, 'alice@example.com');
    });

    test('unsigned, in a signed response', () async {
      final xml = sign(encryptAssertion(responseXml()), 'Response');
      final a = await validate(xml, options(wantResponseSigned: true));
      expect(a.nameId, 'alice@example.com');
    });

    test('when encryption is required', () async {
      final a = await validate(
        signedThenEncrypted(),
        options(wantAssertionsEncrypted: true),
      );
      expect(a.nameId, 'alice@example.com');
    });
  });

  group('refuses', () {
    test('an assertion that is not encrypted, when it must be', () {
      expect(
        validate(
          sign(responseXml(), 'Assertion'),
          options(wantAssertionsEncrypted: true),
        ),
        refusedWith('not encrypted'),
      );
    });

    test('an encrypted assertion, without the SP\'s credentials', () {
      expect(
        validate(signedThenEncrypted(), options(noCredentials: true)),
        refusedWith('no spCredentials'),
      );
    });

    test('an assertion encrypted for another key', () {
      expect(
        validate(
          encryptAssertion(sign(responseXml(), 'Assertion'), key: 'idp.key'),
        ),
        refusedWith('could not be decrypted'),
      );
    });

    test('an encrypted assertion changed, as by a padding oracle attack', () {
      // The last block of AES-CBC, whose padding the change spoils.
      final xml = encryptAssertion(
        sign(responseXml(), 'Assertion'),
        data: EncryptionAlgorithms.aes128Cbc,
        tamper: (c) => c[c.length - 17] ^= 0x01,
      );
      expect(validate(xml), refusedWith('could not be decrypted'));
    });

    test('an encrypted assertion changed, as AES-GCM tells', () {
      final xml = encryptAssertion(
        sign(responseXml(), 'Assertion'),
        data: EncryptionAlgorithms.aes256Gcm,
        tamper: (c) => c[20] ^= 0x01,
      );
      expect(validate(xml), refusedWith('could not be decrypted'));
    });

    test('a signed response changed, before decrypting it', () {
      // Its signature covers the cipher text: the change is caught there,
      // and nothing is decrypted.
      final xml = sign(encryptAssertion(responseXml()), 'Response');
      final start = xml.indexOf(
        '<xenc:CipherValue>',
        xml.indexOf('</xenc:EncryptedKey>'),
      );
      final changed = xml.replaceRange(
        start + 20,
        start + 21,
        xml[start + 20] == 'A' ? 'B' : 'A',
      );
      expect(
        validate(changed, options(wantResponseSigned: true)),
        refusedWith('changed after it was signed'),
      );
    });

    test('an encrypted assertion whose signature is not valid', () {
      final xml = encryptAssertion(
        sign(responseXml(), 'Assertion').replaceFirst(
          'alice@example.com</saml:NameID>',
          'mallory@example.com</saml:NameID>',
        ),
      );
      expect(validate(xml), refusedWith('changed after it was signed'));
    });

    test('an encrypted assertion that is not signed, in an unsigned '
        'response', () {
      expect(
        validate(encryptAssertion(responseXml())),
        refusedWith('not signed'),
      );
    });

    test('a key encrypted with RSA 1.5', () {
      const rsa15 = 'http://www.w3.org/2001/04/xmlenc#rsa-1_5';
      expect(
        validate(
          signedThenEncrypted().replaceFirst(
            EncryptionAlgorithms.rsaOaepMgf1p,
            rsa15,
          ),
          options(
            encryptionAlgorithms: {...EncryptionAlgorithms.secure, rsa15},
          ),
        ),
        refusedWith('encrypted with $rsa15'),
      );
    });

    test('an algorithm that is not allowed', () {
      expect(
        validate(
          signedThenEncrypted(data: EncryptionAlgorithms.aes128Cbc),
          options(
            encryptionAlgorithms: {
              EncryptionAlgorithms.aes256Gcm,
              EncryptionAlgorithms.rsaOaepMgf1p,
            },
          ),
        ),
        refusedWith('encrypted with ${EncryptionAlgorithms.aes128Cbc}'),
      );
    });

    test('Triple DES', () {
      const tripleDes = 'http://www.w3.org/2001/04/xmlenc#tripledes-cbc';
      expect(
        validate(
          signedThenEncrypted().replaceFirst(
            EncryptionAlgorithms.aes256Cbc,
            tripleDes,
          ),
        ),
        refusedWith('encrypted with $tripleDes'),
      );
    });

    test('a key for another recipient', () {
      final xml = encryptAssertion(
        sign(responseXml(), 'Assertion'),
        recipient: 'https://other.example.com/saml',
      );
      expect(validate(xml), refusedWith('no <EncryptedKey> for this SP'));
    });

    test('an encrypted assertion beside a plain one', () {
      final xml = signedThenEncrypted().replaceFirst(
        '</samlp:Response>',
        '<saml:Assertion ID="_other" Version="2.0"/></samlp:Response>',
      );
      expect(validate(xml), refusedWith('must hold one <Assertion>'));
    });

    test('a decrypted assertion that holds another', () {
      final inner = sign(responseXml(), 'Assertion').replaceFirst(
        '</saml:Subject>',
        '</saml:Subject><saml:Assertion ID="_inner" Version="2.0"/>',
      );
      expect(
        validate(encryptAssertion(inner)),
        refusedWith('must hold one <Assertion>'),
      );
    });

    test('a decrypted assertion that has the ID of the response', () {
      final xml = encryptAssertion(
        sign(responseXml(assertionId: '_response1'), 'Assertion'),
      );
      expect(validate(xml), refusedWith('Several elements have the ID'));
    });
  });

  test('the SP metadata gives the encryption certificate', () {
    final metadata = options().spMetadata();
    expect(metadata, contains('<md:KeyDescriptor use="encryption">'));
    expect(metadata, isNot(contains('use="signing"')));
    expect(metadata, contains(spCredentials().certificateBase64));
  });

  group('SpCredentials', () {
    test('refuses a key that is not RSA', () {
      expect(
        () => SpCredentials(
          privateKey: fixture('idp_ec.key'),
          certificate: fixture('idp_ec.crt'),
        ),
        throwsArgumentError,
      );
    });

    test('hides the key from toString', () {
      expect(spCredentials().toString(), isNot(contains('PRIVATE')));
    });
  });
}
