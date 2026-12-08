@TestOn('browser')
library;

import 'package:angel3_route/browser.dart';
import 'package:test/test.dart';
import 'package:web/web.dart';

import 'browser_common.dart';

void main() {
  late BrowserRouter<String> router;
  final resolved = <String>[];
  late Links links;

  setUpAll(() {
    window.location.hash = '';
    links = Links();
    router = BrowserRouter<String>(hash: true);
    router.get('/a', 'a');
    router.get('/user/:id', 'user').name = 'user';
    router.group('/b', (router) {
      router.get('/a', 'b/a').name = 'b/a';
    });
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
    final other = BrowserRouter<String>(hash: true, listen: true);
    expect(other.listen, throwsStateError);
  });

  test('go sets the hash, and resolves its route', () async {
    router.go([
      'user',
      {'id': 7},
    ]);
    await until(() => resolved.isNotEmpty);
    expect(window.location.hash, '#/user/7');
    expect(resolved, ['/user/:id {id: 7}']);
  });

  test('resolves the same route with other parameters', () async {
    router.go([
      'user',
      {'id': 1},
    ]);
    await until(() => resolved.isNotEmpty);
    router.go([
      'user',
      {'id': 2},
    ]);
    await until(() => resolved.length == 2);
    expect(resolved, ['/user/:id {id: 1}', '/user/:id {id: 2}']);
  });

  test('resolves a route of a group', () async {
    router.go(['b/a']);
    await until(() => resolved.isNotEmpty);
    expect(window.location.hash, '#/b/a');
    expect(resolved, ['b/a {}']);
  });

  test('follows a change of the hash, as by the back button', () async {
    window.location.hash = '#/a';
    await until(() => resolved.isNotEmpty);
    expect(resolved, ['/a {}']);
  });

  test('routes a link', () async {
    expect(links.click(links.routed), isTrue);
    await until(() => resolved.isNotEmpty);
    expect(window.location.hash, '#/b/a');
  });

  test('goes to a link without a route, and resolves nothing', () async {
    expect(links.click(links.missing), isTrue);
    await settle();
    expect(window.location.hash, '#/missing');
    expect(resolved, isEmpty);
  });

  test('leaves the links that the browser should follow', () {
    for (final link in [links.external, links.newTab, links.download]) {
      expect(links.click(link), isFalse, reason: link.textContent);
    }
    expect(window.location.hash, isNot('#/a'));
  });

  test('marks the links it prepares', () {
    for (final link in [links.routed, links.external, links.newTab]) {
      expect(link.getAttribute('dynamic'), 'true');
    }
  });

  test('resolves nothing for a hash without a route', () async {
    window.location.hash = '#/missing';
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(resolved, isEmpty);
  });
}
