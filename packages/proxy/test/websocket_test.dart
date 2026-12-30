import 'dart:async';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_proxy/angel3_proxy.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer remote;
  late AngelHttp http;
  late Completer<void> closed;

  // Starts an app that proxies /ws to [baseUrl], and completes [closed] once
  // the request's shutdown hooks run.
  Future<void> startProxy(
    Uri baseUrl, {
    bool recoverFromDead = true,
    Duration? timeout,
  }) async {
    closed = Completer<void>();
    var app = Angel();
    var proxy = Proxy(
      baseUrl,
      recoverFromDead: recoverFromDead,
      timeout: timeout,
    );
    addTearDown(proxy.close);
    app.fallback((req, res) {
      req.shutdownHooks.add(() {
        if (!closed.isCompleted) closed.complete();
      });
      return true;
    });
    app.get('/ws', proxy.handleRequest);
    app.fallback((req, res) => res.write('fallback'));
    http = AngelHttp(app);
    await http.startServer('127.0.0.1', 0);
  }

  Uri wsUri() => http.uri.replace(scheme: 'ws', path: '/ws');

  setUp(() async {
    // An echo server, which closes the socket on `bye`.
    remote = await HttpServer.bind('127.0.0.1', 0);
    remote.listen((rq) async {
      var socket = await WebSocketTransformer.upgrade(rq);
      socket.listen(
        (message) => message == 'bye' ? socket.close() : socket.add(message),
        onDone: socket.close,
      );
    });
  });

  tearDown(() async {
    await http.close();
    await remote.close(force: true);
  });

  test('closes the request once the proxied socket closes', () async {
    await startProxy(Uri.parse('http://127.0.0.1:${remote.port}'));
    var socket = await WebSocket.connect(wsUri().toString());
    var messages = StreamIterator(socket);

    socket.add('hello');
    expect(await messages.moveNext(), isTrue);
    expect(messages.current, 'hello');
    expect(closed.isCompleted, isFalse);

    await socket.close();
    await closed.future.timeout(const Duration(seconds: 5));
  });

  test('closes the request once the remote closes the socket', () async {
    await startProxy(Uri.parse('http://127.0.0.1:${remote.port}'));
    var socket = await WebSocket.connect(wsUri().toString());
    socket.add('bye');
    await socket.drain<void>().timeout(const Duration(seconds: 5));
    await closed.future.timeout(const Duration(seconds: 5));
  });

  group('forwards', () {
    late HttpServer server;
    late HttpRequest received;
    late WebSocket accepted;

    /// Starts a remote that accepts with [protocol], and a proxy of it.
    Future<void> start({String? protocol}) async {
      server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => server.close(force: true));
      server.listen((rq) async {
        received = rq;
        accepted = await WebSocketTransformer.upgrade(
          rq,
          protocolSelector: protocol == null ? null : (_) => protocol,
        );
        accepted.add('ready');
      });
      await startProxy(Uri.parse('http://127.0.0.1:${server.port}'));
    }

    test('the query, headers and protocols', () async {
      await start(protocol: 'p2');
      var socket = await WebSocket.connect(
        '${wsUri()}?token=1',
        protocols: ['p1', 'p2'],
        headers: {
          'cookie': 'session=a b',
          'authorization': 'Bearer x',
          'origin': 'http://app.example',
          'x-forwarded-for': '6.6.6.6',
        },
      );
      expect(await socket.first, 'ready');

      expect(received.uri.query, 'token=1');
      expect(received.headers['cookie'], ['session=a b']);
      expect(received.headers['authorization'], ['Bearer x']);
      expect(received.headers['origin'], ['http://app.example']);
      expect(received.headers['user-agent'], hasLength(1));
      expect(received.headers['x-forwarded-for'], ['6.6.6.6, 127.0.0.1']);
      expect(socket.protocol, 'p2');
    });

    test('no protocol if the remote chooses none', () async {
      await start();
      var socket = await WebSocket.connect('${wsUri()}', protocols: ['p1']);
      expect(await socket.first, 'ready');
      expect(socket.protocol, anyOf(isNull, isEmpty));
    });

    test('the close code and reason of the remote', () async {
      await start();
      var socket = await WebSocket.connect('${wsUri()}');
      var messages = StreamIterator(socket);
      await messages.moveNext();
      await accepted.close(4001, 'expired');
      expect(await messages.moveNext(), isFalse);
      expect(socket.closeCode, 4001);
      expect(socket.closeReason, 'expired');
    });

    test('the close code and reason of the client', () async {
      await start();
      var socket = await WebSocket.connect('${wsUri()}');
      var messages = StreamIterator(socket);
      await messages.moveNext();
      var done = accepted.drain<void>();
      await socket.close(4002, 'bye');
      await done.timeout(const Duration(seconds: 5));
      expect(accepted.closeCode, 4002);
      expect(accepted.closeReason, 'bye');
    });

    test('a close without a code', () async {
      await start();
      var socket = await WebSocket.connect('${wsUri()}');
      var messages = StreamIterator(socket);
      await messages.moveNext();
      await accepted.close();
      expect(
        await messages.moveNext().timeout(const Duration(seconds: 5)),
        isFalse,
      );
      expect(socket.closeCode, WebSocketStatus.noStatusReceived);
      await closed.future.timeout(const Duration(seconds: 5));
    });
  });

  for (var MapEntry(key: scheme, value: isSecure) in {
    'ws': false,
    'wss': true,
    'https': true,
  }.entries) {
    test('uses ${isSecure ? '' : 'no '}TLS for a $scheme baseUrl', () async {
      var firstByte = Completer<int>();
      var server = await ServerSocket.bind('127.0.0.1', 0);
      addTearDown(server.close);
      server.listen((socket) {
        socket.listen((bytes) {
          if (!firstByte.isCompleted) firstByte.complete(bytes.first);
          socket.destroy();
        }, onError: (_) {});
      });
      await startProxy(Uri.parse('$scheme://127.0.0.1:${server.port}'));
      await expectLater(
        WebSocket.connect('${wsUri()}'),
        throwsA(isA<WebSocketException>()),
      );
      // Of a TLS handshake, or of `GET`.
      expect(await firstByte.future, isSecure ? 0x16 : 0x47);
    });
  }

  test('closes a remote that connects after the timeout', () async {
    var closedLate = Completer<void>();
    var server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    server.listen((rq) async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
      var socket = await WebSocketTransformer.upgrade(rq);
      await socket.drain<void>();
      closedLate.complete();
    });
    await startProxy(
      Uri.parse('http://127.0.0.1:${server.port}'),
      timeout: const Duration(milliseconds: 100),
    );
    await expectLater(
      WebSocket.connect('${wsUri()}'),
      throwsA(isA<WebSocketException>()),
    );
    await closedLate.future.timeout(const Duration(seconds: 5));
  });

  group('a dead remote', () {
    late Uri dead;

    setUp(() async {
      var server = await ServerSocket.bind('127.0.0.1', 0);
      dead = Uri.parse('http://127.0.0.1:${server.port}');
      await server.close();
    });

    test('is a 502 without recoverFromDead', () async {
      await startProxy(dead, recoverFromDead: false);
      var client = HttpClient();
      addTearDown(() => client.close(force: true));
      var rq = await client.getUrl(http.uri.replace(path: '/ws'));
      rq.headers
        ..set('connection', 'Upgrade')
        ..set('upgrade', 'websocket')
        ..set('sec-websocket-version', '13')
        ..set('sec-websocket-key', 'dGhlIHNhbXBsZSBub25jZQ==');
      var rs = await rq.close();
      expect(rs.statusCode, 502);
      await rs.drain<void>();
      await closed.future.timeout(const Duration(seconds: 5));
    });

    test('runs the next handlers with recoverFromDead', () async {
      await startProxy(dead);
      var client = HttpClient();
      addTearDown(() => client.close(force: true));
      var rq = await client.getUrl(http.uri.replace(path: '/ws'));
      rq.headers
        ..set('connection', 'Upgrade')
        ..set('upgrade', 'websocket')
        ..set('sec-websocket-version', '13')
        ..set('sec-websocket-key', 'dGhlIHNhbXBsZSBub25jZQ==');
      var rs = await rq.close();
      expect(
        await rs.transform(const SystemEncoding().decoder).join(),
        'fallback',
      );
      await closed.future.timeout(const Duration(seconds: 5));
    });
  });
}
