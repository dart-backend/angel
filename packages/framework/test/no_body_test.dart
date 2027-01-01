import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart' hide Header;
import 'package:angel3_framework/http.dart';
import 'package:angel3_framework/http2.dart';
import 'package:http2/transport.dart';
import 'package:test/test.dart';

/// A 204 and a 304 have no body, and tell no length: a cache may take that of
/// a 304 for the length of the file.
void main() {
  late Angel app;

  setUp(() {
    app = Angel()
      ..get('/plain/:status', (req, res) => _answer(req, res))
      ..get('/buffer/:status', (req, res) {
        res.useBuffer();
        return _answer(req, res);
      })
      ..get('/chunked/:status', (req, res) {
        res
          ..useBuffer()
          ..chunked = true;
        return _answer(req, res);
      })
      ..get('/length/:status', (req, res) {
        res.contentLength = 5;
        return _answer(req, res);
      })
      ..get('/buffer-length/:status', (req, res) {
        res
          ..useBuffer()
          ..contentLength = 5;
        return _answer(req, res);
      })
      ..get('/buffer-body/:status', (req, res) {
        res
          ..useBuffer()
          ..write('hello');
        return _answer(req, res);
      })
      ..get('/next', (req, res) => res.write('next'));
  });

  const kinds = [
    'plain',
    'buffer',
    'chunked',
    'length',
    'buffer-length',
    'buffer-body',
  ];

  for (var version in ['1.1', '1.0']) {
    test('over HTTP/$version', () async {
      var server = AngelHttp(app);
      await server.startServer('127.0.0.1', 0);
      addTearDown(server.close);
      for (var status in [204, 304]) {
        for (var kind in kinds) {
          var socket = await Socket.connect('127.0.0.1', server.uri.port);
          socket.write(
            'GET /$kind/$status HTTP/$version\r\nHost: x\r\n'
            'Connection: keep-alive\r\n\r\n'
            'GET /next HTTP/$version\r\nHost: x\r\nConnection: close\r\n\r\n',
          );
          var response = await latin1.decoder
              .bind(socket)
              .join()
              .timeout(
                const Duration(seconds: 5),
                onTimeout: () => fail('$kind $status does not end'),
              );
          socket.destroy();
          var reason = '$kind $status: $response';
          var parts = response.split('\r\n\r\n');
          expect(parts.first, contains(' $status '), reason: reason);
          expect(
            parts.first.toLowerCase(),
            isNot(anyOf(contains('content-length'), contains('chunked'))),
            reason: reason,
          );
          // The next response comes right after the headers.
          if (version == '1.1') {
            expect(parts[1], startsWith('HTTP/1.1 200'), reason: reason);
          } else {
            expect(parts[1], anyOf(isEmpty, startsWith('HTTP/1.')));
          }
        }
      }
    });
  }

  test('over HTTP/2', () async {
    var context = SecurityContext()
      ..useCertificateChain('dev.pem')
      ..usePrivateKey('dev.key', password: 'dartdart')
      ..setAlpnProtocols(['h2'], true);
    var server = AngelHttp2(app, context);
    await server.startServer('127.0.0.1', 0);
    addTearDown(server.close);
    var connection = ClientTransportConnection.viaSocket(
      await SecureSocket.connect(
        '127.0.0.1',
        server.uri.port,
        onBadCertificate: (_) => true,
        supportedProtocols: ['h2'],
      ),
    );
    addTearDown(connection.terminate);
    for (var status in [204, 304]) {
      for (var kind in ['plain', 'buffer', 'buffer-length', 'buffer-body']) {
        var headers = <String, String>{};
        var length = 0;
        await for (var message in connection.makeRequest([
          Header.ascii(':method', 'GET'),
          Header.ascii(':path', '/$kind/$status'),
          Header.ascii(':scheme', 'https'),
          Header.ascii(':authority', 'x'),
        ], endStream: true).incomingMessages) {
          if (message is HeadersStreamMessage) {
            for (var header in message.headers) {
              headers[ascii.decode(header.name)] = ascii.decode(header.value);
            }
          } else if (message is DataStreamMessage) {
            length += message.bytes.length;
          }
        }
        expect(headers[':status'], '$status', reason: kind);
        expect(headers, isNot(contains('content-length')), reason: kind);
        expect(length, 0, reason: kind);
      }
    }
  });
}

Future<bool> _answer(RequestContext req, ResponseContext res) async {
  res.statusCode = int.parse(req.params['status'] as String);
  await res.close();
  return false;
}
