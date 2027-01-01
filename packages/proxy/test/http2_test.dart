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
  // Of an error page that waits, until [answer].
  late Completer<void> failed, answer;

  setUp(() async {
    upstreamLeft = Completer<void>();
    failed = Completer<void>();
    answer = Completer<void>();
    upstream = await HttpServer.bind('127.0.0.1', 0);
    upstream.listen((rq) async {
      String body;
      try {
        body = await utf8.decoder.bind(rq).join();
      } on HttpException {
        // The proxy gave up on a body that was not of its length.
        return;
      }
      if (rq.uri.path == '/session') {
        rq.response.headers.add('set-cookie', 'DARTSESSID=upstream; Path=/api');
      } else if (rq.uri.path == '/endless') {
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
      } else if (rq.uri.path == '/cut') {
        // Closes the connection before the end of the body.
        var socket = await rq.response.detachSocket(writeHeaders: false);
        socket.write('HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\npart');
        await socket.flush();
        await socket.close();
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
      if (req.path == 'session') req.session!['user'] = 1;
      if (req.path == 'cut') res.useBuffer();
      return true;
    });
    var errorHandler = app.errorHandler;
    app.errorHandler = (e, req, res) async {
      if (req.path == 'cut') {
        failed.complete();
        await answer.future;
      }
      return errorHandler(e, req, res);
    };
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

  for (var (length, body) in [
    ('10', 'abc'),
    ('2', 'abc'),
    ('0', 'abc'),
    ('3', ''),
    ('-3', 'abc'),
  ]) {
    test('is a 400 for a length of $length of "$body"', () async {
      var (status, _, _) = await send(
        'POST',
        '/',
        headers: {'content-length': length},
        body: body,
      );
      expect(status, '400');
    });
  }

  test('forwards a request with its length', () async {
    var (_, _, body) = await send(
      'POST',
      '/',
      headers: {'content-length': '3'},
      body: 'abc',
    );
    expect(body, 'POST / null null [https] abc');
    (_, _, body) = await send('POST', '/', headers: {'content-length': '0'});
    expect(body, 'POST / null null [https] ');
  });

  test('is a 400 for a parsed body with a length of 0', () async {
    for (var (type, body) in [
      ('application/json', '{"a":1}'),
      ('application/json', '[]'),
      ('application/x-www-form-urlencoded', 'a=1'),
    ]) {
      var (status, _, _) = await send(
        'POST',
        '/parsed',
        headers: {'content-length': '0', 'content-type': type},
        body: body,
      );
      expect(status, '400', reason: body);
    }
    var (status, _, _) = await send(
      'POST',
      '/parsed',
      headers: {
        'content-length': '0',
        'content-type': 'application/x-www-form-urlencoded',
      },
    );
    expect(status, '200');
  });

  test('has the sessions of both servers', () async {
    var (_, cookies, _) = await send('GET', '/session');
    expect(cookies, hasLength(2));
    expect(cookies.first, 'DARTSESSID=upstream; Path=/api');
    expect(cookies.last, startsWith('DARTSESSID='));
  });

  test('is a 400 for an invalid header name', () async {
    var (status, _, _) = await send('GET', '/', headers: {'foo bar': '1'});
    expect(status, '400');
  });

  test('sends the cookies of the upstream as they are', () async {
    var (_, cookies, _) = await send('GET', '/');
    expect(cookies, [
      'q="a b"; Path=/',
      'a=1; Secure; SameSite=None; Partitioned',
    ]);
  });

  for (var isDropped in [false, true]) {
    test('lets go of the upstream once the client has left'
        '${isDropped ? ', without a word' : ''}', () async {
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
      if (isDropped) {
        socket.destroy();
      } else {
        stream.terminate();
      }
      await upstreamLeft.future.timeout(const Duration(seconds: 5));
      socket.destroy();
    });
  }

  test('keeps the connection if the client leaves a response that '
      'failed', () async {
    var socket = await SecureSocket.connect(
      '127.0.0.1',
      server.uri.port,
      onBadCertificate: (_) => true,
      supportedProtocols: ['h2'],
    );
    var connection = ClientTransportConnection.viaSocket(socket);
    ClientTransportStream get(String path) => connection.makeRequest([
      Header.ascii(':method', 'GET'),
      Header.ascii(':path', path),
      Header.ascii(':scheme', 'https'),
      Header.ascii(':authority', 'app.example'),
    ], endStream: true);

    var stream = get('/cut');
    stream.incomingMessages.listen(null, onError: (_) {});
    await failed.future.timeout(const Duration(seconds: 5));
    stream.terminate();
    var messages = await get('/next').incomingMessages
        .toList()
        .timeout(const Duration(seconds: 5));
    expect(messages.whereType<DataStreamMessage>(), isNotEmpty);
    answer.complete();
    await connection.terminate();
  });

  test('sends a 204', () async {
    var (status, _, body) = await send('GET', '/none');
    expect(status, '204');
    expect(body, isEmpty);
  });
}
