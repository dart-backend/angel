import 'dart:convert';

import 'package:angel3_container_mirrors/angel3_container_mirrors.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:test/test.dart';

bool refuse(RequestContext req, ResponseContext res) =>
    throw AngelHttpException.forbidden();

bool first(RequestContext req, ResponseContext res) {
  res.write('first,');
  return true;
}

bool second(RequestContext req, ResponseContext res) {
  res.write('second,');
  return true;
}

class Refuse extends HandlerAnnotation {
  const Refuse();

  @override
  RequestHandler get handler => refuse;
}

/// Its handler is a new one each time it is read.
class Trace extends HandlerAnnotation {
  final String name;
  const Trace(this.name);

  @override
  RequestHandler get handler => (req, res) {
    res.write('$name,');
    return true;
  };
}

class Wrap extends HandlerAnnotation {
  const Wrap();

  @override
  RequestHandler get handler => around((req, res, next) async {
    res.write('before,');
    await next();
    res.write('after');
  });
}

@Refuse()
String refusedByAnnotation(RequestContext req, ResponseContext res) => 'ran';

@Middleware([refuse])
String refusedByMiddleware(RequestContext req, ResponseContext res) => 'ran';

@Trace('a')
@Middleware([first])
@Trace('b')
@Middleware([second])
void traced(RequestContext req, ResponseContext res) => res.write('ran');

@Wrap()
bool wrapped(RequestContext req, ResponseContext res) {
  res.write('ran,');
  return true;
}

@Refuse()
String injected() => 'ran';

@Expose('/configured')
class ConfiguredController extends Controller {
  final RequestHandler handler;

  ConfiguredController(this.handler);

  @override
  void configureRoutes(Routable routable) {
    routable
      ..get('/x', handler)
      ..chain([(req, res) => true]).get('/chained', handler);
  }
}

@Refuse()
class GuardedService extends MapService {}

class InheritingService extends GuardedService {}

class GuardedMethodService extends MapService {
  @override
  @Refuse()
  Future<List<Map<String, dynamic>>> index([Map<String, dynamic>? params]) =>
      super.index(params);
}

class OverridingService extends GuardedMethodService {
  @override
  Future<List<Map<String, dynamic>>> index([
    Map<String, dynamic>? params,
  ]) async => [];
}

@Middleware([refuse])
class MiddlewareService extends MapService {}

@Trace('class')
class TracedService extends MapService {
  @override
  @Trace('method')
  @Middleware([first])
  @Middleware([second])
  Future<List<Map<String, dynamic>>> index([Map<String, dynamic>? params]) =>
      super.index(params);
}

/// What [Service.map] makes of [service].
Service<String?, Map<String, dynamic>> mapped(
  Service<String?, Map<String, dynamic>> service,
) => service.map<Map<String, dynamic>>((data) => data, (data) => data);

void main() {
  late Angel app;

  setUp(() => app = Angel(reflector: const MirrorsReflector()));

  Future<(int, String)> get(String path, {String host = 'localhost'}) async {
    var rq = MockHttpRequest('GET', Uri.parse(path))..headers.set('host', host);
    await rq.close();
    await AngelHttp(app).handleRequest(rq);
    var body = await utf8.decoder.bind(rq.response).join();
    return (rq.response.statusCode, body);
  }

  bool pass(RequestContext req, ResponseContext res) => true;

  /// Each way to add a route of a handler, and its path.
  final ways = <String, Future<void> Function(RequestHandler)>{
    '/app': (h) async => app.get('/app', h),
    '/chain': (h) async => app.chain([pass]).get('/chain', h),
    '/chained-twice': (h) async =>
        app.chain([pass]).chain([pass]).get('/chained-twice', h),
    '/group/x': (h) async => app.group('/group', (r) => r.get('/x', h)),
    '/group-chain/x': (h) async => app.group(
      '/group-chain',
      (r) => r.chain([pass]).get('/x', h),
      middleware: [pass],
    ),
    '/routable/x': (h) async =>
        app.mount('/routable', Routable()..get('/x', h)),
    '/router/x': (h) async =>
        app.mount('/router', Router<RequestHandler>()..get('/x', h)),
    '/later/x': (h) async {
      var routable = Routable();
      app.mount('/later', routable);
      routable.get('/x', h);
    },
    '/sub/x': (h) async => app.mount(
      '/sub',
      // A reflector of its own, which is not that of the app.
      Angel(reflector: MirrorsReflector())..get('/x', h),
    ),
    '/configured/x': (h) =>
        app.configure(ConfiguredController(h).configureServer),
    '/configured/chained': (h) =>
        app.configure(ConfiguredController(h).configureServer),
  };

  for (var MapEntry(key: path, value: add) in ways.entries) {
    for (var production in [false, true]) {
      group('of a handler added at $path'
          '${production ? ', once optimized' : ''}', () {
        Future<(int, String)> send(RequestHandler handler) async {
          await add(handler);
          if (production) app.optimizeForProduction(force: true);
          return get(path);
        }

        test('a HandlerAnnotation guards it', () async {
          expect((await send(refusedByAnnotation)).$1, 403);
        });

        test('a @Middleware guards it', () async {
          expect((await send(refusedByMiddleware)).$1, 403);
        });

        test('they run once, in their order', () async {
          expect(await send(traced), (200, 'a,first,b,second,ran'));
        });

        test('one of around runs around it', () async {
          expect(await send(wrapped), (200, 'before,ran,after'));
        });
      });
    }
  }

  test('of a handler run after the middleware of its route', () async {
    app.chain([first]).get('/x', traced, middleware: [second]);
    expect((await get('/x')).$2, 'first,second,a,first,b,second,ran');
  });

  test('of a handler of a HostnameRouter\'s app guard it', () async {
    var hosted = Angel(reflector: const MirrorsReflector())
      ..mount('/routable', Routable()..get('/x', refusedByAnnotation))
      ..get('/open', (req, res) => 'open');
    app.fallback(HostnameRouter(apps: {'api.test': hosted}).handleRequest);
    expect((await get('/open', host: 'api.test')).$2, '"open"');
    expect((await get('/routable/x', host: 'api.test')).$1, 403);
  });

  test('of a function given to ioc guard it, also with an explicit '
      'injection', () async {
    app
      ..get('/ioc', ioc(injected))
      ..get(
        '/explicit',
        ioc(injected, injection: const InjectionRequest.constant()),
      );
    expect((await get('/ioc')).$1, 403);
    expect((await get('/explicit')).$1, 403);
  });

  group('of a service', () {
    for (var (name, service) in <(String, Service Function())>[
      ('its class', GuardedService.new),
      ('a superclass', InheritingService.new),
      ('a method', GuardedMethodService.new),
      ('a method it overrides', OverridingService.new),
      ('its class, as @Middleware,', MiddlewareService.new),
      ('its class, wrapped already,', () => HookedService(GuardedService())),
      ('its class, mapped,', () => mapped(GuardedService())),
      ('a method, mapped,', () => mapped(GuardedMethodService())),
      ('its class, mapped twice,', () => mapped(mapped(GuardedService()))),
      (
        'its class, wrapped and mapped,',
        () => HookedService(mapped(HookedService(GuardedService()))),
      ),
    ]) {
      test('$name guards it', () async {
        app.use('/service', service());
        expect((await get('/service')).$1, 403);
      });
    }

    test('a method of a mapped one does not guard another', () async {
      var service = GuardedMethodService();
      await service.create({'text': 'a'});
      app.use('/service', mapped(service));
      expect((await get('/service/0')).$1, 200);
    });

    test('a method does not guard another', () async {
      var service = GuardedMethodService();
      await service.create({'text': 'a'});
      app.use('/service', service);
      expect((await get('/service/0')).$1, 200);
    });

    test('run once, those of the class first, all in their order', () async {
      app.use('/service', TracedService());
      expect(
        (await get('/service')).$2,
        startsWith('class,method,first,second,['),
      );
    });

    test('do not guard calls of server code', () async {
      var service = app.use('/service', GuardedService());
      expect(await service.index(), isEmpty);
    });
  });
}
