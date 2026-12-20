import 'dart:async';

import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:logging/logging.dart';

final Map<String, String> sampleUser = {'hello': 'world'};

final AngelAuth<Map<String, String>> auth = AngelAuth<Map<String, String>>(
  serializer: (user) async => '1337',
  deserializer: (id) async => sampleUser,
);
var localOpts = AngelAuthOptions<Map<String, String>>(
  failureRedirect: '/failure',
  successRedirect: '/success',
);
var localOpts2 = AngelAuthOptions<Map<String, String>>(
  canRespondWithJson: false,
);

Future<Map<String, String>?> verifier(
  String? username,
  String? password,
) async {
  if (username == 'username' && password == 'password') {
    return sampleUser;
  }
  // Of no user, as of a wrong password.
  return null;
}

Future wireAuth(Angel app) async {
  auth.strategies['local'] = LocalAuthStrategy(
    verifier,
    allowBasic: true,
    forceBasic: true,
    realm: 'test',
  );
  await app.configure(auth.configureServer);
}

/// Signs users in with HTTP Basic credentials:
///
/// ```sh
/// curl -u username:password http://127.0.0.1:3000/hello
/// ```
void main() async {
  Angel app = Angel();
  AngelHttp angelHttp = AngelHttp(app, useZone: false);
  await app.configure(wireAuth);

  app.get('/hello', (req, res) {
    // => 'Woo auth'
    return 'Woo auth';
  }, middleware: [auth.authenticate('local', localOpts2)]);

  app.post(
    '/login',
    (req, res) => 'This should not be shown',
    middleware: [auth.authenticate('local', localOpts)],
  );

  app.get(
    '/success',
    (req, res) => 'yep',
    middleware: [requireAuthentication<Map<String, String>>()],
  );

  app.get('/failure', (req, res) => 'nope');

  app.logger = Logger('local_test')
    ..onRecord.listen((rec) {
      print(
        '${rec.time}: ${rec.level.name}: ${rec.loggerName}: ${rec.message}',
      );

      if (rec.error != null) {
        print(rec.error);
        print(rec.stackTrace);
      }
    });

  await angelHttp.startServer('127.0.0.1', 3000);
  print('Listening at ${angelHttp.uri}');
}
