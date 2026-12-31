import 'dart:async';
import 'dart:convert';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:test/test.dart';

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

  Future<(int, Object?)> get(String host) async {
    var response = await client.get(
      driver.uri,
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
