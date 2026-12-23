import 'dart:convert';

import 'package:angel3_container_mirrors/angel3_container_mirrors.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:test/test.dart';

/// Writes [name] to the response, so a test sees which handlers ran, in
/// which order.
class Trace extends HandlerAnnotation {
  final String name;
  const Trace(this.name);

  @override
  RequestHandler get handler => (req, res) {
    res.write('$name,');
    return true;
  };
}

/// Stops the request, as a check that refuses it would.
class Refuse extends HandlerAnnotation {
  const Refuse();

  @override
  RequestHandler get handler =>
      (req, res) => throw AngelHttpException.forbidden();
}

/// Counts the reads of its [handler], by [name], and writes how many
/// requests the handler read has had, so a test sees which routes share one.
class Counted extends HandlerAnnotation {
  static final reads = <String, int>{};

  final String name;
  const Counted(this.name);

  @override
  RequestHandler get handler {
    reads.update(name, (n) => n + 1, ifAbsent: () => 1);
    var requests = 0;
    return (req, res) {
      res.write('$name:${++requests},');
      return true;
    };
  }
}

bool exposed(RequestContext req, ResponseContext res) {
  res.write('class-expose,');
  return true;
}

bool methodExposed(RequestContext req, ResponseContext res) {
  res.write('method-expose,');
  return true;
}

@Expose('/traced', middleware: [exposed])
@Trace('class')
class TracedController extends Controller {
  TracedController() {
    middleware.add((req, res) {
      res.write('field,');
      return true;
    });
  }

  @Expose('/both', middleware: [methodExposed])
  @Trace('method')
  @Trace('method2')
  String both() => 'done';

  @Expose('/plain')
  String plain() => 'done';

  @Expose('/raw')
  @Trace('raw')
  void raw(RequestContext req, ResponseContext res) => res.write('done');
}

/// Without handlers that write first: a handler that throws once the
/// response has a body leaves the request unfinished, apart from this test.
@Expose('/guarded')
class GuardedController extends Controller {
  @Expose('/refused')
  @Refuse()
  String refused() => 'done';

  @Expose('/open')
  String open() => 'open';
}

/// Refuses every route, of its methods and of [configureRoutes].
@Expose('/locked')
@Refuse()
class LockedController extends Controller {
  @override
  void configureRoutes(Routable routable) {
    routable.get('/manual', (req, res) => 'manual');
  }

  @Expose('/method')
  String method() => 'method';
}

/// Traces the routes of [configureRoutes], before those of its methods.
@Expose('/configured')
@Trace('class')
class ConfiguredController extends Controller {
  @override
  void configureRoutes(Routable routable) {
    routable.get('/manual', (req, res) => 'manual');
  }

  @Expose('/method')
  String method() => 'method';
}

@Trace('base')
abstract class BaseController extends Controller {}

@Refuse()
abstract class RefusingBaseController extends Controller {}

/// Has the annotations of its superclass, before its own, once.
@Expose('/child')
@Trace('base')
@Trace('child')
class ChildController extends BaseController {
  @Expose('/method')
  String method() => 'method';
}

@Expose('/refused-child')
class RefusedChildController extends RefusingBaseController {
  @Expose('/method')
  String method() => 'method';
}

@Refuse()
mixin Refusing on Controller {}

/// Refuses every route, through its mixin.
@Expose('/mixin-refused')
class MixinRefusedController extends Controller with Refusing {
  @override
  void configureRoutes(Routable routable) {
    routable.get('/manual', (req, res) => 'manual');
  }

  @Expose('/method')
  String method() => 'method';
}

/// Refuses its routes through the mixin of its superclass.
abstract class MixinRefusedBase extends Controller with Refusing {}

@Expose('/mixin-refused-child')
class MixinRefusedChild extends MixinRefusedBase {
  @Expose('/method')
  String method() => 'method';
}

@Trace('mixin')
mixin Traced on Controller {}

@Trace('generic-mixin')
mixin GenericTraced<T> on Controller {}

/// Has the annotations of its superclass, its mixins, then its own.
@Expose('/mixins')
@Trace('own')
class MixinsController extends BaseController with Traced, GenericTraced<int> {
  @Expose('/method')
  String method() => 'method';
}

/// Base controllers whose methods have annotations, which their overrides
/// keep, farthest first, then their own, each once.
abstract class GuardedBase extends Controller {
  @Refuse()
  String remove() => 'removed';

  @Trace('base')
  String traced() => 'base';
}

abstract class GenericGuardedBase<T> extends GuardedBase {
  @override
  @Trace('generic')
  String traced() => 'generic';
}

@Expose('/overrides')
class OverridingController extends GenericGuardedBase<int> {
  @override
  String remove() => 'removed anyway';

  @override
  @Trace('base')
  @Trace('own')
  String traced() => 'own';
}

/// Adds no routes in configureRoutes, but an app, and keeps the router, to
/// which routes are added later.
@Expose('/late')
@Trace('class')
class LateRoutesController extends Controller {
  final reports = Angel();
  late Routable kept;

  @override
  void configureRoutes(Routable routable) {
    kept = routable;
    routable.mount('/reports', reports);
  }
}

/// Has the middleware of its `@Expose`, a class annotation and its own, and
/// a wildcard middleware and a route in configureRoutes.
@Expose('/shared', middleware: [exposed])
@Trace('class')
class SharedController extends Controller {
  SharedController() {
    middleware.add((req, res) {
      res.write('field,');
      return true;
    });
  }

  @override
  void configureRoutes(Routable routable) {
    routable
      ..all('*', (req, res) {
        res.write('wildcard,');
        return true;
      })
      ..get('/manual', (req, res) => 'manual');
  }

  @Expose('/method')
  String method() => 'method';
}

/// Runs [around] the handlers after it, noting when in [log].
class Wrap extends HandlerAnnotation {
  static final log = <String>[];

  const Wrap();

  @override
  RequestHandler get handler => around((req, res, next) async {
    log.add('before');
    await next();
    log.add('after');
  });
}

/// A class annotation of [around], with a wildcard middleware and a route
/// in configureRoutes, and a method.
@Expose('/wrapped')
@Wrap()
class WrappedController extends Controller {
  @override
  void configureRoutes(Routable routable) {
    routable
      ..all('*', (req, res) {
        Wrap.log.add('wildcard');
        return true;
      })
      ..get('/manual', (req, res) {
        Wrap.log.add('manual');
        return 'manual';
      });
  }

  @Expose('/method')
  String method() {
    Wrap.log.add('method');
    return 'method';
  }
}

/// Adds to its middleware in configureRoutes, as it adds a route, and has
/// a method.
@Expose('/late-middleware')
class LateMiddlewareController extends Controller {
  @override
  void configureRoutes(Routable routable) {
    middleware.add((req, res) {
      res.write('late,');
      return true;
    });
    routable.get('/manual', (req, res) => 'manual');
  }

  @Expose('/method')
  String method() => 'method';
}

/// Adds nothing in configureRoutes, but keeps the router.
@Expose('/kept')
@Trace('class')
class KeptRoutesController extends Controller {
  late Routable kept;

  @override
  void configureRoutes(Routable routable) => kept = routable;
}

/// A class annotation, read once, of every route; a method's, of its own.
@Expose('/counted')
@Counted('class')
class CountedController extends Controller {
  @override
  void configureRoutes(Routable routable) {
    routable.get('/manual', (req, res) => 'manual');
  }

  @Expose('/a')
  @Counted('a')
  String a() => 'a';

  @Expose('/b')
  @Counted('b')
  String b() => 'b';
}

void main() {
  late Angel app;

  setUp(() async {
    app = Angel(reflector: MirrorsReflector());
    await app.mountController<TracedController>();
    await app.mountController<GuardedController>();
    await app.mountController<LockedController>();
    await app.mountController<ConfiguredController>();
    await app.mountController<ChildController>();
    await app.mountController<RefusedChildController>();
    await app.mountController<OverridingController>();
    await app.mountController<SharedController>();
  });

  Future<(int, String)> get(String path) async {
    var rq = MockHttpRequest('GET', Uri(path: path));
    await AngelHttp(app).handleRequest(rq);
    var body = await utf8.decoder.bind(rq.response).join();
    return (rq.response.statusCode, body);
  }

  test('runs the class\'s and the method\'s annotations, in order', () async {
    var (status, body) = await get('/traced/both');
    expect(status, 200);
    expect(
      body,
      'class-expose,class,field,method-expose,method,method2,"done"',
    );
  });

  test('a method without annotations has its class\'s', () async {
    var (_, body) = await get('/traced/plain');
    expect(body, 'class-expose,class,field,"done"');
  });

  test('an annotation that throws stops the request', () async {
    var (status, body) = await get('/guarded/refused');
    expect(status, 403);
    expect(body, isNot(contains('done')));
    expect((await get('/guarded/open')).$2, '"open"');
  });

  test('applies to a method that takes the request and response', () async {
    var (_, body) = await get('/traced/raw');
    expect(body, 'class-expose,class,field,raw,done');
  });

  group('of a class', () {
    test('guards the routes of configureRoutes', () async {
      expect((await get('/locked/manual')).$1, 403);
      expect((await get('/locked/method')).$1, 403);
    });

    test('runs on the routes of configureRoutes after the middleware of the '
        'class\'s @Expose, and before the controller\'s, as on its '
        'methods', () async {
      expect(await get('/shared/manual'), (
        200,
        'class-expose,class,field,wildcard,"manual"',
      ));
    });

    test('runs once, with that middleware, of a request that matches a '
        'wildcard and a route', () async {
      expect(await get('/shared/method'), (
        200,
        'class-expose,class,field,wildcard,"method"',
      ));
    });

    test('of around runs around the routes of configureRoutes and of its '
        'methods, once', () async {
      await app.mountController<WrappedController>();
      Wrap.log.clear();
      expect(await get('/wrapped/manual'), (200, '"manual"'));
      expect(Wrap.log, ['before', 'wildcard', 'manual', 'after']);
      Wrap.log.clear();
      expect(await get('/wrapped/method'), (200, '"method"'));
      expect(Wrap.log, ['before', 'wildcard', 'method', 'after']);
    });

    test('runs with the middleware that configureRoutes adds to the '
        'controller\'s, on its routes and those of the methods', () async {
      await app.mountController<LateMiddlewareController>();
      expect(await get('/late-middleware/manual'), (200, 'late,"manual"'));
      expect(await get('/late-middleware/method'), (200, 'late,"method"'));
    });

    test('runs before the handlers of configureRoutes', () async {
      expect(await get('/configured/manual'), (200, 'class,"manual"'));
      expect(await get('/configured/method'), (200, 'class,"method"'));
    });

    test('is read once, and its handler shared by every route, where a '
        'method\'s is read for its own', () async {
      Counted.reads.clear();
      await app.mountController<CountedController>();
      expect(Counted.reads, {'class': 1, 'a': 1, 'b': 1});
      expect(await get('/counted/a'), (200, 'class:1,a:1,"a"'));
      expect(await get('/counted/b'), (200, 'class:2,b:1,"b"'));
      expect(await get('/counted/manual'), (200, 'class:3,"manual"'));
      expect(await get('/counted/a'), (200, 'class:4,a:2,"a"'));
    });

    test('guards the routes added after configureRoutes, to an app it mounts '
        'or the router it kept', () async {
      var controller = LateRoutesController();
      await app.configure(controller.configureServer);
      controller.reports.get('/daily', (req, res) => 'daily');
      controller.kept.get('/later', (req, res) => 'later');
      expect(await get('/late/reports/daily'), (200, 'class,"daily"'));
      expect(await get('/late/later'), (200, 'class,"later"'));
    });

    test('guards the routes added after configureRoutes, which added '
        'none', () async {
      var controller = KeptRoutesController();
      await app.configure(controller.configureServer);
      controller.kept.get('/later', (req, res) => 'later');
      expect(await get('/kept/later'), (200, 'class,"later"'));
    });

    test('keeps an app that configureRoutes mounts before it has routes among '
        'the children, whose hooks run', () async {
      var controller = LateRoutesController();
      var started = false;
      controller.reports.startupHooks.add((_) => started = true);
      await app.configure(controller.configureServer);
      expect(app.children, contains(same(controller.reports)));
      await app.runStartupHooks();
      expect(started, isTrue);
    });

    test('of a superclass applies, before the class\'s, once', () async {
      expect(await get('/child/method'), (200, 'base,child,"method"'));
      expect((await get('/refused-child/method')).$1, 403);
    });

    test('of a mixin guards the routes, of the class and of its '
        'subclasses', () async {
      await app.mountController<MixinRefusedController>();
      await app.mountController<MixinRefusedChild>();
      expect((await get('/mixin-refused/method')).$1, 403);
      expect((await get('/mixin-refused/manual')).$1, 403);
      expect((await get('/mixin-refused-child/method')).$1, 403);
    });

    test('of mixins applies after the superclass\'s, in order, before the '
        'class\'s', () async {
      await app.mountController<MixinsController>();
      expect(await get('/mixins/method'), (
        200,
        'base,mixin,generic-mixin,own,"method"',
      ));
    });
  });

  group('of a method', () {
    test('that a subclass overrides guards the override', () async {
      expect((await get('/overrides/remove')).$1, 403);
    });

    test('that a subclass overrides applies, farthest first, before the '
        'override\'s, once', () async {
      expect(await get('/overrides/traced'), (200, 'base,generic,own,"own"'));
    });
  });
}
