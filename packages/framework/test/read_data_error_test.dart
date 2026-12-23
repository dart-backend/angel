import 'dart:convert';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

typedef _Data = Map<String, dynamic>;

/// A `readData` that fails.
void main() {
  late Angel app;
  late AngelHttp driver;

  setUp(() async {
    app = Angel(environment: const AngelEnvironment('production'));
    driver = AngelHttp(app);
  });

  tearDown(() => driver.close());

  Future<(int, String)> send(
    String method,
    String path,
    Object Function() error,
  ) async {
    Future<_Data> read(RequestContext req, ResponseContext res) async =>
        throw error();
    _Data same(_Data data) => data;
    app
      ..use(
        '/own',
        AnonymousService<String, _Data>(
          readData: read,
          create: (data, [params]) => data,
          modify: (id, data, [params]) => data,
          update: (id, data, [params]) => data,
        ),
      )
      ..use('/mapped', MapService().map(same, same, readData: read));
    await driver.startServer('127.0.0.1', 0);
    var request = http.Request(method, driver.uri.replace(path: path))
      ..headers.addAll({
        'accept': 'application/json',
        'content-type': 'application/json',
      })
      ..body = '{}';
    var response = await http.Response.fromStream(await request.send());
    return (
      response.statusCode,
      (json.decode(response.body) as Map)['message'] as String,
    );
  }

  for (var (method, path) in [
    ('POST', '/own'),
    ('PATCH', '/own/1'),
    ('PUT', '/own/1'),
    ('POST', '/own/1'),
    ('POST', '/mapped'),
  ]) {
    test('with a FormatException is a 400 of $method $path', () async {
      expect(
        await send(method, path, () => const FormatException('No title')),
        (400, 'Invalid request body: No title'),
      );
    });
  }

  test('with an AngelHttpException keeps its status', () async {
    expect(
      await send(
        'POST',
        '/own',
        () => AngelHttpException(message: 'Teapot', statusCode: 418),
      ),
      (418, 'Teapot'),
    );
  });

  test('with another error is a 500', () async {
    var (status, message) = await send(
      'POST',
      '/own',
      () => StateError('secret'),
    );
    expect(status, 500);
    expect(message, isNot(contains('secret')));
  });
}
