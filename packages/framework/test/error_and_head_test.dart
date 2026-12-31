import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_framework/http2.dart';
import 'package:file/local.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

import 'http2/http2_client.dart';

/// Buffered responses that fail, or that answer `HEAD`, and repeated headers.
void main() {
  for (var isHttp2 in [false, true]) {
    group(isHttp2 ? 'HTTP/2' : 'HTTP/1', () {
      late Angel app;
      late http.BaseClient client;
      late Uri root;

      setUp(() async {
        hierarchicalLoggingEnabled = true;
        app = Angel(logger: Logger.detached('error_and_head'));
        if (isHttp2) {
          var driver = AngelHttp2(
            app,
            SecurityContext()
              ..useCertificateChain('dev.pem')
              ..usePrivateKey('dev.key', password: 'dartdart')
              ..setAlpnProtocols(['h2'], true),
          );
          var server = await driver.startServer();
          root = Uri.parse('https://127.0.0.1:${server.port}');
          client = Http2Client();
          addTearDown(driver.close);
        } else {
          var driver = AngelHttp(app);
          await driver.startServer();
          root = driver.uri;
          client = IOClient(HttpClient()..autoUncompress = false);
          addTearDown(driver.close);
        }
        addTearDown(client.close);
      });

      test(
        'the error of a buffered response comes without its output',
        () async {
          app.get('/', (req, res) {
            res
              ..useBuffer()
              ..write('{"secret":');
            throw AngelHttpException.forbidden(message: 'no');
          });
          var response = await client.get(
            root,
            headers: {'accept': 'application/json'},
          );
          expect(response.statusCode, 403);
          expect(json.decode(response.body), containsPair('message', 'no'));
        },
      );

      test(
        'the error of a failed finalizer comes without the output',
        () async {
          app.get('/', (req, res) {
            res
              ..useBuffer()
              ..write('secret');
          });
          app.responseFinalizers.add((req, res) => throw StateError('boom'));
          var response = await client.get(
            root,
            headers: {'accept': 'application/json'},
          );
          expect(response.statusCode, 500);
          expect(response.body, isNot(contains('secret')));
        },
      );

      group('HEAD of a buffered response', () {
        const fs = LocalFileSystem();

        test('has the length of the file', () async {
          app.all('/', (req, res) {
            res.useBuffer();
            return res.streamFile(fs.file('pubspec.yaml'));
          });
          var response = await client.head(root);
          expect(response.body, isEmpty);
          expect(
            response.headers['content-length'],
            '${fs.file('pubspec.yaml').lengthSync()}',
          );
          expect(
            (await client.get(root)).bodyBytes,
            hasLength(fs.file('pubspec.yaml').lengthSync()),
          );
        });

        test('has no length if the file would be encoded', () async {
          app
            ..encoders['gzip'] = gzip.encoder
            ..all('/', (req, res) {
              res.useBuffer();
              return res.streamFile(fs.file('pubspec.yaml'));
            });
          var response = await client.head(
            root,
            headers: {'accept-encoding': 'gzip'},
          );
          expect(response.headers['content-encoding'], 'gzip');
          expect(response.headers, isNot(contains('content-length')));
        });

        test('has the length of what was written', () async {
          app.all('/', (req, res) {
            res
              ..useBuffer()
              ..write('12345');
          });
          var response = await client.head(root);
          expect(response.headers['content-length'], '5');
        });
      });
    });
  }

  // Over a socket, as a client joins the values.
  test('several headers of a name are one list', () async {
    var app = Angel(logger: Logger.detached('repeated'));
    app
      ..get(
        '/header',
        ioc(
          (String value) => value,
          injection: InjectionRequest.constant(
            required: ['tag'],
            parameters: {'tag': const Header('x-tag')},
          ),
        ),
      )
      ..get('/xhr', (req, res) => '${req.isXhr}');
    var driver = AngelHttp(app);
    await driver.startServer();
    addTearDown(driver.close);

    Future<String> send(String path, String name, List<String> values) async {
      var socket = await Socket.connect('127.0.0.1', driver.uri.port);
      socket.write(
        [
          // Of a version without chunks.
          'GET $path HTTP/1.0',
          for (var value in values) '$name: $value',
          '\r\n',
        ].join('\r\n'),
      );
      var response = await utf8.decoder.bind(socket).join();
      socket.destroy();
      return '${response.split(' ')[1]} ${response.split('\r\n\r\n')[1]}';
    }

    expect(await send('/header', 'X-Tag', ['a', 'b']), '200 "a, b"');
    expect(await send('/header', 'X-Tag', ['a']), '200 "a"');
    for (var (values, expected) in [
      (['XMLHttpRequest', 'XMLHttpRequest'], true),
      (['x', 'xmlhttprequest'], true),
      (['x', 'y'], false),
    ]) {
      expect(await send('/xhr', 'X-Requested-With', values), '200 "$expected"');
    }
  });
}
