import 'package:angel3_route/angel3_route.dart';
import 'package:test/test.dart';

/// `Router.changeCount`, which tells whether any router has changed, so that
/// what is worked out from a tree of routers can be kept.
void main() {
  /// Whether [change] adds to `Router.changeCount`.
  bool changes(void Function() change) {
    var before = Router.changeCount;
    change();
    return Router.changeCount > before;
  }

  test('grows when a route is added, to any router', () {
    var router = Router<String>();
    var other = Router<String>();
    expect(changes(() => router.get('/', 'root')), isTrue);
    expect(changes(() => other.post('/x', 'x')), isTrue);
  });

  test('grows when a router is mounted, chained or grouped', () {
    var router = Router<String>();
    expect(changes(() => router.mount('/a', Router<String>())), isTrue);
    expect(changes(() => router.chain(['mw'])), isTrue);
    expect(changes(() => router.group('/g', (r) {})), isTrue);
  });

  test('grows when a route is added to a router mounted in another', () {
    var inner = Router<String>();
    Router<String>().mount('/inner', inner);
    expect(changes(() => inner.get('/x', 'x')), isTrue);
  });

  test('stays the same when routes are resolved or listed', () {
    var router = Router<String>()
      ..get('/x', 'x')
      ..mount('/a', Router<String>()..get('/y', 'y'));
    expect(
      changes(() {
        router.resolveAbsolute('/a/y').toList();
        router.routes;
        router.links;
      }),
      isFalse,
    );
  });
}
