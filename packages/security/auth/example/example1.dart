import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:io/ansi.dart';
import 'package:logging/logging.dart';
import 'package:collection/collection.dart';

class User extends Model {
  String? username, password;

  User({super.id, this.username, this.password});

  static User parse(Map<String, dynamic> map) {
    return User(
      id: map['id'],
      username: map['username'],
      password: map['password'],
    );
  }

  // Without the password, as this is sent to the client.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'username': username,
      'created_at': createdAt?.toIso8601String(),
      'updated_at': updatedAt?.toIso8601String(),
    };
  }
}

/// Signs users in with a username and password, and answers with a callback:
///
/// ```sh
/// curl -c jar -d 'username=jdoe1&password=password' http://127.0.0.1:3000/login
/// curl -b jar http://127.0.0.1:3000/me
/// ```
void main() async {
  hierarchicalLoggingEnabled = true;

  Angel app = Angel();
  AngelHttp angelHttp = AngelHttp(app);

  // Not mounted on the app, as it would serve the passwords. A real app stores
  // a hash of each password, not the password itself.
  var userService = MapService();

  var oldErrorHandler = app.errorHandler;
  app.errorHandler = (e, req, res) {
    app.logger.severe(e.message, e, e.stackTrace ?? StackTrace.current);
    return oldErrorHandler(e, req, res);
  };

  app.logger = Logger('angel3_auth')
    ..level = Level.FINEST
    ..onRecord.listen((rec) {
      print(rec);

      if (rec.error != null) {
        print(yellow.wrap(rec.error.toString()));
      }

      if (rec.stackTrace != null) {
        print(yellow.wrap(rec.stackTrace.toString()));
      }
    });

  await userService.create({'username': 'jdoe1', 'password': 'password'});

  var auth = AngelAuth<User>(
    serializer: (u) => u.id ?? '',
    deserializer: (id) async => User.parse(await userService.read(id)),
  );

  await app.configure(auth.configureServer);

  auth.strategies['local'] = LocalAuthStrategy((username, password) async {
    var users = (await userService.index()).map(User.parse);

    // `null`, of no such user, is a 401.
    return users.firstWhereOrNull(
      (user) => user.username == username && user.password == password,
    );
  }, allowBasic: true);

  app.post(
    '/login',
    auth.authenticate(
      'local',
      AngelAuthOptions(
        callback: (req, res, token) {
          res
            ..write('Hello!')
            ..close();
        },
      ),
    ),
  );

  app.get('/', (req, res) => res.write("Hello"));

  // The signed-in user, of the JWT that `/login` sets as a cookie.
  app
      .chain([requireAuthentication<User>()])
      .get('/me', (req, res) => req.container!.make<User>());

  await angelHttp.startServer('127.0.0.1', 3000);
  print('Listening at ${angelHttp.uri}');
}
