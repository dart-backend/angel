import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:test/test.dart';

class User implements HasAuthorities {
  final String id;
  @override
  final Set<String> roles;
  @override
  final Set<String> permissions;

  const User(this.id, {this.roles = const {}, this.permissions = const {}});
}

/// A user type that knows no roles, for `authoritiesOf`.
class Plain {
  final String id;
  const Plain(this.id);
}

final users = {
  'alice': const User('alice', roles: {'admin'}),
  'bob': const User('bob', roles: {'editor'}, permissions: {'posts:write'}),
  'carol': const User('carol'),
};

typedef Got = ({int status, Object? body, HttpHeaders headers});

class Site {
  final Angel app = Angel();
  late final AngelHttp http = AngelHttp(app);
  late final AngelAuth<User> auth;

  Site({
    RoleHierarchy? roleHierarchy,
    FutureOr<Authorities> Function(User, AuthToken)? authoritiesOf,
  }) {
    auth = AngelAuth<User>(
      jwtKey: 'key',
      serializer: (user) => user.id,
      deserializer: (id) =>
          users[id] ?? (throw AngelHttpException.notAuthenticated()),
      enforceIp: false,
      roleHierarchy: roleHierarchy,
      authoritiesOf: authoritiesOf,
    );
  }

  Future<void> start() => app.configure(auth.configureServer);

  String jwtOf(String id) => AuthToken(userId: id).serialize(auth.hmac);

  Future<Got> send(
    String method,
    String path, {
    String? as,
    Object? body,
  }) async {
    var rq = MockHttpRequest(method, Uri.parse(path));
    rq.headers.add('accept', 'application/json');
    if (as != null) rq.headers.add('authorization', 'Bearer ${jwtOf(as)}');
    if (body != null) {
      rq.headers.contentType = ContentType.json;
      rq.write(json.encode(body));
    }
    await rq.close();
    await http.handleRequest(rq);
    var text = await rq.response.transform(utf8.decoder).join();
    Object? decoded;
    try {
      decoded = json.decode(text);
    } on FormatException {
      decoded = text;
    }
    return (
      status: rq.response.statusCode,
      body: decoded,
      headers: rq.response.headers,
    );
  }
}

void main() {
  group('RoleHierarchy', () {
    test('expands roles transitively', () {
      var hierarchy = RoleHierarchy({
        'admin': {'editor'},
        'editor': {'viewer'},
      });
      expect(hierarchy.expand(['admin']), {'admin', 'editor', 'viewer'});
      expect(hierarchy.expand(['editor']), {'editor', 'viewer'});
      expect(hierarchy.expand(['other']), {'other'});
    });

    test('refuses a cycle', () {
      expect(
        () => RoleHierarchy({
          'a': {'b'},
          'b': {'a'},
        }),
        throwsArgumentError,
      );
      expect(
        () => RoleHierarchy({
          'a': {'a'},
        }),
        throwsArgumentError,
      );
    });
  });

  test('Authorities.fromClaims reads lists of strings', () {
    var authorities = Authorities.fromClaims({
      'roles': ['admin', 'editor'],
      'permissions': 'not a list',
    });
    expect(authorities.roles, {'admin', 'editor'});
    expect(authorities.permissions, isEmpty);
  });

  test('RoleMapping maps only the groups it names', () {
    const mapping = RoleMapping({
      'cn=admins': {'admin'},
      'Engineering': {'editor', 'viewer'},
    });
    expect(mapping.rolesOf(['Engineering', 'admin', 'Sales']), {
      'editor',
      'viewer',
    });
  });

  group('middleware', () {
    late Site site;

    setUp(() async {
      site = Site(
        roleHierarchy: RoleHierarchy({
          'admin': {'editor'},
        }),
      );
      await site.start();
      var app = site.app;
      app.get(
        '/admin',
        (req, res) => 'admin',
        middleware: [requireRole('admin')],
      );
      app.get(
        '/edit',
        (req, res) => 'edit',
        middleware: [requireRole('editor')],
      );
      app.get(
        '/any',
        (req, res) => 'any',
        middleware: [
          requireAnyRole(['editor', 'viewer']),
        ],
      );
      app.get(
        '/all',
        (req, res) => 'all',
        middleware: [
          requireAllRoles(['admin', 'editor']),
        ],
      );
      app.get(
        '/write',
        (req, res) => 'write',
        middleware: [requirePermission('posts:write')],
      );
      app.get(
        '/write-any',
        (req, res) => 'write-any',
        middleware: [
          requireAnyPermission(['posts:delete', 'posts:write']),
        ],
      );
      app.get(
        '/bob-only',
        (req, res) => 'bob',
        middleware: [
          requireThat(
            'being an editor without other roles',
            (req, authorities) => authorities.roles.length == 1,
          ),
        ],
      );
      app.get('/whoami', (RequestContext req, res) async {
        return (await req.authorities).roles.toList()..sort();
      });
    });

    test('without a JWT is a 401 that asks for one', () async {
      var got = await site.send('GET', '/admin');
      expect(got.status, 401);
      expect(got.headers.value('www-authenticate'), 'Bearer');
    });

    test('a user without the role is a 403, without naming it', () async {
      var got = await site.send('GET', '/admin', as: 'bob');
      expect(got.status, 403);
      expect('${got.body}', isNot(contains('admin')));
    });

    test('a user with the role passes', () async {
      expect((await site.send('GET', '/admin', as: 'alice')).body, 'admin');
    });

    test('OPTIONS passes, for CORS', () async {
      site.app.addRoute(
        'OPTIONS',
        '/preflight',
        (req, res) => 'preflight',
        middleware: [requireRole('admin')],
      );
      var got = await site.send('OPTIONS', '/preflight');
      expect(got.status, 200);
      expect(got.body, 'preflight');
    });

    test('the role hierarchy gives an admin the role editor', () async {
      expect((await site.send('GET', '/edit', as: 'alice')).body, 'edit');
      expect((await site.send('GET', '/edit', as: 'bob')).body, 'edit');
      expect((await site.send('GET', '/edit', as: 'carol')).status, 403);
      expect((await site.send('GET', '/whoami', as: 'alice')).body, [
        'admin',
        'editor',
      ]);
    });

    test('requireAnyRole and requireAllRoles', () async {
      expect((await site.send('GET', '/any', as: 'bob')).body, 'any');
      expect((await site.send('GET', '/any', as: 'carol')).status, 403);
      expect((await site.send('GET', '/all', as: 'alice')).body, 'all');
      expect((await site.send('GET', '/all', as: 'bob')).status, 403);
    });

    test('requirePermission and requireAnyPermission', () async {
      expect((await site.send('GET', '/write', as: 'bob')).body, 'write');
      expect((await site.send('GET', '/write', as: 'alice')).status, 403);
      expect(
        (await site.send('GET', '/write-any', as: 'bob')).body,
        'write-any',
      );
      expect((await site.send('GET', '/write-any', as: 'carol')).status, 403);
    });

    test('requireThat', () async {
      expect((await site.send('GET', '/bob-only', as: 'bob')).body, 'bob');
      expect((await site.send('GET', '/bob-only', as: 'alice')).status, 403);
      expect((await site.send('GET', '/bob-only')).status, 401);
    });

    test('an expired JWT is a 401', () async {
      var expired = AuthToken(
        userId: 'alice',
        lifeSpan: 1000,
        issuedAt: DateTime.now().subtract(const Duration(days: 1)),
      ).serialize(site.auth.hmac);
      var rq = MockHttpRequest('GET', Uri.parse('/admin'))
        ..headers.add('authorization', 'Bearer $expired');
      await rq.close();
      await site.http.handleRequest(rq);
      await rq.response.drain<void>();
      expect(rq.response.statusCode, 401);
    });

    test('are tagged with their roles, for documents', () {
      SecurityRequirement of(RequestHandler h) =>
          SecurityRequirement.of(h).single;
      expect(of(requireRole('admin')).roles, [
        ['admin'],
      ]);
      expect(of(requireAnyRole(['a', 'b'])).roles, [
        ['a'],
        ['b'],
      ]);
      expect(of(requireAllRoles(['a', 'b'])).roles, [
        ['a', 'b'],
      ]);
      var that = of(requireThat('at night', (req, a) => true));
      expect(that.description, 'at night');
      expect(that.status, 401);
      expect(that.forbiddenStatus, 403);
    });
  });

  group('annotations', () {
    test('give the middleware of their arguments', () async {
      var site = Site();
      await site.start();
      site.app.get(
        '/admin',
        (req, res) => 'admin',
        middleware: [const RequireRole('admin').handler],
      );
      site.app.get(
        '/write',
        (req, res) => 'write',
        middleware: [const RequirePermission('posts:write').handler],
      );
      expect((await site.send('GET', '/admin', as: 'alice')).body, 'admin');
      expect((await site.send('GET', '/admin', as: 'bob')).status, 403);
      expect((await site.send('GET', '/write', as: 'bob')).body, 'write');

      expect(
        SecurityRequirement.of(const RequireAnyRole(['a', 'b']).handler)
            .single
            .roles,
        [
          ['a'],
          ['b'],
        ],
      );
      expect(const RequireAllRoles(['a']).handler, isA<RequestHandler>());
      expect(const RequireAnyPermission(['p']).handler, isA<RequestHandler>());
    });
  });

  group('resolution', () {
    test('authoritiesOf is used over HasAuthorities', () async {
      var site = Site(
        authoritiesOf: (user, token) => Authorities(roles: {'from-${user.id}'}),
      );
      await site.start();
      site.app.get(
        '/x',
        (req, res) => 'x',
        middleware: [requireRole('from-carol')],
      );
      expect((await site.send('GET', '/x', as: 'carol')).body, 'x');
      expect((await site.send('GET', '/x', as: 'alice')).status, 403);
    });

    test('a user that is not HasAuthorities, without authoritiesOf, is a '
        '500, never a pass', () async {
      var app = Angel();
      var auth = AngelAuth<Plain>(
        jwtKey: 'key',
        serializer: (user) => user.id,
        deserializer: Plain.new,
        enforceIp: false,
      );
      await app.configure(auth.configureServer);
      app.get('/x', (req, res) => 'x', middleware: [requireRole('admin')]);
      var rq = MockHttpRequest('GET', Uri.parse('/x'))
        ..headers.add(
          'authorization',
          'Bearer ${AuthToken(userId: 'p').serialize(auth.hmac)}',
        );
      await rq.close();
      await AngelHttp(app).handleRequest(rq);
      await rq.response.drain<void>();
      expect(rq.response.statusCode, 500);
    });
  });

  group('one AngelAuth per app', () {
    test('a second one throws, of any User type', () async {
      var site = Site();
      await site.start();
      var other = AngelAuth<Plain>(
        serializer: (user) => user.id,
        deserializer: Plain.new,
      );
      expect(
        () => site.app.configure(other.configureServer),
        throwsA(isA<StateError>()),
      );
      var same = AngelAuth<User>(
        serializer: (user) => user.id,
        deserializer: (id) => users[id]!,
      );
      expect(
        () => site.app.configure(same.configureServer),
        throwsA(isA<StateError>()),
      );
    });

    test('the same one configured twice returns quietly', () async {
      var site = Site();
      await site.start();
      await site.app.configure(site.auth.configureServer);
    });
  });

  group('hooks', () {
    late Site site;
    late HookedService posts;
    MapService inner() => posts.inner as MapService;

    setUp(() async {
      site = Site();
      await site.start();
      posts = site.app.use('/posts', MapService()) as HookedService;
      posts
        ..beforeAll(restrictToRoles(['admin', 'editor']))
        ..beforeAll(
          restrictToOwner(
            field: 'authorId',
            idOf: (User u) => u.id,
            bypassRoles: ['admin'],
          ),
        )
        ..beforeCreated.listen(
          associateCurrentUser(field: 'authorId', idOf: (User u) => u.id),
        );
      // Calls without a request, as from server code, pass the hooks.
      await posts.create({'title': 'Alice\'s', 'authorId': 'alice'});
      await posts.create({'title': 'Bob\'s', 'authorId': 'bob'});
    });

    String idOf(String title) => inner().items
        .firstWhere((item) => item['title'] == title)['id']
        .toString();

    test('restrictToRoles', () async {
      expect((await site.send('GET', '/posts')).status, 401);
      expect((await site.send('GET', '/posts', as: 'carol')).status, 403);
      expect((await site.send('GET', '/posts', as: 'bob')).status, 200);
    });

    test('restrictToOwner lists only the user\'s records', () async {
      var got = await site.send('GET', '/posts', as: 'bob');
      expect((got.body as List).map((p) => (p as Map)['title']), ['Bob\'s']);
      var forged = await site.send('GET', '/posts?authorId=alice', as: 'bob');
      expect((forged.body as List).map((p) => (p as Map)['title']), ['Bob\'s']);
    });

    test('another\'s record is a 404', () async {
      var alices = idOf('Alice\'s');
      expect((await site.send('GET', '/posts/$alices', as: 'bob')).status, 404);
      expect(
        (await site.send('DELETE', '/posts/$alices', as: 'bob')).status,
        404,
      );
      expect(
        (await site.send(
          'PATCH',
          '/posts/$alices',
          as: 'bob',
          body: {'title': 'Mine'},
        )).status,
        404,
      );
      expect(inner().items.map((p) => p['title']), contains('Alice\'s'));
      var bobs = idOf('Bob\'s');
      expect((await site.send('GET', '/posts/$bobs', as: 'bob')).status, 200);
    });

    test('a bypass role is not limited', () async {
      var got = await site.send('GET', '/posts', as: 'alice');
      expect(got.body as List, hasLength(2));
    });

    test('modify keeps the owner', () async {
      var bobs = idOf('Bob\'s');
      var got = await site.send(
        'PATCH',
        '/posts/$bobs',
        as: 'bob',
        body: {'authorId': 'alice'},
      );
      expect(got.status, 200);
      expect((got.body as Map)['authorId'], 'bob');
    });

    test('associateCurrentUser overwrites the owner the client sent', () async {
      var got = await site.send(
        'POST',
        '/posts',
        as: 'bob',
        body: {'title': 'New', 'authorId': 'alice'},
      );
      expect(got.status, 201);
      expect((got.body as Map)['authorId'], 'bob');
    });

    test('allowInternal: false refuses calls without a request', () async {
      var strict = site.app.use('/strict', MapService()) as HookedService;
      strict.beforeAll(restrictToRoles(['admin'], allowInternal: false));
      expect(
        () => strict.index(),
        throwsA(
          isA<AngelHttpException>().having((e) => e.statusCode, 'status', 403),
        ),
      );
    });
  });
}
