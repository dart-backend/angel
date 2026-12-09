import 'package:angel3_auth_saml2/angel3_auth_saml2.dart';
import 'package:test/test.dart';

import 'common.dart';

void main() {
  late MemorySaml2Store store;
  late DateTime clock;

  setUp(() {
    clock = now;
    store = MemorySaml2Store(clock: () => clock);
  });

  /// Validates [xml] as posted by a browser that waits for [requestIds].
  Future<Saml2Assertion> validate(
    String xml, [
    Saml2Options? options,
    Set<String> requestIds = const {'_request1'},
  ]) => ResponseValidator(
    options ?? testOptions(),
    store,
    clock: () => clock,
  ).validate(encode(xml), requestIds: requestIds);

  Matcher refusedWith(String reason) => throwsA(
    isA<Saml2Exception>().having((e) => e.message, 'message', contains(reason)),
  );

  group('accepts', () {
    test('a signed assertion, and reads it', () async {
      final a = await validate(sign(responseXml(), 'Assertion'));
      expect(a.id, '_assertion1');
      expect(a.issuer, idpEntityId);
      expect(a.nameId, 'alice@example.com');
      expect(a.nameIdFormat, NameIdFormats.emailAddress);
      expect(a.sessionIndex, '_session1');
      expect(a.authnInstant, now);
      expect(a.inResponseTo, '_request1');
      expect(a.attribute('email'), 'alice@example.com');
      expect(a.attributes['groups'], ['admins', 'staff']);
    });

    test('a signed response, as Keycloak sends by default', () async {
      expect(
        (await validate(sign(responseXml(), 'Response'))).nameId,
        'alice@example.com',
      );
    });

    test('a signed assertion in a signed response', () async {
      final xml = sign(sign(responseXml(), 'Assertion'), 'Response');
      final options = testOptions(
        wantAssertionsSigned: true,
        wantResponseSigned: true,
      );
      expect((await validate(xml, options)).nameId, 'alice@example.com');
    });

    test('an ECDSA signature', () async {
      final xml = sign(
        responseXml(),
        'Assertion',
        key: 'idp_ec.key',
        algorithm: SignatureAlgorithms.ecdsaSha256,
      );
      final options = testOptions(certificates: [fixture('idp_ec.crt')]);
      expect((await validate(xml, options)).nameId, 'alice@example.com');
    });

    test(
      'a signature by any of the IdP\'s certificates, as in a key change',
      () async {
        final options = testOptions(
          certificates: [fixture('attacker.crt'), fixture('idp.crt')],
        );
        expect(
          (await validate(sign(responseXml(), 'Assertion'), options)).nameId,
          'alice@example.com',
        );
      },
    );

    test('a response within the clock skew of its expiry', () async {
      clock = now.add(const Duration(minutes: 6));
      expect(
        (await validate(sign(responseXml(), 'Assertion'))).nameId,
        'alice@example.com',
      );
    });

    test('an IdP-initiated response, if allowed', () async {
      final xml = sign(responseXml(inResponseTo: null), 'Assertion');
      final a = await validate(xml, testOptions(allowIdpInitiated: true));
      expect(a.inResponseTo, isNull);
    });

    test('SHA-1, if allowed', () async {
      final xml = sign(
        responseXml(),
        'Assertion',
        algorithm: SignatureAlgorithms.rsaSha1,
        digest: DigestAlgorithms.sha1,
      );
      final options = testOptions(
        signatureAlgorithms: {SignatureAlgorithms.rsaSha1},
        digestAlgorithms: {DigestAlgorithms.sha1},
      );
      expect((await validate(xml, options)).nameId, 'alice@example.com');
    });
  });

  group('refuses a signature', () {
    test('that is missing', () {
      expect(validate(responseXml()), refusedWith('not signed'));
    });

    test('by another key', () {
      expect(
        validate(sign(responseXml(), 'Assertion', key: 'attacker.key')),
        refusedWith("not valid with the IdP's certificate."),
      );
    });

    test('by another key, naming what failed with each certificate', () {
      final options = testOptions(
        certificates: [fixture('idp_ec.crt'), fixture('attacker.crt')],
      );
      expect(
        validate(sign(responseXml(), 'Assertion'), options),
        throwsA(
          isA<Saml2Exception>()
              .having((e) => e.message, 'message', contains('certificate 1: '))
              .having(
                (e) => e.message,
                'message',
                isNot(contains('certificate 2')),
              ),
        ),
      );
    });

    test('of a changed assertion', () {
      final xml = sign(responseXml(), 'Assertion').replaceFirst(
        'alice@example.com</saml:NameID>',
        'bob@example.com</saml:NameID>',
      );
      expect(validate(xml), refusedWith('changed after it was signed'));
    });

    test('with SHA-1, by default', () {
      expect(
        validate(
          sign(
            responseXml(),
            'Assertion',
            algorithm: SignatureAlgorithms.rsaSha1,
          ),
        ),
        refusedWith('rsa-sha1'),
      );
      expect(
        validate(
          sign(responseXml(), 'Assertion', digest: DigestAlgorithms.sha1),
        ),
        refusedWith('sha1'),
      );
    });

    test('of the whole document', () {
      final xml = sign(
        responseXml(),
        'Assertion',
      ).replaceFirst('URI="#_assertion1"', 'URI=""');
      expect(validate(xml), refusedWith('signs another element'));
    });

    test('of another element', () {
      final xml = sign(
        responseXml(),
        'Assertion',
      ).replaceFirst('URI="#_assertion1"', 'URI="#_response1"');
      expect(validate(xml), refusedWith('signs another element'));
    });

    test('that is doubled', () {
      final signed = sign(responseXml(), 'Assertion');
      final signature = RegExp(r'<ds:Signature\b.*?</ds:Signature>')
          .firstMatch(signed)!
          .group(0)!;
      final xml = signed.replaceFirst(signature, '$signature$signature');
      expect(validate(xml), refusedWith('several signatures'));
    });

    test('of the response only, if the assertion must be signed', () {
      expect(
        validate(
          sign(responseXml(), 'Response'),
          testOptions(wantAssertionsSigned: true),
        ),
        refusedWith('<Assertion> is not signed'),
      );
    });

    test('of the assertion only, if the response must be signed', () {
      expect(
        validate(
          sign(responseXml(), 'Assertion'),
          testOptions(wantResponseSigned: true),
        ),
        refusedWith('<Response> is not signed'),
      );
    });
  });

  group('refuses signature wrapping', () {
    String evilAssertion() => RegExp(r'<saml:Assertion\b.*</saml:Assertion>')
        .firstMatch(
          responseXml(assertionId: '_evil', nameId: 'admin@example.com'),
        )!
        .group(0)!;

    test('with an unsigned assertion beside the signed one', () {
      final signed = sign(responseXml(), 'Assertion');
      final xml = signed.replaceFirst(
        '<saml:Assertion ',
        '${evilAssertion()}<saml:Assertion ',
      );
      expect(validate(xml), refusedWith('one <Assertion>'));
    });

    test('with the signed assertion inside an unsigned one', () {
      final signed = sign(responseXml(), 'Assertion');
      final original = RegExp(r'<saml:Assertion\b.*</saml:Assertion>')
          .firstMatch(signed)!
          .group(0)!;
      final wrapper = evilAssertion().replaceFirst(
        '</saml:Assertion>',
        '<saml:Advice>$original</saml:Advice></saml:Assertion>',
      );
      expect(
        validate(signed.replaceFirst(original, wrapper)),
        refusedWith('one <Assertion>'),
      );
    });

    test('with the signed response inside a new one', () {
      final signed = sign(responseXml(), 'Response');
      final xml =
          '<samlp:Response xmlns:samlp="urn:oasis:names:tc:SAML:2.0:protocol" '
          'xmlns:saml="urn:oasis:names:tc:SAML:2.0:assertion" ID="_evilResponse" '
          'Version="2.0" IssueInstant="2026-12-07T12:00:00Z" InResponseTo="_request1">'
          '<samlp:Extensions>$signed</samlp:Extensions>'
          '<samlp:Status><samlp:StatusCode '
          'Value="urn:oasis:names:tc:SAML:2.0:status:Success"/></samlp:Status>'
          '${evilAssertion()}</samlp:Response>';
      expect(validate(xml), refusedWith('one <Assertion>'));
    });

    test('with an element that shares the signed ID', () {
      final xml = sign(responseXml(), 'Assertion').replaceFirst(
        '<samlp:Status>',
        '<samlp:Extensions><x ID="_assertion1"/></samlp:Extensions><samlp:Status>',
      );
      expect(validate(xml), refusedWith('Several elements have the ID'));
    });
  });

  group('accepts a SignedInfo canonicalized with a PrefixList', () {
    const samlNs = 'xmlns:saml="urn:oasis:names:tc:SAML:2.0:assertion"';

    /// The response, with the assertion namespace declared on the
    /// `<Assertion>` and the response's `<Issuer>`, not on the `<Response>`:
    /// the PrefixList's prefix is then declared only above the assertion's
    /// signature, not above the response's.
    String scopedXml() => responseXml()
        .replaceFirst(' $samlNs', '')
        .replaceFirst('<saml:Issuer>', '<saml:Issuer $samlNs>')
        .replaceFirst('<saml:Assertion ', '<saml:Assertion $samlNs ');

    test('on the assertion', () async {
      final xml = sign(scopedXml(), 'Assertion', prefixList: 'saml');
      expect(xml, contains('PrefixList="saml"'));
      final options = testOptions(wantAssertionsSigned: true);
      expect((await validate(xml, options)).nameId, 'alice@example.com');
    });

    test('on the assertion, in a signed response', () async {
      // As IdPs do: the assertion is signed first, then the response.
      final xml = sign(
        sign(scopedXml(), 'Assertion', prefixList: 'saml'),
        'Response',
        prefixList: 'samlp',
      );
      final options = testOptions(
        wantAssertionsSigned: true,
        wantResponseSigned: true,
      );
      expect((await validate(xml, options)).nameId, 'alice@example.com');
    });

    test('that names a prefix the assertion inherits', () async {
      // samlp is declared on the <Response> only, and not used in the
      // assertion: the PrefixList alone puts it in the canonical form.
      final xml = sign(
        sign(scopedXml(), 'Assertion', prefixList: 'samlp saml'),
        'Response',
      );
      expect(xml, contains('PrefixList="samlp saml"'));
      final options = testOptions(
        wantAssertionsSigned: true,
        wantResponseSigned: true,
      );
      expect((await validate(xml, options)).nameId, 'alice@example.com');
    });

    test('and refuses it changed', () {
      final xml = sign(
        sign(scopedXml(), 'Assertion', prefixList: 'samlp saml'),
        'Response',
      ).replaceFirst('alice@example.com</saml:NameID>', 'admin</saml:NameID>');
      expect(
        validate(xml, testOptions(wantAssertionsSigned: true)),
        refusedWith('not valid'),
      );
    });
  });

  test('reads times without a time zone as UTC', () async {
    // As some IdPs send them: the server's local time would move them.
    final xml = sign(
      responseXml().replaceAllMapped(
        RegExp(r'(\d\d:\d\d:\d\d(?:\.\d+)?)Z"'),
        (m) => '${m[1]}"',
      ),
      'Assertion',
    );
    expect(xml, isNot(contains('Z"')));
    final a = await validate(xml);
    expect(a.authnInstant, now);

    clock = now.add(const Duration(minutes: 8));
    store = MemorySaml2Store(clock: () => clock);
    expect(validate(xml), refusedWith('expired'));
  });

  test('reads a NameID with a comment in it whole', () async {
    // Canonicalization drops comments, so the signature covers
    // "admin@example.com.evil.test": a reader that stops at the comment
    // would see "admin@example.com".
    final xml = sign(
      responseXml(nameId: 'admin@example.com<!---->.evil.test'),
      'Assertion',
    );
    expect((await validate(xml)).nameId, 'admin@example.com.evil.test');
  });

  group('refuses a response', () {
    test('with a document type declaration', () {
      final xml =
          '<!DOCTYPE r [<!ENTITY a "aaaa">]>${sign(responseXml(), 'Assertion')}';
      expect(validate(xml), refusedWith('document type declaration'));
    });

    test('that is not base64', () {
      expect(
        ResponseValidator(testOptions(), store).validate('not base64!'),
        refusedWith('not base64'),
      );
    });

    test('that is not a <Response>', () {
      expect(
        validate(
          '<samlp:LogoutRequest xmlns:samlp="urn:oasis:names:tc:SAML:2.0:protocol"/>',
        ),
        refusedWith('not a <Response>'),
      );
    });

    test('that is too long', () {
      final options = Saml2Options(
        spEntityId: spEntityId,
        acsUrl: acsUrl,
        idp: testOptions().idp,
        maxResponseLength: 100,
      );
      expect(
        validate(sign(responseXml(), 'Assertion'), options),
        refusedWith('too long'),
      );
    });

    test('of a failed login', () {
      final xml = responseXml(
        status: 'urn:oasis:names:tc:SAML:2.0:status:Requester',
      );
      expect(validate(xml), refusedWith('status:Requester'));
    });

    test('with an encrypted assertion', () {
      final xml = sign(responseXml(), 'Response').replaceFirst(
        '</samlp:Response>',
        '<saml:EncryptedAssertion/></samlp:Response>',
      );
      expect(validate(xml), refusedWith('must hold one <Assertion>'));
    });

    test('for another destination', () {
      final xml = sign(
        responseXml(destination: 'https://other.example.com/acs'),
        'Assertion',
      );
      expect(validate(xml), refusedWith('is for https://other.example.com'));
    });

    test('from another issuer', () {
      expect(
        validate(sign(responseXml(issuer: 'https://evil.test'), 'Assertion')),
        refusedWith('issued by https://evil.test'),
      );
      expect(
        validate(
          sign(responseXml(assertionIssuer: 'https://evil.test'), 'Assertion'),
        ),
        refusedWith('issued by https://evil.test'),
      );
    });

    test('for another audience, or none', () {
      expect(
        validate(
          sign(responseXml(audience: 'https://other.test'), 'Assertion'),
        ),
        refusedWith('is for https://other.test'),
      );
      expect(
        validate(sign(responseXml(audience: null), 'Assertion')),
        refusedWith('names no audience'),
      );
    });

    test('for another recipient', () {
      expect(
        validate(
          sign(responseXml(recipient: 'https://other.test/acs'), 'Assertion'),
        ),
        refusedWith('not confirmed'),
      );
    });

    test('without a bearer confirmation', () {
      expect(
        validate(
          sign(
            responseXml(method: 'urn:oasis:names:tc:SAML:2.0:cm:holder-of-key'),
            'Assertion',
          ),
        ),
        refusedWith('not bearer'),
      );
    });

    test('of another SAML version', () {
      expect(
        validate(sign(responseXml(version: '1.1'), 'Assertion')),
        refusedWith('not SAML 2.0'),
      );
    });

    test('that has expired', () {
      clock = now.add(const Duration(minutes: 8));
      expect(
        validate(sign(responseXml(), 'Assertion')),
        refusedWith('expired'),
      );
    });

    test('that is not valid yet', () {
      final xml = sign(
        responseXml(notBefore: now.add(const Duration(minutes: 5))),
        'Assertion',
      );
      expect(validate(xml), refusedWith('not valid yet'));
    });

    test('that answers no request, by default', () {
      expect(
        validate(sign(responseXml(inResponseTo: null), 'Assertion')),
        refusedWith('answers no request'),
      );
    });

    test('that answers a request of another browser', () {
      expect(
        validate(sign(responseXml(inResponseTo: '_other'), 'Assertion')),
        refusedWith('no request of the browser'),
      );
    });

    test('posted by a browser that waits for no request', () {
      expect(
        validate(sign(responseXml(), 'Assertion'), null, const {}),
        refusedWith('no request of the browser'),
      );
    });

    test('a second time', () async {
      final xml = sign(responseXml(), 'Assertion');
      await validate(xml);
      expect(validate(xml), refusedWith('used before'));
    });

    test('a second time, IdP-initiated', () async {
      final xml = sign(responseXml(inResponseTo: null), 'Assertion');
      final options = testOptions(allowIdpInitiated: true);
      await validate(xml, options);
      expect(validate(xml, options), refusedWith('used before'));
    });
  });
}
