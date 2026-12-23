import 'dart:convert';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_container_mirrors/angel3_container_mirrors.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

bool refuse(RequestContext req, ResponseContext res) =>
    throw AngelHttpException.forbidden();

class Refuse extends HandlerAnnotation {
  const Refuse();

  @override
  RequestHandler get handler => refuse;
}

class Trace extends HandlerAnnotation {
  const Trace();

  @override
  RequestHandler get handler => (req, res) {
    res.write('guard,');
    return true;
  };
}

/// Handlers with annotations. The framework reads those of a function once,
/// for all apps, so each test tears them off a new instance, as functions
/// that no reflector has described yet.
class Handlers {
  @Refuse()
  String refused(RequestContext req, ResponseContext res) => 'ran';

  @Trace()
  void traced(RequestContext req, ResponseContext res) => res.write('ran');

  @Refuse()
  String injected() => 'ran';
}

class GuardedService extends MapService {}

/// Has [guard] run before its routes.
@Expose('/controller')
class GuardedController extends Controller {
  final RequestHandler guard;

  GuardedController(this.guard);

  @override
  List<RequestHandler> get middleware => [guard];

  @Expose('/x')
  String x() => 'ran';
}

/// An app without a reflector, whose logger does not print that it has none.
Angel plain() => Angel(logger: Logger.detached('plain'));

/// The annotations of handlers that only the reflector of a mounted, or a
/// hosted, app describes: not that of the app which serves the requests.
void main() {
  Future<(int, String)> get(Angel app, String path) async {
    var rq = MockHttpRequest('GET', Uri.parse(path))
      ..headers.set('host', 'api.test');
    await rq.close();
    await AngelHttp(app).handleRequest(rq);
    var body = await utf8.decoder.bind(rq.response).join();
    return (rq.response.statusCode, body);
  }

  RequestHandler explicit(Function function) =>
      ioc(function, injection: const InjectionRequest.constant());

  /// How the app that serves the requests comes to serve [inner].
  final ways = <String, void Function(Angel outer, Angel inner)>{
    'mounted on it': (outer, inner) => outer.mount('/api', inner),
    'mounted two deep': (outer, inner) =>
        outer.mount('/', plain()..mount('/api', inner)),
    'mounted through a chain and a router': (outer, inner) => outer
        .chain([(req, res) => true])
        .mount('/', Router<RequestHandler>()..mount('/api', inner)),
    'of a HostnameRouter': (outer, inner) => outer.fallback(
      HostnameRouter(apps: {'api.test': plain()..mount('/api', inner)})
          .handleRequest,
    ),
  };

  for (var (kind, reflector) in <(String, Reflector Function())>[
    ('has no reflector', () => const ThrowingReflector()),
    ('has one that does not describe them', () => StaticReflector.combine([])),
  ]) {
    for (var MapEntry(key: way, value: serve) in ways.entries) {
      for (var production in [false, true]) {
        group('of an app $way, where the app that serves it $kind'
            '${production ? ', once optimized' : ''}', () {
          Future<(int, String)> send(void Function(Angel inner) add) async {
            var inner = Angel(reflector: const MirrorsReflector());
            add(inner);
            var outer = Angel(reflector: reflector());
            serve(outer, inner);
            if (production) outer.optimizeForProduction(force: true);
            return get(outer, '/api/x');
          }

          test('guard a handler', () async {
            expect(
              (await send((a) => a.get('/x', Handlers().refused))).$1,
              403,
            );
          });

          test('guard a handler of a plain router', () async {
            for (var router in [Routable(), Router<RequestHandler>()]) {
              router.get('/x', Handlers().refused);
              expect((await send((a) => a.mount('/', router))).$1, 403);
            }
          });

          test('guard a function given to ioc', () async {
            expect(
              (await send((a) => a.get('/x', explicit(Handlers().injected))))
                  .$1,
              403,
            );
          });

          test('guard a function given to ioc, of a plain router', () async {
            var routable = Routable()..get('/x', explicit(Handlers().injected));
            expect((await send((a) => a.mount('/', routable))).$1, 403);
          });

          test('run once', () async {
            var routable = Routable()..get('/x', Handlers().traced);
            for (var add in <void Function(Angel)>[
              (a) => a.get('/x', Handlers().traced),
              (a) => a.mount('/', routable),
            ]) {
              expect(await send(add), (200, 'guard,ran'));
            }
          });
        });
      }
    }
  }

  group('of a function given to ioc, in an app of a HostnameRouter, guard '
      'it', () {
    String open(RequestContext req, ResponseContext res) => 'ran';

    for (var (where, path, add)
        in <(String, String, Future<void> Function(Angel, RequestHandler))>[
          (
            'as middleware of a route',
            '/x',
            (app, guard) async => app.get('/x', open, middleware: [guard]),
          ),
          (
            'inside chain',
            '/x',
            (app, guard) async => app.get('/x', chain([guard, open])),
          ),
          (
            'inside a chain of a chain',
            '/x',
            (app, guard) async => app.get(
              '/x',
              chain([
                chain([guard]),
                open,
              ]),
            ),
          ),
          (
            'in Controller.middleware',
            '/controller/x',
            (app, guard) =>
                app.configure(GuardedController(guard).configureServer),
          ),
        ]) {
      for (var nested in [false, true]) {
        test('$where${nested ? ', of a router in another' : ''}', () async {
          var hosted = Angel(reflector: const MirrorsReflector());
          await add(hosted, explicit(Handlers().injected));
          for (var i = 0; i < (nested ? 2 : 1); i++) {
            hosted = plain()
              ..fallback(
                HostnameRouter(apps: {'api.test': hosted}).handleRequest,
              );
          }
          expect((await get(hosted, path)).$1, 403);
        });
      }
    }
  });

  test('of an app mounted once the one that serves it has served a request '
      'guard its handlers', () async {
    var handler = Handlers().refused;
    var router = Router<RequestHandler>();
    var outer = plain()
      ..mount('/api', router)
      ..get('/first', handler);
    expect((await get(outer, '/first')).$1, 200);

    router.mount(
      '/late',
      Angel(reflector: const MirrorsReflector())
        ..mount('/', Routable()..get('/x', handler)),
    );
    expect((await get(outer, '/api/late/x')).$1, 403);
  });

  test('a mapped service warns of the one it maps, if the reflector does not '
      'describe that', () {
    var warnings = <String>[];
    var logger = Logger.detached('test')
      ..onRecord.listen((record) => warnings.add(record.message));
    Angel(reflector: StaticReflector.combine([]), logger: logger).use(
      '/service',
      GuardedService().map<Map<String, dynamic>>(
        (data) => data,
        (data) => data,
      ),
    );
    expect(warnings, [contains('no information about GuardedService')]);
  });
}
