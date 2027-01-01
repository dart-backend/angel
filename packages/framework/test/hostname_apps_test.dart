import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

class Db {
  final String name;

  Db(this.name);
}

/// What the app of a [HostnameRouter] has of its own: what its container has,
/// its finalizers and its error handler.
void main() {
  late Angel app, hosted;

  setUp(() {
    hierarchicalLoggingEnabled = true;
    hosted = Angel();
    app = Angel(logger: Logger.detached('main'))
      ..fallback(HostnameRouter(apps: {'hosted.test': hosted}).handleRequest);
  });

  Future<({int status, String body, HttpHeaders headers})> get(
    String path, {
    String host = 'hosted.test',
  }) async {
    var rq = MockHttpRequest('GET', Uri(path: path))..headers.set('host', host);
    await rq.close();
    await AngelHttp(app).handleRequest(rq);
    return (
      status: rq.response.statusCode,
      body: await utf8.decoder.bind(rq.response).join(),
      headers: rq.response.headers,
    );
  }

  RequestHandler name() => ioc(
    (Db db) => db.name,
    injection: const InjectionRequest.constant(required: [Db]),
  );

  group('a handler is injected with', () {
    test('what its app has', () async {
      hosted.container.registerSingleton(Db('hosted'));
      hosted.get('/db', name());
      expect((await get('/db')).body, '"hosted"');
    });

    test('that of its app, not of the main one', () async {
      hosted.container.registerSingleton(Db('hosted'));
      app.container.registerSingleton(Db('main'));
      hosted
        ..get('/db', name())
        ..get('/made', (req, res) => req.container!.make<Db>().name)
        ..get('/next', (req, res) => true);
      app.get('/next', name());
      expect((await get('/db')).body, '"hosted"');
      expect((await get('/made')).body, '"hosted"');
      // Not once the request goes on to the main app.
      expect((await get('/next')).body, '"main"');
      expect((await get('/next', host: 'other.test')).body, '"main"');
    });

    test('that of the main one, if its app has none', () async {
      app.container.registerSingleton(Db('main'));
      hosted.get('/db', name());
      expect((await get('/db')).body, '"main"');
    });

    test('what a handler before it registers', () async {
      hosted.container.registerSingleton(Db('hosted'));
      hosted
        ..fallback((req, res) {
          req.container!.registerSingleton(Db('request'));
          return true;
        })
        ..get('/db', name());
      expect((await get('/db')).body, '"request"');
    });

    test('what is made of what its app has, and the main one after it, of '
        'its own', () async {
      hosted.container.registerSingleton(Db('hosted'));
      var made = <String>[];
      bool make(RequestContext req, ResponseContext res) {
        made.add(req.container!.make<List<Db>>().single.name);
        return true;
      }

      app = Angel(logger: Logger.detached('main'))
        ..container.registerSingleton(Db('main'))
        ..container.registerLazySingleton<List<Db>>((c) => [c.make<Db>()])
        ..fallback((req, res) => req.path != 'before' || make(req, res))
        ..fallback(HostnameRouter(apps: {'hosted.test': hosted}).handleRequest)
        ..fallback(make);
      hosted.fallback(make);
      await get('/');
      expect(made, ['hosted', 'main']);
      made.clear();
      await get('/before');
      expect(made, ['main', 'hosted', 'main']);
    });

    test(
      'what is registered of a type, not a configuration of its name',
      () async {
        hosted.configuration['db'] = {'host': 'hosted'};
        app.configuration.addAll({
          'db': {'host': 'main'},
          'port': 80,
          'other': 'configured',
        });
        RequestHandler named(Function handler, Type type, String name) => ioc(
          handler,
          injection: InjectionRequest.constant(
            required: [
              [name, type],
            ],
          ),
        );
        hosted
          ..get('/db', named((Db db) => db.name, Db, 'db'))
          ..get('/map', named((Map db) => db, Map, 'db'))
          ..get('/port', named((int port) => port, int, 'port'))
          ..get('/other', named((Object o) => o, Uri, 'other'));
        app.container
          ..registerSingleton(Db('registered'))
          ..registerSingleton<Map>({'not': 'this'})
          ..registerSingleton<int>(1);
        expect((await get('/db')).body, '"registered"');
        expect((await get('/map')).body, '{"host":"hosted"}');
        expect((await get('/port')).body, '80');
        // Of a type that is not registered.
        expect((await get('/other')).body, '"configured"');
      },
    );

    test('a value of the configuration of its app', () async {
      app.configuration['title'] = 'main';
      hosted
        ..configuration['title'] = 'hosted'
        ..get(
          '/title',
          ioc(
            (String title) => title,
            injection: const InjectionRequest.constant(required: ['title']),
          ),
        );
      expect((await get('/title')).body, '"hosted"');
    });
  });

  group('finalizers', () {
    late List<String> ran;

    setUp(() {
      ran = [];
      hosted
        ..container.registerSingleton(Db('hosted'))
        ..responseFinalizers.add((req, res) async {
          ran.add('hosted ${req.container!.make<Db>().name}');
          res.headers['x-hosted'] = '1';
          await Future<void>.delayed(Duration.zero);
        })
        ..get('/value', (req, res) => 'v')
        ..get('/written', (req, res) async {
          res.write('v');
          await res.close();
        })
        ..get('/buffered', (req, res) {
          res.useBuffer();
          return 'v';
        })
        ..get('/fails', (req, res) => throw AngelHttpException.forbidden())
        ..get('/next', (req, res) => true);
      app
        ..container.registerSingleton(Db('main'))
        ..responseFinalizers.add((req, res) async {
          ran.add('main ${req.container!.make<Db>().name}');
        })
        ..get('/next', (req, res) => 'v');
    });

    for (var path in ['/value', '/written', '/buffered', '/fails']) {
      test('of both apps run, for $path', () async {
        expect((await get(path)).headers.value('x-hosted'), '1');
        expect(ran, ['hosted hosted', 'main main']);
      });
    }

    test('of the main app alone run for its own responses', () async {
      expect((await get('/next')).headers.value('x-hosted'), isNull);
      expect(ran, ['main main']);
    });

    test('of the main app have what the request registered', () async {
      var names = <String>[];
      app.responseFinalizers.add((req, res) async {
        names.add(req.container!.make<Db>().name);
      });
      hosted.get('/', (req, res) {
        req.container!.registerSingleton(Db('request'));
        res.write('sent');
        return res.close();
      });
      await get('/');
      expect(names, ['request']);
    });

    test('run also if the main app has none', () async {
      app.responseFinalizers.clear();
      expect((await get('/value')).headers.value('x-hosted'), '1');
      expect((await get('/buffered')).headers.value('x-hosted'), '1');
    });
  });

  group('an error', () {
    setUp(() {
      app
        ..errorHandler = ((e, req, res) => res.write('main ${e.statusCode}'))
        ..get('/next', (req, res) => throw AngelHttpException.forbidden());
      hosted
        ..get('/fails', (req, res) => throw AngelHttpException.forbidden())
        ..get('/next', (req, res) => true);
    });

    test('is answered by the error handler of its app', () async {
      hosted
        ..container.registerSingleton(Db('hosted'))
        ..viewGenerator = ((name, [data]) => 'view $name')
        ..errorHandler = (e, req, res) =>
            res.render('${e.statusCode} ${req.container!.make<Db>().name}');
      var got = await get('/fails');
      expect((got.status, got.body), (403, 'view 403 hosted'));
      expect((await get('/next')).body, 'main 403');
      expect((await get('/none')).body, 'main 404');
    });

    test('or of the main one, if it has none', () async {
      expect((await get('/fails')).body, 'main 403');
    });
  });

  test('of nested routers, the innermost app comes first', () async {
    var inner = Angel()
      ..container.registerSingleton(Db('inner'))
      ..responseFinalizers.add((req, res) {
        res.headers['x-order'] = '${res.headers['x-order'] ?? ''}inner ';
      })
      ..get('/db', name())
      ..get('/fails', (req, res) => throw AngelHttpException.forbidden());
    hosted
      ..container.registerSingleton(Db('hosted'))
      ..errorHandler = ((e, req, res) =>
          res.write('hosted ${req.container!.make<Db>().name}'))
      ..responseFinalizers.add((req, res) {
        res.headers['x-order'] = '${res.headers['x-order'] ?? ''}hosted';
      })
      ..fallback(HostnameRouter(apps: {'*.test': inner}).handleRequest)
      ..get('/after', name());
    hosted.fallback((req, res) => true);
    var got = await get('/db');
    expect(got.body, '"inner"');
    expect(got.headers.value('x-order'), 'inner hosted');
    expect((await get('/fails')).body, 'hosted hosted');
    expect((await get('/after')).body, '"hosted"');
    expect((await get('/after')).headers.value('x-order'), 'hosted');
  });

  group('redirect with a list leads to', () {
    Future<String?> location(List<Object> link) async {
      // Of which a path is found only if no wildcard is before it.
      app = Angel(logger: Logger.detached('main'))
        ..get('/users/:id', (req, res) => 'user')
        ..fallback(HostnameRouter(apps: {'hosted.test': hosted}).handleRequest);
      hosted.get('/go', (req, res) => res.redirect(link));
      hosted.get('/own/:id', (req, res) => 'own').name = 'own';
      hosted
        ..get('/:slug', (req, res) => 'slug')
        ..fallback((req, res) => 'fallback');
      app.get('/home-page', (req, res) => 'home').name = 'home';
      app.get('/main/own', (req, res) => 'own').name = 'own';
      return (await get('/go')).headers.value('location');
    }

    for (var (what, link, expected) in <(String, List<Object>, String)>[
      ('a named route of the main app', ['home'], '/home-page'),
      (
        'a path of the main app',
        [
          'users/:id',
          {'id': '5'},
        ],
        '/users/5',
      ),
      (
        'the route of its own app, if both have the name',
        [
          'own',
          {'id': '5'},
        ],
        '/own/5',
      ),
      ('what matches, if no app has the route', ['other'], '/:slug'),
    ]) {
      test(what, () async => expect(await location(link), expected));
    }
  });

  for (var finalized in [false, true]) {
    for (var clears in [false, true]) {
      test(
        'a buffered response ${finalized ? 'with' : 'without'} a finalizer is '
        '${clears ? 'not compressed if its handler says so' : 'compressed'}',
        () async {
          hosted.encoders['gzip'] = gzip.encoder;
          if (finalized) {
            hosted.responseFinalizers.add((req, res) {
              res.headers['x-finalized'] = 'yes';
            });
          }
          hosted.get('/secret', (req, res) {
            res.useBuffer();
            if (clears) res.encoders.clear();
            return 'secret';
          });
          var rq = MockHttpRequest('GET', Uri(path: '/secret'))
            ..headers.set('host', 'hosted.test')
            ..headers.set('accept-encoding', 'gzip');
          await rq.close();
          await AngelHttp(app).handleRequest(rq);
          var headers = rq.response.headers;
          expect(headers.value('x-finalized'), finalized ? 'yes' : null);
          expect(headers.value('content-encoding'), clears ? null : 'gzip');
          var body = await rq.response.expand((data) => data).toList();
          expect(utf8.decode(clears ? body : gzip.decode(body)), '"secret"');
        },
      );
    }
  }

  for (var end in ['false', 'true', 'throw']) {
    test('a closed buffered response is compressed if its handler ends with '
        '$end', () async {
      hosted
        ..encoders['gzip'] = gzip.encoder
        ..get('/', (req, res) async {
          res
            ..useBuffer()
            ..write('text');
          await res.close();
          if (end == 'throw') throw StateError('late');
          return end == 'true';
        });
      var rq = MockHttpRequest('GET', Uri(path: '/'))
        ..headers.set('host', 'hosted.test')
        ..headers.set('accept-encoding', 'gzip');
      await rq.close();
      await AngelHttp(app).handleRequest(rq);
      expect(rq.response.headers.value('content-encoding'), 'gzip');
      var body = await rq.response.expand((data) => data).toList();
      expect(utf8.decode(gzip.decode(body)), 'text');
    });
  }

  for (var end in ['no route', 'false', 'true', 'throw']) {
    test('a response that the main app closed before is its own, if the hosted '
        'one ends with $end', () async {
      var finalized = <String>[];
      hosted
        ..encoders['gzip'] = gzip.encoder
        ..responseFinalizers.add((req, res) => finalized.add('hosted'));
      if (end != 'no route') {
        hosted.get('/', (req, res) {
          if (end == 'throw') throw StateError('late');
          return end == 'true';
        });
      }
      var main = Angel(logger: Logger.detached('main'))
        ..responseFinalizers.add((req, res) => finalized.add('main'))
        ..fallback((req, res) async {
          res
            ..useBuffer()
            ..write('text');
          await res.close();
          return true;
        })
        ..fallback(HostnameRouter(apps: {'hosted.test': hosted}).handleRequest);
      var rq = MockHttpRequest('GET', Uri(path: '/'))
        ..headers.set('host', 'hosted.test')
        ..headers.set('accept-encoding', 'gzip');
      await rq.close();
      await AngelHttp(main).handleRequest(rq);
      expect(rq.response.headers.value('content-encoding'), isNull);
      expect(await utf8.decoder.bind(rq.response).join(), 'text');
      expect(finalized, ['main']);
    });
  }

  for (var buffered in [false, true]) {
    test('the finalizers after one that fails get the error page, not what it '
        'was for, ${buffered ? '' : 'un'}buffered', () async {
      var seen = <(String, int, bool)>[];
      void see(String name, ResponseContext res) {
        var body = res.buffer?.toBytes() ?? const <int>[];
        seen.add((name, res.statusCode, utf8.decode(body).contains('secret')));
      }

      var inner = Angel()
        ..responseFinalizers.add((req, res) {
          see('inner', res);
          throw StateError('not redacted');
        })
        ..get('/', (req, res) {
          if (buffered) res.useBuffer();
          return 'secret';
        });
      hosted
        ..responseFinalizers.add((req, res) => see('hosted', res))
        ..fallback(HostnameRouter(apps: {'*.test': inner}).handleRequest);
      app.responseFinalizers.add((req, res) => see('main', res));
      var got = await get('/');
      expect(got.status, 500);
      expect(got.body, isNot(contains('secret')));
      expect(seen, [
        ('inner', 200, buffered),
        ('hosted', 500, false),
        ('main', 500, false),
      ]);
    });

    test('the finalizers of an app whose router leads to itself run once, '
        '${buffered ? '' : 'un'}buffered', () async {
      var finalized = <String>[];
      app = Angel(logger: Logger.detached('main'));
      app
        ..responseFinalizers.add((req, res) => finalized.add('main'))
        ..fallback(
          HostnameRouter(apps: {'self.test': app, 'hosted.test': hosted})
              .handleRequest,
        )
        ..get('/', (req, res) {
          if (buffered) res.useBuffer();
          return 'main';
        });
      hosted
        ..responseFinalizers.add((req, res) => finalized.add('hosted'))
        ..get('/', (req, res) => 'hosted');
      expect((await get('/', host: 'self.test')).body, '"main"');
      expect(finalized, ['main']);
      finalized.clear();
      expect((await get('/')).body, '"hosted"');
      expect(finalized, ['hosted', 'main']);
    });

    test('the finalizers of the main app run for the error of one of the '
        'hosted app, ${buffered ? '' : 'un'}buffered', () async {
      app.responseFinalizers.add((req, res) {
        res.headers['x-policy'] = 'main';
      });
      hosted
        ..responseFinalizers.add((req, res) => throw StateError('finalizer'))
        ..get('/', (req, res) {
          if (buffered) res.useBuffer();
          return 'hosted';
        });
      var got = await get('/');
      expect(got.status, 500);
      expect(got.headers.value('x-policy'), 'main');
      expect(got.body, isNot(contains('"hosted"')));
    });

    test('a main app that catches the error of a hosted handler answers as '
        'itself, ${buffered ? '' : 'un'}buffered', () async {
      var finalized = <String>[];
      hosted
        ..responseFinalizers.add((req, res) => finalized.add('hosted'))
        ..errorHandler = ((e, req, res) => res.write('hosted error'))
        ..get('/', (req, res) => throw StateError('handler'));
      var router = HostnameRouter(apps: {'hosted.test': hosted});
      app = Angel(logger: Logger.detached('main'))
        ..responseFinalizers.add((req, res) => finalized.add('main'))
        ..errorHandler = ((e, req, res) => res.write('main error'))
        ..fallback((req, res) async {
          if (buffered) res.useBuffer();
          try {
            return await router.handleRequest(req, res);
          } catch (_) {
            res.write('fallback');
            return false;
          }
        });
      expect((await get('/')).body, 'fallback');
      expect(finalized, ['main']);
    });
  }

  test('an error in sending what the main app answers after that is its '
      'own', () async {
    hosted
      ..errorHandler = ((e, req, res) => res.write('hosted error'))
      ..get('/', (req, res) => throw StateError('handler'));
    var router = HostnameRouter(apps: {'hosted.test': hosted});
    app = Angel(logger: Logger.detached('main'))
      ..errorHandler = ((e, req, res) => res.write('main error'))
      ..fallback((req, res) async {
        res.useBuffer();
        try {
          return await router.handleRequest(req, res);
        } catch (_) {
          res.headers.putIfAbsent('x-bad', () => 'a\nb');
          res.write('fallback');
          return false;
        }
      });
    expect((await get('/')).body, 'main error');
  });

  group('the error page is of the app whose code failed:', () {
    for (var buffered in [false, true]) {
      for (var (where, expected) in [
        ('hosted handler', 'hosted'),
        ('hosted finalizer', 'hosted'),
        ('hosted header', 'hosted'),
        ('main finalizer', 'main'),
        if (buffered) ('main around', 'main'),
        ('main around, rethrown', 'hosted'),
      ]) {
        test('$where, ${buffered ? '' : 'un'}buffered', () async {
          Never fail() => throw AngelHttpException.forbidden();
          hosted
            ..errorHandler = ((e, req, res) => res.write('hosted'))
            ..get('/', (req, res) {
              if (buffered) res.useBuffer();
              if (where == 'hosted header') {
                res.headers.putIfAbsent('x-bad', () => 'a\nb');
              }
              if (where == 'hosted handler' || where.endsWith('rethrown')) {
                fail();
              }
              if (where == 'main around') {
                // A closed response is sent, whatever fails after it.
                res.write('v');
                return false;
              }
              return 'v';
            });
          app = Angel(logger: Logger.detached('main'))
            ..errorHandler = ((e, req, res) => res.write('main'));
          if (where.startsWith('main around')) {
            app.fallback(
              around((req, res, next) async {
                try {
                  await next();
                } catch (_) {
                  rethrow;
                }
                if (where == 'main around') fail();
              }),
            );
          }
          app.fallback(
            HostnameRouter(apps: {'hosted.test': hosted}).handleRequest,
          );
          if (where == 'hosted finalizer') {
            hosted.responseFinalizers.add((req, res) => fail());
          } else if (where == 'main finalizer') {
            app.responseFinalizers.add((req, res) => fail());
          }
          expect((await get('/')).body, expected);
        });
      }
    }
  });
}
