import 'dart:convert';

import 'package:angel3_container_mirrors/angel3_container_mirrors.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:test/test.dart';

bool refuse(RequestContext req, ResponseContext res) =>
    throw AngelHttpException.forbidden();

bool stop(RequestContext req, ResponseContext res) {
  res.write('stopped');
  return false;
}

bool first(RequestContext req, ResponseContext res) {
  res.write('first,');
  return true;
}

bool second(RequestContext req, ResponseContext res) {
  res.write('second,');
  return true;
}

class Trace extends HandlerAnnotation {
  final String name;
  const Trace(this.name);

  @override
  RequestHandler get handler => (req, res) {
    res.write('$name,');
    return true;
  };
}

@Expose('/class')
@Middleware([refuse])
class GuardedController extends Controller {
  @override
  void configureRoutes(Routable routable) =>
      routable.get('/manual', (req, res) => 'ran');

  String injected() => 'ran';

  @Expose('/raw')
  String raw(RequestContext req, ResponseContext res) => 'ran';
}

@Expose('/child')
class ChildController extends GuardedController {
  String own() => 'ran';
}

@Middleware([refuse])
mixin Refusing on Controller {}

@Expose('/mixin')
class MixinController extends Controller with Refusing {
  String own() => 'ran';
}

@Expose('/methods')
class MethodsController extends Controller {
  @Middleware([refuse])
  String injected() => 'ran';

  @Middleware([refuse])
  @Expose('/raw')
  String raw(RequestContext req, ResponseContext res) => 'ran';

  @Middleware([stop])
  String stopped() => 'ran';

  @Trace('before')
  @Middleware([first, second])
  @Trace('after')
  String ordered() => 'ran';

  String open() => 'ran';
}

@Expose('/overrides')
class OverridingController extends MethodsController {
  @override
  String injected() => 'ran anyway';
}

@Middleware([refuse])
String refused() => 'ran';

@Middleware([first])
@Middleware([second])
String traced(@Query('q') String q) => 'ran $q';

@Middleware([stop])
String stopped() => 'ran';

void main() {
  late Angel app;

  setUp(() async {
    app = Angel(reflector: const MirrorsReflector());
    for (var controller in [
      GuardedController(),
      ChildController(),
      MixinController(),
      MethodsController(),
      OverridingController(),
    ]) {
      await app.configure(controller.configureServer);
    }
  });

  Future<(int, String)> get(String path) async {
    var rq = MockHttpRequest('GET', Uri.parse(path));
    await rq.close();
    await AngelHttp(app).handleRequest(rq);
    var body = await utf8.decoder.bind(rq.response).join();
    return (rq.response.statusCode, body);
  }

  group('@Middleware on a controller', () {
    for (var path in [
      '/class/manual',
      '/class/injected',
      '/class/raw',
      '/child/own',
      '/mixin/own',
      '/methods/injected',
      '/methods/raw',
      '/overrides/injected',
    ]) {
      test('guards $path', () async {
        var (status, body) = await get(path);
        expect(status, 403);
        expect(body, isNot(contains('ran')));
      });
    }

    test('of a method does not guard another', () async {
      expect(await get('/methods/open'), (200, '"ran"'));
    });

    test('that returns false stops the request', () async {
      expect(await get('/methods/stopped'), (200, 'stopped'));
    });

    test('runs in the order of the annotations', () async {
      expect(await get('/methods/ordered'), (
        200,
        'before,first,second,after,"ran"',
      ));
    });
  });

  group('@Middleware on a function given to ioc', () {
    test('guards it', () async {
      app.get('/ioc', ioc(refused));
      // Read once, and run for each request.
      expect((await get('/ioc')).$1, 403);
      expect((await get('/ioc')).$1, 403);
    });

    test('guards it with an explicit injection', () async {
      app.get(
        '/ioc',
        ioc(refused, injection: const InjectionRequest.constant()),
      );
      expect((await get('/ioc')).$1, 403);
    });

    test('that continues runs it, with what it injects', () async {
      app.get('/ioc', ioc(traced));
      expect(await get('/ioc?q=a'), (200, 'first,second,"ran a"'));
    });

    test('that returns false stops the request', () async {
      app
        ..get('/ioc', ioc(stopped))
        ..get('/ioc', (req, res) => 'next');
      expect(await get('/ioc'), (200, 'stopped'));
    });
  });
}
