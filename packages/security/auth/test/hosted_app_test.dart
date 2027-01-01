import 'dart:convert';

import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

import 'regression_test.dart' show User;

/// The user of a request that an app of a [HostnameRouter] handles.
void main() {
  late Angel app, hosted;

  setUp(() {
    hierarchicalLoggingEnabled = true;
    hosted = Angel()
      ..get(
        '/secret',
        (req, res) => req.container!.make<User>().id,
        middleware: [requireAuthentication<User>()],
      );
    app = Angel(logger: Logger.detached('hosted'));
  });

  Future<(int, String)> get() async {
    app.fallback(HostnameRouter(apps: {'h.test': hosted}).handleRequest);
    var rq = MockHttpRequest('GET', Uri(path: '/secret'))
      ..headers.set('host', 'h.test');
    await rq.close();
    await AngelHttp(app).handleRequest(rq);
    return (
      rq.response.statusCode,
      await utf8.decoder.bind(rq.response).join(),
    );
  }

  for (var (name, register) in <(String, void Function(Angel))>[
    (
      'singleton',
      (app) => app.container.registerSingleton<User>(User('default')),
    ),
    ('factory', (app) => app.container.registerFactory((_) => User('default'))),
    (
      'lazy singleton',
      (app) => app.container.registerLazySingleton((_) => User('default')),
    ),
  ]) {
    test('is not a $name of that app', () async {
      register(hosted);
      expect((await get()).$1, 401);
    });

    test('is not a $name of the main app', () async {
      register(app);
      expect((await get()).$1, 401);
    });
  }

  test('is the one that a middleware registers', () async {
    hosted.container.registerSingleton(User('default'));
    app.fallback((req, res) {
      req.container!.registerSingleton(User('alice'));
      return true;
    });
    expect(await get(), (200, '"alice"'));
  });
}
