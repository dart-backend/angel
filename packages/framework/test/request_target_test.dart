import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:angel3_framework/angel3_framework.dart' hide Header;
import 'package:angel3_framework/http.dart';
import 'package:angel3_framework/http2.dart';
import 'package:file/local.dart';
import 'package:http2/transport.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

typedef _Got = ({int status, String body, Map<String, String> headers});

/// Requests written as they are, over each protocol, as a client may change
/// or refuse them.
void main() {
  late Angel app;
  late List<LogRecord> errors;

  setUp(() {
    hierarchicalLoggingEnabled = true;
    errors = [];
    app = Angel(logger: Logger.detached('target'));
    app.logger.onRecord.listen((record) {
      if (record.level >= Level.SEVERE) errors.add(record);
    });
  });

  Future<AngelHttp> http1({bool useZone = true}) async {
    var driver = AngelHttp(app, useZone: useZone);
    await driver.startServer();
    addTearDown(driver.close);
    return driver;
  }

  /// What the server sends to a [request], until it closes the connection.
  Future<String> raw(AngelHttp driver, String request) async {
    var socket = await Socket.connect('127.0.0.1', driver.uri.port);
    socket.write(request);
    var response = await utf8.decoder
        .bind(socket)
        .join()
        .timeout(const Duration(seconds: 5));
    socket.destroy();
    return response;
  }

  Future<ClientTransportConnection> http2({
    bool useZone = true,
    bool pushes = false,
  }) async {
    var driver = AngelHttp2(
      app,
      SecurityContext()
        ..useCertificateChain('dev.pem')
        ..usePrivateKey('dev.key', password: 'dartdart')
        ..setAlpnProtocols(['h2'], true),
      useZone: useZone,
    )..closeTimeout = const Duration(seconds: 1);
    var server = await driver.startServer();
    var socket = await SecureSocket.connect(
      '127.0.0.1',
      server.port,
      onBadCertificate: (_) => true,
      supportedProtocols: ['h2'],
    );
    addTearDown(() async {
      socket.destroy();
      await driver.close();
    });
    return ClientTransportConnection.viaSocket(
      socket,
      settings: ClientSettings(allowServerPushes: pushes),
    );
  }

  ClientTransportStream request(
    ClientTransportConnection connection,
    String path, {
    String method = 'GET',
    Map<String, String> headers = const {},
    bool end = true,
  }) => connection.makeRequest([
    Header.ascii(':method', method),
    Header.ascii(':path', path),
    Header.ascii(':scheme', 'https'),
    Header.ascii(':authority', 'localhost'),
    for (var MapEntry(:key, :value) in headers.entries)
      Header.ascii(key, value),
  ], endStream: end);

  Future<_Got> read(Stream<StreamMessage> messages) async {
    var headers = <String, String>{};
    var body = BytesBuilder();
    await for (var message in messages) {
      if (message is HeadersStreamMessage) {
        for (var header in message.headers) {
          headers[ascii.decode(header.name)] = ascii.decode(header.value);
        }
      } else if (message is DataStreamMessage) {
        body.add(message.bytes);
      }
    }
    return (
      status: int.parse(headers[':status']!),
      body: utf8.decode(body.takeBytes()),
      headers: headers,
    );
  }

  group('a path of several slashes at its start', () {
    var paths = ['//evil/admin', '//admin', '///admin', '//evil:80/admin?q=1'];

    setUp(() {
      app
        ..get('/admin', (req, res) => 'admin')
        ..get('/', (req, res) => 'root')
        ..get('/uri', (req, res) => '${req.uri!.path} ${req.uri!.query}')
        ..fallback((req, res) => 'fallback of ${req.uri}');
    });

    test('is of no route, over HTTP/1', () async {
      var driver = await http1();
      Future<String> get(String path) =>
          raw(driver, 'GET $path HTTP/1.0\r\nHost: x\r\n\r\n');
      for (var path in paths) {
        expect(await get(path), startsWith('HTTP/1.0 404'), reason: path);
      }
      expect(await get('/admin/'), endsWith('"admin"'));
      expect(await get('/'), endsWith('"root"'));
      expect(await get('http://x/admin'), endsWith('"admin"'));
      expect(await get('/uri?a=//b'), endsWith('"/uri a=//b"'));
    });

    test('is of no route, over HTTP/2', () async {
      var connection = await http2();
      Future<_Got> get(String path) =>
          read(request(connection, path).incomingMessages);
      for (var path in paths) {
        expect((await get(path)).status, 404, reason: path);
      }
      expect((await get('/admin/')).body, '"admin"');
      expect((await get('/')).body, '"root"');
      expect((await get('/uri?a=//b')).body, '"/uri a=//b"');
    });
  });

  group('a body of a 204 or 304 is left out', () {
    setUp(() {
      app
        ..get('/value/:status', (req, res) {
          res.statusCode = int.parse('${req.params['status']}');
          return {'a': 1};
        })
        ..get('/stream/:status', (req, res) async {
          res.statusCode = int.parse('${req.params['status']}');
          await res.addStream(Stream.value(utf8.encode('streamed')));
          res.write('written');
        })
        ..get('/finalized/:status', (req, res) {
          res.statusCode = int.parse('${req.params['status']}');
          res.write('written');
        })
        ..responseFinalizers.add((req, res) async {
          if (req.path.startsWith('finalized')) {
            await Future<void>.delayed(const Duration(milliseconds: 1));
          }
          return true;
        })
        ..get('/next', (req, res) => 'next');
    });

    for (var kind in ['value', 'stream', 'finalized']) {
      test('of $kind', () async {
        var driver = await http1();
        var connection = await http2();
        for (var status in [204, 304]) {
          var response = await raw(
            driver,
            'GET /$kind/$status HTTP/1.1\r\nHost: x\r\n\r\n'
            'GET /next HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n',
          );
          var parts = response.split('\r\n\r\n');
          expect(parts[0], contains(' $status '));
          expect(parts[0], isNot(contains('chunked')));
          expect(parts[1], startsWith('HTTP/1.1 200'));

          var got = await read(
            request(connection, '/$kind/$status').incomingMessages,
          );
          expect((got.status, got.body), (status, ''));
        }
        expect(errors, isEmpty);
      });
    }
  });

  for (var useZone in [true, false]) {
    for (var buffered in [true, false]) {
      test('a request whose client left before the response is closed, '
          '${useZone ? 'with' : 'without'} a zone, '
          '${buffered ? 'buffered' : 'unbuffered'}', () async {
        var closed = Completer<void>();
        var handling = Completer<void>(), answer = Completer<void>();
        app.get('/', (req, res) async {
          req.shutdownHooks.add(closed.complete);
          if (buffered) res.useBuffer();
          handling.complete();
          await answer.future;
          return 'late';
        });
        var stream = request(await http2(useZone: useZone), '/');
        await handling.future;
        stream.terminate();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        answer.complete();
        await closed.future.timeout(const Duration(seconds: 5));
        expect(errors, isEmpty);
      });
    }
  }

  for (var useZone in [true, false]) {
    test('a request whose error page fails is closed, '
        '${useZone ? 'with' : 'without'} a zone', () async {
      var closed = Completer<void>();
      app
        ..errorHandler = (e, req, res) {
          throw StateError('no page');
        }
        ..get('/', (req, res) {
          req.shutdownHooks.add(closed.complete);
          throw StateError('no answer');
        });
      var driver = await http1(useZone: useZone);
      await raw(
        driver,
        'GET / HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n',
      );
      await closed.future.timeout(const Duration(seconds: 5));
    });
  }

  test('an error handler that fails gives a 500', () async {
    app
      ..errorHandler = ((e, req, res) => throw StateError('no page'))
      ..get('/', (req, res) => throw StateError('no answer'))
      ..get('/begun', (req, res) {
        res.write('begun');
        throw StateError('no answer');
      });
    for (var useZone in [true, false]) {
      var driver = await http1(useZone: useZone);
      var connection = await http2(useZone: useZone);
      for (var path in ['/', '/missing']) {
        expect(
          await raw(
            driver,
            'GET $path HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n',
          ),
          startsWith('HTTP/1.1 500'),
          reason: '$path $useZone',
        );
        var got = await read(request(connection, path).incomingMessages);
        expect(got.status, 500, reason: '$path $useZone');
      }
      // Too late for a status.
      expect(
        await raw(
          driver,
          'GET /begun HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n',
        ),
        isNot(endsWith('0\r\n\r\n')),
      );
    }
  });

  test('a handler runs before the body comes, over HTTP/2', () async {
    var ran = Completer<void>();
    app
      ..post('/refused', (req, res) {
        res.statusCode = 413;
        res.write('too large');
      })
      ..post('/echo', (req, res) async {
        ran.complete();
        await res.addStream(req.body!);
      })
      ..post('/parsed', (req, res) async {
        await req.parseBody();
        return req.bodyAsMap;
      });
    var connection = await http2();
    var refused = request(connection, '/refused', method: 'POST', end: false);
    var got = await read(refused.incomingMessages)
        .timeout(const Duration(seconds: 5));
    expect((got.status, got.body), (413, 'too large'));

    var echo = request(connection, '/echo', method: 'POST', end: false);
    await ran.future.timeout(const Duration(seconds: 5));
    var answer = read(echo.incomingMessages);
    for (var part in ['one ', 'two']) {
      echo.sendData(utf8.encode(part));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    echo.sendHeaders([Header.ascii('x-trailer', 'a')], endStream: true);
    expect((await answer.timeout(const Duration(seconds: 5))).body, 'one two');

    var parsed = request(
      connection,
      '/parsed',
      method: 'POST',
      headers: {'content-type': 'application/json'},
      end: false,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    parsed.sendData(utf8.encode('{"a":1}'), endStream: true);
    expect(
      (await read(parsed.incomingMessages).timeout(const Duration(seconds: 5)))
          .body,
      '{"a":1}',
    );
    expect(errors, isEmpty);
  });

  test('a malformed Content-Type is a 400', () async {
    app.post('/', (req, res) => '${req.contentType}');
    var connection = await http2();
    for (var (type, status) in [
      ('text/plain; a="b', 400),
      ('text/html; charset=utf-8', 200),
    ]) {
      var got = await read(
        request(
          connection,
          '/',
          method: 'POST',
          headers: {'content-type': type},
        ).incomingMessages,
      );
      expect(got.status, status, reason: type);
    }
  });

  test('headers of a connection are not sent over HTTP/2', () async {
    for (var buffered in [true, false]) {
      app.get('/$buffered', (req, res) {
        if (buffered) res.useBuffer();
        res.headers
          ..['Connection'] = 'close'
          ..['transfer-encoding'] = 'chunked'
          ..['keep-alive'] = 'timeout=5'
          ..['upgrade'] = 'h2c'
          ..['x-other'] = 'sent';
        res.write('ok');
      });
    }
    var connection = await http2();
    for (var buffered in [true, false]) {
      var got = await read(request(connection, '/$buffered').incomingMessages);
      expect(got.body, 'ok');
      expect(got.headers['x-other'], 'sent');
      for (var name in [
        'connection',
        'transfer-encoding',
        'keep-alive',
        'upgrade',
      ]) {
        expect(got.headers, isNot(contains(name)));
      }
    }
  });

  test('a body ends once the client resets the stream', () async {
    var events = <String>[];
    var ended = Completer<void>(), started = Completer<void>();
    app.post('/', (req, res) async {
      req.body!.listen(
        (data) {
          events.add('data');
          started.complete();
        },
        onError: (_) => events.add('error'),
        onDone: ended.complete,
      );
      await ended.future;
    });
    var stream = request(await http2(), '/', method: 'POST', end: false);
    stream.sendData(utf8.encode('part'));
    await started.future;
    stream.terminate();
    await ended.future.timeout(const Duration(seconds: 5));
    expect(events, ['data', 'error']);
  });

  test('a file pushed for a HEAD request has its body', () async {
    var directory = Directory.systemTemp.createTempSync('angel3_push');
    addTearDown(() => directory.deleteSync(recursive: true));
    File('${directory.path}/a.txt').writeAsStringSync('0123456789');
    app.get('/', (req, res) async {
      var push = (res as Http2ResponseContext).push('/a.txt');
      await push.streamFile(
        const LocalFileSystem().file('${directory.path}/a.txt'),
      );
      res.write('page');
    });
    var stream = request(await http2(pushes: true), '/', method: 'HEAD');
    var pushed = stream.peerPushes.first.then(
      (push) => read(push.stream.incomingMessages),
    );
    expect((await read(stream.incomingMessages)).body, isEmpty);
    var got = await pushed;
    expect(got.body, '0123456789');
    expect(got.headers['content-length'], '10');
  });

  test('useBuffer keeps what was written to the buffer', () async {
    app.get('/', (req, res) {
      res
        ..useBuffer()
        ..write('first ')
        ..useBuffer()
        ..write('second');
    });
    var driver = await http1();
    expect(
      await raw(driver, 'GET / HTTP/1.0\r\n\r\n'),
      endsWith('\r\n\r\nfirst second'),
    );
    var got = await read(request(await http2(), '/').incomingMessages);
    expect(got.body, 'first second');
  });

  test(
    'a file that cannot be read is an error, not a broken response',
    () async {
      var directory = Directory.systemTemp.createTempSync('angel3_unreadable');
      addTearDown(() => directory.deleteSync(recursive: true));
      var path = '${directory.path}/a.txt';
      File(path).writeAsStringSync('secret');
      Process.runSync('chmod', ['000', path]);
      app
        ..get(
          '/',
          (req, res) => res.streamFile(const LocalFileSystem().file(path)),
        )
        ..get(
          '/d',
          (req, res) => res.download(const LocalFileSystem().file(path)),
        );
      var driver = await http1();
      for (var target in ['/', '/d']) {
        expect(
          await raw(driver, 'GET $target HTTP/1.0\r\n\r\n'),
          startsWith('HTTP/1.0 500'),
        );
      }
    },
    testOn: '!windows',
    skip: _isRoot ? 'root can read any file' : false,
  );

  test('the host of an HTTP/2 request is its :authority', () async {
    app.get('/', (req, res) {
      return [req.hostname, req.uri!.host, req.headers!['host']];
    });
    var connection = await http2();
    for (var (headers, host) in [
      ([(':authority', 'public.test'), ('host', 'admin.test')], 'public.test'),
      ([('host', 'admin.test'), (':authority', 'public.test')], 'public.test'),
      ([(':authority', 'public.test')], 'public.test'),
      // Of a proxy that converts HTTP/1 requests.
      ([('host', 'admin.test')], 'admin.test'),
      ([(':authority', ''), ('host', 'admin.test')], 'admin.test'),
    ]) {
      var stream = connection.makeRequest([
        Header.ascii(':method', 'GET'),
        Header.ascii(':path', '/'),
        Header.ascii(':scheme', 'https'),
        for (var (name, value) in headers) Header.ascii(name, value),
      ], endStream: true);
      var got = await read(stream.incomingMessages);
      expect(json.decode(got.body), [
        host,
        host,
        [host],
      ], reason: '$headers');
    }
  });

  test('the host of an HTTP/1 request is that of a full URL', () async {
    app.get('/', (req, res) => req.hostname);
    var driver = await http1();
    for (var (target, host) in [
      ('http://public.test/', 'public.test'),
      ('http://public.test:8080', 'public.test:8080'),
      ('http://user@public.test/', 'public.test'),
      ('http://[::1]:81/', '[::1]:81'),
      ('/', 'admin.test:80'),
      ('/?a=http://public.test/', 'admin.test:80'),
    ]) {
      var got = await raw(
        driver,
        'GET $target HTTP/1.1\r\nHost: admin.test:80\r\n'
        'Connection: close\r\n\r\n',
      );
      expect(got, contains('"$host"'), reason: target);
    }
  });

  test('a full URL leads to the app of its host', () async {
    Angel named(String name) => Angel()..get('/', (req, res) => name);
    app.fallback(
      HostnameRouter(
        apps: {'public.test': named('public'), 'admin.test': named('admin')},
      ).handleRequest,
    );
    expect(
      await raw(
        await http1(),
        'GET http://public.test/ HTTP/1.1\r\nHost: admin.test\r\n'
        'Connection: close\r\n\r\n',
      ),
      contains('"public"'),
    );
  });

  test('a session is found after a cookie of an unknown one', () async {
    app.get('/auth', (req, res) => req.session!.id);
    var connection = await http2();
    Future<_Got> get([String? cookie]) => read(
      request(
        connection,
        '/auth',
        headers: {'cookie': ?cookie},
      ).incomingMessages,
    );
    var id = json.decode((await get()).body) as String;
    for (var cookie in [
      'DARTSESSID=old; DARTSESSID=$id',
      'DARTSESSID=$id; DARTSESSID=old',
    ]) {
      var got = await get(cookie);
      expect(json.decode(got.body), id, reason: cookie);
    }
    var other = json.decode((await get('DARTSESSID=old')).body);
    expect(other, isNot(anyOf(id, 'old')));
  });

  test('a session is of every path, over HTTP/2', () async {
    app.get('/auth/login', (req, res) => req.session!.id);
    var connection = await http2();
    var got = await read(request(connection, '/auth/login').incomingMessages);
    var cookie = Cookie.fromSetCookieValue(got.headers['set-cookie']!);
    expect(cookie.name, 'DARTSESSID');
    expect(cookie.path, '/');
  });

  test('an HTTP/2 server starts on a hostname', () async {
    var addresses = <InternetAddress?>[];
    var driver = AngelHttp2.custom(app, SecurityContext(), (
      address,
      port,
      ctx,
    ) {
      addresses.add(address);
      return SecureServerSocket.bind(address, port, ctx);
    });
    addTearDown(driver.close);
    var server = await driver.startServer('localhost', 0);
    expect(server.address.isLoopback, isTrue);
    expect(addresses.single!.isLoopback, isTrue);
  });
}

final bool _isRoot =
    !Platform.isWindows &&
    '${Process.runSync('id', ['-u']).stdout}'.trim() == '0';
