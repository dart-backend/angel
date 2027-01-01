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
    bool recoverFrom404 = true,
    HttpClient? webSocketClient,
  }) async {
    closed = Completer<void>();
    var app = Angel();
    var proxy = Proxy(
      baseUrl,
      recoverFromDead: recoverFromDead,
      timeout: timeout,
      recoverFrom404: recoverFrom404,
      webSocketClient: webSocketClient,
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

  group('a remote that refuses', () {
    /// The status of a WebSocket request, which the remote answers with
    /// [status].
    Future<int> statusFor(
      int status, {
      bool recoverFromDead = true,
      bool recoverFrom404 = true,
    }) async {
      var server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => server.close(force: true));
      server.listen((rq) {
        rq.response.statusCode = status;
        rq.response.close();
      });
      await startProxy(
        Uri.parse('http://127.0.0.1:${server.port}'),
        recoverFromDead: recoverFromDead,
        recoverFrom404: recoverFrom404,
      );
      try {
        await WebSocket.connect('${wsUri()}');
        fail('It connected.');
      } on WebSocketException catch (e) {
        return e.httpStatusCode!;
      }
    }

    test('gives its status', () async {
      expect(await statusFor(401), 401);
    });
    test('gives its status without recoverFromDead', () async {
      expect(await statusFor(403, recoverFromDead: false), 403);
    });
    test('runs the next handlers for a 404', () async {
      expect(await statusFor(404), 200);
    });
    test('gives a 404 without recoverFrom404', () async {
      expect(await statusFor(404, recoverFrom404: false), 404);
    });
    test('runs the next handlers for a page', () async {
      expect(await statusFor(200), 200);
    });
  });

  test('connects with the webSocketClient', () async {
    var context = SecurityContext()
      ..useCertificateChain('../framework/dev.pem')
      ..usePrivateKey('../framework/dev.key', password: 'dartdart');
    var server = await HttpServer.bindSecure('127.0.0.1', 0, context);
    addTearDown(() => server.close(force: true));
    late List<String>? userAgent;
    server.listen((rq) async {
      userAgent = rq.headers['user-agent'];
      var socket = await WebSocketTransformer.upgrade(rq);
      socket.add('secure');
      await socket.close();
    });
    await startProxy(
      Uri.parse('https://127.0.0.1:${server.port}'),
      webSocketClient: HttpClient()
        ..userAgent = 'mine'
        ..badCertificateCallback = (_, _, _) => true,
    );
    var socket = await WebSocket.connect('${wsUri()}');
    expect(await socket.first, 'secure');
    expect(userAgent, ['mine']);
  });

  test('sends the user of baseUrl, unless the client sends one', () async {
    var server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    server.listen((rq) async {
      var socket = await WebSocketTransformer.upgrade(rq);
      socket.add('${rq.headers['authorization']}');
      await socket.close();
    });
    await startProxy(Uri.parse('http://u:p%40ss@127.0.0.1:${server.port}'));
    var socket = await WebSocket.connect('${wsUri()}');
    expect(await socket.first, '[Basic dTpwQHNz]');
    socket = await WebSocket.connect(
      '${wsUri()}',
      headers: {'authorization': 'Bearer x'},
    );
    expect(await socket.first, '[Bearer x]');
  });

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
