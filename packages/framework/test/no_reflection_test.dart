import 'dart:async';
import 'dart:convert';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

import 'common.dart';

/// Everything here runs on an `Angel()` with no reflector (the default),
/// i.e. the configuration used by AOT-compiled apps without `dart:mirrors`.
void main() {
  late Angel app;
  late AngelHttp http;

  setUp(() {
    app = Angel();
    http = AngelHttp(app);
  });

  tearDown(() => http.close());

  Future<(int, dynamic)> send(
    String method,
    String path, {
    Object? body,
  }) async {
    var rq = MockHttpRequest(method, Uri(path: path))
      ..headers.set('accept', 'application/json');
    if (body != null) {
      rq
        ..headers.set('content-type', 'application/json')
        ..write(json.encode(body));
    }
    await rq.close();
    await http.handleRequest(rq);
    var text = await rq.response.transform(utf8.decoder).join();
    return (rq.response.statusCode, text.isEmpty ? null : json.decode(text));
  }

  group('services', () {
    test('can be mounted and used over REST', () async {
      app.use('/todos', MapService());

      var (createStatus, created) = await send(
        'POST',
        '/todos',
        body: {'text': 'clean'},
      );
      expect(createStatus, 201);
      expect(created['text'], 'clean');

      var (_, all) = await send('GET', '/todos');
      expect(all, hasLength(1));
    });

    test('fire hooked events', () async {
      var hooked = app.use('/todos', MapService());
      var events = <String>[];
      hooked.beforeCreated.listen((e) => events.add('before'));
      hooked.afterCreated.listen((e) => events.add('after'));

      await send('POST', '/todos', body: {'text': 'clean'});
      expect(events, ['before', 'after']);
    });
  });

  group('controllers', () {
    test('use explicit expose and configureRoutes', () async {
      await app.configure(_TodoController().configureServer);

      var (status, body) = await send('GET', '/api/todos/hello');
      expect(status, 200);
      expect(body, 'hello');
      expect(app.controllers['todos'], isA<_TodoController>());
    });

    test('run the middleware of their expose and their middleware on the '
        'routes of configureRoutes, once', () async {
      _ran.clear();
      await app.configure(_GuardedController().configureServer);

      var (status, body) = await send('GET', '/guarded/hello');
      expect(status, 200);
      expect(body, 'hello');
      expect(_ran, ['expose', 'field', 'wildcard']);
    });

    test('run an around middleware of theirs around the routes of '
        'configureRoutes, once', () async {
      _ran.clear();
      await app.configure(_AroundController().configureServer);

      var (status, body) = await send('GET', '/around/hello');
      expect(status, 200);
      expect(body, 'hello');
      expect(_ran, ['before', 'wildcard', 'route', 'after']);
    });

    test(
      'let an around middleware of theirs catch the error of a route',
      () async {
        _ran.clear();
        await app.configure(_AroundController().configureServer);

        var (status, body) = await send('GET', '/around/fail');
        expect(status, 200);
        expect(body, 'caught');
        expect(_ran, ['before', 'wildcard', 'caught']);
      },
    );

    test('give the security requirements of their middleware to their '
        'routes', () async {
      await app.configure(_SecuredController().configureServer);

      var routes = flatten<RequestHandler>(app).routes;
      var hello = routes.singleWhere(
        (r) => r.method == 'GET' && r.path.endsWith('secured/hello'),
      );
      expect(
        {for (var h in hello.handlers) ...SecurityRequirement.of(h)},
        {same(_bearer), same(_admin)},
      );
    });

    test('run the middleware that configureRoutes adds to their '
        'middleware on its routes', () async {
      await app.configure(_LateGuardController().configureServer);

      var (status, _) = await send('GET', '/late-guard/hello');
      expect(status, 403);
    });

    group('with a wildcard route in configureRoutes', () {
      late List<String> warnings;

      setUp(() {
        warnings = [];
        app.logger = Logger.detached('wildcards')
          ..onRecord
              .where((r) => r.level == Level.WARNING)
              .listen((r) => warnings.add(r.message));
      });

      test('warn that their middleware runs for every request it matches, '
          'as of the app\'s other routes', () async {
        await app.configure(
          _WildcardController('/', guarded: true).configureServer,
        );
        app.get('/login', (req, res) => 'login');

        expect(warnings, [
          allOf(
            contains('_WildcardController'),
            contains('under "/"'),
            contains('"*"'),
            contains('app.all'),
          ),
        ]);
        // As the warning says.
        expect((await send('GET', '/login')).$1, 401);
      });

      test('do not warn without middleware of their own', () async {
        await app.configure(
          _WildcardController('/', guarded: false).configureServer,
        );
        app.get('/login', (req, res) => 'login');

        expect(warnings, isEmpty);
        expect(await send('GET', '/login'), (200, 'login'));
      });

      test('do not warn of routes without a wildcard', () async {
        await app.configure(_LateGuardController().configureServer);
        expect(warnings, isEmpty);
      });
    });

    test('derive mount path from class name without expose', () async {
      await app.configure(PlainController().configureServer);

      var (status, body) = await send('GET', '/plain/ping');
      expect(status, 200);
      expect(body, 'pong');
    });

    test('can be mounted from the container', () async {
      app.container.registerSingleton(_TodoController());
      var controller = await app.mountController<_TodoController>();
      expect(controller.mountPoint, isNotNull);
    });
  });

  group('ioc', () {
    test('injects from an explicit InjectionRequest', () async {
      app.container.registerSingleton(Todo(text: 'Hey!'));
      app.get(
        '/todo/:id',
        ioc(
          (RequestContext req, Todo todo, String id) => '${todo.text} $id',
          injection: InjectionRequest.constant(
            required: [
              RequestContext,
              Todo,
              ['id', String],
            ],
          ),
        ),
      );

      var (status, body) = await send('GET', '/todo/7');
      expect(status, 200);
      expect(body, 'Hey! 7');
    });

    test('merges optional names into a const InjectionRequest', () async {
      app.get(
        '/optional',
        ioc(
          (String? missing) => missing ?? 'none',
          injection: const InjectionRequest.constant(required: ['missing']),
          optional: ['missing'],
        ),
      );

      var (status, body) = await send('GET', '/optional');
      expect(status, 200);
      expect(body, 'none');
    });

    test('without an InjectionRequest fails clearly', () async {
      app.get('/reflect', ioc((Todo todo) => todo.text));

      var (status, body) = await send('GET', '/reflect');
      expect(status, 500);
      expect(body['message'], contains('ThrowingReflector'));
    });
  });
}

class _TodoController extends Controller {
  _TodoController() : super(expose: const Expose('/api/todos', as: 'todos'));

  @override
  void configureRoutes(Routable routable) {
    routable.get('/hello', (req, res) => 'hello');
  }
}

final _ran = <String>[];

bool _exposed(RequestContext req, ResponseContext res) {
  _ran.add('expose');
  return true;
}

/// The middleware of its expose and its own, with a wildcard middleware and
/// a route in configureRoutes, which both match a request.
class _GuardedController extends Controller {
  _GuardedController()
    : super(expose: const Expose('/guarded', middleware: [_exposed])) {
    middleware.add((req, res) {
      _ran.add('field');
      return true;
    });
  }

  @override
  void configureRoutes(Routable routable) {
    routable
      ..all('*', (req, res) {
        _ran.add('wildcard');
        return true;
      })
      ..get('/hello', (req, res) => 'hello');
  }
}

/// An around middleware of its own, with a wildcard middleware and routes
/// in configureRoutes, which both match a request.
class _AroundController extends Controller {
  _AroundController() : super(expose: const Expose('/around')) {
    middleware.add(
      around((req, res, next) async {
        _ran.add('before');
        try {
          await next();
          _ran.add('after');
        } on StateError {
          _ran.add('caught');
          res.write('"caught"');
          await res.close();
        }
      }),
    );
  }

  @override
  void configureRoutes(Routable routable) {
    routable
      ..all('*', (req, res) {
        _ran.add('wildcard');
        return true;
      })
      ..get('/hello', (req, res) {
        _ran.add('route');
        return 'hello';
      })
      ..get('/fail', (req, res) => throw StateError('fail'));
  }
}

const _bearer = SecurityRequirement([SecurityScheme.bearer]);
const _admin = SecurityRequirement(
  [SecurityScheme.bearer],
  roles: [
    ['admin'],
  ],
  forbiddenStatus: 403,
);

/// Middleware of its expose and its own, tagged with requirements.
class _SecuredController extends Controller {
  _SecuredController()
    : super(expose: Expose('/secured', middleware: [_bearer.tag(_allow)])) {
    middleware.add(_admin.tag(around((req, res, next) => next())));
  }

  static bool _allow(RequestContext req, ResponseContext res) => true;

  @override
  void configureRoutes(Routable routable) {
    routable.get('/hello', (req, res) => 'hello');
  }
}

/// Adds a middleware that refuses every request to its middleware in
/// configureRoutes.
class _LateGuardController extends Controller {
  _LateGuardController() : super(expose: const Expose('/late-guard'));

  @override
  void configureRoutes(Routable routable) {
    middleware.add((req, res) => throw AngelHttpException.forbidden());
    routable.get('/hello', (req, res) => 'hello');
  }
}

bool _refuse(RequestContext req, ResponseContext res) =>
    throw AngelHttpException.notAuthenticated();

/// Adds a wildcard middleware in configureRoutes, and, if [guarded], has
/// middleware of its expose.
class _WildcardController extends Controller {
  _WildcardController(String path, {required bool guarded})
    : super(expose: Expose(path, middleware: guarded ? [_refuse] : []));

  @override
  void configureRoutes(Routable routable) {
    routable
      ..all('*', (req, res) => true)
      ..get('/dashboard', (req, res) => 'dashboard');
  }
}

class PlainController extends Controller {
  @override
  void configureRoutes(Routable routable) {
    routable.get('/ping', (req, res) => 'pong');
  }
}
