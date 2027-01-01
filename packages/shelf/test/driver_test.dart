@Timeout(Duration(seconds: 20))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_shelf/angel3_shelf.dart';
import 'package:file/local.dart';
import 'package:logging/logging.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:test/test.dart';

class _Pages extends Controller {
  _Pages() : super(expose: const Expose('/pages', as: 'pages'));

  @override
  Future<void> configureRoutes(Router<RequestHandler> router) async {
    routeMappings['show'] = router.get('/:id', (req, res) => 'page');
  }
}

/// The routes, the shutdown and the connections of an [AngelShelf].
void main() {
  late Angel app;

  setUp(() => app = Angel(logger: Logger.detached('shelf')));

  shelf.Request get(String path) =>
      shelf.Request('GET', Uri.parse('http://localhost$path'));

  Future<String> read(FutureOr<shelf.Response> response) async =>
      (await response).readAsString().timeout(const Duration(seconds: 5));

  group('routes added after the driver', () {
    late AngelShelf driver;
    late shelf.Handler middleware;

    setUp(() {
      app.get('/before', (req, res) => 'before');
      driver = AngelShelf(app);
      middleware = driver.middleware((_) => shelf.Response.ok('inner'));
      app.get('/after', (req, res) => 'after');
    });

    test('are answered', () async {
      expect(await read(middleware(get('/before'))), '"before"');
      expect(await read(middleware(get('/after'))), '"after"');
      expect(await read(middleware(get('/other'))), 'inner');
      expect((await driver.handler(get('/other'))).statusCode, 404);
    });

    test('are answered, if added after a request', () async {
      expect(await read(middleware(get('/later'))), 'inner');
      app.get('/later', (req, res) => 'later');
      expect(await read(middleware(get('/later'))), '"later"');
      expect(await read(middleware(get('/other'))), 'inner');
    });

    test('can pass a request on', () async {
      app.get('/passed', (req, res) => true);
      expect(await read(middleware(get('/passed'))), 'inner');
    });

    test('are answered by two drivers of the app', () async {
      var other = AngelShelf(app);
      app.get('/later', (req, res) => 'later');
      await read(middleware(get('/later')));
      var routes = app.routes.length;
      for (var i = 0; i < 3; i++) {
        expect(await read(other.handler(get('/later'))), '"later"');
        expect(await read(middleware(get('/later'))), '"later"');
      }
      expect(app.routes, hasLength(routes));
    });

    test('and an app that was optimized first, pass requests on', () async {
      app = Angel(
        logger: Logger.detached('shelf'),
        environment: AngelEnvironment('production'),
      );
      app
        ..get('/hi', (req, res) => 'hi')
        ..get('/passed', (req, res) => true)
        ..optimizeForProduction();
      driver = AngelShelf(app, notFound: () => shelf.Response(410));
      middleware = driver.middleware((_) => shelf.Response.ok('inner'));
      for (var i = 0; i < 2; i++) {
        expect(await read(middleware(get('/hi'))), '"hi"');
        expect(await read(middleware(get('/passed'))), 'inner');
        expect(await read(middleware(get('/other'))), 'inner');
        expect((await driver.handler(get('/other'))).statusCode, 410);
      }
    });

    test('are the only ones: the driver adds none', () {
      expect(app.routes, hasLength(2));
    });

    test('are answered in production', () async {
      app = Angel(
        logger: Logger.detached('shelf'),
        environment: AngelEnvironment('production'),
      );
      driver = AngelShelf(app);
      app.get('/after', (req, res) => 'after');
      app.startupHooks.add((app) => app.get('/hook', (req, res) => 'hook'));
      await driver.startServer();
      addTearDown(driver.close);
      expect(app.optimizedRouter, isNot(same(app)));
      middleware = driver.middleware((_) => shelf.Response.ok('inner'));
      expect(await read(middleware(get('/after'))), '"after"');
      expect(await read(middleware(get('/hook'))), '"hook"');
      expect(await read(middleware(get('/other'))), 'inner');
    });
  });

  group('middleware gives the next handler the body', () {
    Future<String> post(String type, String body) => read(
      AngelShelf(app).middleware(
        // Not as text, of which shelf reads the encoding of the type.
        (rq) async =>
            shelf.Response.ok('next ${await utf8.decodeStream(rq.read())}'),
      )(
        shelf.Request(
          'POST',
          Uri.parse('http://localhost/'),
          headers: {'content-type': type},
          // As of a connection, it can be read once.
          body: Stream.fromFuture(Future.value(utf8.encode(body))),
        ),
      ),
    );

    test('that a handler parsed', () async {
      app.fallback((req, res) async {
        await req.parseBody();
        req.bodyAsMap['b'] = '2';
        return true;
      });
      expect(await post('application/json', '{"a":1}'), 'next {"a":1,"b":"2"}');
      expect(
        await post('application/x-www-form-urlencoded', 'a=1'),
        'next a=1&b=2',
      );
      expect(await post('text/plain', 'text'), 'next text');
    });

    test('of a malformed type, or the reason why not', () async {
      var isRead = false;
      app.fallback((req, res) async {
        if (isRead) await req.body!.drain<void>();
        req.bodyAsObject = {'a': 1};
        return true;
      });
      const type = 'text/plain; charset="x';
      expect(await post(type, 'text'), 'next text');
      isRead = true;
      await expectLater(
        post(type, 'text'),
        throwsA(
          isStateError.having((e) => e.message, 'message', contains('unknown')),
        ),
      );
    });

    test('that no handler read', () async {
      expect(await post('application/json', '{"a": 1}'), 'next {"a": 1}');
    });
  });

  group('an invalid status code is a 500', () {
    for (var (name, handler) in <(String, RequestHandler)>[
      ('of writes', (req, res) => res.write('x')),
      ('of a stream', (req, res) => res.addStream(Stream.value([1]))),
    ]) {
      test(name, () async {
        app.get('/', (req, res) {
          res.statusCode = 0;
          return handler(req, res);
        });
        var rs = await Future.value(AngelShelf(app).handler(get('/')))
            .timeout(const Duration(seconds: 5));
        expect(rs.statusCode, 500);
        expect(await read(rs), '500 Internal Server Error');
      });
    }
  });

  test('the path of req.uri starts with a slash', () async {
    app.fallback((req, res) => res.write('${req.uri}'));
    var driver = AngelShelf(app);
    for (var (path, uri) in [
      ('/a/b?q=1', '/a/b?q=1'),
      ('/a%20b/', '/a%20b/'),
      ('/', '/'),
    ]) {
      expect(await read(driver.handler(get(path))), uri);
    }
  });

  test('a path of several slashes at its start is not found', () async {
    app
      ..get('/admin/x', (req, res) => 'admin')
      ..fallback((req, res) => 'fallback ${req.uri!.path}');
    var driver = AngelShelf(app);
    var middleware = driver.middleware((_) => shelf.Response.ok('inner'));
    for (var path in ['//admin/x', '///admin/x', '//x/admin/x', '//admin/x/']) {
      expect((await driver.handler(get(path))).statusCode, 404, reason: path);
      expect(await read(middleware(get(path))), 'inner', reason: path);
    }
    expect(await read(driver.handler(get('/admin/x'))), '"admin"');
    expect(await read(driver.handler(get('/a//b'))), '"fallback /a//b"');
    expect((await driver.handler(get('//'))).statusCode, 200);

    // Nor of what follows the path that the driver is mounted under.
    Future<shelf.Response> mounted(String path) async =>
        driver.handler(get(path).change(path: 'app'));
    expect((await mounted('/app//admin/x')).statusCode, 404);
    expect(await read(mounted('/app/admin/x')), '"admin"');
    for (var path in ['/app', '/app/']) {
      expect(await read(mounted(path)), '"fallback /"');
    }
  });

  test('redirects to routes are under the path of the driver', () async {
    await app.configure(_Pages().configureServer);
    app
      ..get('/', (req, res) => 'home').name = 'home'
      ..get('/users/:id', (req, res) => 'user').name = 'user'
      ..get('/go/home', (req, res) => res.redirectTo('home'))
      ..get('/go/user', (req, res) => res.redirectTo('user', {'id': 'é/1'}))
      ..get(
        '/go/page',
        (req, res) => res.redirectToAction('pages@show', {'id': 1}),
      )
      ..get('/go/login', (req, res) => res.redirect('/login'));
    var handler = AngelShelf(app).handler;
    for (var (mount, prefix) in [
      (null, ''),
      ('app', '/app'),
      ('a/b%20c/', '/a/b%20c'),
    ]) {
      for (var (path, location) in [
        ('/go/home', '$prefix/'),
        ('/go/user', '$prefix/users/%C3%A9%2F1'),
        ('/go/page', '$prefix/pages/1'),
        // Any other is as it is given.
        ('/go/login', '/login'),
      ]) {
        var request = get('$prefix$path');
        if (mount != null) request = request.change(path: mount);
        var response = await handler(request);
        expect(response.statusCode, 302);
        expect(response.headers['location'], location, reason: '$mount $path');
      }
    }
  });

  test('responses use the serializer and encoders of the app', () async {
    app
      ..serializer = ((value) => 'custom $value')
      ..encoders['gzip'] = gzip.encoder
      ..get('/', (req, res) => 1);
    var handler = AngelShelf(app).handler;
    expect(await read(handler(get('/'))), 'custom 1');
    var response = await handler(
      get('/').change(headers: {'accept-encoding': 'gzip'}),
    );
    expect(response.headers['content-encoding'], 'gzip');
    var bytes = await response.read().expand((data) => data).toList();
    expect(utf8.decode(gzip.decode(bytes)), 'custom 1');
  });

  test('an onTimeout that fails is not of the next request', () async {
    var errors = <Object?>[];
    app.logger.onRecord.listen((record) => errors.add(record.error));
    var timedOut = 0;
    app
      ..get('/fail', (req, res) {
        req.session!.onTimeout = () => throw StateError('timeout');
      })
      ..get('/count', (req, res) {
        req.session!.onTimeout = () => timedOut++;
      })
      ..get('/', (req, res) => '${req.session!.isNew}');
    var driver = AngelShelf(
      app,
      sessionTimeout: const Duration(milliseconds: 50),
    );
    await driver.handler(get('/fail'));
    await driver.handler(get('/count'));
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(await read(driver.handler(get('/'))), '"true"');
    expect(timedOut, 1);
    expect(errors, [isStateError]);
  });

  group('session', () {
    late AngelShelf driver;

    setUp(() {
      app.get('/set', (req, res) {
        req.session!['a'] = 1;
        return 'new: ${req.session!.isNew}';
      });
      app.get('/get', (req, res) => {'a': req.session!['a']});
      app.get('/destroy', (req, res) => req.session!.destroy());
      app.get('/none', (req, res) => 'none');
      driver = AngelShelf(app);
    });

    Future<(String body, String? cookie)> visit(
      String path, [
      String? cookie,
      String scheme = 'http',
    ]) async {
      var rs = await driver.handler(
        shelf.Request(
          'GET',
          Uri.parse('$scheme://localhost$path'),
          headers: {'cookie': ?cookie},
        ),
      );
      return (await read(rs), rs.headers['set-cookie']);
    }

    test('is that of the cookie', () async {
      var (body, cookie) = await visit('/set');
      expect(body, '"new: true"');
      expect(cookie, matches(r'^DARTSESSID=[0-9a-f]{32}; Path=/; HttpOnly$'));
      var id = cookie!.split(';').first;
      expect((await visit('/get', id)).$1, '{"a":1}');
      expect((await visit('/set', id)).$1, '"new: false"');
      expect((await visit('/get')).$1, '{"a":null}');
    });

    test('is found after a cookie of an unknown one', () async {
      var id = (await visit('/set')).$2!.split(';').first;
      for (var cookie in ['DARTSESSID=old; $id', '$id; DARTSESSID=old']) {
        var (body, sent) = await visit('/get', cookie);
        expect(body, '{"a":1}');
        expect(sent, startsWith(id));
      }
    });

    test('has a secure cookie over HTTPS', () async {
      expect((await visit('/set', null, 'https')).$2, contains('Secure'));
    });

    test('is not made for a request that does not read it', () async {
      expect(await visit('/none'), ('"none"', null));
    });

    test('never has the id of an unknown cookie', () async {
      var (_, cookie) = await visit('/set', 'DARTSESSID=chosen');
      expect(cookie, isNot(contains('chosen')));
    });

    test('ends once it is destroyed', () async {
      var id = (await visit('/set')).$2!.split(';').first;
      expect((await visit('/destroy', id)).$2, isNull);
      expect((await visit('/get', id)).$1, '{"a":null}');
    });

    test('ends after the timeout', () async {
      driver = AngelShelf(
        app,
        sessionTimeout: const Duration(milliseconds: 100),
      );
      var id = (await visit('/set')).$2!.split(';').first;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect((await visit('/get', id)).$1, '{"a":null}');
    });

    test('that is created after the response was sent is warned of', () async {
      var warnings = <String>[];
      app.logger.onRecord.listen((r) => warnings.add(r.message));
      app.get('/late', (req, res) async {
        await res.addStream(Stream.value(utf8.encode('x')));
        req.session!['a'] = 1;
      });
      expect(await visit('/late'), ('x', null));
      await pumpEventQueue();
      expect(warnings, contains(contains('DARTSESSID')));
    });
  });

  group('close', () {
    late List<String> events;
    late Completer<void> arrived;
    late Completer<void> release;
    late AngelShelf driver;

    setUp(() {
      events = [];
      arrived = Completer();
      release = Completer();
      app.shutdownHooks.add((_) => events.add('hook'));
      app.get('/slow', (req, res) async {
        arrived.complete();
        await release.future;
        events.add('responded');
        return 'done';
      });
      driver = AngelShelf(app);
    });

    test('lets requests in progress finish, before the hooks', () async {
      var response = read(driver.handler(get('/slow')));
      await arrived.future;
      var closed = driver.close();
      await pumpEventQueue();
      expect(events, isEmpty);
      release.complete();
      await closed;
      expect(await response, '"done"');
      expect(events, ['responded', 'hook']);
    });

    test('does not wait past closeTimeout', () async {
      driver.closeTimeout = const Duration(milliseconds: 50);
      var response = read(driver.handler(get('/slow')));
      await arrived.future;
      await driver.close().timeout(const Duration(seconds: 5));
      expect(events, ['hook']);
      release.complete();
      await response;
    });
  });

  group('served by shelf_io', () {
    late HttpServer server;

    Future<void> serve() async {
      server = await shelf_io.serve(AngelShelf(app).handler, '127.0.0.1', 0);
      addTearDown(() => server.close(force: true));
    }

    /// The headers and body of the response to [head].
    Future<(String, String)> send(String head) async {
      var socket = await Socket.connect('127.0.0.1', server.port);
      addTearDown(socket.destroy);
      socket.write('$head\r\nConnection: close\r\n\r\n');
      var bytes = await socket
          .expand((data) => data)
          .toList()
          .timeout(const Duration(seconds: 5));
      var text = latin1.decode(bytes);
      var end = text.indexOf('\r\n\r\n');
      return (text.substring(0, end).toLowerCase(), text.substring(end + 4));
    }

    test('an HTTP/1.0 client gets a response', () async {
      app.get('/', (req, res) => 'hé');
      app.get('/none', (req, res) => throw AngelHttpException.conflict());
      app.get('/set', (req, res) {
        res.headers['Content-Length'] = '2';
        res.write('ab');
      });
      await serve();
      var (headers, body) = await send('GET / HTTP/1.0\r\nHost: a');
      expect(headers, contains('content-length: 5'));
      expect(utf8.decode(latin1.encode(body)), '"hé"');
      (headers, body) = await send('GET /none HTTP/1.0\r\nHost: a');
      expect(headers, contains(' 409 '));
      expect(body, isNotEmpty);
      (headers, body) = await send('GET /set HTTP/1.0\r\nHost: a');
      expect('content-length'.allMatches(headers), hasLength(1));
      expect(body, 'ab');
    });

    test('an HTTP/1.0 client gets a compressed response', () async {
      var text = 'text ' * 100;
      app.get('/', (req, res) {
        res.encoders['gzip'] = gzip.encoder;
        res.write(text);
      });
      await serve();
      var (headers, body) = await send(
        'GET / HTTP/1.0\r\nHost: a\r\nAccept-Encoding: gzip',
      );
      expect(headers, contains('content-encoding: gzip'));
      expect(headers, contains('content-length: ${body.length}'));
      expect(utf8.decode(gzip.decode(latin1.encode(body))), text);
    });

    test('an error page is not of the headers of the failed body', () async {
      app.get('/', (req, res) {
        res.headers['Content-Length'] = '5000';
        res.headers['Content-Encoding'] = 'gzip';
        throw AngelHttpException.notFound();
      });
      await serve();
      var (headers, body) = await send('GET / HTTP/1.1\r\nHost: a');
      expect(headers, contains(' 404 '));
      expect(headers, isNot(contains('content-encoding')));
      expect(headers, contains('content-length: ${body.length}'));
      expect(body, contains('404 Not Found'));
    });

    test('a 204, a 304 and a HEAD have no length of an empty body', () async {
      app.get('/204', (req, res) {
        res.statusCode = 204;
      });
      app.get('/304', (req, res) {
        res.statusCode = 304;
      });
      app.addRoute('HEAD', '/head', (req, res) => res.close());
      await serve();
      for (var line in ['GET /204', 'GET /304', 'HEAD /head']) {
        var (headers, body) = await send('$line HTTP/1.1\r\nHost: a');
        expect(headers, isNot(contains('content-length')), reason: line);
        if (line != 'HEAD /head') expect(body, isEmpty);
      }
    });

    test('a file is not sent for a HEAD, also by an override', () async {
      var file = const LocalFileSystem().file('pubspec.yaml');
      var length = file.lengthSync();
      app
        ..all('/file', (req, res) => res.streamFile(file))
        ..all('/download', (req, res) => res.download(file))
        ..all('/gzip', (req, res) {
          res.encoders['gzip'] = gzip.encoder;
          return res.streamFile(file);
        });
      await serve();
      const override = 'Host: a\r\nX-HTTP-Method-Override: HEAD';
      for (var path in ['/file', '/download']) {
        var (headers, body) = await send('HEAD $path HTTP/1.1\r\nHost: a');
        expect(headers, contains('content-length: $length'), reason: path);
        expect(body, isEmpty);

        // Which would wait for a body of that length.
        for (var method in ['POST', 'GET']) {
          (headers, body) = await send('$method $path HTTP/1.1\r\n$override');
          expect(headers, contains(' 200 '), reason: '$method $path');
          expect(headers, contains('content-length: 0'));
          expect(body, isEmpty);
        }
      }

      var (headers, body) = await send(
        'POST /gzip HTTP/1.1\r\n$override\r\nAccept-Encoding: gzip',
      );
      expect(headers, contains('content-encoding: gzip'));
      expect(headers, contains('content-length: ${body.length}'));
      expect(gzip.decode(latin1.encode(body)), isEmpty);
    });

    test('a stream is sent as it comes, if the context asks for it', () async {
      var parts = StreamController<List<int>>();
      app.get('/', (req, res) {
        res.properties['shelf_context'] = {'shelf.io.buffer_output': false};
        return res.addStream(parts.stream);
      });
      await serve();
      parts.add(utf8.encode('one'));
      var client = HttpClient();
      addTearDown(() => client.close(force: true));
      var rs = await (await client.get('127.0.0.1', server.port, '/')).close();
      var body = StreamIterator(utf8.decoder.bind(rs));
      await body.moveNext().timeout(const Duration(seconds: 5));
      expect(body.current, 'one');
      parts.add(utf8.encode('two'));
      await body.moveNext().timeout(const Duration(seconds: 5));
      expect(body.current, 'two');
      await parts.close();
      expect(await body.moveNext(), isFalse);
    });

    test('a request without a Host header has a hostname', () async {
      app.get('/', (req, res) => req.hostname);
      await serve();
      var (headers, body) = await send('GET / HTTP/1.0');
      expect(headers, contains(' 200 '));
      expect(json.decode(body), startsWith('127.0.0.1'));
    });

    group('the hostname is', () {
      Future<Object?> hostname(String request) async {
        app.get('/', (req, res) => req.hostname);
        await serve();
        var (headers, body) = await send(request);
        expect(headers, contains(' 200 '));
        return json.decode(body);
      }

      for (var (name, request, host) in [
        ('of a full URL', 'GET http://a.b/ HTTP/1.0\r\nHost: x.y', 'a.b'),
        (
          'of a full URL with a port',
          'GET http://u@[::1]:81/ HTTP/1.0\r\nHost: x.y',
          '[::1]:81',
        ),
        (
          'of a full URL, not X-Forwarded-Host',
          'GET http://a.b/ HTTP/1.0\r\nHost: x.y\r\nX-Forwarded-Host: c.d',
          'a.b',
        ),
        (
          'of a full URL, with an invalid X-Forwarded-Host',
          'GET http://a.b/ HTTP/1.0\r\nHost: x.y\r\nX-Forwarded-Host: [',
          'a.b',
        ),
        ('else the Host', 'GET / HTTP/1.0\r\nHost: X.y:80', 'X.y:80'),
        (
          'the Host, not X-Forwarded-Host',
          'GET / HTTP/1.0\r\nHost: x.y\r\nX-Forwarded-Host: c.d:443\r\n'
              'X-Forwarded-Proto: https',
          'x.y',
        ),
      ]) {
        test(name, () async => expect(await hostname(request), host));
      }
    });

    test('a full URL leads to the app of its host', () async {
      Angel named(String name) => Angel()..get('/', (req, res) => name);
      app.fallback(
        HostnameRouter(
          apps: {'public.test': named('public'), 'admin.test': named('admin')},
        ).handleRequest,
      );
      await serve();
      var (_, body) = await send(
        'GET http://public.test/ HTTP/1.0\r\nHost: admin.test',
      );
      expect(json.decode(body), 'public');
    });
  });
}
