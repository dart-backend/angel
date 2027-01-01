import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpServer;

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:test/test.dart';

/// Runs [body] with the 10 seconds that a request waits cut to half a second.
T withShortLimit<T>(T Function() body) => runZoned(
  body,
  zoneSpecification: ZoneSpecification(
    createTimer: (self, parent, zone, d, f) => parent.createTimer(
      zone,
      d == const Duration(seconds: 10) ? d ~/ 20 : d,
      f,
    ),
  ),
);

/// When the apps of a [HostnameRouter] start and stop.
void main() {
  late Angel main, api;
  late AngelHttp driver;
  late List<String> events;
  late http.Client client;

  setUp(() {
    hierarchicalLoggingEnabled = true;
    events = [];
    main = Angel(logger: Logger.detached('main'));
    api = Angel(logger: Logger.detached('api'))
      ..get('/', (req, res) => 'api')
      ..startupHooks.add((app) async {
        events.add('start');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        events.add('started');
      })
      ..shutdownHooks.add((app) => events.add('stop'))
      ..use('/things', _Service(events));
    driver = AngelHttp(main);
    client = http.Client();
    addTearDown(client.close);
    addTearDown(driver.close);
  });

  Future<(int, Object?)> get(String host, [String path = '/']) async {
    var response = await client.get(
      driver.uri.resolve(path),
      headers: {'host': host, 'accept': 'application/json'},
    );
    return (response.statusCode, json.decode(response.body));
  }

  for (var created in [false, true]) {
    test('one ${created ? 'of creators' : 'given'} starts once, on the first '
        'request for it, and stops with the main app', () async {
      var router = created
          ? HostnameRouter(creators: {'api.test': () => api})
          : HostnameRouter(apps: {'api.test': api, 'api2.test': api});
      main
        ..fallback(router.handleRequest)
        ..fallback((req, res) => 'main');
      await driver.startServer();
      expect(await get('other.test'), (200, 'main'));
      expect(events, isEmpty);

      for (var answer in await Future.wait([
        for (var i = 0; i < 3; i++) get('api.test'),
      ])) {
        expect(answer, (200, 'api'));
      }
      if (!created) expect(await get('api2.test'), (200, 'api'));
      expect(events, ['start', 'started']);

      await driver.close();
      expect(events, ['start', 'started', 'stop', 'service closed']);
    });
  }

  test('start starts it before the server serves', () async {
    var router = HostnameRouter(apps: {'api.test': api});
    main
      ..startupHooks.add(router.start)
      ..fallback(router.handleRequest);
    await driver.startServer();
    expect(events, ['start', 'started']);
    expect(await get('api.test'), (200, 'api'));
    await driver.close();
    expect(events, ['start', 'started', 'stop', 'service closed']);
  });

  test('a startup hook that fails is tried again', () async {
    var attempts = 0;
    api.startupHooks.add((app) {
      if (++attempts == 1) throw StateError('not ready');
    });
    main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
    await driver.startServer();
    // At once, as the error is to reach each of them.
    for (var (status, _) in await Future.wait([
      for (var i = 0; i < 3; i++) get('api.test'),
    ])) {
      expect(status, 500);
    }
    expect(await get('api.test'), (200, 'api'));
    expect(attempts, 2);
  });

  test('a creator that fails answers each request that waits for it', () async {
    var creations = 0;
    main.fallback(
      HostnameRouter(
        creators: {
          'api.test': () async {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            if (++creations == 1) throw StateError('no app');
            return api;
          },
        },
      ).handleRequest,
    );
    await driver.startServer();
    var answers = await Future.wait([
      for (var i = 0; i < 2; i++) get('api.test'),
    ]).timeout(const Duration(seconds: 5));
    expect([for (var (status, _) in answers) status], [500, 500]);
    expect(await get('api.test'), (200, 'api'));
  });

  test('one started already is left to what started it', () async {
    var own = AngelHttp(api);
    await own.startServer();
    main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
    await driver.startServer();
    expect(await get('api.test'), (200, 'api'));
    await driver.close();
    expect(events, ['start', 'started']);
    await own.close();
    expect(events, ['start', 'started', 'stop', 'service closed']);
  });

  for (var mounted in [false, true]) {
    test('a request waits while its own driver starts '
        '${mounted ? 'an app mounted on one' : 'one'}', () async {
      var isReady = false;
      var target = mounted ? Angel() : api;
      if (mounted) api.mount('/inner', target);
      target.startupHooks.add((app) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        isReady = true;
      });
      api.get('/ready', (req, res) => 'ready: $isReady');
      main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
      await driver.startServer();
      var own = AngelHttp(api);
      var starting = own.startServer();
      while (events.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(isReady, isFalse);
      for (var answer in await Future.wait([
        for (var i = 0; i < 2; i++) get('api.test', '/ready'),
      ])) {
        expect(answer, (200, 'ready: true'));
      }
      await starting;
      // It is still that of its own driver.
      await driver.close();
      expect(events, ['start', 'started']);
      await own.close();
      expect(events, ['start', 'started', 'stop', 'service closed']);
    });
  }

  for (var own in [false, true]) {
    test(
      'a startup hook of one, started by ${own ? 'its driver' : 'the router'}'
      ', gets a 503 if it asks the main app for it',
      () async {
        (int, Object?)? answer;
        api.startupHooks.add((app) async => answer = await get('api.test'));
        main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
        await withShortLimit(driver.startServer);
        if (own) {
          var driver = AngelHttp(api);
          addTearDown(driver.close);
          await driver.startServer().timeout(const Duration(seconds: 5));
        } else {
          expect(
            (await get('api.test').timeout(const Duration(seconds: 5))).$1,
            503,
          );
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(answer?.$1, 503);
        expect(await get('api.test'), (200, 'api'));
      },
    );
  }

  test('the router starts one whose own driver fails to', () async {
    var attempts = 0;
    api.startupHooks.add((app) async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (++attempts == 1) throw StateError('not ready');
    });
    main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
    await driver.startServer();
    var failed = expectLater(AngelHttp(api).startServer(), throwsStateError);
    while (events.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    for (var answer in await Future.wait([
      for (var i = 0; i < 2; i++) get('api.test'),
    ])) {
      expect(answer, (200, 'api'));
    }
    await failed;
    expect(attempts, 2);
    await driver.close();
    expect(events, containsAllInOrder(['stop', 'service closed']));
  });

  test('a startup hook of one can start the main app', () async {
    var router = HostnameRouter(apps: {'api.test': api});
    main
      ..startupHooks.add(router.start)
      ..fallback(router.handleRequest);
    api.startupHooks.add((app) async {
      await driver.startServer();
      // Not told from a request of a client, which waits for the hooks.
      expect((await get('api.test')).$1, 503);
    });
    var own = AngelHttp(api);
    addTearDown(own.close);
    await withShortLimit(own.startServer).timeout(const Duration(seconds: 5));
    expect(await get('api.test'), (200, 'api'));
  });

  test('a request to a main app that a startup hook of one started waits for '
      'that hook', () async {
    var isReady = false;
    var serving = Completer<void>();
    api
      ..get('/ready', (req, res) => 'ready: $isReady')
      ..startupHooks.add((app) async {
        await driver.startServer();
        serving.complete();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        isReady = true;
      });
    main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
    var own = AngelHttp(api);
    addTearDown(own.close);
    var starting = own.startServer();
    await serving.future;
    expect(await get('api.test', '/ready'), (200, 'ready: true'));
    await starting;
  });

  for (var requested in [false, true]) {
    test('one that no request was for stops with the main app, '
        '${requested ? 'which had others' : 'which had none'}', () async {
      var inner = Angel(logger: Logger.detached('inner'))
        ..shutdownHooks.add((app) => events.add('inner stop'));
      api.fallback(HostnameRouter(apps: {'in.test': inner}).handleRequest);
      main
        ..chain([(req, res) => true])
            .all('*', HostnameRouter(apps: {'api.test': api}).handleRequest)
        ..fallback((req, res) => 'main');
      await driver.startServer();
      if (requested) expect(await get('other.test'), (200, 'main'));
      await driver.close();
      expect(events, unorderedEquals(['stop', 'service closed', 'inner stop']));
    });
  }

  test('one whose start failed stops with the main app', () async {
    api.startupHooks.add((app) => throw StateError('not ready'));
    main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
    await driver.startServer();
    expect((await get('api.test')).$1, 500);
    await driver.close();
    expect(events, ['start', 'started', 'stop', 'service closed']);
  });

  test('one that no request was for stops with the last of two main '
      'apps', () async {
    main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
    await driver.startServer();
    var other = Angel(logger: Logger.detached('other'))
      ..fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
    var otherDriver = AngelHttp(other);
    await otherDriver.startServer();
    await otherDriver.close();
    expect(events, isEmpty);
    expect(await get('api.test'), (200, 'api'));
    await driver.close();
    expect(events, ['start', 'started', 'stop', 'service closed']);
  });

  for (var late in [false, true]) {
    test('one that the first of two main apps ${late ? 'starts' : 'started'} '
        'as it closes stays open for the other', () async {
      var ready = Completer<void>();
      if (late) api.startupHooks.add((app) => ready.future);
      main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
      await driver.startServer();
      var other = Angel(logger: Logger.detached('other'))
        ..fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
      var otherDriver = AngelHttp(other)
        ..closeTimeout = const Duration(milliseconds: 100);
      await otherDriver.startServer();
      var answer = client
          .get(otherDriver.uri, headers: {'host': 'api.test'})
          .then<int?>((r) => r.statusCode, onError: (_) => null);
      if (late) {
        while (events.length < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
      } else {
        expect(await answer, 200);
      }
      await otherDriver.close();
      ready.complete();
      await answer;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(events, ['start', 'started']);
      expect(await get('api.test'), (200, 'api'));
      await driver.close();
      expect(events, ['start', 'started', 'stop', 'service closed']);
    });
  }

  for (var configured in [false, true]) {
    test(
      'a router used by another main app once the first has closed makes '
      'a new one, with ${configured ? 'a configurer' : 'a creator'}',
      () async {
        var made = 0;
        void configure(Angel app) {
          var number = ++made;
          app
            ..get('/', (req, res) => 'app $number')
            ..shutdownHooks.add((_) => events.add('stop $number'));
        }

        var router = configured
            ? HostnameRouter.configure({'api.test': configure})
            : HostnameRouter(
                creators: {
                  'api.test': () =>
                      Angel(logger: Logger.detached('made'))
                        ..configure(configure),
                },
              );
        for (var i = 1; i <= 2; i++) {
          driver = AngelHttp(
            Angel(logger: Logger.detached('main $i'))
              ..startupHooks.add(router.start)
              ..fallback(router.handleRequest),
          );
          addTearDown(driver.close);
          await driver.startServer();
          for (var answer in await Future.wait([
            for (var j = 0; j < 2; j++) get('api.test'),
          ])) {
            expect(answer, (200, 'app $i'));
          }
          await driver.close();
          expect(events, [for (var j = 1; j <= i; j++) 'stop $j']);
        }
        expect(made, 2);
      },
    );
  }

  test('a creator that gives a closed one again is a 503', () async {
    var creations = 0;
    var router = HostnameRouter(
      creators: {
        'api.test': () {
          creations++;
          return api;
        },
      },
    );
    main.fallback(router.handleRequest);
    await driver.startServer();
    expect(await get('api.test'), (200, 'api'));
    await driver.close();
    driver = AngelHttp(
      Angel(logger: Logger.detached('next'))..fallback(router.handleRequest),
    );
    addTearDown(driver.close);
    await driver.startServer();
    expect((await get('api.test')).$1, 503);
    expect(creations, 2);
  });

  for (var shared in [false, true]) {
    test('those that route to each other stop with the '
        '${shared ? 'last of two main apps' : 'main app'}', () async {
      var web = Angel(logger: Logger.detached('web'))
        ..get('/', (req, res) => 'web')
        ..shutdownHooks.add((app) => events.add('web stop'));
      var router = HostnameRouter(apps: {'api.test': api, 'web.test': web});
      for (var app in [main, api, web]) {
        app.fallback(router.handleRequest);
      }
      await driver.startServer();
      AngelHttp? otherDriver;
      if (shared) {
        var other = Angel(logger: Logger.detached('other'))
          ..fallback(router.handleRequest);
        otherDriver = AngelHttp(other);
        addTearDown(otherDriver.close);
        await otherDriver.startServer();
      }
      expect(await get('api.test'), (200, 'api'));
      expect(await get('web.test'), (200, 'web'));
      await driver.close();
      if (otherDriver != null) {
        expect(events, ['start', 'started']);
        for (var host in ['api.test', 'web.test']) {
          var answer = await client.get(
            otherDriver.uri,
            headers: {'host': host},
          );
          expect(answer.statusCode, 200);
        }
        await otherDriver.close();
      }
      expect(
        events,
        unorderedEquals([
          'start',
          'started',
          'stop',
          'service closed',
          'web stop',
        ]),
      );
    });
  }

  for (var requested in ['the one closed', 'the other', 'none']) {
    test('one of two main apps, of which one is closed without its driver, '
        'stops with the other, if $requested had a request', () async {
      var other = Angel(logger: Logger.detached('other'))
        ..fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
      main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
      var otherDriver = AngelHttp(other);
      addTearDown(otherDriver.close);
      await driver.startServer();
      await otherDriver.startServer();
      var started = <String>[];
      if (requested != 'none') {
        var uri = requested == 'the other' ? driver.uri : otherDriver.uri;
        var answer = await client.get(uri, headers: {'host': 'api.test'});
        expect(answer.statusCode, 200);
        started = ['start', 'started'];
      }
      await other.close();
      expect(events, started);
      await driver.close();
      expect(events, [...started, 'stop', 'service closed']);
    });
  }

  for (var fails in [false, true]) {
    test(
      'one of a main app that closes while another starts '
      'stays open for that, ${fails ? 'if it is tried again' : 'once'}',
      () async {
        var router = HostnameRouter(apps: {'api.test': api});
        var old = AngelHttp(
          Angel(logger: Logger.detached('old'))..fallback(router.handleRequest),
        );
        addTearDown(old.close);
        await old.startServer();
        var answer = await client.get(old.uri, headers: {'host': 'api.test'});
        expect(answer.statusCode, 200);

        var starting = Completer<void>(), ready = Completer<void>();
        main
          ..startupHooks.add((app) {
            if (starting.isCompleted) return null;
            starting.complete();
            return ready.future;
          })
          ..fallback(router.handleRequest);
        var started = driver.startServer();
        await starting.future;
        if (fails) {
          var failed = expectLater(started, throwsStateError);
          ready.completeError(StateError('not ready'));
          await failed;
          await old.close();
          expect(events, ['start', 'started']);
          await driver.startServer();
        } else {
          await old.close();
          expect(events, ['start', 'started']);
          ready.complete();
          await started;
        }
        expect(await get('api.test'), (200, 'api'));
        await driver.close();
        expect(events, ['start', 'started', 'stop', 'service closed']);
      },
    );
  }

  test('one of a main app that failed to start stops as its driver '
      'closes', () async {
    var router = HostnameRouter(apps: {'api.test': api});
    main
      ..startupHooks.add((app) => throw StateError('not ready'))
      ..fallback(router.handleRequest);
    await expectLater(driver.startServer(), throwsStateError);
    expect(events, isEmpty);
    await driver.close();
    expect(events, ['stop', 'service closed']);
  });

  for (var created in [false, true]) {
    test('one ${created ? 'of creators' : 'given'} is left open by '
        'runShutdownHooks of a main app that stays open', () async {
      var creations = 0;
      var router = created
          ? HostnameRouter(
              creators: {
                'api.test': () {
                  creations++;
                  return api;
                },
              },
            )
          : HostnameRouter(apps: {'api.test': api});
      main.fallback(router.handleRequest);
      await driver.startServer();
      expect(await get('api.test'), (200, 'api'));
      await main.runShutdownHooks();
      expect(events, ['start', 'started']);
      for (var i = 0; i < 2; i++) {
        expect(await get('api.test'), (200, 'api'));
      }
      expect(creations, created ? 1 : 0);
      await driver.close();
      expect(events, ['start', 'started', 'stop', 'service closed']);
    });
  }

  for (var created in [false, true]) {
    test('the main app itself, ${created ? 'of a creator' : 'given'}, is not '
        'stopped, if it is served without a start', () async {
      var router = created
          ? HostnameRouter(creators: {'api.test': () => api})
          : HostnameRouter(apps: {'api.test': api});
      api.fallback(router.handleRequest);
      main.fallback(router.handleRequest);
      var byHand = AngelHttp(api);
      var server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => server.close(force: true));
      server.listen(byHand.handleRequest);
      Future<int> ask(String path) async => (await client.get(
        Uri.parse('http://127.0.0.1:${server.port}$path'),
        headers: {'host': 'api.test'},
      )).statusCode;
      expect(await ask('/none'), 404);
      // Nor as another app that has it closes.
      await driver.startServer();
      await get('other.test');
      await driver.close();
      expect(await ask('/'), 200);
      expect(events, isEmpty);
      await byHand.close();
      expect(events, ['stop', 'service closed']);
    });
  }

  test('none is created for a main app that closes', () async {
    var creations = 0;
    var reached = Completer<void>(), closing = Completer<void>();
    var router = HostnameRouter(
      creators: {
        'api.test': () {
          creations++;
          return api;
        },
      },
    );
    main
      ..shutdownHooks.add((app) => closing.complete())
      ..fallback((req, res) async {
        reached.complete();
        await closing.future;
        return router.handleRequest(req, res);
      });
    driver.closeTimeout = const Duration(milliseconds: 100);
    await driver.startServer();
    var answer = get('api.test').then((_) {}, onError: (_) {});
    await reached.future;
    await driver.close();
    await answer;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(creations, 0);
  });

  test('one that is closed by itself is a 503', () async {
    main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
    await driver.startServer();
    expect(await get('api.test'), (200, 'api'));
    await api.close();
    expect((await get('api.test')).$1, 503);
  });

  test('one that is created once the main app has closed is closed', () async {
    var creating = Completer<void>(), created = Completer<Angel>();
    main.fallback(
      HostnameRouter(
        creators: {
          'api.test': () {
            creating.complete();
            return created.future;
          },
        },
      ).handleRequest,
    );
    driver.closeTimeout = const Duration(milliseconds: 100);
    await driver.startServer();
    var answer = get('api.test').then((_) {}, onError: (_) {});
    await creating.future;
    await driver.close();
    created.complete(api);
    await answer;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(events, ['stop', 'service closed']);
  });

  for (var configured in [false, true]) {
    test('a request waits for at most the limit for '
        '${configured ? 'a configurer' : 'a creator'}', () async {
      var ready = Completer<void>();
      var router = configured
          ? HostnameRouter.configure({
              'api.test': (app) async {
                await ready.future;
                app.get('/', (req, res) => 'api');
              },
            })
          : HostnameRouter(
              creators: {
                'api.test': () async {
                  await ready.future;
                  return api;
                },
              },
            );
      main.fallback(router.handleRequest);
      await withShortLimit(driver.startServer);
      expect(
        (await get('api.test').timeout(const Duration(seconds: 5))).$1,
        503,
      );
      ready.complete();
      expect(await get('api.test'), (200, 'api'));
    });
  }

  for (var created in [false, true]) {
    test('an error of ${created ? 'a creator' : 'a startup hook'} after the '
        'limit is logged once', () async {
      var records = <LogRecord>[];
      (created ? main : api).logger.onRecord.listen((record) {
        if (record.level >= Level.SEVERE) records.add(record);
      });
      var ready = Completer<void>();
      var error = StateError('no database');
      if (!created) {
        api.startupHooks.add((app) async {
          await ready.future;
          throw error;
        });
      }
      var router = created
          ? HostnameRouter(
              creators: {
                'api.test': () async {
                  await ready.future;
                  throw error;
                },
              },
            )
          : HostnameRouter(apps: {'api.test': api});
      main.fallback(router.handleRequest);
      await withShortLimit(driver.startServer);
      for (var (status, _) in await Future.wait([
        for (var i = 0; i < 2; i++) get('api.test'),
      ]).timeout(const Duration(seconds: 5))) {
        expect(status, 503);
      }
      records.clear();
      ready.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect([for (var record in records) record.error], [error]);
    });
  }

  test('one started by its own driver once the router failed to is left to '
      'that', () async {
    var isReady = false;
    api.startupHooks.add((app) {
      if (!isReady) throw StateError('not ready');
    });
    main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
    await driver.startServer();
    expect((await get('api.test')).$1, 500);
    isReady = true;
    var own = AngelHttp(api);
    await own.startServer();
    expect(await get('api.test'), (200, 'api'));
    await own.close();
    expect(events, containsAllInOrder(['stop', 'service closed']));
  });

  for (var nested in [false, true]) {
    test('start, called late by a startup hook, does not wait for its own '
        'start${nested ? ', from a start made in it' : ''}', () async {
      var router = HostnameRouter(apps: {'api.test': api});
      main
        ..mount('/api', api)
        ..startupHooks.add((app) async {
          // By then, the start of the main app has run the hooks of the other.
          await Future<void>.delayed(const Duration(milliseconds: 60));
          if (nested) {
            // A start made in the hook, whose own hook calls the router.
            var inner = Angel(logger: Logger.detached('inner'))
              ..startupHooks.add((_) => router.start(app));
            var start = await inner.runStartupHooks();
            await inner.stop(start: start);
          } else {
            await router.start(app);
          }
        })
        ..fallback(router.handleRequest);
      await driver.startServer().timeout(const Duration(seconds: 5));
      expect(events, ['start', 'started']);
      expect(await get('api.test'), (200, 'api'));
      await driver.close();
      expect(events, ['start', 'started', 'stop', 'service closed']);
    });
  }

  test('start does not wait for one that its own driver starts', () async {
    var served = Completer<void>();
    api.startupHooks.add((app) => served.future);
    var router = HostnameRouter(apps: {'api.test': api});
    main
      ..startupHooks.add(router.start)
      ..fallback(router.handleRequest);
    var own = AngelHttp(api);
    var starting = own.startServer();
    addTearDown(own.close);
    addTearDown(() {
      if (!served.isCompleted) served.complete();
    });
    await driver.startServer().timeout(const Duration(seconds: 5));
    // A request does wait for it.
    var isAnswered = false;
    var answer = get('api.test').whenComplete(() => isAnswered = true);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(isAnswered, isFalse);
    served.complete();
    await starting;
    expect(await answer, (200, 'api'));
    await driver.close();
    expect(events, ['start', 'started']);
    await own.close();
    expect(events, ['start', 'started', 'stop', 'service closed']);
  });

  test('one that its own driver has closed is a 503', () async {
    var own = AngelHttp(api);
    await own.startServer();
    main
      ..fallback(HostnameRouter(apps: {'api.test': api}).handleRequest)
      ..fallback((req, res) => 'main');
    await driver.startServer();
    expect(await get('api.test'), (200, 'api'));
    await own.close();
    for (var i = 0; i < 2; i++) {
      var (status, body) = await get('api.test');
      expect(status, 503);
      expect(body, containsPair('message', 'The app is closed.'));
    }
    expect(await get('other.test'), (200, 'main'));
    expect(events, ['start', 'started', 'stop', 'service closed']);
  });

  test('one of two main apps stops with the last', () async {
    main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
    await driver.startServer();
    var other = Angel(logger: Logger.detached('other'))
      ..fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
    var otherDriver = AngelHttp(other);
    await otherDriver.startServer();
    expect(await get('api.test'), (200, 'api'));
    var answer = await client.get(
      otherDriver.uri,
      headers: {'host': 'api.test'},
    );
    expect(answer.statusCode, 200);
    await driver.close();
    expect(events, ['start', 'started']);
    await otherDriver.close();
    expect(events, ['start', 'started', 'stop', 'service closed']);
  });

  test('one still starting as the main app closes is stopped', () async {
    var ready = Completer<void>();
    api.startupHooks.add((app) => ready.future);
    main.fallback(HostnameRouter(apps: {'api.test': api}).handleRequest);
    driver.closeTimeout = const Duration(milliseconds: 100);
    await driver.startServer();
    var answer = get('api.test').then((_) {}, onError: (_) {});
    while (events.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await driver.close();
    expect(events, isNot(contains('stop')));
    ready.complete();
    await answer;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(events, ['start', 'started', 'stop', 'service closed']);
  });
}

class _Service extends Service<String, Object?> {
  final List<String> events;

  _Service(this.events);

  @override
  Future<void> close() async {
    events.add('service closed');
    super.close();
  }
}
