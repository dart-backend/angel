import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:http/http.dart' show MultipartFile, MultipartRequest;
import 'package:test/test.dart';

void main() {
  late AngelHttp http;

  setUp(() async {
    var app = Angel()
      ..get('/', (req, res) => 'ok')
      ..post('/type', (req, res) => req.contentType.mimeType);
    http = AngelHttp(app);
    await http.startServer('127.0.0.1', 0);
  });

  tearDown(() => http.close());

  /// Sends [headers] in a raw request, so dart:io's own header parsing (which
  /// accepts values a client library would refuse to send) is what the
  /// server sees.
  Future<(int, String)> send(
    String method,
    String path,
    List<String> headers, {
    int? port,
  }) async {
    var socket = await Socket.connect('127.0.0.1', port ?? http.uri.port);
    socket.write(
      '$method $path HTTP/1.1\r\nHost: localhost\r\n'
      '${headers.map((h) => '$h\r\n').join()}'
      'Content-Length: 0\r\nConnection: close\r\n\r\n',
    );
    var bytes = <int>[];
    await socket.listen(bytes.addAll).asFuture<void>();
    socket.destroy();

    var text = latin1.decode(bytes);
    var end = text.indexOf('\r\n\r\n');
    var status = int.parse(text.substring(0, end).split(' ')[1]);
    return (status, text.substring(end + 4));
  }

  test('an invalid Content-Type falls back to text/plain', () async {
    var (status, body) = await send('POST', '/type', ['Content-Type: foo']);
    expect(status, 200);
    expect(body, contains('text/plain'));
  });

  test('a request that cannot be handled gets a 400, and the server '
      'keeps serving', () async {
    // dart:io refuses to pick one of several values for this header.
    var (status, _) = await send('GET', '/', [
      'X-HTTP-Method-Override: POST',
      'X-HTTP-Method-Override: PUT',
    ]);
    expect(status, 400);
    expect((await send('GET', '/', [])).$1, 200);
  });

  test('handleRequest on a user-owned server answers 400 instead of '
      'throwing', () async {
    var server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    server.listen(http.handleRequest);

    var (status, _) = await send('GET', '/', [
      'X-HTTP-Method-Override: POST',
      'X-HTTP-Method-Override: PUT',
    ], port: server.port);
    expect(status, 400);
  });

  test('an uploaded file that is not of the encoding it is read with is a '
      '400', () async {
    http.app.post('/upload', (req, res) async {
      await req.parseBody();
      return req.uploadedFiles!.single.readAsString();
    });

    Future<int> upload(List<int> bytes) async {
      var request = MultipartRequest('POST', http.uri.resolve('/upload'))
        ..files.add(MultipartFile.fromBytes('file', bytes, filename: 'a.txt'));
      return (await request.send()).statusCode;
    }

    expect(await upload(utf8.encode('é')), 200);
    expect(await upload([0xff, 0xfe]), 400);
  });

  for (var useZone in [true, false]) {
    test('a multipart body with a malformed part header is a 400 that the '
        'handler can catch, with useZone: $useZone', () async {
      Object? caught;
      var app = Angel()
        ..post('/', (req, res) async {
          try {
            await req.parseBody();
          } catch (e) {
            caught = e;
            rethrow;
          }
        });
      var http = AngelHttp(app, useZone: useZone);
      await http.startServer('127.0.0.1', 0);
      addTearDown(http.close);
      var client = HttpClient();
      addTearDown(() => client.close(force: true));
      var request = await client.postUrl(http.uri);
      request.headers.set('content-type', 'multipart/form-data; boundary=x');
      request.write('--x\r\nfoo\r\n');
      var response = await request.close().timeout(const Duration(seconds: 5));
      await response.drain<void>();
      expect(response.statusCode, 400);
      expect(caught, isA<AngelHttpException>());
    });
  }
}
