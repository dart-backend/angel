import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:angel3_framework/angel3_framework.dart' hide Header;
import 'package:angel3_framework/http.dart';
import 'package:angel3_framework/http2.dart';
import 'package:http2/transport.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

/// Requests and responses that cannot be served as they are.
void main() {
  late Angel app;
  late List<LogRecord> logged;

  setUp(() {
    hierarchicalLoggingEnabled = true;
    logged = [];
    app = Angel(logger: Logger.detached('failed'))
      ..logger.onRecord.listen(logged.add)
      ..errorHandler = (e, req, res) => res.write('error ${e.statusCode}');
  });

  Future<AngelHttp> start() async {
    var http = AngelHttp(app);
    await http.startServer();
    addTearDown(http.close);
    return http;
  }

  Future<Socket> connect(AngelHttp http, String request) async {
    var socket = await Socket.connect('127.0.0.1', http.uri.port);
    addTearDown(socket.destroy);
    socket.write(request);
    return socket;
  }

  /// What the server sends until it closes the connection.
  Future<String> send(AngelHttp http, String target, [String method = 'GET']) =>
      connect(
            http,
            '$method $target HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n',
          )
          .then((socket) => latin1.decoder.bind(socket).join())
          .timeout(const Duration(seconds: 5));

  Future<ClientTransportConnection> http2(
    List<String> serverProtocols,
    List<String> clientProtocols, {
    void Function(AngelHttp2 driver)? onStarted,
  }) async {
    var driver = AngelHttp2(
      app,
      SecurityContext()
        ..useCertificateChain('dev.pem')
        ..usePrivateKey('dev.key', password: 'dartdart')
        ..setAlpnProtocols(serverProtocols, true),
    )..closeTimeout = const Duration(seconds: 1);
    var server = await driver.startServer();
    var socket = await SecureSocket.connect(
      '127.0.0.1',
      server.port,
      onBadCertificate: (_) => true,
      supportedProtocols: clientProtocols,
    );
    addTearDown(() async {
      socket.destroy();
      await driver.close();
    });
    return ClientTransportConnection.viaSocket(socket);
  }

  group('a target', () {
    setUp(() {
      app
        ..get('/admin', (req, res) => 'admin')
        ..get('/', (req, res) => 'root')
        ..fallback((req, res) => 'fallback');
    });

    test('that is no path is a 400, over HTTP/1', () async {
      var http = await start();
      for (var target in ['admin', 'admin?a=1', 'foo:/admin', 'x/../admin']) {
        var got = await send(http, target);
        expect(got, startsWith('HTTP/1.1 400'), reason: target);
        expect(got, isNot(contains('"')), reason: target);
      }
      expect(await send(http, '*'), startsWith('HTTP/1.1 400'));
    });

    test('that is one is served, over HTTP/1', () async {
      var http = await start();
      for (var target in ['/admin', 'http://a/admin']) {
        expect(await send(http, target), contains('"admin"'), reason: target);
      }
      expect(await send(http, 'http://a'), contains('"root"'));
      expect(await send(http, '*', 'OPTIONS'), contains('"fallback"'));
    });

    test('of HTTP/2 is a path', () async {
      var connection = await http2(['h2'], ['h2']);
      for (var (method, path, status) in [
        ('GET', '/admin', '200'),
        ('GET', '', '200'),
        ('GET', '?a=1', '200'),
        ('OPTIONS', '*', '200'),
        ('GET', '/*', '200'),
        ('GET', '/*/', '200'),
        ('GET', '/*?a=1', '200'),
        ('GET', '*', '400'),
        ('GET', 'admin', '400'),
        ('GET', 'https://evil/admin', '400'),
      ]) {
        var stream = connection.makeRequest([
          Header.ascii(':method', method),
          Header.ascii(':path', path),
          Header.ascii(':scheme', 'https'),
          Header.ascii(':authority', 'localhost'),
        ], endStream: true);
        var messages = await stream.incomingMessages.toList();
        var headers = (messages.first as HeadersStreamMessage).headers;
        expect(
          ascii.decode(headers.first.value),
          status,
          reason: '$method "$path"',
        );
      }
    });
  });

  test('a client with an unknown ALPN protocol is disconnected', () async {
    var uncaught = <Object>[];
    await runZonedGuarded(() async {
      await http2(['h2', 'spdy/3.1'], ['spdy/3.1']);
      while (!logged.any((r) => r.message.contains('spdy/3.1')) &&
          uncaught.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }, (e, _) => uncaught.add(e));
    expect(uncaught, isEmpty);
  });

  group('a header that cannot be sent is a 500', () {
    for (var buffered in [false, true]) {
      test('of a ${buffered ? '' : 'un'}buffered response', () async {
        app
          ..get('/closed', (req, res) async {
            if (buffered) res.useBuffer();
            res.cookies.add(Cookie('a', 'b'));
            res.headers['content-length'] = 'abc';
            await res.close();
          })
          ..get('/written', (req, res) {
            if (buffered) res.useBuffer();
            res.headers['content-length'] = '-';
            res.write('secret');
          })
          ..get('/value', (req, res) {
            if (buffered) res.useBuffer();
            res.headers.putIfAbsent('x-policy', () => 'é');
            return 'secret';
          });
        var http = await start();
        for (var path in ['/closed', '/written', '/value']) {
          var got = await send(http, path);
          expect(got, startsWith('HTTP/1.1 500'), reason: path);
          expect(got, contains('error 500'), reason: path);
          expect(got, isNot(contains('secret')), reason: path);
          expect(
            'set-cookie'.allMatches(got).length,
            path == '/closed' ? 1 : 0,
          );
        }
        expect(logged.where((r) => r.level >= Level.SEVERE), hasLength(3));
      });
    }

    for (var buffered in [false, true]) {
      test('without the encoding of a ${buffered ? '' : 'un'}buffered '
          'body', () async {
        app.get('/', (req, res) async {
          if (buffered) res.useBuffer();
          res.headers['content-encoding'] = 'gzip';
          res.headers['content-length'] = 'abc';
          res.add(gzip.encode(utf8.encode('secret')));
        });
        var got = await send(await start(), '/');
        expect(got, startsWith('HTTP/1.1 500'));
        expect(got.toLowerCase(), isNot(contains('content-encoding')));
        expect(got, contains('error 500'));
      });
    }

    test('over HTTP/2, of a buffered response', () async {
      app.get('/value', (req, res) {
        res.useBuffer();
        res.headers.putIfAbsent('x-policy', () => 'é');
        return 'secret';
      });
      var connection = await http2(['h2'], ['h2']);
      var stream = connection.makeRequest([
        Header.ascii(':method', 'GET'),
        Header.ascii(':path', '/value'),
        Header.ascii(':scheme', 'https'),
        Header.ascii(':authority', 'localhost'),
      ], endStream: true);
      var messages = await stream.incomingMessages.toList();
      var headers = (messages.first as HeadersStreamMessage).headers;
      expect(ascii.decode(headers.first.value), '500');
      expect(
        ascii.decode([
          for (var m in messages.whereType<DataStreamMessage>()) ...m.bytes,
        ]),
        'error 500',
      );
    });
  });

  test('a response that a handler wrote itself is no error', () async {
    var closed = Completer<void>();
    app.get('/raw', (req, res) async {
      req.shutdownHooks.add(closed.complete);
      var raw = (res as HttpResponseContext).rawResponse..write('raw');
      await raw.close();
      return false;
    });
    expect(await send(await start(), '/raw'), contains('raw'));
    await closed.future.timeout(const Duration(seconds: 5));
    expect(logged.where((r) => r.level >= Level.SEVERE), isEmpty);
  });

  group('a compressed stream', () {
    // More than gzip looks back at, so that it cannot make it smaller: only what
    // is sent tells that the client has left, or is slow.
    var random = Random(1);
    var noise = List.generate(65536, (_) => random.nextInt(256));

    setUp(() => app.encoders['gzip'] = gzip.encoder);

    Future<String> get(AngelHttp http, String path) async {
      var client = HttpClient();
      addTearDown(() => client.close(force: true));
      var response = await (await client.getUrl(http.uri.resolve(path)))
          .close();
      expect(
        response.compressionState,
        HttpClientResponseCompressionState.decompressed,
      );
      return utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 5));
    }

    test('ends once the client leaves', () async {
      var cancelled = Completer<void>(), closed = Completer<void>();
      app.get('/endless', (req, res) async {
        req.shutdownHooks.add(closed.complete);
        late Timer timer;
        var source = StreamController<List<int>>(
          onCancel: () {
            timer.cancel();
            cancelled.complete();
          },
        );
        timer = Timer.periodic(
          const Duration(milliseconds: 5),
          (_) => source.add(noise),
        );
        await res.addStream(source.stream);
      });
      var socket = await connect(
        await start(),
        'GET /endless HTTP/1.1\r\nHost: a\r\nAccept-Encoding: gzip\r\n\r\n',
      );
      await socket.first;
      socket.destroy();
      await cancelled.future.timeout(const Duration(seconds: 5));
      await closed.future.timeout(const Duration(seconds: 5));
    });

    test('is sent whole, with what is written around it', () async {
      app.get('/', (req, res) async {
        res.write('a');
        await res.addStream(
          Stream.fromIterable(['b', 'c' * 100000].map(utf8.encode)),
        );
        res.write('d');
        await res.addStream(Stream.value(utf8.encode('e')));
      });
      expect(await get(await start(), '/'), 'ab${'c' * 100000}de');
    });

    test('that is not waited for ends with the response', () async {
      var cancelled = Completer<void>();
      app.get('/', (req, res) async {
        var source = StreamController<List<int>>(onCancel: cancelled.complete);
        res.write('a');
        unawaited(res.addStream(source.stream));
        source.add(utf8.encode('b'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      expect(await get(await start(), '/'), 'ab');
      await cancelled.future.timeout(const Duration(seconds: 5));
    });

    test('that fails gives the handler its error', () async {
      Object? caught;
      app.get('/', (req, res) async {
        try {
          await res.addStream(Stream.error(StateError('failed')));
        } catch (e) {
          caught = e;
        }
        res.write('after');
      });
      expect(await get(await start(), '/'), 'after');
      expect(caught, isStateError);
    });

    test('of a slow client is not read ahead', () async {
      var read = 0;
      app.get('/', (req, res) async {
        Stream<List<int>> source() async* {
          for (var i = 0; i < 1000; i++) {
            read++;
            yield noise;
          }
        }

        await res.addStream(source());
      });
      var socket = await connect(
        await start(),
        'GET / HTTP/1.1\r\nHost: a\r\nAccept-Encoding: gzip\r\n\r\n',
      );
      var sub = socket.listen(null)..pause();
      int before;
      do {
        before = read;
        await Future<void>.delayed(const Duration(milliseconds: 300));
      } while (read != before || read == 0);
      expect(read, lessThan(1000));
      await sub.cancel();
    });
  });

  for (var compressed in [false, true]) {
    for (var aborts in [false, true]) {
      test('${aborts ? 'abort' : 'addError'} during '
          '${compressed ? 'a compressed' : 'an uncompressed'} stream closes '
          'the connection', () async {
        if (compressed) app.encoders['gzip'] = gzip.encoder;
        var cancelled = Completer<void>(), closed = Completer<void>();
        Object? thrown;
        app.get('/', (req, res) async {
          req.shutdownHooks.add(closed.complete);
          var source = StreamController<List<int>>(
            onCancel: cancelled.complete,
          );
          var added = res.addStream(source.stream);
          source.add(utf8.encode('part'));
          await Future<void>.delayed(const Duration(milliseconds: 50));
          try {
            aborts
                ? await res.abort(StateError('boom'))
                : res.addError(StateError('boom'));
          } catch (e) {
            thrown = e;
          }
          await added;
        });
        var socket = await connect(
          await start(),
          'GET / HTTP/1.1\r\nHost: a\r\nAccept-Encoding: gzip\r\n\r\n',
        );
        var got = await latin1.decoder
            .bind(socket)
            .join()
            .timeout(const Duration(seconds: 5));
        expect(thrown, isNull);
        // Not ended as if it were whole.
        expect(got, isNot(endsWith('0\r\n\r\n')));
        await cancelled.future.timeout(const Duration(seconds: 5));
        await closed.future.timeout(const Duration(seconds: 5));
      });
    }
  }

  test('an uncompressed stream that fails closes the connection', () async {
    Object? caught;
    app.get('/', (req, res) async {
      try {
        await res.addStream(
          Stream.fromFutures([
            Future.value(utf8.encode('part')),
            Future.delayed(
              const Duration(milliseconds: 20),
              () => throw StateError('failed'),
            ),
          ]),
        );
      } catch (e) {
        caught = e;
        rethrow;
      }
    });
    var got = await send(await start(), '/');
    expect(got, isNot(endsWith('0\r\n\r\n')));
    expect(caught, isStateError);
  });

  test('an uncompressed stream that is not waited for ends with the '
      'response', () async {
    var cancelled = Completer<void>();
    app.get('/', (req, res) async {
      var source = StreamController<List<int>>(onCancel: cancelled.complete);
      res.write('a');
      unawaited(res.addStream(source.stream));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      source.add(utf8.encode('b'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    var got = await send(await start(), '/');
    expect(got, allOf(contains('a\r\n'), contains('b\r\n')));
    expect(got, endsWith('0\r\n\r\n'));
    await cancelled.future.timeout(const Duration(seconds: 5));
  });

  test('abort in a handler returns', () async {
    var closed = Completer<void>();
    app.get('/', (req, res) async {
      req.shutdownHooks.add(closed.complete);
      res.write('part');
      await res.abort(StateError('boom'));
    });
    expect(await send(await start(), '/'), isNot(endsWith('0\r\n\r\n')));
    await closed.future.timeout(const Duration(seconds: 5));
  });

  group('a client that has stopped reading', () {
    var chunk = Uint8List(1 << 20);

    /// Starts the server with half a second that a client may take nothing, also
    /// of a response that failed, for which that is 10.
    Future<AngelHttp> startImpatient() async {
      Duration shorten(Duration d) =>
          d == const Duration(seconds: 10) ? d ~/ 20 : d;
      var http = await runZoned(
        start,
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, d, f) =>
              parent.createTimer(zone, shorten(d), f),
          createPeriodicTimer: (self, parent, zone, d, f) =>
              parent.createPeriodicTimer(zone, shorten(d), f),
        ),
      );
      return http..stallTimeout = const Duration(milliseconds: 500);
    }

    /// Sends a request to [http], whose answer is not read until resumed.
    Future<StreamSubscription<List<int>>> stall(AngelHttp http) async {
      var socket = await connect(
        http,
        'GET / HTTP/1.1\r\nHost: a\r\nAccept-Encoding: gzip\r\n\r\n',
      );
      return socket.listen(null, onError: (_) {})..pause();
    }

    /// Adds a stream to [res], and returns once the client takes no more.
    Future<Future<void>> fill(
      ResponseContext res,
      Completer<void> cancelled,
    ) async {
      var paused = Completer<void>();
      late StreamController<List<int>> source;
      Timer? timer;
      source = StreamController(
        onPause: () {
          timer?.cancel();
          timer = Timer(const Duration(milliseconds: 200), () {
            if (!paused.isCompleted) paused.complete();
          });
        },
        onResume: () {
          timer?.cancel();
          if (!source.isClosed) source.add(chunk);
        },
        onCancel: cancelled.complete,
      );
      var added = res.addStream(source.stream);
      for (var i = 0; i < 20; i++) {
        source.add(chunk);
      }
      await paused.future;
      return added;
    }

    Future<void> connectionsEnd(AngelHttp http) async {
      while (http.server!.connectionsInfo().total > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    const limit = Duration(seconds: 5);

    for (var way in ['abort', 'addError', 'throw', 'close']) {
      for (var compressed in [false, true]) {
        test('is disconnected by $way during '
            '${compressed ? 'a compressed' : 'an uncompressed'} '
            'stream', () async {
          if (compressed) {
            // Its output is as long as its input.
            app.encoders['gzip'] = ZLibEncoder(gzip: true, level: 0);
          }
          var cancelled = Completer<void>(), closed = Completer<void>();
          var ended = Completer<void>();
          app.get('/', (req, res) async {
            req.shutdownHooks.add(closed.complete);
            var added = await fill(res, cancelled);
            added.then((_) => ended.complete(), onError: ended.completeError);
            switch (way) {
              case 'abort':
                await res.abort(StateError('boom'));
              case 'addError':
                res.addError(StateError('boom'));
              case 'throw':
                throw StateError('boom');
            }
          });
          var http = await startImpatient();
          await stall(http);
          await closed.future.timeout(limit);
          await cancelled.future.timeout(limit);
          // The `addStream` of the handler returns.
          await ended.future.timeout(limit);
          await connectionsEnd(http).timeout(limit);
        });
      }
    }

    test('is disconnected by abort after a large write', () async {
      var closed = Completer<void>();
      app.get('/', (req, res) async {
        req.shutdownHooks.add(closed.complete);
        res.add(Uint8List(20 << 20));
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await res.abort(StateError('boom'));
      });
      var http = await startImpatient();
      await stall(http);
      await closed.future.timeout(limit);
      await connectionsEnd(http).timeout(limit);
    });

    test('and a stream added after abort is dropped', () async {
      var ended = Completer<void>();
      app.get('/', (req, res) async {
        await fill(res, Completer());
        await res.abort(StateError('boom'));
        await res.addStream(Stream.value([1]));
        ended.complete();
      });
      await stall(await startImpatient());
      await ended.future.timeout(limit);
    });

    for (var way in [
      'an awaited stream',
      'an awaited compressed stream',
      'an awaited chunk',
      'a buffer',
    ]) {
      test('is disconnected during $way', () async {
        var closed = Completer<void>(), cancelled = Completer<void>();
        if (way.contains('compressed')) {
          app.encoders['gzip'] = ZLibEncoder(gzip: true, level: 0);
        }
        Object? error;
        app.get('/', (req, res) async {
          req.shutdownHooks.add(closed.complete);
          switch (way) {
            case 'a buffer':
              res.useBuffer();
              res.add(Uint8List(40 << 20));
            case 'an awaited chunk':
              await res.addStream(Stream.value(Uint8List(40 << 20)));
            default:
              try {
                await (await fill(res, cancelled));
                // Dropped, with no error.
                res.write('late');
                await res.addStream(Stream.value([1]));
              } catch (e) {
                error = e;
              }
          }
        });
        var http = await startImpatient();
        await stall(http);
        await closed.future.timeout(limit);
        if (way.endsWith('stream')) await cancelled.future.timeout(limit);
        expect(error, isNull);
        await connectionsEnd(http).timeout(limit);
      });
    }

    // Shared, as making them delays the tests that run beside these.
    var large = Uint8List(20 << 20), small = Uint8List(64 << 10);
    var text = 'x' * (20 << 20);

    for (var way in [
      'a value returned',
      'an unbuffered write',
      'many small writes',
      'a compressed write',
      'a small write before a large one',
      'a write of a handler that reads the raw response',
      'a write to the raw response',
      'a flush of the raw response',
    ]) {
      test('is disconnected after $way', () async {
        if (way.contains('compressed')) {
          app.encoders['gzip'] = ZLibEncoder(gzip: true, level: 0);
        }
        app.get('/', (req, res) {
          switch (way) {
            case 'a value returned':
              return text;
            case 'many small writes':
              for (var i = 0; i < 20 << 4; i++) {
                res.add(small);
              }
            case 'a write of a handler that reads the raw response':
              (res as HttpResponseContext).rawResponse.connectionInfo;
              res.add(large);
            case 'a write to the raw response':
              (res as HttpResponseContext).rawResponse.add(large);
            case 'a flush of the raw response':
              return () async {
                while (true) {
                  res.add(Uint8List(32 << 10));
                  await (res as HttpResponseContext).rawResponse.flush();
                }
              }();
            case 'a small write before a large one':
              res
                ..write('a')
                ..add(large);
            default:
              res.add(large);
          }
          return null;
        });
        var http = await startImpatient();
        await stall(http);
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(http.server!.connectionsInfo().total, 1);
        await connectionsEnd(http).timeout(limit);
      });
    }

    for (var buffered in [true, false]) {
      test('is disconnected from ${buffered ? 'buffered' : 'unbuffered'} '
          'small responses to pipelined requests', () async {
        var opened = 0, closed = 0;
        app.get('/', (req, res) {
          opened++;
          req.shutdownHooks.add(() => closed++);
          if (buffered) res.useBuffer();
          res.add(Uint8List(60 << 10));
        });
        var http = await startImpatient();
        var socket = await connect(
          http,
          'GET / HTTP/1.1\r\nHost: a\r\n\r\n' * 1000,
        );
        socket.listen(null, onError: (_) {}).pause();
        await connectionsEnd(http).timeout(limit);
        expect(opened, inExclusiveRange(0, 1000));
        while (closed < opened) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
    }

    test('is not one that is slow to take large writes', () async {
      const size = 24 << 20;
      app.get('/', (req, res) {
        res
          ..add(Uint8List(size ~/ 2))
          ..add(Uint8List(size ~/ 2))
          ..write('end');
      });
      var socket = await connect(
        await startImpatient(),
        'GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n',
      );
      var got = 0, since = 0;
      var last = <int>[];
      await for (var data in socket) {
        got += data.length;
        since += data.length;
        last = [...last.skip(last.length > 20 ? last.length - 20 : 0), ...data];
        if (since > 2 << 20) {
          since = 0;
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      }
      expect(got, greaterThan(size));
      expect(latin1.decode(last), endsWith('end\r\n0\r\n\r\n'));
    });

    test('is waited for without a stallTimeout', () async {
      var closed = false;
      app.get('/', (req, res) async {
        req.shutdownHooks.add(() => closed = true);
        await res.addStream(Stream.value(Uint8List(40 << 20)));
      });
      var http = await startImpatient();
      http.stallTimeout = null;
      var reading = await stall(http);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(closed, isFalse);
      reading.resume();
      while (!closed) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });

    test('is not one that waits for the server', () async {
      app.get('/', (req, res) async {
        Stream<List<int>> events() async* {
          yield 'a'.codeUnits;
          await Future<void>.delayed(const Duration(seconds: 1));
          yield 'b'.codeUnits;
        }

        await res.addStream(events());
      });
      var socket = await connect(
        await startImpatient(),
        'GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n',
      );
      var got = latin1.decode(await socket.expand((data) => data).toList());
      expect(got, endsWith('1\r\na\r\n1\r\nb\r\n0\r\n\r\n'));
    });

    test('has a minute for it by default', () {
      expect(AngelHttp(app).stallTimeout, const Duration(minutes: 1));
    });

    test('is not one that is slow', () async {
      const size = 24 << 20;
      app.get('/', (req, res) async {
        // One chunk, of which the client takes parts.
        unawaited(res.addStream(Stream.value(Uint8List(size))));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      var http = await startImpatient();
      var socket = await connect(
        http,
        'GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n',
      );
      var got = 0, since = 0;
      var last = <int>[];
      await for (var data in socket) {
        got += data.length;
        since += data.length;
        last = data;
        if (since > 2 << 20) {
          since = 0;
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      }
      expect(got, greaterThan(size));
      expect(latin1.decode(last), endsWith('0\r\n\r\n'));
    });
  });

  group('a large write', () {
    test('is sent before a stream added after it, and what follows', () async {
      app.get('/', (req, res) async {
        res.add(Uint8List(1 << 20)..fillRange(0, 1 << 20, 97));
        res.write('b');
        await res.addStream(Stream.value('c'.codeUnits));
        res.write('d');
      });
      var http = await start();
      var client = HttpClient();
      addTearDown(() => client.close(force: true));
      var rs = await (await client.getUrl(http.uri)).close();
      var body = await latin1.decodeStream(rs);
      expect(body.length, (1 << 20) + 3);
      expect(body, endsWith('abcd'));
    });

    for (var way in [
      'flush',
      'an unawaited flush',
      'write',
      'addStream',
      'close',
      'detach',
      'detach and addStream',
    ]) {
      test('can be followed by $way of the raw response', () async {
        app.get('/', (req, res) async {
          res.add(Uint8List(1 << 20));
          if (way.startsWith('detach')) {
            var raw = await res.detach() as HttpResponse;
            if (way == 'detach') {
              raw.write('b');
              await raw.flush();
            } else {
              await raw.addStream(Stream.value('b'.codeUnits));
            }
            raw.write('c');
            await raw.close();
            return;
          }
          var raw = (res as HttpResponseContext).rawResponse;
          switch (way) {
            case 'flush':
              await raw.flush();
              res.write('b');
            case 'an unawaited flush':
              unawaited(raw.flush());
              res.write('b');
            case 'write':
              raw.write('b');
            case 'addStream':
              await raw.addStream(Stream.value('b'.codeUnits));
            case 'close':
              raw.write('bc');
              return raw.close();
          }
          res.write('c');
        });
        var http = await start();
        var client = HttpClient();
        addTearDown(() => client.close(force: true));
        var rs = await (await client.getUrl(http.uri)).close();
        var body = await latin1.decodeStream(rs);
        expect(body.length, (1 << 20) + 2);
        expect(body, endsWith('bc'));
        expect(logged.where((r) => r.level >= Level.WARNING), isEmpty);
      });
    }
  });

  group('a client that uploads for longer than the stallTimeout', () {
    for (var way in ['unbuffered', 'buffered', 'large', 'stream', 'empty']) {
      for (var chunked in [false, true]) {
        test('gets an answer that is $way, '
            '${chunked ? 'chunked' : 'of known length'}', () async {
          app.post('/', (req, res) async {
            res.statusCode = 401;
            switch (way) {
              case 'unbuffered':
                res.write('no');
              case 'buffered':
                res
                  ..useBuffer()
                  ..write('no');
              case 'large':
                res.add(Uint8List(1 << 20));
              case 'stream':
                await res.addStream(Stream.value('no'.codeUnits));
              case 'empty':
                await res.close();
            }
          });
          var http = await start();
          http.stallTimeout = const Duration(milliseconds: 300);
          var socket = await connect(
            http,
            'POST / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n'
            '${chunked ? 'Transfer-Encoding: chunked' : 'Content-Length: 10'}'
            '\r\n\r\n',
          );
          var got = socket.expand((data) => data).toList();
          for (var i = 0; i < 10; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
            socket.write(chunked ? '1\r\na\r\n' : 'a');
          }
          if (chunked) socket.write('0\r\n\r\n');
          var text = latin1.decode(await got);
          expect(text, startsWith('HTTP/1.1 401 '));
          if (way != 'empty' && way != 'large') expect(text, contains('no'));
          if (way == 'large') expect(text.length, greaterThan(1 << 20));
        });
      }
    }

    test('is still disconnected if it then takes nothing', () async {
      app.post('/', (req, res) => 'x' * (20 << 20));
      var http = await start();
      http.stallTimeout = const Duration(milliseconds: 300);
      var socket = await connect(
        http,
        'POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 1\r\n\r\n',
      );
      socket.listen(null, onError: (_) {}).pause();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(http.server!.connectionsInfo().total, 1);
      socket.write('a');
      var until = DateTime.now().add(const Duration(seconds: 5));
      while (http.server!.connectionsInfo().total > 0) {
        expect(DateTime.now().isBefore(until), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
  });

  group('a stream that was listened to already', () {
    Stream<List<int>> used() =>
        (StreamController<List<int>>()..stream.drain<void>()).stream;

    for (var useZone in [false, true]) {
      for (var compressed in [false, true]) {
        for (var caught in [false, true]) {
          test('fails addStream, ${caught ? 'caught' : 'uncaught'}, '
              '${compressed ? 'compressed' : 'uncompressed'}, '
              'useZone: $useZone', () async {
            if (compressed) app.encoders['gzip'] = gzip.encoder;
            var closed = Completer<void>();
            Object? error;
            app.get('/', (req, res) async {
              req.shutdownHooks.add(closed.complete);
              res.write('a');
              try {
                await res.addStream(used());
              } catch (e) {
                error = e;
                if (!caught) rethrow;
              }
              res.write('b');
              await res.addStream(Stream.value(utf8.encode('c')));
            });
            var http = AngelHttp(app, useZone: useZone);
            await http.startServer();
            addTearDown(http.close);
            var socket = await connect(
              http,
              'GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n'
              'Accept-Encoding: gzip\r\n\r\n',
            );
            var bytes = await socket
                .expand((data) => data)
                .toList()
                .timeout(const Duration(seconds: 5));
            await closed.future.timeout(const Duration(seconds: 5));
            expect(error, isStateError);
            var got = latin1.decode(bytes);
            expect(got.endsWith('0\r\n\r\n'), caught);
            if (caught && !compressed) {
              expect(got, endsWith('a\r\n1\r\nb\r\n1\r\nc\r\n0\r\n\r\n'));
            }
          });
        }
      }
    }

    test('fails addStream, over HTTP/2', () async {
      Object? error;
      app.get('/', (req, res) async {
        res.write('a');
        try {
          await res.addStream(used());
        } catch (e) {
          error = e;
        }
        res.write('b');
        await res.addStream(Stream.value(utf8.encode('c')));
        res.write('d');
      });
      var connection = await http2(['h2'], ['h2']);
      var stream = connection.makeRequest([
        Header.ascii(':method', 'GET'),
        Header.ascii(':path', '/'),
        Header.ascii(':scheme', 'https'),
        Header.ascii(':authority', 'localhost'),
      ], endStream: true);
      var messages = await stream.incomingMessages.toList().timeout(
        const Duration(seconds: 5),
      );
      expect(error, isStateError);
      expect(
        ascii.decode([
          for (var m in messages.whereType<DataStreamMessage>()) ...m.bytes,
        ]),
        'abcd',
      );
    });
  });

  for (var status in [204, 304]) {
    test('a status of $status set once the body has begun ends the '
        'response', () async {
      app.get('/', (req, res) async {
        res.write('hi');
        res.statusCode = status;
        await res.close();
      });
      var got = await send(await start(), '/');
      expect(got, startsWith('HTTP/1.1 200'));
      expect(got, endsWith('hi\r\n0\r\n\r\n'));
    });
  }

  for (var buffered in [false, true]) {
    test('an error page of ${buffered ? 'a' : 'an un'}buffered response has no '
        'header that the error handler removes', () async {
      app
        ..errorHandler = (e, req, res) {
          res.headers
            ..remove('cache-control')
            ..remove('x-frame-options');
          res.write('error');
        }
        ..get('/', (req, res) {
          if (buffered) res.useBuffer();
          res.headers
            ..['cache-control'] = 'public, max-age=999'
            ..['x-frame-options'] = 'DENY'
            ..['x-kept'] = 'yes'
            ..['content-length'] = 'abc';
          res.write('secret');
        });
      var got = (await send(await start(), '/')).toLowerCase();
      expect(got, startsWith('http/1.1 500'));
      expect(got, isNot(contains('cache-control')));
      expect('x-kept: yes'.allMatches(got), hasLength(1));
      // The default of the server, again.
      expect(got, contains('x-frame-options: sameorigin'));
      expect('x-frame-options'.allMatches(got), hasLength(1));
    });
  }
}
