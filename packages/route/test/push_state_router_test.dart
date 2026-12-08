@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:angel3_route/browser.dart';
import 'package:test/test.dart';
import 'package:web/web.dart';

import 'browser_common.dart';

void main() {
  /// The directory of the test's page, which the routes are under.
  final dir = window.location.pathname.substring(
    0,
    window.location.pathname.lastIndexOf('/'),
  );
  late BrowserRouter<String> router;
  final resolved = <String>[];
  late Links links;

  BrowserRouter<String> newRouter({bool listen = false}) {
    final router = BrowserRouter<String>(listen: listen);
    router.get('/a', 'a');
    router.get('/user/:id', 'user').name = 'user';
    router.group('/b', (router) {
      router.get('/a', 'b/a').name = 'b/a';
    });
    return router;
  }

  test('needs a <base href>', () {
    expect(BrowserRouter<String>.new, throwsStateError);
  });

  group('with a <base href>', () {
    setUpAll(() {
      document.head!.appendChild(HTMLBaseElement()..href = '$dir/');
      links = Links();
      router = newRouter();
      router.onResolve.listen(
        (result) => resolved.add('${result.route.path} ${result.params}'),
      );
      router.listen();
    });

    setUp(resolved.clear);
    tearDown(settle);

    test('listens once', () {
      expect(router.listen, throwsStateError);
    });

    test('listens from the start when asked to', () {
      expect(newRouter(listen: true).listen, throwsStateError);
    });

    test('go pushes the route, under the base', () async {
      router.go([
        'user',
        {'id': 7},
      ]);
      await until(() => resolved.isNotEmpty);
      expect(window.location.pathname, '$dir/user/7');
      expect(resolved, ['/user/:id {id: 7}']);
      expect(window.history.state.dartify(), {'path': '/user/7'});
    });

    test('goes back to the same route with its parameters', () async {
      for (final id in [1, 2]) {
        router.go([
          'user',
          {'id': id},
        ]);
      }
      await until(() => resolved.length == 2);
      resolved.clear();
      window.history.back();
      await until(() => resolved.isNotEmpty);
      expect(window.location.pathname, '$dir/user/1');
      expect(resolved, ['/user/:id {id: 1}']);
    });

    test('resolves nothing for a history entry without a route', () async {
      window.history.pushState({'path': '/missing'}.jsify(), '', '$dir/x');
      window.history.pushState(null, '', '$dir/y');
      window.history.back();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(window.location.pathname, '$dir/x');
      expect(resolved, isEmpty);
    });

    test('goes back to the route before', () async {
      router.go(['/a']);
      router.go(['b/a']);
      await until(() => resolved.length == 2);
      expect(window.location.pathname, '$dir/b/a');
      resolved.clear();
      window.history.back();
      await until(() => resolved.isNotEmpty);
      expect(window.location.pathname, '$dir/a');
      expect(resolved, ['/a {}']);
    });

    test('routes a link', () async {
      expect(links.click(links.routed), isTrue);
      await until(() => resolved.isNotEmpty);
      expect(window.location.pathname, '$dir/b/a');
      expect(resolved, ['b/a {}']);
    });

    test('goes to a link without a route, and resolves nothing', () async {
      expect(links.click(links.missing), isTrue);
      await settle();
      expect(window.location.pathname, '$dir/missing');
      expect(resolved, isEmpty);
      expect(window.history.state.dartify(), {'path': '/missing'});
    });

    test('leaves the links that the browser should follow', () {
      for (final link in [links.external, links.newTab, links.download]) {
        expect(links.click(link), isFalse, reason: link.textContent);
      }
      expect(resolved, isEmpty);
    });
  });
}
