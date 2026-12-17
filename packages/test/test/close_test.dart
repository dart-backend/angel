import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_test/angel3_test.dart';
import 'package:angel3_websocket/server.dart';
import 'package:test/test.dart';

/// A service that counts how often it was closed.
class _CountedService extends Service {
  var closes = 0;

  @override
  void close() => closes++;
}

void main() {
  late Angel app;
  late List<String> events;
  late _CountedService service;

  setUp(() async {
    events = [];
    service = _CountedService();
    app = Angel()
      ..use('/things', service)
      ..shutdownHooks.add((_) => events.add('shutdown'));
    var ws = AngelWebSocket(app);
    await app.configure(ws.configureServer);
    app.all('/ws', ws.handleRequest);
  });

  test('close runs the shutdown hooks once and closes the app', () async {
    var client = await connectTo(app);
    await client.close();
    expect(events, ['shutdown']);
    expect(service.closes, 1);
  });

  test('close, once a WebSocket was opened, runs the shutdown hooks once, '
      'closes the app, and frees the port of its server', () async {
    var client = await connectTo(app);
    var socket = await client.websocket();
    var port = Uri.parse(socket.baseUrl.toString()).port;
    await socket.close();

    await client.close();
    expect(events, ['shutdown']);
    expect(service.closes, 1);
    await expectLater(
      Socket.connect('127.0.0.1', port),
      throwsA(isA<SocketException>()),
    );
  });

  test(
    'websocket calls made at once share one server, which close frees',
    () async {
      var client = await connectTo(app);
      var sockets = await Future.wait([client.websocket(), client.websocket()]);
      var ports = {
        for (var socket in sockets) Uri.parse(socket.baseUrl.toString()).port,
      };
      expect(ports, hasLength(1));
      for (var socket in sockets) {
        await socket.close();
      }

      await client.close();
      expect(events, ['shutdown']);
      await expectLater(
        Socket.connect('127.0.0.1', ports.single),
        throwsA(isA<SocketException>()),
      );
    },
  );

  test('close stops the start of connectTo, not that of a driver started '
      'after it, which then closes the app', () async {
    var client = await connectTo(app);
    var driver = AngelHttp(app);
    await driver.startServer();

    await client.close();
    // The driver still serves the app.
    expect(events, isEmpty);
    expect(service.closes, 0);

    await driver.close();
    expect(events, ['shutdown']);
    expect(service.closes, 1);
  });

  test('close of a client made without connectTo stops the latest start of '
      'its server', () async {
    await app.runStartupHooks();
    var client = TestClient(app);
    await client.close();
    expect(events, ['shutdown']);
    expect(service.closes, 1);
  });
}
