import 'dart:async';
import 'dart:io' show SocketException;

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:test/test.dart';

/// A service that takes a while to close, as one of a database pool does,
/// or fails to.
class _PoolService extends Service {
  final bool fails;
  bool closed = false;
  int closes = 0;

  _PoolService({this.fails = false});

  @override
  Future close() async {
    closes++;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (fails) throw StateError('Could not close the pool.');
    closed = true;
  }
}

/// A service that fails to close with [error], as one of a shared pool
/// that rethrows the error it closed with.
class _FailingWith extends Service {
  final Object error;

  _FailingWith(this.error);

  @override
  Future close() async => throw error;
}

/// A service that closes with [_close].
class _ClosingService extends Service {
  final Future<void> Function() _close;

  _ClosingService(this._close);

  @override
  Future close() => _close();
}

/// What a startup hook registers in the container.
class _Database {}

/// A service whose close completes as [closing] does.
class _HangingService extends Service {
  final closing = Completer<void>();

  @override
  Future close() => closing.future;
}

/// A HookedService of its own close, as one that flushes a log first.
class _FlushingService extends HookedService {
  final List<String> flushed;

  _FlushingService(super.inner, this.flushed);

  @override
  Future close() async {
    flushed.add('flushed');
    return super.close();
  }
}

/// An app that releases what it holds in its own close.
class _ReleasingApp extends Angel {
  final List<String> log;
  final String name;
  final bool fails;

  _ReleasingApp(this.log, this.name, {this.fails = false, super.logger});

  @override
  Future<void> close() async {
    log.add('$name closing');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await super.close();
    log.add('$name closed');
    if (fails) throw StateError('$name failed');
  }
}

/// An app whose close also closes its driver.
class _DrivenApp extends Angel {
  late final driver = AngelHttp(this);
  int closes = 0;

  @override
  Future<void> close() async {
    closes++;
    await driver.close();
    await super.close();
  }
}

/// An app that fails as its driver begins to serve it.
class _UnservableApp extends _ReleasingApp {
  _UnservableApp(super.log, super.name);

  @override
  void optimizeForProduction({bool force = false}) =>
      throw UnsupportedError('Cannot be served.');
}

void main() {
  late Angel app;
  late List<LogRecord> logged;

  setUp(() {
    logged = [];
    app = Angel(logger: Logger.detached('test'));
    app.logger.onRecord.listen(logged.add);
  });

  group('closing', () {
    test('leaves a service closing after the time limit, with a warning, and '
        'closes the others', () async {
      var hanging = _HangingService(), pool = _PoolService();
      app
        ..serviceCloseTimeout = const Duration(milliseconds: 200)
        ..use('/hanging', hanging)
        ..use('/pool', pool);
      var driver = AngelHttp(app);
      await driver.startServer();
      await driver.close().timeout(const Duration(seconds: 5));
      expect(pool.closed, isTrue);
      expect(
        logged.where((r) => r.level == Level.WARNING).map((r) => r.message),
        [contains('did not close within')],
      );
    });

    group('warns once of a service that two apps use', () {
      late _HangingService hanging;
      late Angel api;

      setUp(() {
        hanging = _HangingService();
        api = Angel(logger: app.logger);
        // Each wraps it in a HookedService of its own, as use does; this one
        // twice.
        app.use('/pool', _FlushingService(hanging, []));
        api.use('/pool', hanging);
        app.mount('/api', api);
      });

      Iterable<LogRecord> warnings() =>
          logged.where((r) => r.level == Level.WARNING);

      test('as the app that wraps it waits less', () async {
        app.serviceCloseTimeout = const Duration(milliseconds: 20);
        api.serviceCloseTimeout = const Duration(milliseconds: 100);
        await app.close();
        expect(warnings().map((r) => r.message), [
          contains('_FlushingService'),
        ]);
      });

      test('as the app that uses it as it is waits less', () async {
        app.serviceCloseTimeout = const Duration(milliseconds: 100);
        api.serviceCloseTimeout = const Duration(milliseconds: 20);
        await app.close();
        expect(warnings().map((r) => r.message), [
          allOf(contains('_HangingService'), isNot(contains('Flushing'))),
        ]);
      });
    });

    test('warns of each of two services that do not close', () async {
      app
        ..serviceCloseTimeout = const Duration(milliseconds: 20)
        ..use('/a', _HangingService())
        ..use('/b', _HangingService());
      await app.close();
      expect(logged.where((r) => r.level == Level.WARNING), hasLength(2));
    });

    test('logs a service that fails after the time limit', () async {
      var hanging = _HangingService();
      app
        ..serviceCloseTimeout = const Duration(milliseconds: 50)
        ..use('/hanging', hanging);
      await app.close();
      hanging.closing.completeError(StateError('Closed too late.'));
      await Future<void>.delayed(Duration.zero);
      expect(
        logged.map((r) => '${r.message}: ${r.error}'),
        contains(contains('Closed too late.')),
      );
    });

    test('waits for a service as long as it takes, without a time '
        'limit', () async {
      var hanging = _HangingService();
      app
        ..serviceCloseTimeout = null
        ..use('/hanging', hanging);
      var closed = false;
      var closing = app.close().then((_) => closed = true);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(closed, isFalse);
      hanging.closing.complete();
      await closing;
      expect(logged.where((r) => r.level == Level.WARNING), isEmpty);
    });

    test('waits for its services to close', () async {
      var pool = _PoolService();
      // Wrapped in a HookedService, as app.use does.
      app.use('/pool', pool);
      var driver = AngelHttp(app);
      await driver.startServer();
      await driver.close();
      expect(pool.closed, isTrue);
    });

    test('fails as a service that fails to close, once the others are closed, '
        'and logs it', () async {
      var failing = _PoolService(fails: true), other = _PoolService();
      app
        ..use('/failing', failing)
        ..use('/other', other);
      await expectLater(app.close(), throwsStateError);
      expect(other.closed, isTrue);
      expect(app.services, isEmpty);
      expect(
        logged.map((r) => '${r.message}: ${r.error}'),
        contains(contains('Could not close the pool.')),
      );
    });

    test('closes a service used at several paths once', () async {
      var pool = _PoolService();
      app
        ..use('/a', pool)
        ..use('/b', pool);
      await app.close();
      expect(pool.closes, 1);
    });

    test('closes its services once, though closed again', () async {
      var pool = _PoolService();
      app.use('/pool', pool);
      await app.close();
      await app.close();
      expect(pool.closes, 1);
    });

    test('runs the close of a HookedService of its own, and closes the '
        'service it wraps once', () async {
      var pool = _PoolService(), flushed = <String>[];
      app
        ..use('/a', _FlushingService(pool, flushed))
        ..use('/b', pool);
      await app.close();
      expect(flushed, ['flushed']);
      expect(pool.closes, 1);
    });

    test('logs services that fail with the same error, each', () async {
      var error = StateError('Could not close the shared pool.');
      app
        ..use('/a', _FailingWith(error))
        ..use('/b', _FailingWith(error));
      await expectLater(app.close(), throwsStateError);
      expect(
        logged.where((r) => r.message == 'Failed to close a service'),
        hasLength(2),
      );
    });

    test('closes a service another app has closed', () async {
      var pool = _PoolService();
      app.use('/pool', pool);
      await app.close();
      var other = Angel(logger: app.logger)..use('/pool', pool);
      await other.close();
      expect(pool.closes, 2);
    });

    test('logs a service that fails to close once, though shared', () async {
      var failing = _PoolService(fails: true);
      var child = Angel(logger: app.logger)..use('/pool', failing);
      app
        ..use('/a', failing)
        ..use('/b', failing)
        ..mount('/child', child);
      await expectLater(app.close(), throwsStateError);
      expect(failing.closes, 1);
      expect(
        logged.where((r) => r.message == 'Failed to close a service'),
        hasLength(1),
      );
    });

    test('closes apps mounted on each other', () async {
      var pool = _PoolService(), childPool = _PoolService();
      var child = Angel(logger: app.logger)..use('/pool', childPool);
      app
        ..use('/pool', pool)
        ..mount('/child', child);
      child.mount('/parent', app);
      await app.close().timeout(const Duration(seconds: 5));
      expect(pool.closes, 1);
      expect(childPool.closes, 1);
    });

    group('with a time limit on the shutdown hooks', () {
      var limit = const Duration(milliseconds: 20);
      late List<String> timedOut;
      setUp(() => timedOut = []);
      Future<void> stop() => app.stop(
        hooksTimeout: limit,
        onHooksTimeout: () => timedOut.add('timed out'),
      );
      Iterable<String> failures() => logged
          .where((r) => r.message.contains('after the time limit'))
          .map((r) => '${r.error}');

      test('logs a hook that fails after it, once stopped', () async {
        var failed = Completer<void>();
        app.shutdownHooks.add((_) => failed.future);
        await stop();
        expect(timedOut, ['timed out']);
        failed.completeError(ArgumentError('hook failed late'));
        await Future<void>.delayed(Duration.zero);
        expect(failures(), [contains('hook failed late')]);
      });

      test('logs, and does not rethrow, a hook that fails after it, while the '
          'app closes', () async {
        var pool = _PoolService();
        app
          ..use('/pool', pool)
          ..shutdownHooks.add((_) async {
            await Future<void>.delayed(limit * 2);
            throw ArgumentError('hook failed late');
          });
        await stop();
        expect(pool.closed, isTrue);
        expect(failures(), [contains('hook failed late')]);
      });

      test('rethrows a hook that fails within it', () async {
        app.shutdownHooks.add((_) => throw ArgumentError('hook failed'));
        await expectLater(stop(), throwsArgumentError);
        expect(failures(), isEmpty);
      });
    });

    group('with callbacks that fail', () {
      late _PoolService pool;
      late List<String> hooks;
      setUp(() {
        hooks = [];
        pool = _PoolService();
        app
          ..use('/pool', pool)
          ..shutdownHooks.add((_) => hooks.add('stopped'));
      });

      test('closes the apps, then rethrows what onError throws', () async {
        app.shutdownHooks.add((_) => throw ArgumentError('hook failed'));
        await expectLater(
          app.stop(onError: (e, st) => throw StateError('onError failed')),
          throwsA(
            isStateError.having((e) => e.message, 'message', 'onError failed'),
          ),
        );
        expect(pool.closes, 1);

        // Closed, so a second stop runs no hook again.
        await app.stop();
        expect(hooks, ['stopped']);
        expect(pool.closes, 1);
      });

      test(
        'closes the apps, then rethrows what onHooksTimeout throws',
        () async {
          app.shutdownHooks.add((_) => Completer<void>().future);
          await expectLater(
            app.stop(
              hooksTimeout: const Duration(milliseconds: 20),
              onHooksTimeout: () => throw StateError('onHooksTimeout failed'),
            ),
            throwsStateError,
          );
          expect(pool.closes, 1);
        },
      );

      test('logs what onError throws after the time limit', () async {
        var failed = Completer<void>();
        app.shutdownHooks.add((_) => failed.future);
        await app.stop(
          hooksTimeout: const Duration(milliseconds: 20),
          onError: (e, st) => throw StateError('onError failed late'),
        );
        expect(pool.closes, 1);
        failed.completeError(ArgumentError('hook failed late'));
        await Future<void>.delayed(Duration.zero);
        expect(
          logged
              .where((r) => r.message.contains('after the time limit'))
              .map((r) => '${r.error}'),
          [contains('onError failed late')],
        );
      });
    });

    test('fails as a shutdown hook that fails, and logs a failure to close '
        'the app then', () async {
      app
        ..use('/failing', _PoolService(fails: true))
        ..shutdownHooks.add((_) => throw ArgumentError('hook failed'));
      var driver = AngelHttp(app);
      await driver.startServer();
      await expectLater(driver.close(), throwsArgumentError);
      expect(
        logged.map((r) => '${r.message}: ${r.error}'),
        contains(
          allOf(
            contains('after a shutdown hook failed'),
            contains('Could not close the pool.'),
          ),
        ),
      );
    });
  });

  test('warns of a chain added once the routes are optimized', () {
    app.optimizeForProduction(force: true);
    app.chain([(req, res) => true]).get('/late', (req, res) => 'late');
    expect(
      logged.map((r) => r.message),
      contains(
        contains(
          'chain of middleware to the router, after it had been '
          'optimized',
        ),
      ),
    );
  });

  group('a mounted app', () {
    late Angel child, grandchild;
    late _PoolService childPool, grandchildPool;
    late List<String> hooks;

    setUp(() {
      hooks = [];
      child = Angel(logger: app.logger);
      grandchild = Angel(logger: app.logger);
      childPool = _PoolService();
      grandchildPool = _PoolService();
      child.use('/pool', childPool);
      grandchild.use('/pool', grandchildPool);
      for (var (name, a) in [
        ('app', app),
        ('child', child),
        ('grand', grandchild),
      ]) {
        a.startupHooks.add((started) => hooks.add('$name started'));
        a.shutdownHooks.add((stopped) => hooks.add('$name stopped'));
      }
      child.mount('/grandchild', grandchild);
      app.mount('/child', child);
    });

    test('runs its hooks with those of the app it is mounted on, and is '
        'closed with it', () async {
      var driver = AngelHttp(app);
      await driver.startServer();
      expect(
        hooks,
        unorderedEquals(['app started', 'child started', 'grand started']),
      );
      await driver.close();
      expect(
        hooks.skip(3),
        unorderedEquals(['app stopped', 'child stopped', 'grand stopped']),
      );
      expect(childPool.closed, isTrue);
      expect(grandchildPool.closed, isTrue);
    });

    test('runs its hooks and is closed once, though mounted at several '
        'paths and on several apps', () async {
      app.mount('/again', child);
      app.mount('/grandchild', grandchild);
      var driver = AngelHttp(app);
      await driver.startServer();
      await driver.close();
      expect(hooks.where((h) => h.startsWith('child')), [
        'child started',
        'child stopped',
      ]);
      expect(hooks.where((h) => h.startsWith('grand')), [
        'grand started',
        'grand stopped',
      ]);
      expect(childPool.closes, 1);
      expect(grandchildPool.closes, 1);
    });

    test('through chain or group runs its hooks, and is closed', () async {
      var chained = Angel(logger: app.logger),
          grouped = Angel(logger: app.logger);
      var chainedPool = _PoolService(), groupedPool = _PoolService();
      chained
        ..use('/pool', chainedPool)
        ..startupHooks.add((_) => hooks.add('chained started'))
        ..shutdownHooks.add((_) => hooks.add('chained stopped'));
      grouped
        ..use('/pool', groupedPool)
        ..startupHooks.add((_) => hooks.add('grouped started'))
        ..shutdownHooks.add((_) => hooks.add('grouped stopped'));
      app.chain([(req, res) => true]).mount('/chained', chained);
      app.group('/v1', (router) => router.mount('/grouped', grouped));

      var driver = AngelHttp(app);
      await driver.startServer();
      await driver.close();
      expect(
        hooks,
        containsAll([
          'chained started',
          'chained stopped',
          'grouped started',
          'grouped stopped',
        ]),
      );
      expect(chainedPool.closes, 1);
      expect(groupedPool.closes, 1);
    });

    test('is listed in children however mounted, once, without the apps '
        'mounted on it', () {
      var chained = Angel(), grouped = Angel();
      app.chain([(req, res) => true]).mount('/chained', chained);
      app.group('/v1', (router) => router.mount('/grouped', grouped));
      app.mount('/again', child);
      expect(app.children, [same(child), same(chained), same(grouped)]);
      expect(child.children, [same(grandchild)]);
    });

    test('has as its parent the app it is mounted on, however mounted', () {
      var chained = Angel(), chainedTwice = Angel(), grouped = Angel();
      var nested = Angel(), chainedInGroup = Angel();
      app.chain([(req, res) => true]).mount('/chained', chained);
      app
          .chain([(req, res) => true])
          .chain([(req, res) => true])
          .mount('/twice', chainedTwice);
      app.group('/v1', (router) {
        router.mount('/grouped', grouped);
        router.group('/v2', (inner) => inner.mount('/nested', nested));
        router.chain([(req, res) => true]).mount('/chained', chainedInGroup);
      });
      for (var mounted in [
        child,
        chained,
        chainedTwice,
        grouped,
        nested,
        chainedInGroup,
      ]) {
        expect(mounted.parent, same(app));
      }
      expect(grandchild.parent, same(child));
    });

    test('through a router of its own has as its parent the app the router '
        'is mounted on', () async {
      var before = Angel(), after = Angel(), nested = Angel();
      var router = Routable(), inner = Routable();
      router.mount('/before', before);
      inner.mount('/nested', nested);
      router.mount('/inner', inner);
      app.mount('/v1', router);
      expect(before.parent, same(app));
      expect(nested.parent, same(app));

      // Mounted on the router once it is mounted: given by the walk.
      router.mount('/after', after);
      expect(after.parent, isNull);
      await app.runStartupHooks();
      expect(after.parent, same(app));
    });

    test('through a router of its own mounted through chain or group has as '
        'its parent the app the router is mounted on, the last', () {
      var other = Angel(), chained = Angel(), grouped = Angel();
      var nested = Angel(), inGroupChain = Angel(), late = Angel();
      var all = [chained, grouped, nested, inGroupChain, late];
      for (var mounted in all) {
        other.mount('/first', mounted);
        expect(mounted.parent, same(other));
      }
      Routable routerOf(Angel mounted) =>
          Routable()..mount('/app', Routable()..mount('/deep', mounted));
      app.chain([(req, res) => true]).mount('/chained', routerOf(chained));
      late Router<RequestHandler> group;
      app.group('/v1', (router) {
        group = router;
        router.mount('/grouped', routerOf(grouped));
        router.group('/v2', (inner) => inner.mount('/n', routerOf(nested)));
        router
            .chain([(req, res) => true])
            .mount('/chained', routerOf(inGroupChain));
      });
      // On the group's router, once the group is mounted.
      group.mount('/late', routerOf(late));
      for (var mounted in all) {
        expect(mounted.parent, same(app));
      }
    });

    test('keeps the parent its mount gave it, though another app finds it', () {
      var router = Routable();
      router.mount('/child', child);
      var other = Angel()..mount('/v1', router);
      app.mount('/again', child);
      expect(child.parent, same(app));
      expect(other.children, [same(child)]);
      expect(child.parent, same(app));
    });

    test('of a parent finds its properties, however mounted', () {
      var chained = Angel(), grouped = Angel();
      app.configuration['db_url'] = 'postgres://db';
      app.chain([(req, res) => true]).mount('/chained', chained);
      app.group('/v1', (router) => router.mount('/grouped', grouped));
      expect(chained.findProperty('db_url'), 'postgres://db');
      expect(grouped.findProperty('db_url'), 'postgres://db');
    });

    test('mounted by a startup hook, after it awaits, is started, as is one '
        'that it mounts', () async {
      var admin = Angel(), reports = Angel();
      admin.startupHooks.add((a) async {
        hooks.add('admin started');
        await Future<void>.delayed(const Duration(milliseconds: 10));
        a.mount('/reports', reports);
      });
      reports.startupHooks.add((_) => hooks.add('reports started'));
      app.startupHooks.add((a) async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        a.mount('/admin', admin);
      });
      await app.runStartupHooks();
      expect(hooks, containsAllInOrder(['admin started', 'reports started']));
      expect(hooks.where((h) => h == 'admin started'), hasLength(1));
      expect(hooks.where((h) => h == 'reports started'), hasLength(1));
    });

    test('runs each hook with its own app', () async {
      var configured = <Angel>[];
      child.startupHooks
        ..clear()
        ..add(configured.add);
      await app.runStartupHooks();
      expect(configured, [same(child)]);
    });
  });

  group('an app mounted on a started app', () {
    late Angel api;
    late _PoolService pool;
    late List<String> hooks;

    setUp(() {
      hooks = [];
      pool = _PoolService();
      api = Angel(logger: app.logger)..use('/pool', pool);
      api.startupHooks.add((_) => hooks.add('started'));
      api.shutdownHooks.add((_) => hooks.add('stopped'));
    });

    test('between two starts is left open by the first stop, and closed with '
        'the last', () async {
      await app.runStartupHooks();
      app.mount('/api', api);
      await app.runStartupHooks();
      expect(hooks, ['started']);

      await app.stop();
      expect(hooks, ['started']);
      expect(pool.closes, 0);

      // Still started, so another start does not run its hooks again.
      await app.runStartupHooks();
      expect(hooks, ['started']);
      await app.stop();
      expect(pool.closes, 0);

      await app.stop();
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    test('after every start is left open until the last stop', () async {
      await app.runStartupHooks();
      await app.runStartupHooks();
      app.mount('/api', api);

      await app.stop();
      expect(hooks, isEmpty);
      expect(pool.closes, 0);

      await app.stop();
      expect(hooks, ['stopped']);
      expect(pool.closes, 1);
    });

    test('has the apps mounted on it left open, at any depth', () async {
      var dbPool = _PoolService();
      var db = Angel(logger: app.logger)..use('/pool', dbPool);
      api.mount('/db', db);
      await app.runStartupHooks();
      app.mount('/api', api);
      await app.runStartupHooks();

      await app.stop();
      expect(dbPool.closes, 0);
      await app.stop();
      expect(dbPool.closes, 1);
    });

    test('is left open by a close of the app, until its last', () async {
      await app.runStartupHooks();
      app.mount('/api', api);
      await app.runStartupHooks();

      await app.close();
      expect(pool.closes, 0);
      await app.close();
      expect(pool.closes, 1);
    });

    test('does not have its shutdown hooks run by the app\'s first', () async {
      await app.runStartupHooks();
      app.mount('/api', api);
      await app.runStartupHooks();

      await app.runShutdownHooks();
      expect(hooks, ['started']);
    });

    test('left open, though also mounted on an app the stop closes', () async {
      var closing = Angel(logger: app.logger), open = Angel(logger: app.logger);
      var dbPool = _PoolService();
      api.mount('/db', Angel(logger: app.logger)..use('/pool', dbPool));
      app.mount('/closing', closing);
      closing.mount('/api', api);
      app.mount('/open', open);
      // Served by a driver of its own too.
      await open.runStartupHooks();
      await app.runStartupHooks();
      open.mount('/api', api);

      await app.stop();
      expect(hooks, ['started']);
      expect(pool.closes, 0);
      expect(dbPool.closes, 0);

      await open.stop();
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
      expect(dbPool.closes, 1);
    });
  });

  group('an app with a start of its own', () {
    late Angel api;
    late _PoolService pool;
    late List<String> hooks;

    setUp(() {
      hooks = [];
      pool = _PoolService();
      api = Angel(logger: app.logger)..use('/pool', pool);
      api.startupHooks.add((_) => hooks.add('started'));
      api.shutdownHooks.add((_) => hooks.add('stopped'));
    });

    test('mounted on a started app is left open by that app\'s stop, and '
        'closed by its own', () async {
      var own = await api.runStartupHooks();
      var appStart = await app.runStartupHooks();
      app.mount('/api', api);

      await app.stop(start: appStart);
      expect(hooks, ['started']);
      expect(pool.closes, 0);

      await api.stop(start: own);
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    test('mounted on a started app, of drivers, is left open by that app\'s '
        'driver', () async {
      api.get('/ping', (req, res) => 'pong');
      var own = AngelHttp(api), parent = AngelHttp(app);
      await own.startServer();
      await parent.startServer();
      app.mount('/api', api);

      await parent.close();
      expect(pool.closes, 0);
      var response = await http.get(own.uri.resolve('/ping'));
      expect(response.body, '"pong"');

      await own.close();
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    test('mounted on an app never started is left open by its close', () async {
      var own = await api.runStartupHooks();
      app.mount('/api', api);

      await app.close();
      expect(pool.closes, 0);

      await api.stop(start: own);
      expect(pool.closes, 1);
    });

    test('is left open by a driver of it that failed to start', () async {
      var first = AngelHttp(api), second = AngelHttp(api);
      await first.startServer();
      await expectLater(
        second.startServer('127.0.0.1', first.server!.port),
        throwsA(isA<SocketException>()),
      );

      await second.close();
      expect(hooks, ['started']);
      expect(pool.closes, 0);

      await first.close();
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    test('is left open by a stop that ends no start', () async {
      await api.runStartupHooks();

      await api.stop(start: null);
      expect(pool.closes, 0);

      await api.stop();
      expect(pool.closes, 1);
    });

    test('is stopped once by a start ended twice', () async {
      var first = await api.runStartupHooks();
      await api.runStartupHooks();

      await api.stop(start: first);
      await api.stop(start: first);
      expect(hooks, ['started']);
      expect(pool.closes, 0);

      await api.stop();
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    test('started only through another app is left open by its own stop, '
        'which ends none of that start', () async {
      app.mount('/api', api);
      var appStart = await app.runStartupHooks();

      await api.stop();
      expect(pool.closes, 0);

      await app.stop(start: appStart);
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    test('runs its hooks again on a retry after an app mounted on it fails '
        'to start', () async {
      var fails = true;
      var child = Angel(logger: app.logger)
        ..startupHooks.add((_) {
          if (fails) throw StateError('not ready');
        });
      api.mount('/child', child);
      await expectLater(api.runStartupHooks(), throwsStateError);
      expect(hooks, ['started']);

      fails = false;
      await api.runStartupHooks();
      expect(hooks, ['started', 'started']);
    });

    test('runs its hooks again on a retry after two starts at once '
        'failed', () async {
      var fails = true;
      api.startupHooks.add((_) {
        if (fails) throw StateError('not ready');
      });
      var both = [api.runStartupHooks(), api.runStartupHooks()];
      for (var start in both) {
        await expectLater(start, throwsStateError);
      }
      expect(hooks, ['started']);

      fails = false;
      await api.runStartupHooks();
      expect(hooks, ['started', 'started']);
    });

    test('is not stopped with the start of another app', () async {
      var appStart = await app.runStartupHooks();
      await expectLater(
        api.stop(start: appStart),
        throwsA(isA<ArgumentError>()),
      );
      expect(pool.closes, 0);
    });

    test('whose shutdown hooks are not run by a preview of another app\'s '
        'stop', () async {
      await api.runStartupHooks();
      var appStart = await app.runStartupHooks();
      app.mount('/api', api);

      await app.runShutdownHooks(start: appStart);
      expect(hooks, ['started']);
    });
  });

  group('a shared app', () {
    late Angel api, other;
    late _PoolService pool;
    late List<String> hooks;

    setUp(() {
      hooks = [];
      pool = _PoolService();
      api = Angel(logger: app.logger)..use('/pool', pool);
      api.startupHooks.add((_) => hooks.add('started'));
      api.shutdownHooks.add((_) => hooks.add('stopped'));
      other = Angel(logger: app.logger);
    });

    test('mounted on two served apps starts once, and is closed with the '
        'last', () async {
      app.mount('/api', api);
      other.mount('/api', api);
      var first = AngelHttp(app), second = AngelHttp(other);
      await first.startServer();
      await second.startServer();
      expect(hooks, ['started']);

      await first.close();
      expect(hooks, ['started']);
      expect(pool.closes, 0);
      expect(api.services, isNotEmpty);

      await second.close();
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    test('mounted, and served by its own driver, starts once, and is closed '
        'with the last', () async {
      app.mount('/api', api);
      var parent = AngelHttp(app), own = AngelHttp(api);
      await own.startServer();
      await parent.startServer();
      expect(hooks, ['started']);

      await own.close();
      expect(pool.closes, 0);
      await parent.close();
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    test('has the apps mounted on it closed with its last start', () async {
      var dbPool = _PoolService();
      var db = Angel(logger: app.logger)..use('/pool', dbPool);
      api.mount('/db', db);
      app.mount('/api', api);
      other.mount('/api', api);
      var first = AngelHttp(app), second = AngelHttp(other);
      await first.startServer();
      await second.startServer();
      await first.close();
      expect(dbPool.closes, 0);
      await second.close();
      expect(dbPool.closes, 1);
    });

    test('of two drivers closed at once runs its shutdown hooks once, and '
        'is closed', () async {
      app.mount('/api', api);
      other.mount('/api', api);
      var first = AngelHttp(app), second = AngelHttp(other);
      await first.startServer();
      await second.startServer();
      await Future.wait([first.close(), second.close()]);
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    test('of one app served by two drivers closed at once runs its shutdown '
        'hooks once, and is closed', () async {
      var first = AngelHttp(api), second = AngelHttp(api);
      await first.startServer();
      await second.startServer();
      await Future.wait([first.close(), second.close()]);
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    test('stopped twice at once, of two starts, runs its shutdown hooks '
        'once, and is closed', () async {
      await api.runStartupHooks();
      await api.runStartupHooks();
      await Future.wait([api.stop(), api.stop()]);
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    test('whose startup hook fails starts again, running its hooks, and is '
        'stopped once', () async {
      var ready = false;
      api.startupHooks.add((_) {
        if (!ready) throw StateError('The database is not ready.');
      });
      app.mount('/api', api);
      var driver = AngelHttp(app);
      await expectLater(driver.startServer(), throwsStateError);
      await expectLater(driver.startServer(), throwsStateError);
      expect(hooks, ['started', 'started']);

      ready = true;
      await driver.startServer();
      expect(hooks, ['started', 'started', 'started']);
      await driver.close();
      expect(hooks.last, 'stopped');
      expect(pool.closes, 1);
    });

    test('started while it is stopping fails, without running its hooks, '
        'and is closed once', () async {
      var stopped = Completer<void>();
      api.shutdownHooks.add((_) => stopped.future);
      await api.runStartupHooks();
      var stopping = api.stop();
      await Future<void>.delayed(Duration.zero);
      await expectLater(api.runStartupHooks(), throwsStateError);

      stopped.complete();
      await stopping;
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    for (var way in ['stop', 'close']) {
      test('is left to a stop in progress by a $way, which waits for '
          'it', () async {
        var stopped = Completer<void>();
        api.shutdownHooks.add((_) => stopped.future);
        await api.runStartupHooks();
        var first = api.stop();
        await Future<void>.delayed(Duration.zero);

        var done = false;
        var second = (way == 'stop' ? api.stop() : api.close()).then(
          (_) => done = true,
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(done, isFalse);
        // Not closed under the hook that still runs.
        expect(pool.closes, 0);

        stopped.complete();
        await second;
        expect(pool.closed, isTrue);
        await first;
        expect(hooks, ['started', 'stopped']);
        expect(pool.closes, 1);
      });

      test('can be told to $way by its own shutdown hook', () async {
        api.shutdownHooks.add(
          (app) => way == 'stop' ? app.stop() : app.close(),
        );
        // By a hook of another app that the hook stops, too.
        other.shutdownHooks.add(
          (_) => way == 'stop' ? api.stop() : api.close(),
        );
        api.shutdownHooks.add((_) => other.stop());
        await api.runStartupHooks();
        await api.stop().timeout(const Duration(seconds: 3));
        expect(hooks, ['started', 'stopped']);
        expect(pool.closes, 1);
      });

      test('told to $way while its startup hooks run fails to start, once '
          'they are done', () async {
        var release = Completer<void>();
        api.startupHooks.add((_) => release.future);
        var driver = AngelHttp(api);
        var failed = expectLater(driver.startServer(), throwsStateError);
        while (hooks.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        await (way == 'stop' ? api.stop() : api.close());
        expect(pool.closed, isTrue);
        release.complete();
        await failed;
        expect(driver.server, isNull);
        await driver.close();
        expect(pool.closes, 1);
      });
    }

    test('whose stop fails does not fail another stop, that waits for '
        'it', () async {
      api.shutdownHooks.add((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        throw StateError('A hook failed.');
      });
      await api.runStartupHooks();
      var first = expectLater(api.stop(), throwsStateError);
      await api.stop();
      await first;
      expect(pool.closes, 1);
    });

    test('is waited for, of a stop in progress, for at most the time limit '
        'of the hooks', () async {
      var stopped = Completer<void>();
      api.shutdownHooks.add((_) => stopped.future);
      await api.runStartupHooks();
      var first = api.stop();
      var timedOut = false;
      await api.stop(
        hooksTimeout: const Duration(milliseconds: 20),
        onHooksTimeout: () => timedOut = true,
      );
      expect(timedOut, isTrue);
      stopped.complete();
      await first;
      expect(pool.closes, 1);
    });

    test('served by a driver is stopped once, though a driver of it that '
        'never started closes meanwhile', () async {
      api.shutdownHooks.add(
        (_) => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      var driver = AngelHttp(api);
      await driver.startServer();
      var closing = driver.close();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await Future.wait([closing, AngelHttp(api).close()]);
      expect(hooks, ['started', 'stopped']);
      expect(pool.closes, 1);
    });

    test('closed fails to start, and so does an app it is mounted '
        'on', () async {
      await api.close();
      await expectLater(api.runStartupHooks(), throwsStateError);
      app.mount('/api', api);
      await expectLater(app.runStartupHooks(), throwsStateError);
      expect(hooks, isEmpty);
    });

    test('started twice at once runs its hooks once, and both wait for '
        'them', () async {
      var done = false;
      api.startupHooks
        ..clear()
        ..add((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          done = true;
          hooks.add('started');
        });
      app.mount('/api', api);
      other.mount('/api', api);
      var both = [app.runStartupHooks(), other.runStartupHooks()];
      await both[1];
      expect(done, isTrue);
      await both[0];
      expect(hooks, ['started']);
    });
  });

  group('a stop that leaves the app open', () {
    late Angel app;
    late List<String> infos;

    setUp(() {
      infos = [];
      app = Angel(
        logger: Logger.detached('test')
          ..onRecord.listen((r) {
            if (r.message.startsWith('The app stays open')) {
              infos.add(r.level.name);
            }
          }),
      );
    });

    test('for another driver logs it, and the last one does not', () async {
      var hooks = 0;
      app.shutdownHooks.add((_) => hooks++);
      var one = AngelHttp(app), two = AngelHttp(app);
      await one.startServer('127.0.0.1', 0);
      await two.startServer('127.0.0.1', 0);
      await one.close();
      expect(infos, ['INFO']);
      expect(hooks, 0);
      await two.close();
      expect(infos, ['INFO']);
      expect(hooks, 1);
    });

    test('does not log of a start it did not end', () async {
      var start = await app.runStartupHooks();
      var other = await app.runStartupHooks();
      await app.stop(start: null);
      expect(infos, isEmpty);
      await app.stop(start: start);
      await app.stop(start: start);
      expect(infos, ['INFO']);
      await app.stop(start: other);
      await app.close();
      expect(infos, ['INFO']);
    });
  });

  group('a startup hook', () {
    late Angel app;
    late List<String> ran;

    setUp(() {
      app = Angel();
      ran = [];
    });

    AngelConfigurer hook(String name) => (_) async {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      ran.add(name);
    };

    test('added once the app has started runs with its next start, '
        'once', () async {
      app.startupHooks.add(hook('first'));
      await app.runStartupHooks();
      app.startupHooks.add(hook('late'));
      await Future.wait([app.runStartupHooks(), app.runStartupHooks()]);
      expect(ran, ['first', 'late']);
      await app.runStartupHooks();
      expect(ran, ['first', 'late']);
    });

    test('added by another runs before the server serves, and so do those it '
        'adds', () async {
      app.startupHooks.add((app) {
        app.startupHooks.add((app) async {
          await hook('second')(app);
          app.startupHooks.add(hook('third'));
        });
        ran.add('first');
      });
      var driver = AngelHttp(app);
      await driver.startServer('127.0.0.1', 0);
      expect(ran, ['first', 'second', 'third']);
      await driver.close();
    });

    for (var mounted in [false, true]) {
      test('${mounted ? 'of a mounted app ' : ''}that closes its own driver '
          'does not wait for the start, which fails, and is stopped', () async {
        var warnings = <String>[];
        app = Angel(
          logger: Logger.detached('test')
            ..onRecord.listen((r) {
              if (r.level == Level.WARNING) warnings.add(r.message);
            }),
        );
        var api = Angel();
        app.mount('/api', api);
        var driver = AngelHttp(app)..closeTimeout = const Duration(minutes: 1);
        app.shutdownHooks.add((_) => ran.add('stopped'));
        (mounted ? api : app).startupHooks.add((_) async {
          await driver.close();
          expect(driver.server, isNull);
          ran.add('closed');
        });
        await expectLater(
          driver.startServer().timeout(const Duration(seconds: 5)),
          throwsStateError,
        );
        expect(ran, ['closed', 'stopped']);
        expect(warnings, isEmpty);
      });
    }

    test('that closes another driver of the app, whose start waits for it, '
        'does not wait for that start', () async {
      var first = AngelHttp(app);
      var second = AngelHttp(app)..closeTimeout = const Duration(minutes: 1);
      app.shutdownHooks.add((_) => ran.add('stopped'));
      app.startupHooks.add((_) async {
        while (second.server == null) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        await second.close();
        ran.add('closed');
      });
      var starting = first.startServer();
      var failed = expectLater(second.startServer(), throwsStateError);
      await starting.timeout(const Duration(seconds: 5));
      await failed;
      expect(ran, ['closed']);
      await first.close();
      expect(ran, ['closed', 'stopped']);
    });

    test('that closes another driver that has started drains it, and ends '
        'its start', () async {
      var first = AngelHttp(app), second = AngelHttp(app);
      app.shutdownHooks.add((_) => ran.add('stopped'));
      await first.startServer();
      var port = first.server!.port;
      app.startupHooks.add((_) => first.close());
      await second.startServer().timeout(const Duration(seconds: 5));
      await expectLater(
        http.get(Uri.parse('http://127.0.0.1:$port/')),
        throwsA(anything),
      );
      expect(ran, isEmpty);
      await second.close();
      expect(ran, ['stopped']);
    });

    test('added to an app by one of an app mounted on it runs', () async {
      var api = Angel();
      app.mount('/api', api);
      api.startupHooks.add((_) async {
        await hook('api')(api);
        app.startupHooks.add(hook('app'));
      });
      await app.runStartupHooks();
      expect(ran, ['api', 'app']);
    });

    test('added twice runs twice', () async {
      var twice = hook('twice');
      app.startupHooks
        ..add(twice)
        ..add(twice);
      await app.runStartupHooks();
      expect(ran, ['twice', 'twice']);
    });

    test('added late that fails fails its start alone, and runs again on a '
        'retry', () async {
      var ready = false;
      app.startupHooks.add(hook('first'));
      var start = await app.runStartupHooks();
      app.startupHooks.add((_) async {
        if (!ready) throw StateError('not ready');
        ran.add('late');
      });
      await expectLater(app.runStartupHooks(), throwsStateError);
      ready = true;
      var retry = await app.runStartupHooks();
      expect(ran, ['first', 'late']);

      app.shutdownHooks.add((_) => ran.add('stopped'));
      await app.stop(start: start);
      expect(ran, ['first', 'late']);
      await app.stop(start: retry);
      expect(ran, ['first', 'late', 'stopped']);
    });

    test('that checks the container first, as the README\'s, opens what it '
        'registers once, though another fails and the start is tried '
        'again', () async {
      var ready = false;
      app.startupHooks.add((app) async {
        if (app.container.has<_Database>()) return;
        app.container.registerSingleton<_Database>(_Database());
        ran.add('opened');
        app.shutdownHooks.add((_) => ran.add('closed'));
      });
      app.startupHooks.add((_) {
        if (!ready) throw StateError('The cache is not ready.');
      });
      var driver = AngelHttp(app);
      await expectLater(driver.startServer(), throwsStateError);
      ready = true;
      await driver.startServer();
      expect(ran, ['opened']);
      await driver.close();
      expect(ran, ['opened', 'closed']);
    });

    test('added by another that fails, of two starts at once, has both run '
        'again on a retry', () async {
      var ready = false;
      app.startupHooks.add((app) async {
        await hook('first')(app);
        app.startupHooks.add((_) async {
          if (!ready) throw StateError('not ready');
          ran.add('second');
        });
      });
      await Future.wait([
        for (var i = 0; i < 2; i++)
          expectLater(app.runStartupHooks(), throwsStateError),
      ]);
      ready = true;
      await app.runStartupHooks();
      expect(ran, ['first', 'first', 'second']);
    });

    test('of an app mounted on one whose hook fails, of two starts at once, '
        'runs again on a retry', () async {
      var api = Angel(), ready = false;
      app.mount('/api', api);
      api.startupHooks.add(hook('api'));
      app.startupHooks.add((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (!ready) throw StateError('not ready');
        ran.add('app');
      });
      await Future.wait([
        for (var i = 0; i < 2; i++)
          expectLater(app.runStartupHooks(), throwsStateError),
      ]);
      ready = true;
      await app.runStartupHooks();
      expect(ran, ['api', 'api', 'app']);
    });

    test('of an app that has started does not run again after a later start '
        'fails', () async {
      app.startupHooks.add(hook('first'));
      var start = await app.runStartupHooks();
      app.startupHooks.add((_) async {
        await app.stop(start: start);
        throw StateError('late');
      });
      await expectLater(app.runStartupHooks(), throwsStateError);
      app.startupHooks.removeLast();
      await app.runStartupHooks();
      expect(ran, ['first']);
    });

    test('can serve its app with another driver', () async {
      app.get('/', (req, res) => 'served');
      late AngelHttp other;
      app.startupHooks.add((app) async {
        await hook('first')(app);
        other = AngelHttp(app);
        await other.startServer('127.0.0.1', 0);
        app.startupHooks.add(hook('added'));
      });
      var driver = AngelHttp(app);
      await driver
          .startServer('127.0.0.1', 0)
          .timeout(const Duration(seconds: 5));
      expect(ran, ['first', 'added']);
      app.shutdownHooks.add((_) => ran.add('stopped'));
      await driver.close();
      expect((await http.get(other.uri)).body, '"served"');
      expect(ran, ['first', 'added']);
      await other.close();
      expect(ran, ['first', 'added', 'stopped']);
    });

    test('can start its app again at once, and each runs once', () async {
      var api = Angel();
      app.mount('/api', api);
      app.startupHooks.add((app) async {
        ran.add('app');
        await app.runStartupHooks();
      });
      api.startupHooks.add((api) async {
        ran.add('api');
        await app.runStartupHooks();
        await api.runStartupHooks();
      });
      await app.runStartupHooks().timeout(const Duration(seconds: 5));
      expect(ran, unorderedEquals(['app', 'api']));
    });

    test('added by another, of a start that fails, runs once on a '
        'retry', () async {
      var ready = false;
      app.startupHooks
        ..add((app) async {
          await hook('outer')(app);
          app.startupHooks
            ..add(hook('added'))
            ..insert(0, hook('inserted'))
            ..insertAll(1, [hook('inserted too')])
            ..addAll([hook('added too')]);
        })
        ..add((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          if (!ready) throw StateError('not ready');
        });
      for (var i = 0; i < 3; i++) {
        await expectLater(app.runStartupHooks(), throwsStateError);
        expect(app.startupHooks, hasLength(2));
      }
      ran.clear();
      ready = true;
      await app.runStartupHooks();
      expect(ran, ['outer', 'inserted', 'inserted too', 'added', 'added too']);
    });

    test('added by one of an app mounted on it, of a start that fails, runs '
        'once on a retry', () async {
      var api = Angel(), ready = false;
      app.mount('/api', api);
      var added = hook('added');
      api.startupHooks.add((_) {
        ran.add('api');
        app.startupHooks.add(added);
      });
      app.startupHooks.add((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (!ready) throw StateError('not ready');
      });
      await expectLater(app.runStartupHooks(), throwsStateError);
      expect(app.startupHooks, hasLength(1));
      ran.clear();
      ready = true;
      await app.runStartupHooks();
      expect(ran, ['api', 'added']);
    });

    test('added by one of an app mounted on one that has started, of a start '
        'that fails, runs again on a retry', () async {
      var shared = Angel(), ready = false;
      await shared.runStartupHooks();
      app.mount('/shared', shared);
      var added = hook('added');
      app.startupHooks.add((_) async {
        shared.startupHooks.add(added);
        await shared.runStartupHooks();
        if (!ready) throw StateError('not ready');
      });
      await expectLater(app.runStartupHooks(), throwsStateError);
      expect(shared.startupHooks, isEmpty);
      ready = true;
      await app.runStartupHooks();
      expect(ran, ['added', 'added']);
    });

    test('that has run does not run again if another adds it again, and '
        'fails', () async {
      var ready = false, again = hook('again');
      app.startupHooks.add(again);
      await app.runStartupHooks();
      app.startupHooks.add((app) {
        app.startupHooks.add(again);
        if (!ready) throw StateError('not ready');
      });
      await expectLater(app.runStartupHooks(), throwsStateError);
      ready = true;
      await app.runStartupHooks();
      expect(ran, ['again', 'again']);
    });

    test('that adds one that fails runs again with it on a retry, of an app '
        'that has started', () async {
      var ready = false;
      await app.runStartupHooks();
      app.startupHooks.add((app) async {
        await hook('first')(app);
        app.startupHooks.add((_) {
          if (!ready) throw StateError('not ready');
          ran.add('second');
        });
      });
      await expectLater(app.runStartupHooks(), throwsStateError);
      ready = true;
      await app.runStartupHooks();
      expect(ran, ['first', 'first', 'second']);
    });

    test('added by other code while a start fails is kept', () async {
      var ready = false;
      app.startupHooks.add((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (!ready) throw StateError('not ready');
      });
      var failing = expectLater(app.runStartupHooks(), throwsStateError);
      app.startupHooks.add(hook('kept'));
      await failing;
      ready = true;
      await app.runStartupHooks();
      expect(ran, ['kept']);
    });

    test('added by one whose app is closed meanwhile does not run', () async {
      app.startupHooks.add((app) async {
        await hook('first')(app);
        app.close().ignore();
        app.startupHooks.add(hook('second'));
      });
      await expectLater(app.runStartupHooks(), throwsStateError);
      expect(ran, ['first']);
    });
  });

  group('closes at once', () {
    test('of an app close its services once, and all wait for them', () async {
      var app = Angel(), service = _PoolService();
      app.use('/pool', service);
      var first = app.close();
      await app.close();
      expect(service.closed, isTrue);
      await first;
      expect(service.closes, 1);
    });

    test('of an app and its driver close its services once', () async {
      var app = Angel(), service = _PoolService();
      app.use('/pool', service);
      var driver = AngelHttp(app);
      await driver.startServer('127.0.0.1', 0);
      await Future.wait([app.close(), driver.close()]);
      expect(service.closed, isTrue);
      expect(service.closes, 1);
    });

    test('of an app and one mounted on it close its services once', () async {
      var app = Angel(), api = Angel(), service = _PoolService();
      api.use('/pool', service);
      app.mount('/api', api);
      await Future.wait([api.close(), app.close()]);
      expect(service.closed, isTrue);
      expect(service.closes, 1);
    });

    test('by the close of a service of the app do not wait for it', () async {
      var app = Angel();
      var closed = false;
      app.use(
        '/closing',
        _ClosingService(() async {
          await app.close();
          closed = true;
        }),
      );
      await app.close().timeout(const Duration(seconds: 5));
      expect(closed, isTrue);
    });
  });

  group('stops at once that wait for each other complete', () {
    const limit = Duration(seconds: 5);

    for (var parentFirst in [false, true]) {
      test('of an app and one mounted on it, whose shutdown hook closes the '
          'first, ${parentFirst ? 'the first' : 'the mounted one'} stopped '
          'first', () async {
        var service = _PoolService(), mounted = _PoolService();
        var app = Angel()..use('/pool', service);
        var api = Angel()..use('/pool', mounted);
        app.mount('/api', api);
        var hooks = 0;
        api.shutdownHooks.add((_) async {
          hooks++;
          // Once both stops have begun.
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await app.close();
        });
        var stops = [
          for (var a in parentFirst ? [app, api] : [api, app]) a.stop(),
        ];
        await Future.wait(stops).timeout(limit);
        expect(hooks, 1);
        expect([service.closes, mounted.closes], [1, 1]);
      });
    }

    test('of two apps whose shutdown hooks close each other', () async {
      var one = Angel(), two = Angel();
      var services = [_PoolService(), _PoolService()];
      one.use('/pool', services[0]);
      two.use('/pool', services[1]);
      one.shutdownHooks.add((_) => two.close());
      two.shutdownHooks.add((_) => one.close());
      await Future.wait([one.stop(), two.stop()]).timeout(limit);
      expect(services.map((s) => s.closes), [1, 1]);
    });
  });

  group('an overridden close', () {
    test('is not called again by the driver of an app closed '
        'already', () async {
      var log = <String>[];
      var app = _ReleasingApp(log, 'app');
      var driver = AngelHttp(app);
      await driver.startServer('127.0.0.1', 0);
      await app.close();
      await driver.close();
      expect(log, ['app closing', 'app closed']);
    });

    test('is not called again by the driver whose start failed to '
        'serve', () async {
      var log = <String>[];
      var app = _UnservableApp(log, 'app');
      var driver = AngelHttp(app);
      await expectLater(
        driver.startServer('127.0.0.1', 0),
        throwsUnsupportedError,
      );
      await driver.close();
      expect(log, ['app closing', 'app closed']);
    });

    test('is not called again by the close of the app it is mounted '
        'on', () async {
      var log = <String>[];
      var app = Angel(), api = _ReleasingApp(log, 'api');
      app.mount('/api', api);
      var driver = AngelHttp(api);
      await driver.startServer('127.0.0.1', 0);
      await driver.close();
      await app.close();
      expect(log, ['api closing', 'api closed']);
    });

    test('is called once by the close of its driver, after the shutdown '
        'hooks', () async {
      var log = <String>[];
      var app = _ReleasingApp(log, 'app');
      var service = _PoolService();
      app
        ..use('/pool', service)
        ..shutdownHooks.add((_) => log.add('hook'));
      var driver = AngelHttp(app);
      await driver.startServer('127.0.0.1', 0);
      await driver.close();
      expect(log, ['hook', 'app closing', 'app closed']);
      expect(service.closes, 1);
    });

    test('is called once by its own caller, and of the apps mounted on '
        'it', () async {
      var log = <String>[];
      var app = _ReleasingApp(log, 'app'), api = _ReleasingApp(log, 'api');
      var service = _PoolService();
      api.use('/pool', service);
      app.mount('/api', api);
      await app.close();
      expect(log, ['app closing', 'api closing', 'api closed', 'app closed']);
      expect(service.closes, 1);
    });

    test('is not called by a driver that leaves the app open', () async {
      var log = <String>[];
      var app = _ReleasingApp(log, 'app');
      var one = AngelHttp(app), two = AngelHttp(app);
      await one.startServer('127.0.0.1', 0);
      await two.startServer('127.0.0.1', 0);
      await one.close();
      expect(log, isEmpty);
      await two.close();
      expect(log, ['app closing', 'app closed']);
    });

    test('that closes the driver of the app completes', () async {
      var app = _DrivenApp(), service = _PoolService();
      app.use('/pool', service);
      await app.driver.startServer('127.0.0.1', 0);
      await app.close().timeout(const Duration(seconds: 5));
      expect(service.closes, 1);

      var other = _DrivenApp();
      await other.driver.startServer('127.0.0.1', 0);
      await other.driver.close().timeout(const Duration(seconds: 5));
      expect(other.closes, 1);
    });

    test('that fails fails the stop, once all are closed; another failure '
        'is logged', () async {
      var log = <String>[], records = <LogRecord>[];
      var logger = Logger.detached('test')..onRecord.listen(records.add);
      var app = _ReleasingApp(log, 'app', fails: true, logger: logger);
      var api = _ReleasingApp(log, 'api', fails: true, logger: logger);
      app.mount('/api', api);
      await expectLater(app.stop(), throwsStateError);
      expect(log, containsAll(['app closed', 'api closed']));
      expect(records.where((r) => r.message == 'Failed to close an app'), [
        isA<LogRecord>(),
      ]);
    });
  });

  test('a driver closed by a request that a startup hook of its app waits for '
      'does not wait for that hook', () async {
    var app = Angel(logger: Logger.detached('app'));
    var driver = AngelHttp(app)..closeTimeout = const Duration(seconds: 20);
    var admin = AngelHttp(
      Angel(logger: Logger.detached('admin'))..get('/close', (req, res) async {
        await driver.close();
        return 'closed';
      }),
    );
    addTearDown(admin.close);
    app.startupHooks.add((app) async {
      await admin.startServer();
      var answer = await http.get(admin.uri.resolve('/close'));
      expect(answer.body, '"closed"');
    });
    await expectLater(
      driver.startServer().timeout(const Duration(seconds: 5)),
      throwsStateError,
    );
  });
}
