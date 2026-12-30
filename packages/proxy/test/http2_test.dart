import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart' hide Header;
import 'package:angel3_framework/http2.dart';
import 'package:angel3_proxy/angel3_proxy.dart';
import 'package:http2/transport.dart';
import 'package:test/test.dart';

void main() {
  late AngelHttp2 server;
  late HttpServer upstream;
  late Completer<void> upstreamLeft;

  setUp(() async {
    upstreamLeft = Completer<void>();
    upstream = await HttpServer.bind('127.0.0.1', 0);
    upstream.listen((rq) async {
      var body = await utf8.decoder.bind(rq).join();
      if (rq.uri.path == '/endless') {
        rq.response.bufferOutput = false;
        try {
          while (rq.connectionInfo != null) {
            rq.response.write('x');
            await rq.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        } catch (_) {}
        upstreamLeft.complete();
        return;
      } else if (rq.uri.path == '/none') {
        rq.response.statusCode = 204;
      } else {
        rq.response.headers
          ..add('set-cookie', 'q="a b"; Path=/')
          ..add('set-cookie', 'a=1; Secure; SameSite=None; Partitioned');
        rq.response.write(
          '${rq.method} ${rq.uri} ${rq.headers['cookie']} '
          '${rq.headers['transfer-encoding']} '
          '${rq.headers['x-forwarded-proto']} $body',
        );
      }
      await rq.response.close();
    });

    var app = Angel();
    var proxy = Proxy('http://127.0.0.1:${upstream.port}');
    app.fallback((req, res) async {
      if (req.path.startsWith('parsed')) await req.parseBody();
      return true;
    });
    app.fallback(proxy.handleRequest);
    // The certificate that the framework's own tests use.
    var context = SecurityContext()
      ..useCertificateChain('../framework/dev.pem')
      ..usePrivateKey('../framework/dev.key', password: 'dartdart')
      ..setAlpnProtocols(['h2'], true);
    server = AngelHttp2(app, context);
    await server.startServer('127.0.0.1', 0);
    addTearDown(() async {
      proxy.close();
      await server.close();
      await upstream.close(force: true);
    });
  });

  Future<(String status, List<String> cookies, String body)> send(
    String method,
    String path, {
    Map<String, String> headers = const {},
    String body = '',
  }) async {
    var socket = await SecureSocket.connect(
      '127.0.0.1',
      server.uri.port,
      onBadCertificate: (_) => true,
      supportedProtocols: ['h2'],
    );
    var connection = ClientTransportConnection.viaSocket(socket);
    try {
      var stream = connection.makeRequest([
        Header.ascii(':method', method),
        Header.ascii(':path', path),
        Header.ascii(':scheme', 'https'),
        Header.ascii(':authority', 'app.example'),
        for (var MapEntry(:key, :value) in headers.entries)
          Header.ascii(key, value),
      ], endStream: body.isEmpty);
      if (body.isNotEmpty) stream.sendData(utf8.encode(body), endStream: true);

      var status = '';
      var cookies = <String>[];
      var bytes = <int>[];
      await for (var message in stream.incomingMessages) {
        if (message is DataStreamMessage) {
          bytes.addAll(message.bytes);
        } else if (message is HeadersStreamMessage) {
          for (var header in message.headers) {
            var value = ascii.decode(header.value);
            switch (ascii.decode(header.name)) {
              case ':status':
                status = value;
              case 'set-cookie':
                cookies.add(value);
            }
          }
        }
      }
      return (status, cookies, utf8.decode(bytes));
    } finally {
      await connection.terminate();
    }
  }

  test('forwards a request with its cookies and body', () async {
    var (status, _, body) = await send(
      'POST',
      '/a/?q=1',
      headers: {'cookie': 'x=1; y=a b; z={"k":1,"l":2}'},
      body: 'hello',
    );
    expect(status, '200');
    expect(
      body,
      'POST /a/?q=1 [x=1; y=a b; z={"k":1,"l":2}] [chunked] [https] hello',
    );
  });

  for (var method in ['GET', 'DELETE', 'OPTIONS', 'POST']) {
    test('forwards a $method without a body as such', () async {
      for (var path in ['/plain', '/parsed']) {
        var (status, _, body) = await send(method, path);
        expect(status, '200', reason: path);
        expect(body, '$method $path null null [https] ');
      }
    });
  }

  test('sends the cookies of the upstream as they are', () async {
    var (_, cookies, _) = await send('GET', '/');
    expect(cookies, [
      'q="a b"; Path=/',
      'a=1; Secure; SameSite=None; Partitioned',
    ]);
  });

  test('lets go of the upstream once the client has left', () async {
    var socket = await SecureSocket.connect(
      '127.0.0.1',
      server.uri.port,
      onBadCertificate: (_) => true,
      supportedProtocols: ['h2'],
    );
    var stream = ClientTransportConnection.viaSocket(socket).makeRequest([
      Header.ascii(':method', 'GET'),
      Header.ascii(':path', '/endless'),
      Header.ascii(':scheme', 'https'),
      Header.ascii(':authority', 'app.example'),
    ], endStream: true);
    await stream.incomingMessages.first;
    stream.terminate();
    await upstreamLeft.future.timeout(const Duration(seconds: 5));
    socket.destroy();
  });

  test('sends a 204', () async {
    var (status, _, body) = await send('GET', '/none');
    expect(status, '204');
    expect(body, isEmpty);
  });
}
