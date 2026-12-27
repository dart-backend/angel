import 'dart:async';
import 'dart:convert';

import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_client/base_angel_client.dart';
import 'package:angel3_client/io.dart' as c;
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

class _Client extends BaseAngelClient {
  _Client(super.client, super.baseUrl);

  @override
  void signedIn(c.AngelAuthResult result) => authToken = result.token;

  @override
  Stream<String> authenticateViaPopup(
    String url, {
    String eventName = 'token',
  }) => throw UnsupportedError('popup');
}

void main() {
  group('a relative URL', () {
    late List<String> sent;

    _Client connect(String baseUrl) => _Client(
      MockClient((rq) async {
        sent.add('${rq.method} ${rq.url}');
        return http.Response('{"data":{},"token":"<jwt>"}', 200);
      }),
      baseUrl,
    );

    setUp(() => sent = []);

    for (var (url, expected) in [
      ('foo', 'http://h:3000/api/foo'),
      ('foo?x=1', 'http://h:3000/api/foo?x=1'),
      ('/foo', 'http://h:3000/foo'),
      ('http://other/foo', 'http://other/foo'),
    ]) {
      test('is of the host of the base URL: $url', () async {
        var client = connect('http://h:3000/api');
        var uri = Uri.parse(url);
        await client.get(uri);
        await client.head(uri);
        await client.post(uri);
        await client.put(uri);
        await client.patch(uri);
        await client.delete(uri);
        expect(sent, [
          for (var method in ['GET', 'HEAD', 'POST', 'PUT', 'PATCH', 'DELETE'])
            '$method $expected',
        ]);
      });
    }

    test('keeps the query of the base URL', () async {
      var client = connect('http://h/api?key=x');
      await client.get(Uri.parse('foo'));
      await client.get(Uri.parse('foo?a=1'));
      await client.authenticate(type: 'local', credentials: {});
      expect(sent, [
        'GET http://h/api/foo?key=x',
        'GET http://h/api/foo?key=x&a=1',
        'POST http://h/auth/local?key=x',
      ]);
    });

    test('of the sign-in is under the path, without a slash', () async {
      var client = connect('http://h/api');
      await client.authenticate(type: 'local', authEndpoint: 'auth');
      expect(sent, ['POST http://h/api/auth/local']);
    });
  });

  test('the requests of a client of WebSockets are over HTTP', () async {
    for (var (baseUrl, server) in [
      ('ws://h:3000/ws', 'http://h:3000'),
      ('wss://h/ws', 'https://h'),
    ]) {
      var sent = <String>[];
      var client = _Client(
        MockClient((rq) async {
          sent.add('${rq.url}');
          return http.Response('{"data":{},"token":"<jwt>"}', 200);
        }),
        baseUrl,
      );
      await client.get(Uri.parse('/api/todos'));
      await client.get(Uri.parse('todos'));
      await client.authenticate(type: 'local', credentials: {});
      expect(sent, [
        '$server/api/todos',
        '$server/ws/todos',
        '$server/auth/local',
      ]);
    }
  });

  group('of sign-ins that overlap', () {
    late Map<String, Completer<http.Response>> answers;
    late _Client client;
    late List<String?> events;

    setUp(() {
      answers = {'a': Completer(), 'b': Completer()};
      client = _Client(
        MockClient((rq) => answers[rq.url.pathSegments.last]!.future),
        'http://h',
      );
      events = [];
      client.onAuthenticated.listen((r) => events.add(r.token));
    });

    void answer(String user) => answers[user]!.complete(
      http.Response('{"data":{},"token":"$user"}', 200),
    );

    test('the last one counts, also if it is answered first', () async {
      var a = client.authenticate(type: 'a', credentials: {});
      var b = client.authenticate(type: 'b', credentials: {});
      answer('b');
      await b;
      answer('a');
      expect((await a).token, 'a');
      expect(client.authToken, 'b');
      await pumpEventQueue();
      expect(events, ['b']);
    });

    test('each counts, if they are answered in order', () async {
      var a = client.authenticate(type: 'a', credentials: {});
      var b = client.authenticate(type: 'b', credentials: {});
      answer('a');
      await a;
      expect(client.authToken, 'a');
      answer('b');
      await b;
      expect(client.authToken, 'b');
    });

    test('an earlier one counts, if the last one fails', () async {
      var a = client.authenticate(type: 'a', credentials: {});
      var b = client.authenticate(type: 'b', credentials: {});
      answers['b']!.complete(http.Response('{}', 401));
      await expectLater(b, throwsA(isA<c.AngelHttpException>()));
      answer('a');
      await a;
      expect(client.authToken, 'a');
    });
  });

  group('the token is sent', () {
    for (var (baseUrl, url, isSent) in [
      ('http://h/api', 'foo', true),
      ('http://h/api', '/foo', true),
      ('http://h', 'http://h:80/foo', true),
      ('http://h', 'HTTP://H/foo', true),
      ('ws://h/ws', 'http://h/foo', true),
      ('wss://h/ws', 'https://h/foo', true),
      ('http://h', 'http://other/foo', false),
      ('http://h', 'http://sub.h/foo', false),
      ('http://h', 'http://h:81/foo', false),
      ('https://h', 'http://h/foo', false),
      ('wss://h/ws', 'http://h/foo', false),
    ]) {
      test('${isSent ? '' : 'not '}by $baseUrl to $url', () async {
        String? sent;
        var client = _Client(
          MockClient((rq) async {
            sent = rq.headers['authorization'];
            return http.Response('', 200);
          }),
          baseUrl,
        )..authToken = '<jwt>';
        await client.get(Uri.parse(url));
        expect(sent, isSent ? 'Bearer <jwt>' : isNull);
        await client.get(
          Uri.parse(url),
          headers: {'Authorization': 'Bearer own'},
        );
        expect(sent, 'Bearer own');
      });
    }
  });

  group('signing in', () {
    late AngelHttp driver;
    late c.Rest client;
    late List<String> logged;

    setUp(() async {
      var app = Angel(logger: Logger.detached('auth'));
      var auth = AngelAuth<Map<String, dynamic>>(
        serializer: (user) => user['id'] as String,
        deserializer: (id) => {'id': id},
      );
      auth.strategies['local'] = LocalAuthStrategy(
        (username, password) => {'id': username},
      );
      await app.configure(auth.configureServer);
      app.post(
        '/auth/local',
        auth.authenticate('local', AngelAuthOptions(canRespondWithJson: true)),
      );
      app
          .chain([requireAuthentication<Map<String, dynamic>>()])
          .get(
            '/me',
            (req, res) => req.container!.make<Map<String, dynamic>>(),
          );
      driver = AngelHttp(app);
      await driver.startServer('127.0.0.1', 0);
      addTearDown(driver.close);
      client = c.Rest('${driver.uri}');
      addTearDown(client.close);
      logged = [];
      var sub = Logger.root.onRecord.listen((r) => logged.add(r.message));
      addTearDown(sub.cancel);
    });

    Future<c.AngelAuthResult> signIn(String user) => client.authenticate(
      type: 'local',
      credentials: {'username': user, 'password': 'x'},
    );

    Future<Object?> me() async =>
        (json.decode((await client.get(Uri.parse('/me'))).body) as Map)['id'];

    test('signs the later requests in', () async {
      expect((await client.get(Uri.parse('/me'))).statusCode, 401);
      var result = await signIn('a');
      expect(client.authToken, result.token);
      expect(await me(), 'a');
      await client.logout();
      expect((await client.get(Uri.parse('/me'))).statusCode, 401);
    });

    test('has the token once onAuthenticated tells it', () async {
      var token = client.onAuthenticated.first.then((_) => client.authToken);
      var result = await signIn('a');
      expect(await token, result.token);
    });

    test('is as the new user, not that of an earlier token', () async {
      var first = await signIn('a');
      expect((await signIn('b')).data, {'id': 'b'});
      expect(await me(), 'b');
      expect((await client.reviveJwt(first.token!)).data, {'id': 'a'});
      expect(await me(), 'a');
    });

    test('keeps the token if it fails', () async {
      var token = (await signIn('a')).token;
      await expectLater(
        client.reviveJwt('invalid'),
        throwsA(isA<c.AngelHttpException>()),
      );
      expect(client.authToken, token);
    });

    test('without credentials revives the authToken', () async {
      client.authToken = (await signIn('a')).token;
      expect((await client.authenticate()).data, {'id': 'a'});
    });

    test('is not done after a logout or close that it overlaps', () async {
      for (var end in [client.logout, client.close]) {
        var events = <Object?>[];
        client.onAuthenticated.listen(events.add);
        var signedIn = signIn('a');
        await end();
        try {
          await signedIn;
        } on http.ClientException {
          // Of the client that was closed.
        }
        await pumpEventQueue();
        expect(client.authToken, isNull);
        expect(events, isEmpty);
      }
    });

    test('is done again after a logout', () async {
      await signIn('a');
      await client.logout();
      await signIn('b');
      expect(await me(), 'b');
    });

    test('does not log the token', () async {
      var token = (await signIn('a')).token!;
      expect(logged.where((message) => message.contains(token)), isEmpty);
    });
  });
}
