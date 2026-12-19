import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart' hide Header;
import 'package:angel3_framework/http2.dart';
import 'package:http2/transport.dart';
import 'package:test/test.dart';

SecurityContext _context() => SecurityContext()
  ..useCertificateChain('dev.pem')
  ..usePrivateKey('dev.key', password: 'dartdart')
  ..setAlpnProtocols(['h2', 'http/1.1'], true);

/// The body of an HTTP/2 GET of `/`.
Future<String> _get2(int port) async {
  var socket = await SecureSocket.connect(
    '127.0.0.1',
    port,
    onBadCertificate: (_) => true,
    supportedProtocols: ['h2'],
  );
  var connection = ClientTransportConnection.viaSocket(socket);
  try {
    var stream = connection.makeRequest([
      Header.ascii(':authority', 'localhost'),
      Header.ascii(':method', 'GET'),
      Header.ascii(':path', '/'),
      Header.ascii(':scheme', 'https'),
    ], endStream: true);
    return utf8.decode([
      await for (var message in stream.incomingMessages)
        if (message is DataStreamMessage) ...message.bytes,
    ]);
  } finally {
    await connection.terminate();
  }
}

/// The body of an HTTP/1 GET of `/`.
Future<String> _get1(int port) async {
  var client = HttpClient()..badCertificateCallback = (_, _, _) => true;
  try {
    var rq = await client.getUrl(Uri.parse('https://127.0.0.1:$port/'));
    return await (await rq.close()).transform(utf8.decoder).join();
  } finally {
    client.close(force: true);
  }
}

Future<int> _freePort() async {
  var probe = await ServerSocket.bind('127.0.0.1', 0);
  var port = probe.port;
  await probe.close();
  return port;
}

void main() {
  const limit = Duration(seconds: 5);

  for (var allowHttp1 in [false, true]) {
    test('a start whose startup hook failed may be tried again, on the same '
        'port, ${allowHttp1 ? 'with' : 'without'} allowHttp1', () async {
      var failures = 2;
      var app = Angel()
        ..startupHooks.add((_) {
          if (failures-- > 0) throw StateError('db down');
        })
        ..get('/', (req, res) => res.write('hello'));
      var http2 = AngelHttp2(app, _context(), allowHttp1: allowHttp1);
      addTearDown(http2.close);
      var port = await _freePort();

      for (var i = 0; i < 2; i++) {
        await expectLater(
          http2.startServer('127.0.0.1', port),
          throwsA(
            isA<StateError>().having((e) => e.message, 'message', 'db down'),
          ),
        );
      }
      await http2.startServer('127.0.0.1', port);
      expect(await _get2(port).timeout(limit), 'hello');
      if (allowHttp1) expect(await _get1(port).timeout(limit), 'hello');
    });
  }

  test('onHttp1, listened to once, has the requests of a start tried again, '
      'and ends once the driver is closed', () async {
    var fails = true;
    var app = Angel()
      ..startupHooks.add((_) {
        if (fails) throw StateError('db down');
      });
    var http2 = AngelHttp2(app, _context());
    var ended = false;
    http2.onHttp1.listen((request) {
      request.response.write('listener');
      request.response.close();
    }, onDone: () => ended = true);

    await expectLater(http2.startServer(), throwsStateError);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(ended, isFalse);

    fails = false;
    var port = (await http2.startServer()).port;
    expect(await _get1(port).timeout(limit), 'listener');

    await http2.close().timeout(limit);
    await Future<void>.delayed(Duration.zero);
    expect(ended, isTrue);
  });

  test('onHttp1 ends once a driver closed while it starts is, past '
      'closeTimeout', () async {
    var release = Completer<void>();
    var app = Angel()..startupHooks.add((_) => release.future);
    var http2 = AngelHttp2(app, _context())
      ..closeTimeout = const Duration(milliseconds: 20);
    var ended = http2.onHttp1.drain<void>();
    var failed = expectLater(http2.startServer(), throwsStateError);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await http2.close().timeout(limit);
    await ended.timeout(limit);
    release.complete();
    await failed;
  });

  test('onHttp1 ends once the driver is drained', () async {
    var http2 = AngelHttp2(Angel(), _context());
    addTearDown(http2.close);
    var ended = http2.onHttp1.drain<void>();
    await http2.startServer();
    await http2.drain().timeout(limit);
    await ended.timeout(limit);
  });

  test('onHttp1 does not end with a second close, while the first waits for '
      'a request', () async {
    var started = Completer<void>(), release = Completer<void>();
    var app = Angel()
      ..get('/', (req, res) async {
        started.complete();
        await release.future;
        res.write('slow');
      });
    var http2 = AngelHttp2(app, _context());
    var ended = false;
    http2.onHttp1.listen((_) {}, onDone: () => ended = true);
    var port = (await http2.startServer()).port;
    var body = _get2(port);
    await started.future.timeout(limit);

    var first = http2.close();
    await http2.close();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(ended, isFalse);

    release.complete();
    expect(await body.timeout(limit), 'slow');
    await first.timeout(limit);
    await Future<void>.delayed(Duration.zero);
    expect(ended, isTrue);
  });

  test('close completes, of onHttp1 not listened to', () async {
    var http2 = AngelHttp2(Angel(), _context());
    await http2.startServer();
    await http2.close().timeout(limit);
  });

  test('an HTTP/1 request once the listener of onHttp1 has cancelled has its '
      'connection closed', () async {
    var http2 = AngelHttp2(Angel(), _context());
    addTearDown(http2.close);
    late StreamSubscription<HttpRequest> sub;
    sub = http2.onHttp1.listen((request) async {
      await sub.cancel();
      request.response.write('first');
      await request.response.close();
    });
    var port = (await http2.startServer()).port;
    var client = HttpClient()
      ..badCertificateCallback = ((_, _, _) => true)
      ..maxConnectionsPerHost = 1;
    addTearDown(() => client.close(force: true));
    Future<String> get() async {
      var rq = await client.getUrl(Uri.parse('https://127.0.0.1:$port/'));
      return await (await rq.close()).transform(utf8.decoder).join();
    }

    expect(await get().timeout(limit), 'first');
    await expectLater(get().timeout(limit), throwsA(isA<IOException>()));
  });

  test('a server that cannot be set up is closed', () async {
    var port = 0;
    var http2 = AngelHttp2.custom(Angel(), _context(), (
      address,
      _,
      context,
    ) async {
      var server = await SecureServerSocket.bind(address, 0, context);
      port = server.port;
      return server..listen((_) {});
    });
    await expectLater(http2.startServer(), throwsStateError);
    var again = await ServerSocket.bind('127.0.0.1', port);
    await again.close();
    await http2.close().timeout(limit);
  });
}
