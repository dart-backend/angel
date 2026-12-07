import 'dart:convert';
import 'dart:io';

import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_auth_saml2/angel3_auth_saml2.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_test/angel3_test.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

import 'common.dart';

void main() {
  late TestClient client;
  late List<Saml2Assertion> verified;
  late List<Saml2Exception> errors;

  setUp(() async {
    verified = [];
    errors = [];
    final app = Angel();
    final auth = AngelAuth<String>(
      jwtKey: 'test-secret',
      allowCookie: false,
      serializer: (user) => user,
      deserializer: (id) => id.toString(),
    );
    final saml = Saml2Strategy<String>(
      testOptions(),
      (assertion, req, res) {
        verified.add(assertion);
        return assertion.nameId;
      },
      onError: (e, req, res) => errors.add(e),
      clock: () => now,
    );
    auth.strategies['saml'] = saml;

    app.get('/auth/saml', auth.authenticate('saml'));
    app.post('/auth/saml/acs', auth.authenticate('saml'));
    app.get('/saml/metadata', saml.metadataHandler);
    client = await connectTo(app);
  });

  tearDown(() => client.close());

  /// The cookies that [rs] sets. They have no `Expires`, so its commas
  /// only join them.
  List<Cookie> setCookies(dynamic rs) {
    final header = (rs.headers as Map<String, String>)['set-cookie'];
    if (header == null) return [];
    return header.split(',').map(Cookie.fromSetCookieValue).toList();
  }

  /// Starts a login, keeps its cookies as the browser does, and returns the
  /// IdP URL it redirects to.
  Future<Uri> startLogin([String query = '']) async {
    final rs = await client.get(Uri.parse('/auth/saml$query'));
    expect(rs.statusCode, 302);
    client.cookies.addAll(setCookies(rs));
    return Uri.parse(rs.headers['location']!);
  }

  XmlElement requestOf(Uri idpUrl) {
    final deflated = base64.decode(idpUrl.queryParameters['SAMLRequest']!);
    final xml = utf8.decode(ZLibCodec(raw: true).decode(deflated));
    return XmlDocument.parse(xml).rootElement;
  }

  Future<dynamic> postResponse(String xml, {String? relayState}) => client.post(
    Uri.parse('/auth/saml/acs'),
    headers: {'accept': 'application/json'},
    body: {'SAMLResponse': encode(xml), 'RelayState': ?relayState},
  );

  test('redirects to the IdP with an AuthnRequest', () async {
    final url = await startLogin('?RelayState=/dashboard');
    expect(url.replace(query: ''), ssoUrl.replace(query: ''));
    expect(url.queryParameters['tenant'], 'acme');
    expect(url.queryParameters['RelayState'], '/dashboard');

    final request = requestOf(url);
    expect(request.name.local, 'AuthnRequest');
    expect(request.getAttribute('ID'), startsWith('_'));
    expect(request.getAttribute('Version'), '2.0');
    expect(request.getAttribute('IssueInstant'), '2026-12-07T12:00:00.000Z');
    expect(request.getAttribute('Destination'), '$ssoUrl');
    expect(request.getAttribute('AssertionConsumerServiceURL'), '$acsUrl');
    expect(request.getAttribute('ProtocolBinding'), Saml2Bindings.httpPost);
    expect(request.getElement('saml:Issuer')!.innerText, spEntityId);
    expect(
      request.getElement('samlp:NameIDPolicy')!.getAttribute('Format'),
      NameIdFormats.emailAddress,
    );
  });

  test('drops a RelayState that leaves the site', () async {
    for (final unsafe in ['//evil.test', 'https://evil.test', '/\\evil.test']) {
      final url = await startLogin(
        '?RelayState=${Uri.encodeQueryComponent(unsafe)}',
      );
      expect(url.queryParameters, isNot(contains('RelayState')));
    }
  });

  test('signs in the user of a valid response, with a JWT', () async {
    final id = requestOf(await startLogin()).getAttribute('ID')!;
    final rs = await postResponse(
      sign(responseXml(inResponseTo: id), 'Assertion'),
      relayState: '/dashboard',
    );
    expect(rs.statusCode, 200);
    final body = json.decode(rs.body as String) as Map;
    expect(body['data'], 'alice@example.com');
    expect(body['token'], isA<String>());
    expect(verified.single.nameId, 'alice@example.com');
    expect(verified.single.relayState, '/dashboard');
    expect(errors, isEmpty);
  });

  test('refuses an invalid response with a 401, and tells onError', () async {
    final id = requestOf(await startLogin()).getAttribute('ID')!;
    final rs = await postResponse(
      sign(
        responseXml(inResponseTo: id),
        'Assertion',
      ).replaceFirst('alice@example.com</saml:NameID>', 'admin</saml:NameID>'),
    );
    expect(rs.statusCode, 401);
    expect(verified, isEmpty);
    expect(errors.single.message, contains('not valid'));
  });

  test('accepts each response once', () async {
    final id = requestOf(await startLogin()).getAttribute('ID')!;
    final xml = sign(responseXml(inResponseTo: id), 'Assertion');
    expect((await postResponse(xml)).statusCode, 200);
    expect((await postResponse(xml)).statusCode, 401);
    expect(errors.single.message, contains('used before'));
  });

  test('keeps the request in a cookie of the browser', () async {
    final id = requestOf(await startLogin()).getAttribute('ID')!;
    final cookie = client.cookies.single;
    expect(cookie.name, '__Host-saml2-$id');
    expect(cookie.httpOnly, isTrue);
    expect(cookie.secure, isTrue);
    expect(cookie.sameSite, SameSite.none);
    expect(cookie.path, '/');
    expect(cookie.domain, isNull);
    expect(cookie.maxAge, const Duration(minutes: 10).inSeconds);
  });

  test('keeps the requests of several logins at once', () async {
    final first = requestOf(await startLogin()).getAttribute('ID')!;
    final second = requestOf(await startLogin()).getAttribute('ID')!;
    expect(client.cookies, hasLength(2));
    for (final id in [second, first]) {
      final rs = await postResponse(
        sign(
          responseXml(inResponseTo: id).replaceAll('_assertion1', '_a$id'),
          'Assertion',
        ),
      );
      expect(rs.statusCode, 200);
    }
    expect(errors, isEmpty);
  });

  test('forgets a request once it is answered', () async {
    final id = requestOf(await startLogin()).getAttribute('ID')!;
    final rs = await postResponse(
      sign(responseXml(inResponseTo: id), 'Assertion'),
    );
    expect(rs.statusCode, 200);
    final cleared = setCookies(rs).where((c) => c.name == '__Host-saml2-$id');
    expect(cleared.single.maxAge, 0);
  });

  test('refuses a response posted from another browser', () async {
    // The attacker starts a login, and posts the IdP's response to them from
    // the victim's browser, which waits for no request: login CSRF.
    final id = requestOf(await startLogin()).getAttribute('ID')!;
    client.cookies.clear();
    final rs = await postResponse(
      sign(responseXml(inResponseTo: id), 'Assertion'),
    );
    expect(rs.statusCode, 401);
    expect(verified, isEmpty);
    expect(errors.single.message, contains('no request of the browser'));
  });

  test('serves the SP metadata', () async {
    final rs = await client.get(Uri.parse('/saml/metadata'));
    expect(rs.statusCode, 200);
    expect(
      rs.headers['content-type'],
      startsWith('application/samlmetadata+xml'),
    );
    final root = XmlDocument.parse(rs.body).rootElement;
    expect(root.getAttribute('entityID'), spEntityId);
    final acs = root.findAllElements(
      'AssertionConsumerService',
      namespaceUri: Saml2Namespaces.metadata,
    );
    expect(acs.single.getAttribute('Location'), '$acsUrl');
    expect(acs.single.getAttribute('Binding'), Saml2Bindings.httpPost);
  });

  group('safeRelayState', () {
    test('keeps a path on this site', () {
      expect(Saml2Strategy.safeRelayState('/a/b?c=d'), '/a/b?c=d');
    });

    test('drops anything else', () {
      for (final value in [
        null,
        42,
        '',
        'dashboard',
        '//evil.test',
        'https://evil.test',
        '/\\evil.test',
        '/a\nb',
        '/${'a' * 80}',
      ]) {
        expect(Saml2Strategy.safeRelayState(value), isNull, reason: '$value');
      }
    });
  });
}
