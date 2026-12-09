import 'dart:async';

import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';

void main() async {
  var app = Angel();
  var auth = AngelAuth<User>(
    serializer: (user) => user.id ?? '',
    deserializer: (id) => fetchAUserByIdSomehow(id),
    // An admin is also an editor.
    roleHierarchy: RoleHierarchy({
      'admin': {'editor'},
    }),
  );

  // Middleware to decode JWT's and inject a user object...
  await app.configure(auth.configureServer);

  auth.strategies['local'] = LocalAuthStrategy((username, password) {
    // Retrieve a user somehow...
    // If authentication succeeds, return a User object.
    //
    // Otherwise, return `null`.
    return null;
  });

  app.post('/auth/local', auth.authenticate('local'));

  // Only admins: a 401 without a user, a 403 for a user who isn't one.
  app.chain([requireRole('admin')]).get('/admin/stats', (req, res) => {});

  // Editors manage their own posts; admins, every post.
  var posts = app.use('/api/posts', MapService()) as HookedService;
  posts
    ..beforeAll(restrictToRoles(['editor']))
    ..beforeAll(
      restrictToOwner(
        field: 'authorId',
        idOf: (User user) => user.id,
        bypassRoles: ['admin'],
      ),
    )
    ..beforeCreated.listen(
      associateCurrentUser(field: 'authorId', idOf: (User user) => user.id),
    );

  var http = AngelHttp(app);
  await http.startServer('127.0.0.1', 3000);

  print('Listening at http://127.0.0.1:3000');
}

class User implements HasAuthorities {
  String? id, username, password;

  @override
  Set<String> roles = {};

  @override
  Set<String> get permissions => const {};
}

Future<User> fetchAUserByIdSomehow(String id) async {
  // Fetch a user somehow...
  throw UnimplementedError();
}
