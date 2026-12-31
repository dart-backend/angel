import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:test/test.dart';

class _Teams extends Controller {
  _Teams() : super(expose: const Expose('/clubs/:club'));

  @override
  Future<void> configureRoutes(Router<RequestHandler> router) async {
    routeMappings['member'] = router.get('/members/:id', (req, res) => 'm');
  }
}

class _Users extends Controller {
  _Users() : super(expose: const Expose('/users'));

  @override
  Future<void> configureRoutes(Router<RequestHandler> router) async {
    routeMappings['list'] = router.get('/list', (req, res) => 'list');
    routeMappings['show'] = router.get('/:id', (req, res) => 'show');
  }
}

/// The `Location` of redirects to routes, from a page deep in the site.
void main() {
  late Angel app;
  setUp(() async {
    app = Angel();
    await app.configure(_Teams().configureServer);
    await app.configure(_Users().configureServer);
    app
      ..get('/', (req, res) => 'home').name = 'home'
      ..get('/people/:name', (req, res) => 'person').name = 'person'
      ..mount(
        '/teams/:team',
        Router<RequestHandler>()
          ..get('/members', (req, res) => 'members').name = 'members',
      );
  });

  Future<(int, String?)> redirect(
    Future<void> Function(ResponseContext res) handler,
  ) async {
    app.get('/a/b/c', (req, res) => handler(res));
    var request = MockHttpRequest('GET', Uri(path: '/a/b/c'));
    await request.close();
    await AngelHttp(app).handleRequest(request);
    return (
      request.response.statusCode,
      request.response.headers.value('location'),
    );
  }

  for (var (name, params, location) in [
    ('home', null, '/'),
    ('person', {'name': 'ann'}, '/people/ann'),
    ('members', {'team': 'red'}, '/teams/red/members'),
    ('person', {'name': 'José'}, '/people/Jos%C3%A9'),
    ('person', {'name': 'a?b#c%/d e'}, '/people/a%3Fb%23c%25%2Fd%20e'),
    // Which a browser would take for another site, or for its root.
    ('person', {'name': r'\x'}, '/people/%5Cx'),
  ]) {
    test('redirectTo $name with $params', () async {
      expect(await redirect((res) => res.redirectTo(name, params)), (
        302,
        location,
      ));
    });
  }

  test('a parameter that comes first cannot name another site', () async {
    app.get('/:any', (req, res) => 'any').name = 'any';
    for (var value in [r'\evil.com', '\t/evil.com', '//evil.com']) {
      var (_, location) = await redirect(
        (res) => res.redirectTo('any', {'any': value}),
      );
      var target = Uri.parse('https://site.test/x').resolve(location!);
      expect(target.host, 'site.test');
      expect(location, isNot(matches(r'^/[\\/\s]')));
    }
  });

  for (var (action, params, location) in [
    ('list', null, '/users/list'),
    ('show', {'id': 7}, '/users/7'),
  ]) {
    test('redirectToAction $action with $params', () async {
      var controller = _nameOf(app, _Users);
      expect(
        await redirect(
          (res) => res.redirectToAction('$controller@$action', params),
        ),
        (302, location),
      );
    });
  }

  test('redirectToAction fills in the path of the controller', () async {
    var action = '${_nameOf(app, _Teams)}@member';
    expect(
      await redirect(
        (res) => res.redirectToAction(action, {'club': 'réd', 'id': 7}),
      ),
      (302, '/clubs/r%C3%A9d/members/7'),
    );
  });

  test(
    'redirectToAction without a parameter of the controller fails',
    () async {
      var action = '${_nameOf(app, _Teams)}@member';
      var (status, _) = await redirect(
        (res) => res.redirectToAction(action, {'id': 7}),
      );
      expect(status, 500);
    },
  );

  test('redirectToAction without a parameter of its path fails', () async {
    var controller = _nameOf(app, _Users);
    var (status, _) = await redirect(
      (res) => res.redirectToAction('$controller@show'),
    );
    expect(status, 500);
  });
}

Pattern _nameOf(Angel app, Type type) => app.controllers.entries
    .firstWhere((entry) => entry.value.runtimeType == type)
    .key;
