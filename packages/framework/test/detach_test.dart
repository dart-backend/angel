import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

/// A response with nothing sent, whose headers cannot be set.
class _UnanswerableResponse implements HttpResponse {
  @override
  int statusCode = 200;

  @override
  Duration? deadline;

  @override
  final List<Cookie> cookies = [];

  @override
  HttpHeaders get headers => throw const HttpException('No headers.');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late AngelHttp http;

  setUp(() async {
    var app = Angel();
    http = AngelHttp(app);

    app.get('/detach', (req, res) async {
      if (res is HttpResponseContext) {
        var io = res.detach();
        io.write('Hey!');
        await io.close();
      } else {
        throw StateError('This endpoint only supports HTTP/1.1.');
      }
    });
  });

  tearDown(() => http.close());

  test('detach response', () async {
    var rq = MockHttpRequest('GET', Uri.parse('/detach'));
    await rq.close();
    var rs = rq.response;
    await http.handleRequest(rq);
    var body = await rs.transform(utf8.decoder).join();
    expect(body, 'Hey!');
  });

  test('the request of a detached response stays open, until its handler '
      'closes it', () async {
    var app = Angel();
    var hooks = <String>[];
    var closed = Completer<void>();
    app.get('/rooms/:room', (req, res) {
      req.shutdownHooks.add(() => hooks.add('ran'));
      var io = (res as HttpResponseContext).detach();
      // After the handlers have run, as a WebSocket or an event stream.
      Timer(const Duration(milliseconds: 100), () async {
        io.write(
          'auth=${req.headers?.value('authorization')} '
          'room=${req.params['room']} hooks=$hooks',
        );
        await io.close();
        await req.close();
        closed.complete();
      });
      return false;
    });
    var driver = AngelHttp(app, useZone: false);
    var server = await driver.startServer();
    var client = HttpClient();
    try {
      var rq = await client.get('127.0.0.1', server.port, '/rooms/lobby');
      rq.headers.set('authorization', 'Bearer x');
      var rs = await rq.close();
      expect(
        await rs.transform(utf8.decoder).join(),
        'auth=Bearer x room=lobby hooks=[]',
      );
      await closed.future.timeout(const Duration(seconds: 3));
      expect(hooks, ['ran']);
    } finally {
      client.close();
      await driver.close();
    }
  });

  test('the request of a detached response is closed if its handler then '
      'fails', () async {
    var app = Angel();
    var closed = Completer<void>();
    app.get('/fails', (req, res) {
      req.shutdownHooks.add(() {
        if (!closed.isCompleted) closed.complete();
      });
      var io = (res as HttpResponseContext).detach();
      io.close();
      throw StateError('Failed after detaching.');
    });
    var driver = AngelHttp(app, useZone: false);
    var server = await driver.startServer();
    var client = HttpClient();
    try {
      var rq = await client.get('127.0.0.1', server.port, '/fails');
      await (await rq.close()).drain<void>();
      await closed.future.timeout(const Duration(seconds: 3));
    } finally {
      client.close();
      await driver.close();
    }
  });

  group('a buffered response that is detached', () {
    late Angel app;
    late AngelHttp driver;
    late List<String> finalized;
    late Completer<void> closed;

    setUp(() {
      app = Angel();
      finalized = [];
      closed = Completer<void>();
      app.responseFinalizers.add((req, res) {
        finalized.add('${req.uri}');
        res.headers['x-finalized'] = 'yes';
      });
      app.fallback((req, res) {
        res.useBuffer();
        res.write('buffered, not sent');
        return true;
      });
      driver = AngelHttp(app, useZone: false);
    });

    tearDown(() => driver.close());

    /// Detaches the response, and writes it after the handlers have run, as
    /// a WebSocket does; with [error], writes it, then fails with it.
    void detaching(String path, [Object? error]) {
      app.get(path, (req, res) async {
        req.shutdownHooks.add(closed.complete);
        var io = (res as HttpResponseContext).detach();
        if (error != null) {
          io.write('Hey!');
          await io.close();
          throw error;
        }
        Timer(const Duration(milliseconds: 50), () async {
          io.write('Hey!');
          await io.close();
          await req.close();
        });
        return false;
      });
    }

    Future<HttpClientResponse> get(String path) async {
      var server = await driver.startServer();
      var client = HttpClient();
      addTearDown(client.close);
      return (await client.get('127.0.0.1', server.port, path)).close();
    }

    test('is not finalized or written to, once its handler returns', () async {
      detaching('/returns');
      var rs = await get('/returns');
      expect(await rs.transform(utf8.decoder).join(), 'Hey!');
      expect(rs.headers.value('x-finalized'), isNull);
      expect(finalized, isEmpty);
      await closed.future.timeout(const Duration(seconds: 3));
    });

    test('is not finalized or written to, once its handler fails, and its '
        'request is closed', () async {
      detaching('/fails', StateError('Failed after detaching.'));
      var rs = await get('/fails');
      expect(await rs.transform(utf8.decoder).join(), 'Hey!');
      expect(rs.headers.value('x-finalized'), isNull);
      expect(finalized, isEmpty);
      await closed.future.timeout(const Duration(seconds: 3));
    });
  });

  group('a response detached by a handler that returns a value', () {
    for (var (name, value) in <(String, Object)>[
      ('a string', 'started'),
      ('a map', {'started': true}),
      ('true', true),
    ]) {
      test('is left to the handler, of $name', () async {
        var app = Angel();
        var driver = AngelHttp(app);
        var client = HttpClient();
        addTearDown(() async {
          client.close(force: true);
          await driver.close();
        });
        var closed = false, later = 0;
        app.get('/', (req, res) async {
          req.shutdownHooks.add(() => closed = true);
          var io = (res as HttpResponseContext).detach()..write('a');
          await io.flush();
          Timer(const Duration(milliseconds: 50), () async {
            expect(closed, isFalse);
            io.write('b');
            await io.close();
            await req.close();
          });
          return value;
        });
        app.fallback((req, res) => later++);
        var server = await driver.startServer();
        var rs = await (await client.get(
          '127.0.0.1',
          server.port,
          '/',
        )).close();
        expect(await rs.transform(utf8.decoder).join(), 'ab');
        expect(later, 0);
      });
    }
  });

  group('a response detached by a handler', () {
    late Angel app;
    late AngelHttp driver;
    late List<String> events;

    setUp(() {
      events = [];
      app = Angel(
        logger: Logger.detached('test')
          ..onRecord
              .where((record) => record.level >= Level.WARNING)
              .listen((record) => events.add('logged ${record.message}')),
      );
      driver = AngelHttp(app);
    });

    tearDown(() => driver.close());

    for (var (name, wrap) in <(String, Object Function(WebSocket))>[
      ('its WebSocket', (socket) => socket),
      (
        'a function that returns it',
        (socket) =>
            () => socket,
      ),
    ]) {
      test('that returns $name is left to it, and its request open', () async {
        var closed = Completer<void>();
        app.get('/', (req, res) async {
          req.shutdownHooks.add(() {
            events.add('closed');
            closed.complete();
          });
          (res as HttpResponseContext).detach();
          var socket = await WebSocketTransformer.upgrade(
            (req as HttpRequestContext).rawRequest!,
          );
          socket.listen((message) {
            events.add('echoed');
            socket.add(message);
          }, onDone: req.close);
          return wrap(socket);
        });
        var server = await driver.startServer();
        var client = await WebSocket.connect('ws://127.0.0.1:${server.port}/');
        var messages = StreamIterator(client);
        for (var message in ['a', 'b']) {
          client.add(message);
          expect(await messages.moveNext(), isTrue);
          expect(messages.current, message);
        }
        await client.close();
        await closed.future.timeout(const Duration(seconds: 5));
        expect(events, ['echoed', 'echoed', 'closed']);
      });
    }

    test('has the Future that it returns awaited, whose error closes its '
        'request', () async {
      app.get('/', (req, res) {
        req.shutdownHooks.add(() => events.add('closed'));
        (res as HttpResponseContext).detach();
        return Future<void>.delayed(Duration.zero, () {
          events.add('failed');
          throw StateError('late');
        });
      });
      var rq = MockHttpRequest('GET', Uri.parse('/'));
      await rq.close();
      await driver.handleRequest(rq);
      expect(events.first, 'failed');
      expect(events, contains('closed'));
    });

    test('already, has the result of a later one, as of a guard of a '
        'WebSocket', () async {
      var results = <Object?>[];
      app.get('/', (req, res) async {
        var io = (res as HttpResponseContext).detach();
        for (var guard in <RequestHandler>[
          (req, res) => true,
          (req, res) async => false,
        ]) {
          results.add(await app.getHandlerResult(guard, req, res));
        }
        await io.close();
        await req.close();
      });
      var rq = MockHttpRequest('GET', Uri.parse('/'));
      await rq.close();
      await driver.handleRequest(rq);
      expect(results, [true, false]);
    });

    test('already, continues after a handler that returns true, also in '
        'chain, ioc and around', () async {
      bool yes(RequestContext req, ResponseContext res) => true;
      bool no(RequestContext req, ResponseContext res) => false;
      RequestHandler contained(Object? result) =>
          ioc(() => result, injection: const InjectionRequest.constant());
      var pass = around((req, res, next) => next());
      var guards = <String, (RequestHandler, bool)>{
        'plain': (yes, true),
        'plain, refusing': (no, false),
        'plain, of a value': ((req, res) => 'value', false),
        'chain': (chain([yes, yes]), true),
        'chain, refusing first': (chain([no, yes]), false),
        'chain, refusing last': (chain([yes, no]), false),
        'chain, of a value': (chain([(req, res) => 'value', yes]), false),
        'chain in chain': (
          chain([
            chain([yes]),
            yes,
          ]),
          true,
        ),
        'chain with around': (chain([pass, yes]), true),
        'chain with around, refusing': (chain([pass, no]), false),
        'ioc': (contained(true), true),
        'ioc, refusing': (contained(false), false),
        'ioc in chain': (chain([contained(true), yes]), true),
      };
      var results = <String, Object?>{};
      var executed = <String, Object?>{};
      app.get('/', (req, res) async {
        var io = (res as HttpResponseContext).detach();
        for (var MapEntry(key: name, value: (guard, _)) in guards.entries) {
          results[name] = await app.getHandlerResult(guard, req, res) == true;
          executed[name] = await app.executeHandler(guard, req, res);
        }
        await io.close();
        await req.close();
      });
      var rq = MockHttpRequest('GET', Uri.parse('/'));
      await rq.close();
      await driver.handleRequest(rq);
      var expected = guards.map((name, guard) => MapEntry(name, guard.$2));
      expect(results, expected);
      expect(executed, expected);
      expect(await rq.response.transform(utf8.decoder).join(), isEmpty);
    });

    for (var (name, wrap)
        in <(String, RequestHandler Function(RequestHandler))>[
          ('a handler', (handler) => handler),
          ('chain', (handler) => chain([handler])),
        ]) {
      test('by a handler of around, runs no $name after it', () async {
        var ran = <String>[];
        app.get(
          '/',
          chain([
            around((req, res, next) async {
              var io = (res as HttpResponseContext).detach();
              await next();
              await io.close();
              await req.close();
            }),
            wrap((req, res) {
              ran.add('chained');
              return true;
            }),
          ]),
        );
        app
            .chain([
              around((req, res, next) async {
                var io = (res as HttpResponseContext).detach();
                await next();
                await io.close();
                await req.close();
              }),
            ])
            .get(
              '/piped',
              wrap((req, res) {
                ran.add('piped');
                return true;
              }),
            );
        for (var path in ['/', '/piped']) {
          var rq = MockHttpRequest('GET', Uri.parse(path));
          await rq.close();
          await driver.handleRequest(rq);
        }
        expect(ran, isEmpty);
      });
    }
  });

  group('a response detached by a handler that then fails', () {
    late Angel app;
    late AngelHttp driver;
    late HttpClient client;

    setUp(() {
      app = Angel();
      driver = AngelHttp(app, useZone: false);
      client = HttpClient();
    });

    tearDown(() async {
      client.close(force: true);
      await driver.close();
    });

    Future<HttpClientResponse> get(String path) async {
      var server = await driver.startServer();
      return (await client.get('127.0.0.1', server.port, path)).close();
    }

    test('is answered with a 500, of nothing sent', () async {
      app.get('/nothing', (req, res) {
        (res as HttpResponseContext).detach();
        throw StateError('Failed before writing.');
      });
      var rs = await get('/nothing').timeout(const Duration(seconds: 3));
      expect(rs.statusCode, 500);
      expect(
        await rs.transform(utf8.decoder).join(),
        '500 Internal Server Error',
      );
    });

    test('is answered with a 500 of its own, of a content length set for '
        'the body it meant', () async {
      app.get('/length', (req, res) {
        (res as HttpResponseContext).detach().contentLength = 1000;
        throw StateError('Failed before writing.');
      });
      var rs = await get('/length').timeout(const Duration(seconds: 3));
      expect(rs.statusCode, 500);
      expect(
        await rs.transform(utf8.decoder).join(),
        '500 Internal Server Error',
      );
    });

    test('is answered with a 500 of its own, of an encoding set for the '
        'body it meant', () async {
      app.get('/gzip', (req, res) {
        (res as HttpResponseContext).detach().headers.set(
          'content-encoding',
          'gzip',
        );
        throw StateError('Failed before writing.');
      });
      var rs = await get('/gzip').timeout(const Duration(seconds: 3));
      expect(rs.statusCode, 500);
      expect(
        await rs.transform(utf8.decoder).join(),
        '500 Internal Server Error',
      );
    });

    test('is answered with a 500 without what the handler set, with the '
        'server\'s defaults, and not to be cached', () async {
      app.get('/headers', (req, res) {
        (res as HttpResponseContext).detach()
          ..headers.set('cache-control', 'public, max-age=3600')
          ..headers.set('x-upstream', 'yes')
          ..cookies.add(Cookie('session', 'abc'));
        throw StateError('Failed before writing.');
      });
      app.get('/ok', (req, res) => 'ok');
      var server = await driver.startServer();
      // Set after a response, as the server's defaults are read as they are.
      await (await (await client.get(
        '127.0.0.1',
        server.port,
        '/ok',
      )).close()).drain<void>();
      server.defaultResponseHeaders.set('x-default', 'kept');
      var rs = await (await client.get(
        '127.0.0.1',
        server.port,
        '/headers',
      )).close().timeout(const Duration(seconds: 3));
      expect(rs.statusCode, 500);
      expect(rs.headers.value('cache-control'), 'no-store');
      expect(rs.headers.value('x-upstream'), isNull);
      expect(rs.cookies, isEmpty);
      expect(rs.headers.value('x-default'), 'kept');
      expect(rs.headers.value('x-content-type-options'), 'nosniff');
      await rs.drain<void>();
    });

    test('of a server not of the driver, keeps that server\'s '
        'defaults', () async {
      app.get('/other', (req, res) {
        (res as HttpResponseContext).detach().headers.set('x-upstream', 'yes');
        throw StateError('Failed before writing.');
      });
      var other = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => other.close(force: true));
      other.defaultResponseHeaders.set('x-default', 'kept');
      other.listen(driver.handleRequest);
      var rs = await (await client.get(
        '127.0.0.1',
        other.port,
        '/other',
      )).close().timeout(const Duration(seconds: 3));
      expect(rs.statusCode, 500);
      expect(rs.headers.value('x-upstream'), isNull);
      expect(rs.headers.value('x-default'), 'kept');
      await rs.drain<void>();
    });

    for (var started in [false, true]) {
      test(
        'of a server not of the driver, ${started ? 'which has its own, ' : ''}'
        'has the defaults set since its first response',
        () async {
          app
            ..get('/ok', (req, res) => 'ok')
            ..get('/other', (req, res) {
              (res as HttpResponseContext).detach();
              throw StateError('Failed before writing.');
            });
          if (started) {
            var own = await driver.startServer('127.0.0.1', 0);
            own.defaultResponseHeaders.set('x-own', 'yes');
          }
          var other = await HttpServer.bind('127.0.0.1', 0);
          addTearDown(() => other.close(force: true));
          other.defaultResponseHeaders.set('x-default', 'old');
          other.listen(driver.handleRequest);
          Future<HttpClientResponse> get(String path) async {
            var rq = await client.get('127.0.0.1', other.port, path);
            var rs = await rq.close().timeout(const Duration(seconds: 3));
            await rs.drain<void>();
            return rs;
          }

          expect((await get('/ok')).statusCode, 200);
          other.defaultResponseHeaders
            ..set('x-default', 'new')
            ..set('x-later', 'yes');
          var rs = await get('/other');
          expect(rs.statusCode, 500);
          expect(rs.headers.value('x-default'), 'new');
          expect(rs.headers.value('x-later'), 'yes');
          expect(rs.headers.value('x-own'), isNull);
        },
      );
    }

    /// What a server on [port] answers a GET of [path] over HTTP/1.0 with,
    /// until it closes the connection.
    Future<String> get10(int port, String path) async {
      var socket = await Socket.connect('127.0.0.1', port);
      try {
        socket.write('GET $path HTTP/1.0\r\n\r\n');
        return await utf8.decoder
            .bind(socket)
            .join()
            .timeout(const Duration(seconds: 3));
      } finally {
        socket.destroy();
      }
    }

    test('over HTTP/1.0 is answered with a 500, after a response over '
        'HTTP/1.1, of a server not of the driver', () async {
      app
        ..get('/ok', (req, res) => 'ok')
        ..get('/old', (req, res) {
          (res as HttpResponseContext).detach();
          throw StateError('Failed before writing.');
        });
      var other = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => other.close(force: true));
      other.listen(driver.handleRequest);
      await (await (await client.get(
        '127.0.0.1',
        other.port,
        '/ok',
      )).close()).drain<void>();
      var answer = await get10(other.port, '/old');
      expect(answer, startsWith('HTTP/1.0 500 '));
      expect(answer, endsWith('500 Internal Server Error'));
      expect(answer.toLowerCase(), isNot(contains('transfer-encoding')));
    });

    test('has its connection closed, if it cannot be answered', () async {
      var response = _UnanswerableResponse();
      await driver.endFailedDetachedResponse(response, StateError('Failed.'));
      expect(response.deadline, Duration.zero);
    });

    test('is aborted, partly sent', () async {
      app.get('/partial', (req, res) async {
        var io = (res as HttpResponseContext).detach();
        // Chunked, so that a close would end it as if complete.
        io.write('part');
        await io.flush();
        throw StateError('Failed while writing.');
      });
      var rs = await get('/partial').timeout(const Duration(seconds: 3));
      expect(rs.statusCode, 200);
      await expectLater(
        rs.transform(utf8.decoder).join().timeout(const Duration(seconds: 3)),
        throwsA(isA<HttpException>()),
      );
    });

    for (var busy in ['a stream is added to it', 'it is flushed']) {
      test('is aborted, while $busy', () async {
        var cancelled = Completer<void>();
        var source = StreamController<List<int>>(onCancel: cancelled.complete);
        app.get('/busy', (req, res) async {
          var io = (res as HttpResponseContext).detach()..bufferOutput = false;
          if (busy == 'it is flushed') {
            io.write('part');
            unawaited(io.flush());
          } else {
            unawaited(io.addStream(source.stream));
            source.add(utf8.encode('part'));
            // Until it is sent.
            await Future<void>.delayed(const Duration(milliseconds: 30));
          }
          throw StateError('Failed while sending.');
        });
        var rs = await get('/busy').timeout(const Duration(seconds: 3));
        expect(rs.statusCode, 200);
        await expectLater(
          rs.transform(utf8.decoder).join().timeout(const Duration(seconds: 3)),
          throwsA(isA<HttpException>()),
        );
        if (busy != 'it is flushed') {
          await cancelled.future.timeout(const Duration(seconds: 3));
        }
      });
    }

    test('is left to finish sending, once its close is called, though it is '
        'long, and the client slow', () async {
      app.get('/long', (req, res) {
        var io = (res as HttpResponseContext).detach();
        io.add(List.filled(5000000, 65));
        unawaited(io.close());
        throw StateError('Failed while closing.');
      });
      var rs = await get('/long').timeout(const Duration(seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      var length = 0;
      await rs
          .forEach((chunk) => length += chunk.length)
          .timeout(const Duration(seconds: 5));
      expect(length, 5000000);
    });

    test('is left as it is, once a WebSocket took its socket', () async {
      app.get('/ws', (req, res) async {
        (res as HttpResponseContext).detach();
        var ws = await WebSocketTransformer.upgrade(
          (req as HttpRequestContext).rawRequest!,
        );
        Timer(const Duration(milliseconds: 100), () async {
          ws.add('hello');
          await ws.close();
        });
        throw StateError('Failed after upgrading.');
      });
      var server = await driver.startServer();
      var ws = await WebSocket.connect('ws://127.0.0.1:${server.port}/ws');
      expect(await ws.toList().timeout(const Duration(seconds: 3)), ['hello']);
    });

    test('is left as it is, once closed', () async {
      app.get('/closed', (req, res) async {
        var io = (res as HttpResponseContext).detach();
        io.write('done');
        await io.close();
        throw StateError('Failed after closing.');
      });
      var rs = await get('/closed').timeout(const Duration(seconds: 3));
      expect(rs.statusCode, 200);
      expect(await rs.transform(utf8.decoder).join(), 'done');
    });

    test(
      'is left as it is, once its close is called, though not awaited',
      () async {
        // dart:io sends the headers as close is called, so the 500 is not
        // set over them.
        app.get('/closing', (req, res) {
          var io = (res as HttpResponseContext).detach();
          io.write('done');
          unawaited(io.close());
          throw StateError('Failed while closing.');
        });
        var rs = await get('/closing').timeout(const Duration(seconds: 3));
        expect(rs.statusCode, 200);
        expect(await rs.transform(utf8.decoder).join(), 'done');
      },
    );
  });

  group('in the zone of its request', () {
    late Angel app;
    late AngelHttp driver;
    late HttpClient client;
    late List<String> logged;

    setUp(() {
      app = Angel(logger: Logger.detached('detach'));
      logged = [];
      app.logger.onRecord.listen((r) => logged.add('${r.message}: ${r.error}'));
      driver = AngelHttp(app);
      client = HttpClient();
    });

    tearDown(() async {
      client.close(force: true);
      await driver.close();
    });

    Future<HttpClientResponse> get(String path) async {
      var server = await driver.startServer();
      return (await client.get('127.0.0.1', server.port, path)).close();
    }

    test('an error left by a handler that detached, once it has run, is '
        'logged, and closes neither the request nor the response', () async {
      var events = <String>[];
      app.get('/stream/:room', (req, res) async {
        req.shutdownHooks.add(() => events.add('closed'));
        var io = (res as HttpResponseContext).detach();
        io.write('a,');
        await io.flush();
        // As an unawaited future a WebSocket's action starts, that fails.
        Timer(
          const Duration(milliseconds: 20),
          () => throw StateError('A stray error.'),
        );
        Timer(const Duration(milliseconds: 100), () async {
          io.write('b:${req.params['room']}');
          events.add('written');
          await io.close();
          await req.close();
        });
        return false;
      });
      var rs = await get('/stream/lobby');
      expect(
        await rs
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 3)),
        'a,b:lobby',
      );
      expect(events, ['written', 'closed']);
      expect(
        logged,
        contains(
          allOf(contains('detached, of what its handler'), contains('stray')),
        ),
      );
    });

    for (var (name, start) in [
      (
        'just after it returns',
        (void Function() fail) => scheduleMicrotask(fail),
      ),
      (
        'while it still runs',
        (void Function() fail) => Timer(Duration.zero, fail),
      ),
    ]) {
      test('an error left by a handler that detached, $name, is logged, and '
          'closes neither the request nor the response', () async {
        var events = <String>[];
        var stray = Completer<void>();
        app.get('/ws', (req, res) async {
          req.shutdownHooks.add(() => events.add('closed'));
          var io = (res as HttpResponseContext).detach();
          io.write('a,');
          await io.flush();
          // As a WebSocket server's handling of the client, started in a
          // microtask, that fails.
          start(() {
            stray.complete();
            throw StateError('A stray error.');
          });
          if (name == 'while it still runs') {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
          Timer(const Duration(milliseconds: 100), () async {
            io.write('b');
            events.add('written');
            await io.close();
            await req.close();
          });
          return false;
        });
        var rs = await get('/ws');
        expect(
          await rs
              .transform(utf8.decoder)
              .join()
              .timeout(const Duration(seconds: 3)),
          'a,b',
        );
        await stray.future;
        expect(events, ['written', 'closed']);
        expect(
          logged,
          contains(
            allOf(contains('detached, of what its handler'), contains('stray')),
          ),
        );
      });
    }

    test('an error left by a handler just before it detaches is logged, and '
        'closes neither the request nor the response', () async {
      var events = <String>[];
      app.get('/before', (req, res) async {
        req.shutdownHooks.add(() => events.add('closed'));
        scheduleMicrotask(() => throw StateError('A stray error.'));
        // Until the error is caught, but not yet answered.
        await Future<void>.value();
        await Future<void>.value();
        expect(res.isDetached, isFalse);
        var io = (res as HttpResponseContext).detach()..write('a,');
        await io.flush();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        io.write('b');
        events.add('written');
        await io.close();
        await req.close();
      });
      var rs = await get('/before');
      expect(
        await rs
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 3)),
        'a,b',
      );
      expect(events, ['written', 'closed']);
      expect(
        logged,
        contains(
          allOf(contains('detached, of what its handler'), contains('stray')),
        ),
      );
    });

    test('an error left by a handler that did not detach is handled as '
        'before', () async {
      var stray = Completer<void>();
      app.get('/plain', (req, res) {
        Timer(const Duration(milliseconds: 20), () {
          stray.complete();
          throw StateError('A stray error.');
        });
        return 'done';
      });
      var rs = await get('/plain');
      expect(await rs.transform(utf8.decoder).join(), '"done"');
      await stray.future;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(logged, contains(contains('stray')));
      expect(logged, isNot(contains(contains('detached'))));
    });

    test('a handler that fails once it detached still has its response '
        'ended', () async {
      app.get('/fails', (req, res) {
        (res as HttpResponseContext).detach();
        throw StateError('Failed before writing.');
      });
      var rs = await get('/fails').timeout(const Duration(seconds: 3));
      expect(rs.statusCode, 500);
    });

    test('a handler that fails later once it detached still has its '
        'response ended, and its request closed', () async {
      var closed = Completer<void>();
      app.get('/later', (req, res) async {
        req.shutdownHooks.add(closed.complete);
        (res as HttpResponseContext).detach();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        throw StateError('Failed later.');
      });
      var rs = await get('/later').timeout(const Duration(seconds: 3));
      expect(rs.statusCode, 500);
      await closed.future.timeout(const Duration(seconds: 3));
      expect(logged, isNot(contains(contains('detached, of what'))));
    });
  });
}
