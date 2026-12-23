import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/src/core/annotation_handlers.dart'
    show reflectorsOf;
import 'package:logging/logging.dart';
import 'package:test/test.dart';

/// [reflectorsOf], which runs for each request: it walks the routers mounted
/// on an app only once they have changed, as the app may have many, as one
/// for each service.
void main() {
  Angel app(Reflector reflector) =>
      Angel(reflector: reflector, logger: Logger.detached('test'));

  late Angel outer;
  late Router<RequestHandler> router;

  setUp(() {
    router = Router<RequestHandler>();
    outer = app(StaticReflector.combine([]))..mount('/api', router);
    for (var i = 0; i < 20; i++) {
      outer.use('/s$i', MapService());
    }
  });

  test('are the same, not found again, while no router changes', () {
    var first = reflectorsOf(outer);
    expect(reflectorsOf(outer), same(first));
  });

  test('are found again once an app is mounted, also on a router of the '
      "user's own", () {
    var first = reflectorsOf(outer);
    var reflector = StaticReflector.combine([]);
    router.mount('/late', app(reflector));
    var again = reflectorsOf(outer);
    expect(again, isNot(same(first)));
    expect(again, [first.single, reflector]);
    expect(reflectorsOf(outer), same(again));
  });

  test('are found again once a router is mounted on an app mounted on it', () {
    var inner = app(const ThrowingReflector());
    outer.mount('/inner', inner);
    var first = reflectorsOf(outer);
    var reflector = StaticReflector.combine([]);
    inner.mount('/deeper', app(reflector));
    expect(reflectorsOf(outer), [first.single, reflector]);
  });

  test('also in production, of an app that is not flattened', () {
    var hosted = app(StaticReflector.combine([]));
    hosted.optimizeForProduction(force: true);
    var first = reflectorsOf(hosted);
    expect(reflectorsOf(hosted), same(first));
  });
}
