import 'dart:convert';
import 'dart:io';

import 'package:angel3_auth_saml2/angel3_auth_saml2.dart';
import 'package:angel3_auth_saml2/src/redirect_binding.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_test/angel3_test.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';
import 'package:xml_crypto/xml_crypto.dart' show SignedXml;

import 'common.dart';
import 'encrypt.dart';

final sloUrl = Uri.parse('https://sp.example.com/auth/saml/slo');
final idpSloUrl = Uri.parse('https://idp.example.com/slo?tenant=acme');

/// The IdP's own key pair, to sign its messages in the tests.
final idpKey = SpCredentials(
  privateKey: fixture('idp.key'),
  certificate: fixture('idp.crt'),
);

Saml2Options logoutOptions({bool signRequests = true}) => Saml2Options(
  spEntityId: spEntityId,
  acsUrl: acsUrl,
  sloUrl: sloUrl,
  idp: IdentityProvider(
    entityId: idpEntityId,
    ssoUrl: ssoUrl,
    sloUrl: idpSloUrl,
    signingCertificates: [fixture('idp.crt')],
  ),
  spCredentials: spCredentials(),
  signRequests: signRequests,
);

String _time(DateTime t) => t.toUtc().toIso8601String();

/// A `<LogoutRequest>` of the IdP.
String idpLogoutRequest({
  String id = '_logout1',
  DateTime? issued,
  String issuer = idpEntityId,
  String? destination,
  String nameId =
      '<saml:NameID Format="urn:oasis:names:tc:SAML:1.1:'
      'nameid-format:emailAddress" SPNameQualifier="$spEntityId">'
      'alice@example.com</saml:NameID>',
  List<String> sessions = const ['_session1'],
  DateTime? notOnOrAfter,
}) =>
    '<samlp:LogoutRequest xmlns:samlp="urn:oasis:names:tc:SAML:2.0:protocol" '
    'xmlns:saml="urn:oasis:names:tc:SAML:2.0:assertion" ID="$id" '
    'Version="2.0" IssueInstant="${_time(issued ?? now)}" '
    'Destination="${destination ?? sloUrl}"'
    '${notOnOrAfter == null ? '' : ' NotOnOrAfter="${_time(notOnOrAfter)}"'}>'
    '<saml:Issuer>$issuer</saml:Issuer>$nameId'
    '${sessions.map((s) => '<samlp:SessionIndex>$s</samlp:SessionIndex>').join()}'
    '</samlp:LogoutRequest>';

/// A `<LogoutResponse>` of the IdP.
String idpLogoutResponse({
  String inResponseTo = '_request1',
  String status = 'urn:oasis:names:tc:SAML:2.0:status:Success',
  String issuer = idpEntityId,
}) =>
    '<samlp:LogoutResponse xmlns:samlp="urn:oasis:names:tc:SAML:2.0:protocol" '
    'xmlns:saml="urn:oasis:names:tc:SAML:2.0:assertion" ID="_lresp1" '
    'Version="2.0" IssueInstant="${_time(now)}" Destination="$sloUrl" '
    'InResponseTo="$inResponseTo"><saml:Issuer>$issuer</saml:Issuer>'
    '<samlp:Status><samlp:StatusCode Value="$status"/></samlp:Status>'
    '</samlp:LogoutResponse>';

/// [xml] in the HTTP-Redirect binding, signed by [key], as the query the
/// SP receives: parsed, as `dart:io` parses the request's URL.
String redirectQuery(
  String xml, {
  String parameter = 'SAMLRequest',
  SpCredentials? key,
  bool signed = true,
  String? relayState,
}) => Uri.parse(
  redirectUrl(
    sloUrl,
    parameter,
    xml,
    relayState: relayState,
    signingKey: signed ? (key ?? idpKey) : null,
    signatureAlgorithm: SignatureAlgorithms.rsaSha256,
  ).toString(),
).query;

String inflate(String base64Value) =>
    utf8.decode(ZLibCodec(raw: true).decode(base64.decode(base64Value)));

void main() {
  Matcher refusedWith(String reason) => throwsA(
    isA<Saml2Exception>().having((e) => e.message, 'message', contains(reason)),
  );

  group('signed requests', () {
    test('an AuthnRequest is signed in the query, which the SP\'s '
        'certificate checks', () {
      final url = AuthnRequest(logoutOptions())
          .redirectUrl(relayState: '/home');
      expect(url.queryParameters['tenant'], 'acme');
      expect(url.queryParameters['SigAlg'], SignatureAlgorithms.rsaSha256);
      final message = RedirectMessage.read(
        url.query,
        'SAMLRequest',
        maxLength: 100000,
      );
      expect(message.relayState, '/home');
      expect(message.signedOctets, startsWith('SAMLRequest='));
      expect(message.signedOctets, isNot(contains('tenant')));
      message.verify(
        certificates: [spCredentials().certificate],
        algorithms: SignatureAlgorithms.secure,
        name: 'AuthnRequest',
      );
    });

    test('a query that cannot be decoded is refused', () {
      for (final query in [
        'SAMLRequest=%FF',
        'SAMLRequest=%zz',
        'SAMLRequest=a&%FF=b',
        'SAMLRequest=a&%zz=b',
      ]) {
        expect(
          () => RedirectMessage.read(query, 'SAMLRequest', maxLength: 100000),
          throwsA(isA<Saml2Exception>()),
          reason: query,
        );
      }
    });

    test('a changed query is refused', () {
      final url = AuthnRequest(logoutOptions())
          .redirectUrl(relayState: '/home');
      final changed = url.query.replaceFirst(
        'RelayState=%2Fhome',
        'RelayState=%2Fevil',
      );
      expect(
        () => RedirectMessage.read(changed, 'SAMLRequest', maxLength: 100000)
            .verify(
              certificates: [spCredentials().certificate],
              algorithms: SignatureAlgorithms.secure,
              name: 'AuthnRequest',
            ),
        refusedWith('not valid'),
      );
    });

    test('an AuthnRequest is unsigned without signRequests', () {
      final url = AuthnRequest(logoutOptions(signRequests: false))
          .redirectUrl();
      expect(url.queryParameters, isNot(contains('Signature')));
      expect(url.queryParameters, isNot(contains('SigAlg')));
    });

    test('signRequests needs spCredentials', () {
      expect(
        () => Saml2Options(
          spEntityId: spEntityId,
          acsUrl: acsUrl,
          idp: logoutOptions().idp,
          signRequests: true,
        ),
        throwsArgumentError,
      );
    });

    test('the SP metadata says requests are signed, with the certificate, '
        'and gives the single logout URL', () {
      final metadata = XmlDocument.parse(logoutOptions().spMetadata());
      final sp = metadata.findAllElements('md:SPSSODescriptor').single;
      expect(sp.getAttribute('AuthnRequestsSigned'), 'true');
      expect(
        sp.findElements('md:KeyDescriptor').map((k) => k.getAttribute('use')),
        ['signing', 'encryption'],
      );
      expect(
        sp
            .findElements('md:SingleLogoutService')
            .map(
              (s) => (s.getAttribute('Binding'), s.getAttribute('Location')),
            ),
        [
          (Saml2Bindings.httpRedirect, '$sloUrl'),
          (Saml2Bindings.httpPost, '$sloUrl'),
        ],
      );
    });

    test('the IdP metadata gives its single logout URL, and whether it '
        'wants signed requests', () {
      final idp = IdentityProvider.fromMetadata(
        '<md:EntityDescriptor xmlns:md="urn:oasis:names:tc:SAML:2.0:metadata" '
        'xmlns:ds="http://www.w3.org/2000/09/xmldsig#" entityID="$idpEntityId">'
        '<md:IDPSSODescriptor WantAuthnRequestsSigned="true" '
        'protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol">'
        '<md:KeyDescriptor use="signing"><ds:KeyInfo><ds:X509Data>'
        '<ds:X509Certificate>${idpKey.certificateBase64}</ds:X509Certificate>'
        '</ds:X509Data></ds:KeyInfo></md:KeyDescriptor>'
        '<md:SingleLogoutService Binding="${Saml2Bindings.httpPost}" '
        'Location="https://idp.example.com/slo-post"/>'
        '<md:SingleLogoutService Binding="${Saml2Bindings.httpRedirect}" '
        'Location="https://idp.example.com/slo" '
        'ResponseLocation="https://idp.example.com/slo-response"/>'
        '<md:SingleSignOnService Binding="${Saml2Bindings.httpRedirect}" '
        'Location="https://idp.example.com/sso"/>'
        '</md:IDPSSODescriptor></md:EntityDescriptor>',
      );
      expect(idp.sloUrl, Uri.parse('https://idp.example.com/slo'));
      expect(
        idp.sloResponseUrl,
        Uri.parse('https://idp.example.com/slo-response'),
      );
      expect(idp.wantAuthnRequestsSigned, isTrue);
    });
  });

  group('LogoutRequest', () {
    test('names the subject and its session, to the IdP, signed', () {
      final url = LogoutRequest(
        logoutOptions(),
        const Saml2Subject(
          nameId: 'alice@example.com',
          nameIdFormat: NameIdFormats.emailAddress,
          spNameQualifier: spEntityId,
          sessionIndex: '_session1',
        ),
        issueInstant: now,
      ).redirectUrl(relayState: '/bye');
      expect(url.replace(query: ''), idpSloUrl.replace(query: ''));
      final xml = XmlDocument.parse(
        inflate(url.queryParameters['SAMLRequest']!),
      ).rootElement;
      expect(xml.name.local, 'LogoutRequest');
      expect(xml.getAttribute('Destination'), '$idpSloUrl');
      expect(xml.getElement('saml:Issuer')!.innerText, spEntityId);
      final nameId = xml.getElement('saml:NameID')!;
      expect(nameId.innerText, 'alice@example.com');
      expect(nameId.getAttribute('Format'), NameIdFormats.emailAddress);
      expect(nameId.getAttribute('SPNameQualifier'), spEntityId);
      expect(xml.getElement('samlp:SessionIndex')!.innerText, '_session1');
      expect(url.queryParameters['Signature'], isNotNull);
    });

    test('Saml2Subject goes to JSON and back', () {
      const subject = Saml2Subject(
        nameId: 'alice',
        nameIdFormat: NameIdFormats.persistent,
        sessionIndex: '_s',
      );
      final back = Saml2Subject.fromJson(
        jsonDecode(jsonEncode(subject.toJson())) as Map<String, dynamic>,
      );
      expect(back.toJson(), subject.toJson());
    });
  });

  group('LogoutValidator', () {
    late MemorySaml2Store store;
    late LogoutValidator validator;

    setUp(() {
      store = MemorySaml2Store(clock: () => now);
      validator = LogoutValidator(logoutOptions(), store, clock: () => now);
    });

    group('accepts the IdP\'s logout request', () {
      test('in the HTTP-Redirect binding', () async {
        final request = await validator.validateRequest(
          LogoutMessage.redirect(
            redirectQuery(idpLogoutRequest(), relayState: 'idp-state'),
          ),
        );
        expect(request.id, '_logout1');
        expect(request.subject.nameId, 'alice@example.com');
        expect(request.subject.spNameQualifier, spEntityId);
        expect(request.sessionIndexes, ['_session1']);
        expect(request.relayState, 'idp-state');
      });

      test('in the HTTP-POST binding', () async {
        final request = await validator.validateRequest(
          LogoutMessage.post(
            encode(sign(idpLogoutRequest(), 'LogoutRequest')),
            relayState: 'idp-state',
          ),
        );
        expect(request.subject.nameId, 'alice@example.com');
        expect(request.relayState, 'idp-state');
      });

      test('signed with escapes in lower case, as ADFS signs them', () async {
        // The IdP signs the octets it sends; dart:io's parsing of the URL
        // turns them to upper case.
        final deflated = ZLibCodec(raw: true)
            .encode(utf8.encode(idpLogoutRequest()));
        String lower(String v) => Uri.encodeQueryComponent(
          v,
        ).replaceAllMapped(RegExp(r'%[0-9A-F]{2}'), (m) => m[0]!.toLowerCase());
        final signed =
            'SAMLRequest=${lower(base64.encode(deflated))}'
            '&SigAlg=${lower(SignatureAlgorithms.rsaSha256)}';
        expect(signed, contains('%2f'));
        final value = SignedXml
            .signatureAlgorithms[SignatureAlgorithms.rsaSha256]!
            .getSignature(signed, idpKey.privateKeyPemBytes);
        final received = Uri.parse('$sloUrl?$signed&Signature=${lower(value)}')
            .query;
        expect(received, isNot(contains('%2f')));
        final request = await validator.validateRequest(
          LogoutMessage.redirect(received),
        );
        expect(request.subject.nameId, 'alice@example.com');
      });

      test('with an encrypted name ID', () async {
        final xml = encryptAssertion(
          idpLogoutRequest(),
          element: 'saml:NameID',
          container: 'saml:EncryptedID',
        );
        expect(xml, isNot(contains('alice@example.com')));
        final request = await validator.validateRequest(
          LogoutMessage.redirect(redirectQuery(xml)),
        );
        expect(request.subject.nameId, 'alice@example.com');
      });
    });

    group('refuses a logout request', () {
      test('that is not signed, in the HTTP-Redirect binding', () {
        expect(
          validator.validateRequest(
            LogoutMessage.redirect(
              redirectQuery(idpLogoutRequest(), signed: false),
            ),
          ),
          refusedWith('not signed'),
        );
      });

      test('that is not signed, in the HTTP-POST binding', () {
        expect(
          validator.validateRequest(
            LogoutMessage.post(encode(idpLogoutRequest())),
          ),
          refusedWith('not signed'),
        );
      });

      test('signed by another key', () {
        final attacker = SpCredentials(
          privateKey: fixture('attacker.key'),
          certificate: fixture('attacker.crt'),
        );
        expect(
          validator.validateRequest(
            LogoutMessage.redirect(
              redirectQuery(idpLogoutRequest(), key: attacker),
            ),
          ),
          refusedWith('not valid'),
        );
      });

      test('of another issuer', () {
        expect(
          validator.validateRequest(
            LogoutMessage.redirect(
              redirectQuery(
                idpLogoutRequest(issuer: 'https://evil.example.com'),
              ),
            ),
          ),
          refusedWith('issued by https://evil.example.com'),
        );
      });

      test('for another destination', () {
        expect(
          validator.validateRequest(
            LogoutMessage.redirect(
              redirectQuery(
                idpLogoutRequest(destination: 'https://other.example.com/slo'),
              ),
            ),
          ),
          refusedWith('is for https://other.example.com/slo'),
        );
      });

      test('that is old', () {
        expect(
          validator.validateRequest(
            LogoutMessage.redirect(
              redirectQuery(
                idpLogoutRequest(
                  issued: now.subtract(const Duration(hours: 1)),
                ),
              ),
            ),
          ),
          refusedWith('not recent'),
        );
      });

      test('that has expired', () {
        expect(
          validator.validateRequest(
            LogoutMessage.redirect(
              redirectQuery(
                idpLogoutRequest(
                  notOnOrAfter: now.subtract(const Duration(minutes: 5)),
                ),
              ),
            ),
          ),
          refusedWith('has expired'),
        );
      });

      test('a second time', () async {
        final query = redirectQuery(idpLogoutRequest());
        await validator.validateRequest(LogoutMessage.redirect(query));
        expect(
          validator.validateRequest(LogoutMessage.redirect(query)),
          refusedWith('used before'),
        );
      });

      test('that gives a parameter twice', () {
        final query = redirectQuery(idpLogoutRequest());
        expect(
          validator.validateRequest(LogoutMessage.redirect('$query&SigAlg=x')),
          refusedWith('twice'),
        );
      });

      test('without a name ID', () {
        expect(
          validator.validateRequest(
            LogoutMessage.redirect(redirectQuery(idpLogoutRequest(nameId: ''))),
          ),
          refusedWith('no <NameID>'),
        );
      });
    });

    group('the IdP\'s logout response', () {
      test('is accepted, and gives the request it answers', () {
        expect(
          validator.validateResponse(
            LogoutMessage.redirect(
              redirectQuery(idpLogoutResponse(), parameter: 'SAMLResponse'),
            ),
            requestIds: {'_request1'},
          ),
          '_request1',
        );
      });

      test('is refused for a request of another browser', () {
        expect(
          () => validator.validateResponse(
            LogoutMessage.redirect(
              redirectQuery(idpLogoutResponse(), parameter: 'SAMLResponse'),
            ),
            requestIds: {'_other'},
          ),
          refusedWith('answers no request of the browser'),
        );
      });

      test('is refused if the IdP failed', () {
        expect(
          () => validator.validateResponse(
            LogoutMessage.post(
              encode(
                sign(
                  idpLogoutResponse(
                    status: 'urn:oasis:names:tc:SAML:2.0:status:Responder',
                  ),
                  'LogoutResponse',
                ),
              ),
            ),
            requestIds: {'_request1'},
          ),
          refusedWith('did not log the user out'),
        );
      });

      test('is refused unsigned', () {
        expect(
          () => validator.validateResponse(
            LogoutMessage.redirect(
              redirectQuery(
                idpLogoutResponse(),
                parameter: 'SAMLResponse',
                signed: false,
              ),
            ),
            requestIds: {'_request1'},
          ),
          refusedWith('not signed'),
        );
      });
    });
  });

  group('Saml2Strategy', () {
    late TestClient client;
    late List<Saml2LogoutRequest> loggedOut;
    late List<Saml2Exception> errors;
    late bool failLogout;

    Future<TestClient> connect({bool handlesRequests = true}) async {
      final app = Angel();
      final saml = Saml2Strategy<String>(
        logoutOptions(),
        (assertion, req, res) => assertion.nameId,
        onError: (e, req, res) => errors.add(e),
        onLogoutRequest: handlesRequests
            ? (request, req, res) {
                if (failLogout) throw StateError('database down');
                loggedOut.add(request);
              }
            : null,
        clock: () => now,
      );
      app.get('/logout', (req, res) async {
        await res.redirect(
          saml.logoutUrl(
            res,
            const Saml2Subject(nameId: 'alice@example.com'),
            relayState: '/goodbye',
          ),
        );
      });
      app.get('/auth/saml/slo', saml.logoutHandler);
      app.post('/auth/saml/slo', saml.logoutHandler);
      return connectTo(app);
    }

    setUp(() async {
      loggedOut = [];
      errors = [];
      failLogout = false;
      client = await connect();
    });

    tearDown(() => client.close());

    List<Cookie> setCookies(dynamic rs) {
      final header = (rs.headers as Map<String, String>)['set-cookie'];
      if (header == null) return [];
      return header.split(',').map(Cookie.fromSetCookieValue).toList();
    }

    test('logs out of the IdP, and back, to the relay state', () async {
      final rs = await client.get(Uri.parse('/logout'));
      expect(rs.statusCode, 302);
      final idpUrl = Uri.parse(rs.headers['location']!);
      expect(idpUrl.host, 'idp.example.com');
      final cookies = setCookies(rs);
      expect(cookies.single.name, startsWith('__Host-saml2-'));
      client.cookies.addAll(cookies);

      final requestId = XmlDocument.parse(
        inflate(idpUrl.queryParameters['SAMLRequest']!),
      ).rootElement.getAttribute('ID')!;
      final back = await client.get(
        Uri.parse(
          '/auth/saml/slo?${redirectQuery(
            idpLogoutResponse(inResponseTo: requestId),
            parameter: 'SAMLResponse',
            relayState: idpUrl.queryParameters['RelayState'],
          )}',
        ),
      );
      expect(back.statusCode, 302);
      expect(back.headers['location'], '/goodbye');
      expect(setCookies(back).single.maxAge, 0);
      expect(errors, isEmpty);
    });

    test('refuses a message whose query cannot be decoded', () async {
      for (final query in [
        'SAMLResponse=%FF',
        'SAMLRequest=%FF',
        'SAMLResponse=a&%FF=b',
      ]) {
        final rs = await client.get(Uri.parse('/auth/saml/slo?$query'));
        expect(rs.statusCode, 400, reason: query);
      }
    });

    test('refuses a logout response that the browser did not ask for', () async {
      final back = await client.get(
        Uri.parse(
          '/auth/saml/slo?${redirectQuery(idpLogoutResponse(), parameter: 'SAMLResponse')}',
        ),
      );
      expect(back.statusCode, 400);
      expect(errors.single.message, contains('answers no request'));
    });

    test('ends the sessions the IdP\'s logout request names, and answers '
        'the IdP', () async {
      final rs = await client.get(
        Uri.parse(
          '/auth/saml/slo?${redirectQuery(idpLogoutRequest(), relayState: 'idp-state')}',
        ),
      );
      expect(rs.statusCode, 302);
      expect(loggedOut.single.subject.nameId, 'alice@example.com');
      final idpUrl = Uri.parse(rs.headers['location']!);
      expect(idpUrl.replace(query: ''), idpSloUrl.replace(query: ''));
      expect(idpUrl.queryParameters['RelayState'], 'idp-state');
      expect(idpUrl.queryParameters['Signature'], isNotNull);
      final response = XmlDocument.parse(
        inflate(idpUrl.queryParameters['SAMLResponse']!),
      ).rootElement;
      expect(response.getAttribute('InResponseTo'), '_logout1');
      expect(
        response
            .findAllElements('samlp:StatusCode')
            .first
            .getAttribute('Value'),
        LogoutStatus.success,
      );
    });

    test(
      'answers the IdP with a failure if ending the sessions fails',
      () async {
        failLogout = true;
        final rs = await client.get(
          Uri.parse('/auth/saml/slo?${redirectQuery(idpLogoutRequest())}'),
        );
        final idpUrl = Uri.parse(rs.headers['location']!);
        final response = XmlDocument.parse(
          inflate(idpUrl.queryParameters['SAMLResponse']!),
        ).rootElement;
        expect(
          response
              .findAllElements('samlp:StatusCode')
              .first
              .getAttribute('Value'),
          LogoutStatus.responder,
        );
      },
    );

    test('answers the IdP with a failure without onLogoutRequest', () async {
      await client.close();
      client = await connect(handlesRequests: false);
      final rs = await client.get(
        Uri.parse('/auth/saml/slo?${redirectQuery(idpLogoutRequest())}'),
      );
      final response = XmlDocument.parse(
        inflate(
          Uri.parse(rs.headers['location']!).queryParameters['SAMLResponse']!,
        ),
      ).rootElement;
      expect(
        response
            .findAllElements('samlp:StatusCode')
            .first
            .getAttribute('Value'),
        LogoutStatus.responder,
      );
    });

    test('takes a logout request in the HTTP-POST binding', () async {
      final rs = await client.post(
        Uri.parse('/auth/saml/slo'),
        body: {
          'SAMLRequest': encode(sign(idpLogoutRequest(), 'LogoutRequest')),
        },
      );
      expect(rs.statusCode, 302);
      expect(loggedOut.single.subject.nameId, 'alice@example.com');
    });

    test('refuses a forged logout request, without logging anyone out', () async {
      final rs = await client.get(
        Uri.parse(
          '/auth/saml/slo?${redirectQuery(idpLogoutRequest(), signed: false)}',
        ),
      );
      expect(rs.statusCode, 400);
      expect(loggedOut, isEmpty);
      expect(errors.single.message, contains('not signed'));
    });
  });
}
