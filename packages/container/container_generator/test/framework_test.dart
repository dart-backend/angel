import 'dart:convert';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:test/test.dart';

import 'fixtures/app.dart';

/// The framework's annotation-driven features, with the reflection data
/// generated for `fixtures/app.dart` instead of `dart:mirrors`; the same
/// cases as `framework_mirrors_test`'s `metadata_test.dart`.
void main() {
  late Angel app;
  late AngelHttp http;

  setUp(() {
    app = Angel(reflector: StaticReflector.combine([appReflection]));
    http = AngelHttp(app);
  });

  Future<(int, String)> send(String method, String path) async {
    var rq = MockHttpRequest(method, Uri.parse(path))
      ..headers.set('accept', 'application/json');
    await rq.close();
    await http.handleRequest(rq);
    var body = await rq.response.transform(utf8.decoder).join();
    return (rq.response.statusCode, body);
  }

  group('an @Expose controller', () {
    setUp(() => app.configure(ItemController().configureServer));

    for (var (method, path, expected) in [
      ('GET', '/items/item/5', 'get 5'),
      ('PUT', '/items/item/5', 'put 5'),
      ('DELETE', '/items/item/5', 'delete 5'),
      ('GET', '/items/posts', 'posts'),
      ('GET', '/items/headers', 'headers'),
      ('GET', '/items/getter', 'getter'),
    ]) {
      test('routes $method $path', () async {
        expect(await send(method, path), (200, json.encode(expected)));
      });
    }

    test('injects a @Query parameter', () async {
      expect(await send('GET', '/items/search?q=dart'), (
        200,
        json.encode('search dart'),
      ));
    });

    test('skips a @noExpose method', () async {
      expect((await send('GET', '/items/hidden')).$1, 404);
    });

    test('is named after its class', () {
      expect(app.controllers.keys, contains('ItemController'));
    });
  });

  test('skips an override of a @noExpose method of a base that is not '
      'described, unless it has an @Expose', () async {
    await app.configure(HelpersController().configureServer);
    expect((await send('GET', '/helpers/helper')).$1, 404);
    expect(await send('GET', '/helpers/published'), (
      200,
      json.encode('published'),
    ));
  });

  test('an @Expose that names a static member of its class', () async {
    await app.configure(LimitsController().configureServer);
    expect(await send('GET', '/limits/max'), (200, json.encode('max')));
  });

  test('@Middleware on a service and its methods', () async {
    app.use('/query', QueryService());
    expect((await send('GET', '/query/foo')).$2, 'Service with Middleware');
  });

  test('@Hooks on a service and its methods', () async {
    var service = HookedService(CountedService())..addHooks(app);
    hookCalls = 0;
    await service.index();
    expect(hookCalls, 2);
  });

  group('@Hooks of a service given to app.use', () {
    for (var (where, service) in <(String, Service Function())>[
      ('its class', HookedClassService.new),
      ('a method', HookedMethodService.new),
      ('a method inherited from a mixin', HookedMixinService.new),
      ('a method inherited from a described class', HookedChildService.new),
      (
        'a method, mapped,',
        () => HookedMethodService().map((data) => data, (data) => data),
      ),
    ]) {
      test('on $where run', () async {
        app.use('/service', service());
        var (status, body) = await send('GET', '/service');
        expect(status, 403);
        expect(body, contains('hook'));
      });
    }

    test('on a method do not run for another', () async {
      app
        ..use('/method', HookedMethodService())
        ..use('/mixin', HookedMixinService());
      expect((await send('GET', '/method/5')).$1, 200);
      expect((await send('GET', '/mixin/5')).$1, 200);
    });
  });

  test('@Middleware on a top-level handler', () async {
    app.get('/meta', annotatedHandler);
    expect((await send('GET', '/meta')).$2, 'Middleware');
  });

  test('ioc on a top-level function', () async {
    app.get('/hello/:name', ioc(hello));
    expect(await send('GET', '/hello/bob'), (200, json.encode('Hello, bob!')));
  });

  group('the annotations of a base controller the reflector cannot '
      'describe', () {
    test('of a private base apply', () async {
      await app.configure(PrivateController().configureServer);
      var (status, body) = await send('GET', '/private');
      expect(status, 403);
      expect(body, contains('private base'));
    });

    test('of a generic base, of another library, apply', () async {
      await app.configure(GenericController().configureServer);
      var (status, body) = await send('GET', '/generic');
      expect(status, 403);
      expect(body, contains('generic base'));
    });

    test('apply farthest first, before those of the class, once', () async {
      await app.configure(TaggedController().configureServer);
      expect(await send('GET', '/tagged'), (
        200,
        'outer inner own ${json.encode('served')}',
      ));
    });
  });

  group('the annotations of a mixin', () {
    test('apply to the class, and its subclasses', () async {
      await app.configure(MixinController().configureServer);
      await app.configure(MixinChildController().configureServer);
      for (var path in ['/mixin', '/mixin-child']) {
        var (status, body) = await send('GET', path);
        expect(status, 403);
        expect(body, contains('mixin'));
      }
    });

    test('apply after the superclass\'s, in order, before the '
        'class\'s', () async {
      await app.configure(MixinsController().configureServer);
      expect(await send('GET', '/mixins'), (
        200,
        'outer mixin generic mixin own ${json.encode('served')}',
      ));
    });

    test('of a method apply to its override', () async {
      await app.configure(MixinMethodsController().configureServer);
      var (status, body) = await send('GET', '/mixin-methods/remove');
      expect(status, 403);
      expect(body, contains('mixin method'));
      expect((await send('GET', '/mixin-methods/helper')).$1, 404);
    });
  });

  group('the annotations of a method that a controller overrides, of a base '
      'the reflector cannot describe', () {
    test('of a private base guard the override', () async {
      await app.configure(PrivateMethodsController().configureServer);
      var (status, body) = await send('GET', '/private-methods/remove');
      expect(status, 403);
      expect(body, contains('private method'));
    });

    test('of a generic base, of another library, guard the override', () async {
      await app.configure(GenericMethodsController().configureServer);
      var (status, body) = await send('GET', '/generic-methods/remove');
      expect(status, 403);
      expect(body, contains('generic base'));
    });

    test('apply before the override\'s own', () async {
      await app.configure(GenericMethodsController().configureServer);
      expect(await send('GET', '/generic-methods/tagged'), (
        200,
        'base own ${json.encode('own')}',
      ));
    });
  });

  group('@Middleware', () {
    Future<void> refused(String path) async {
      var (status, body) = await send('GET', path);
      expect(status, 403);
      expect(body, contains('middleware'));
    }

    test('on a controller guards its routes', () async {
      await app.configure(MiddlewareController().configureServer);
      await refused('/middleware');
    });

    test('on a base, or a mixin, that is not described guards a '
        'controller\'s routes', () async {
      await app.configure(MiddlewareBaseController().configureServer);
      await app.configure(MiddlewareMixinController().configureServer);
      await refused('/middleware-base');
      await refused('/middleware-mixin');
    });

    test('on a method guards it, and its override, alone', () async {
      await app.configure(MiddlewareMethodsController().configureServer);
      await refused('/middleware-methods/own');
      await refused('/middleware-methods/remove');
      expect(await send('GET', '/middleware-methods/open'), (
        200,
        json.encode('open'),
      ));
    });

    test('on a function given to ioc guards it, also with an explicit '
        'injection', () async {
      app
        ..get('/ioc/:name', ioc(guardedHello))
        ..get(
          '/explicit/:name',
          ioc(
            guardedHello,
            injection: const InjectionRequest.constant(required: ['name']),
          ),
        );
      await refused('/ioc/bob');
      await refused('/explicit/bob');
    });
  });

  group('a HandlerAnnotation', () {
    Future<void> refused(String path, String reason) async {
      var (status, body) = await send('GET', path);
      expect(status, 403);
      expect(body, contains(reason));
    }

    test('on a function guards it, as a handler and given to ioc', () async {
      app
        ..get('/handler', refusedHandler)
        ..mount('/routable', Routable()..get('/handler', refusedHandler))
        ..get('/ioc/:name', ioc(refusedHello));
      await refused('/handler', 'function');
      await refused('/routable/handler', 'function');
      await refused('/ioc/bob', 'function');
    });

    test('on a base of a service that is not described guards it', () async {
      app.use('/service', GuardedService());
      await refused('/service', 'service base');
    });

    test('on a method of a service guards it alone', () async {
      app.use('/service', GuardedMethodService());
      await refused('/service', 'service method');
      expect((await send('GET', '/service/5')).$1, 200);
    });

    for (var (base, service) in <(String, Service Function())>[
      ('a generic base', GenericIndexService.new),
      ('a mixin', MixinIndexService.new),
      ('a private base', PrivateIndexService.new),
      ('a base that is not injectable', UndescribedIndexService.new),
    ]) {
      test('on a method that a service inherits from $base, without '
          'overriding it, guards it', () async {
        app.use('/service', service());
        await refused('/service', 'inherited from $base');
      });
    }

    test('on an inherited method does not guard another', () async {
      app
        ..use('/generic', GenericIndexService())
        ..use('/mixin', MixinIndexService());
      expect((await send('GET', '/generic/5')).$1, 200);
      expect((await send('GET', '/mixin/5')).$1, 200);
    });

    test('on a method inherited through a class that is described guards '
        'it', () async {
      app.use('/service', DescribedIndexService());
      await refused('/service', 'inherited from a mixin');
    });

    test('on the method that an inherited one overrides guards it', () async {
      app.use('/service', OverridingIndexService());
      await refused('/service', 'inherited from a generic base');
    });
  });

  test('@Middleware on a method that a service inherits without overriding '
      'it guards it', () async {
    app
      ..use('/mixin', MixinIndexService())
      ..use('/described', DescribedIndexService());
    for (var path in ['/mixin/5', '/described/5']) {
      var (status, body) = await send('DELETE', path);
      expect(status, 403);
      expect(body, contains('middleware'));
    }
  });
}
