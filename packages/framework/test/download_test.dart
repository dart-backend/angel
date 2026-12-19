import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:file/local.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  const fs = LocalFileSystem();

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('angel_download');
    File('${tmp.path}/report.txt').writeAsStringSync('report body');
    File('${tmp.path}/data.unknownext').writeAsStringSync('data');
  });

  tearDownAll(() async {
    try {
      await tmp.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a file open briefly.
    }
  });

  group('download', () {
    late AngelHttp http;
    late HttpClient client;

    setUp(() async {
      var app = Angel()
        ..get('/report', (req, res) {
          return res.download(fs.file('${tmp.path}/report.txt'));
        })
        ..get('/named', (req, res) {
          return res.download(
            fs.file('${tmp.path}/report.txt'),
            filename: 'Q3 "final" résumé.txt',
          );
        })
        ..get('/unknown', (req, res) {
          return res.download(fs.file('${tmp.path}/data.unknownext'));
        })
        ..get('/missing', (req, res) {
          return res.download(fs.file('${tmp.path}/nope.txt'));
        })
        ..get('/buffered', (req, res) {
          res.useBuffer();
          return res.download(fs.file('${tmp.path}/report.txt'));
        })
        // The router does not route HEAD to GET handlers, so register it.
        ..addRoute('HEAD', '/report', (req, res) {
          return res.download(fs.file('${tmp.path}/report.txt'));
        })
        ..get('/stream-missing', (req, res) {
          return res.streamFile(fs.file('${tmp.path}/nope.txt'));
        });
      http = AngelHttp(app);
      await http.startServer('127.0.0.1', 0);
      client = HttpClient();
    });

    tearDown(() async {
      client.close(force: true);
      await http.close();
    });

    Future<(HttpClientResponse, String)> request(
      String path, {
      String method = 'GET',
    }) async {
      var rq = await client.openUrl(method, http.uri.replace(path: path));
      rq.headers
        ..set('accept', 'application/json')
        ..set('accept-encoding', 'identity');
      var rs = await rq.close();
      return (rs, await rs.transform(utf8.decoder).join());
    }

    test('sends the file with its base name, not its path', () async {
      var (rs, body) = await request('/report');
      expect(rs.statusCode, 200);
      expect(body, 'report body');
      expect(
        rs.headers.value('content-disposition'),
        'attachment; filename="report.txt"',
      );
      expect(rs.headers.contentType?.mimeType, 'text/plain');
      expect(rs.headers.contentLength, 'report body'.length);
    });

    test('encodes any filename safely', () async {
      var (rs, body) = await request('/named');
      expect(rs.statusCode, 200);
      expect(body, 'report body');
      var header = rs.headers.value('content-disposition')!;
      expect(header, contains('filename="Q3 _final_ r_sum_.txt"'));
      expect(
        header,
        contains("filename*=UTF-8''Q3%20%22final%22%20r%C3%A9sum%C3%A9.txt"),
      );
    });

    test('uses application/octet-stream for unknown types', () async {
      var (rs, body) = await request('/unknown');
      expect(rs.statusCode, 200);
      expect(rs.headers.contentType?.mimeType, 'application/octet-stream');
      expect(body, 'data');
    });

    test('a missing file is a 404 that does not reveal the path', () async {
      var (rs, body) = await request('/missing');
      expect(rs.statusCode, 404);
      expect(body, isNot(contains(tmp.path)));
    });

    test('HEAD sends the headers without a body', () async {
      var (rs, body) = await request('/report', method: 'HEAD');
      expect(rs.statusCode, 200);
      expect(rs.headers.contentLength, 'report body'.length);
      expect(body, isEmpty);
    });

    test('works on a buffered response', () async {
      var (rs, body) = await request('/buffered');
      expect(rs.statusCode, 200);
      expect(body, 'report body');
    });

    test('streamFile: a missing file is a 404 without the path', () async {
      var (rs, body) = await request('/stream-missing');
      expect(rs.statusCode, 404);
      expect(body, isNot(contains(tmp.path)));
    });
  });

  group('attachmentDisposition', () {
    test('quotes a plain name', () {
      expect(
        ResponseContext.attachmentDisposition('a b.pdf'),
        'attachment; filename="a b.pdf"',
      );
    });

    test('adds filename* for names that need it', () {
      expect(
        ResponseContext.attachmentDisposition("it's (1)*.txt"),
        'attachment; filename="it\'s (1)*.txt"',
      );
      expect(
        ResponseContext.attachmentDisposition('日本.txt'),
        "attachment; filename=\"__.txt\"; filename*=UTF-8''%E6%97%A5%E6%9C%AC.txt",
      );
      expect(
        ResponseContext.attachmentDisposition('a\\b.txt'),
        "attachment; filename=\"a_b.txt\"; filename*=UTF-8''a%5Cb.txt",
      );
    });

    test('the result is always a valid header value', () {
      for (var name in ['x\r\ny.txt', '"', 'é', 'tab\there']) {
        expect(
          ResponseContext.isValidHeaderValue(
            ResponseContext.attachmentDisposition(name),
          ),
          isTrue,
          reason: name,
        );
      }
    });
  });

  group('startServer', () {
    test('rethrows the original error when binding fails', () async {
      var first = AngelHttp(Angel());
      var server = await first.startServer('127.0.0.1', 0);
      var second = AngelHttp(Angel());
      try {
        await expectLater(
          second.startServer('127.0.0.1', server.port),
          throwsA(isA<SocketException>()),
        );
      } finally {
        await first.close();
      }
    });

    test('closes the server and rethrows when a startup hook fails', () async {
      var app = Angel()
        ..startupHooks.add((app) => throw StateError('hook failed'));
      var http = AngelHttp(app);
      // Find a free port to bind.
      var probe = await ServerSocket.bind('127.0.0.1', 0);
      var port = probe.port;
      await probe.close();

      await expectLater(
        http.startServer('127.0.0.1', port),
        throwsA(isA<StateError>()),
      );
      expect(http.server, isNull);

      // The port was released, so it can be bound again.
      var again = await HttpServer.bind('127.0.0.1', port);
      await again.close(force: true);
    });

    test('of a failure once the startup hooks ran, closes the server, '
        'stops the start, and rethrows', () async {
      var events = <String>[];
      var app = _UnservableApp()
        ..startupHooks.add((app) => events.add('startup'))
        ..shutdownHooks.add((app) => events.add('shutdown'));
      var http = AngelHttp(app);
      var probe = await ServerSocket.bind('127.0.0.1', 0);
      var port = probe.port;
      await probe.close();

      await expectLater(
        http.startServer('127.0.0.1', port),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', 'unservable'),
        ),
      );
      expect(http.server, isNull);
      expect(events, ['startup', 'shutdown']);

      // The port was released, so it can be bound again.
      var again = await HttpServer.bind('127.0.0.1', port);
      await again.close(force: true);

      // The app is closed: it cannot be started again, and a close does
      // nothing more.
      await expectLater(app.runStartupHooks(), throwsA(isA<StateError>()));
      await http.close();
      expect(events, ['startup', 'shutdown']);
    });

    test('of a server listened to already, closes it, stops the start, and '
        'rethrows', () async {
      var events = <String>[];
      var app = Angel()
        ..startupHooks.add((app) => events.add('startup'))
        ..shutdownHooks.add((app) => events.add('shutdown'));
      var taken = await HttpServer.bind('127.0.0.1', 0);
      var port = taken.port;
      taken.listen((_) {});
      var http = AngelHttp.custom(app, (_, _) async => taken);

      await expectLater(
        http.startServer(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('already listened to'),
          ),
        ),
      );
      expect(http.server, isNull);
      expect(events, ['startup', 'shutdown']);

      var again = await HttpServer.bind('127.0.0.1', port);
      await again.close(force: true);
      await http.close();
      expect(events, ['startup', 'shutdown']);
    });

    group('of a driver closed while it starts', () {
      Future<int> freePort() async {
        var probe = await ServerSocket.bind('127.0.0.1', 0);
        var port = probe.port;
        await probe.close();
        return port;
      }

      test('of startup hooks that run past closeTimeout, close frees the '
          'port and returns, and the start stops once they are done', () async {
        var events = <String>[];
        var release = Completer<void>();
        var app = Angel(logger: Logger.detached('left'))
          ..startupHooks.add((app) async {
            events.add('startup');
            await release.future;
          })
          ..shutdownHooks.add((app) => events.add('shutdown'));
        var warnings = <String>[];
        app.logger.onRecord
            .where((r) => r.level == Level.WARNING)
            .listen((r) => warnings.add(r.message));
        var http = AngelHttp(app)
          ..closeTimeout = const Duration(milliseconds: 100);
        var port = await freePort();

        var starting = http.startServer('127.0.0.1', port);
        var failed = expectLater(starting, throwsA(isA<StateError>()));
        while (events.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        await http.close().timeout(const Duration(seconds: 3));
        expect(events, ['startup']);
        expect(warnings, [contains('startup hooks still ran')]);
        expect(http.server, isNull);
        var again = await HttpServer.bind('127.0.0.1', port);
        await again.close(force: true);

        release.complete();
        await failed;
        expect(events, ['startup', 'shutdown']);
      });

      test('of a startup hook that fails past closeTimeout, the app is '
          'closed once it has', () async {
        var release = Completer<void>();
        var service = _ClosedService();
        var app = Angel()
          ..use('/things', service)
          ..startupHooks.add((app) async {
            await release.future;
            throw ArgumentError('hook failed');
          });
        var http = AngelHttp(app)
          ..closeTimeout = const Duration(milliseconds: 100);

        var starting = http.startServer('127.0.0.1', 0);
        var failed = expectLater(starting, throwsA(isA<ArgumentError>()));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await http.close().timeout(const Duration(seconds: 3));
        expect(service.closed, isFalse);

        release.complete();
        await failed;
        expect(service.closed, isTrue);
      });

      test('fails, once the startup hooks have run, whose shutdown hooks '
          'close then runs, and releases the port', () async {
        var events = <String>[];
        var release = Completer<void>();
        var app = Angel()
          ..startupHooks.add((app) async {
            events.add('startup');
            await release.future;
          })
          ..shutdownHooks.add((app) => events.add('shutdown'));
        var http = AngelHttp(app);
        var port = await freePort();

        var starting = http.startServer('127.0.0.1', port);
        var failed = expectLater(starting, throwsA(isA<StateError>()));
        while (events.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        var closing = http.close().then((_) => events.add('closed'));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        // close waits for the start.
        expect(events, ['startup']);

        release.complete();
        await failed;
        await closing;
        expect(events, ['startup', 'shutdown', 'closed']);
        expect(http.server, isNull);

        var again = await HttpServer.bind('127.0.0.1', port);
        await again.close(force: true);
        // A later close does nothing more.
        await http.close();
        expect(events, ['startup', 'shutdown', 'closed']);
      });

      test('fails once it has bound the server, without running the startup '
          'hooks', () async {
        var ran = false;
        var bind = Completer<void>();
        var app = Angel()..startupHooks.add((app) => ran = true);
        var http = AngelHttp.custom(app, (address, port) async {
          await bind.future;
          return HttpServer.bind(address, port);
        });
        var port = await freePort();

        var starting = http.startServer('127.0.0.1', port);
        var failed = expectLater(starting, throwsA(isA<StateError>()));
        var closing = http.close();
        bind.complete();
        await failed;
        await closing;
        expect(ran, isFalse);
        expect(http.server, isNull);

        var again = await HttpServer.bind('127.0.0.1', port);
        await again.close(force: true);
      });

      for (var binds in [true, false]) {
        test('of a bind that ${binds ? 'ends' : 'fails'} past closeTimeout, '
            'the app is closed once it has', () async {
          var bind = Completer<void>();
          var service = _ClosedService();
          var app = Angel()..use('/things', service);
          var http = AngelHttp.custom(app, (address, port) async {
            await bind.future;
            if (!binds) throw const SocketException('bind failed');
            return HttpServer.bind(address, port);
          })..closeTimeout = const Duration(milliseconds: 100);

          var starting = http.startServer('127.0.0.1', 0);
          var failed = expectLater(
            starting,
            throwsA(binds ? isA<StateError>() : isA<SocketException>()),
          );
          await http.close().timeout(const Duration(seconds: 3));
          expect(service.closed, isFalse);

          bind.complete();
          await failed;
          expect(service.closed, isTrue);
          expect(http.server, isNull);
        });
      }

      test('fails with the error of a startup hook that fails, and close '
          'completes', () async {
        var release = Completer<void>();
        var app = Angel()
          ..startupHooks.add((app) async {
            await release.future;
            throw ArgumentError('hook failed');
          });
        var http = AngelHttp(app);

        var starting = http.startServer('127.0.0.1', 0);
        var failed = expectLater(starting, throwsA(isA<ArgumentError>()));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        var closing = http.close();
        release.complete();
        await failed;
        await closing;
        expect(http.server, isNull);
      });
    });

    group('again', () {
      test('fails before binding, while the driver serves, and close stops '
          'its server and app', () async {
        var events = <String>[];
        var binds = 0;
        var app = Angel()
          ..startupHooks.add((app) => events.add('startup'))
          ..shutdownHooks.add((app) => events.add('shutdown'))
          ..get('/', (req, res) => 'ok');
        var http = AngelHttp.custom(app, (address, port) {
          binds++;
          return HttpServer.bind(address, port);
        });
        var server = await http.startServer('127.0.0.1', 0);
        var port = server.port;

        await expectLater(
          http.startServer('127.0.0.1', 0),
          throwsA(isA<StateError>()),
        );
        expect(binds, 1);
        expect(http.server, same(server));
        var client = HttpClient();
        var rs = await (await client.get(
          '127.0.0.1',
          server.port,
          '/',
        )).close();
        expect(rs.statusCode, 200);
        await rs.drain<void>();
        client.close(force: true);

        await http.close();
        expect(events, ['startup', 'shutdown']);
        var again = await HttpServer.bind('127.0.0.1', port);
        await again.close(force: true);
      });

      test('fails while the startup hooks run', () async {
        var release = Completer<void>();
        var app = Angel()..startupHooks.add((app) => release.future);
        var http = AngelHttp(app);
        var starting = http.startServer('127.0.0.1', 0);

        await expectLater(
          http.startServer('127.0.0.1', 0),
          throwsA(isA<StateError>()),
        );
        release.complete();
        await starting;
        await http.close();
      });

      test('starts, once a start failed', () async {
        var fail = true;
        var app = Angel()
          ..startupHooks.add((app) {
            if (fail) throw ArgumentError('hook failed');
          });
        var http = AngelHttp(app);
        await expectLater(
          http.startServer('127.0.0.1', 0),
          throwsA(isA<ArgumentError>()),
        );

        fail = false;
        var server = await http.startServer('127.0.0.1', 0);
        expect(http.server, same(server));
        await http.close();
      });
    });

    test('of a driver closed before fails without binding, or running the '
        'startup hooks', () async {
      var ran = false;
      var bound = false;
      var app = Angel()..startupHooks.add((app) => ran = true);
      var http = AngelHttp.custom(app, (address, port) {
        bound = true;
        return HttpServer.bind(address, port);
      });
      await http.close();

      await expectLater(
        http.startServer('127.0.0.1', 0),
        throwsA(isA<StateError>()),
      );
      expect(bound, isFalse);
      expect(ran, isFalse);
    });
  });
}

/// A service that notes that it was closed.
class _ClosedService extends Service {
  var closed = false;

  @override
  void close() => closed = true;
}

/// An app whose routes cannot be flattened for production.
class _UnservableApp extends Angel {
  @override
  void optimizeForProduction({bool force = false}) =>
      throw StateError('unservable');
}
