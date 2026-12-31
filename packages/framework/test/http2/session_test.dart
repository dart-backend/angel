import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart' hide Header;
import 'package:angel3_framework/http2.dart';
import 'package:http/http.dart' as http;
import 'package:http2/transport.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

import 'http2_client.dart';

/// Sessions, method overrides and pushes over HTTP/2.
void main() {
  late Angel app;
  late Uri root;
  final client = Http2Client();

  Future<void> start({Duration timeout = const Duration(minutes: 20)}) async {
    var driver = AngelHttp2(
      app,
      SecurityContext()
        ..useCertificateChain('dev.pem')
        ..usePrivateKey('dev.key', password: 'dartdart')
        ..setAlpnProtocols(['h2'], true),
      sessionTimeout: timeout,
    );
    var server = await driver.startServer();
    root = Uri.parse('https://127.0.0.1:${server.port}');
    addTearDown(driver.close);
  }

  setUp(() {
    hierarchicalLoggingEnabled = true;
    app = Angel(logger: Logger.detached('session'));
  });

  String? cookieOf(http.Response response) =>
      response.headers['set-cookie']?.split(';').first;

  group('a session', () {
    setUp(() {
      app
        ..get('/login', (req, res) {
          req.session!['user'] = 'ann';
          return {'new': req.session!.isNew};
        })
        ..get(
          '/me',
          (req, res) => {
            'user': req.session!['user'],
            'new': req.session!.isNew,
          },
        )
        ..get('/logout', (req, res) {
          req.session!.destroy();
          return 'bye';
        })
        ..get('/switch', (req, res) {
          req.session!.destroy();
          req.session!['user'] = 'bob';
          return req.session!['user'];
        });
    });

    Future<Object?> me(String cookie) async => json.decode(
      (await client.get(
        root.replace(path: '/me'),
        headers: {'cookie': cookie},
      )).body,
    );

    test('is gone once it is destroyed', () async {
      await start();
      var login = await client.get(root.replace(path: '/login'));
      expect(json.decode(login.body), {'new': true});
      var cookie = cookieOf(login)!;
      expect(await me(cookie), {'user': 'ann', 'new': false});

      var logout = await client.get(
        root.replace(path: '/logout'),
        headers: {'cookie': cookie},
      );
      expect(cookieOf(logout), isNull);
      expect(await me(cookie), {'user': null, 'new': true});
    });

    test('read once another is destroyed is a new one', () async {
      await start();
      var cookie = cookieOf(await client.get(root.replace(path: '/login')))!;
      var response = await client.get(
        root.replace(path: '/switch'),
        headers: {'cookie': cookie},
      );
      var next = cookieOf(response)!;
      expect(next, isNot(cookie));
      expect(await me(next), {'user': 'bob', 'new': false});
      expect(await me(cookie), {'user': null, 'new': true});
    });

    test('that times out calls its onTimeout, once', () async {
      var timeouts = 0;
      app
        ..get('/watch', (req, res) {
          req.session!.onTimeout = () {
            timeouts++;
            throw StateError('of the callback');
          };
          return 'ok';
        })
        ..get('/none', (req, res) => 'ok');
      await start(timeout: const Duration(milliseconds: 100));
      await client.get(root.replace(path: '/watch'));
      expect(timeouts, 0);
      for (var i = 0; i < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        var response = await client.get(root.replace(path: '/none'));
        expect(response.statusCode, 200);
      }
      expect(timeouts, 1);
    });
  });

  group('X-HTTP-Method-Override', () {
    setUp(() {
      app
        ..post('/', (req, res) => 'post')
        ..delete('/', (req, res) => '${req.method} of ${req.originalMethod}');
    });

    Future<http.Response> post() =>
        client.post(root, headers: {'x-http-method-override': 'delete'});

    test('changes the method', () async {
      await start();
      expect(json.decode((await post()).body), 'DELETE of POST');
    });

    test('is ignored without allowMethodOverrides', () async {
      app.allowMethodOverrides = false;
      await start();
      expect(json.decode((await post()).body), 'post');
    });
  });

  test('a push has its path and query', () async {
    var targets = <String>[];
    app.get('/', (req, res) async {
      for (var path in ['/app.js?v=1&w=a b', 'plain.js']) {
        var push = (res as Http2ResponseContext).push(path)..write('js');
        targets.add('${push.targetUri!.path}?${push.targetUri!.query}');
        await push.close();
      }
      res.write('ok');
    });
    await start();
    var socket = await SecureSocket.connect(
      root.host,
      root.port,
      onBadCertificate: (_) => true,
      supportedProtocols: ['h2'],
    );
    addTearDown(socket.destroy);
    var stream =
        ClientTransportConnection.viaSocket(
          socket,
          settings: const ClientSettings(allowServerPushes: true),
        ).makeRequest([
          Header.ascii(':method', 'GET'),
          Header.ascii(':path', '/?q=1'),
          Header.ascii(':scheme', 'https'),
          Header.ascii(':authority', 'localhost'),
        ], endStream: true);
    var pushed = stream.peerPushes
        .map(
          (push) => [
            for (var header in push.requestHeaders)
              if (ascii.decode(header.name) == ':path')
                ascii.decode(header.value),
          ].single,
        )
        .take(2)
        .toList();
    await stream.incomingMessages.drain<void>();
    expect(await pushed, ['/app.js?v=1&w=a%20b', '/plain.js']);
    expect(targets, ['/app.js?v=1&w=a%20b', '/plain.js?']);
  });
}
