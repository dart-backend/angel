import 'dart:async';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart' hide Header;
import 'package:angel3_framework/http.dart';
import 'package:angel3_framework/http2.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:http2/transport.dart';
import 'package:test/test.dart';

/// A request whose connection closed before its context was made.
class _ClosedRequest implements HttpRequest {
  @override
  String get method => 'GET';

  @override
  final HttpHeaders headers = MockHttpHeaders();

  @override
  HttpConnectionInfo? get connectionInfo => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  test('is that of the client once it has disconnected', () async {
    var arrived = Completer<void>(), left = Completer<void>();
    var address = Completer<(HttpConnectionInfo?, String)>();
    var app = Angel();
    app.get('/', (req, res) async {
      arrived.complete();
      await left.future;
      var raw = (req as HttpRequestContext).rawRequest!;
      // dart:io notices once it cannot send.
      raw.response.bufferOutput = false;
      for (var i = 0; i < 100 && raw.connectionInfo != null; i++) {
        raw.response.write('x');
        await raw.response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      address.complete((raw.connectionInfo, req.ip));
    });
    var http = AngelHttp(app);
    await http.startServer('127.0.0.1', 0);
    addTearDown(http.close);

    var socket = await Socket.connect(
      '127.0.0.1',
      http.uri.port,
      sourceAddress: '127.0.0.3',
    );
    socket.write('GET / HTTP/1.1\r\nHost: x\r\n\r\n');
    await arrived.future;
    socket.destroy();
    left.complete();
    var (info, ip) = await address.future;
    expect(info, isNull);
    expect(ip, '127.0.0.3');
  }, testOn: 'linux');

  test('is that of a disconnected client over HTTP/2', () async {
    var arrived = Completer<void>();
    var address = Completer<String>();
    var app = Angel();
    app.get('/', (req, res) async {
      arrived.complete();
      try {
        // For the server to notice.
        await Future<void>.delayed(const Duration(milliseconds: 500));
        address.complete(req.ip);
      } catch (e, st) {
        address.completeError(e, st);
      }
    });
    var context = SecurityContext()
      ..useCertificateChain('dev.pem')
      ..usePrivateKey('dev.key', password: 'dartdart')
      ..setAlpnProtocols(['h2'], true);
    var http = AngelHttp2(app, context);
    await http.startServer('127.0.0.1', 0);
    addTearDown(http.close);

    var socket = await SecureSocket.connect(
      '127.0.0.1',
      http.uri.port,
      onBadCertificate: (_) => true,
      supportedProtocols: ['h2'],
    );
    ClientTransportConnection.viaSocket(socket)
        .makeRequest([
          Header.ascii(':method', 'GET'),
          Header.ascii(':path', '/'),
          Header.ascii(':scheme', 'https'),
          Header.ascii(':authority', 'x'),
        ], endStream: true)
        .incomingMessages
        .listen(null, onError: (_) {});
    await arrived.future;
    socket.destroy();
    expect(await address.future, '127.0.0.1');
  });

  test('is not a local one if it is not known', () async {
    var app = Angel();
    addTearDown(app.close);
    var req = await HttpRequestContext.from(_ClosedRequest(), app, '/');
    expect(req.ip, '0.0.0.0');
  });
}
