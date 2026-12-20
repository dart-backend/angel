import 'dart:convert';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_validate/server.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

/// What the middleware make of a JSON body is what a service stores.
void main() {
  late Angel app;
  late AngelHttp driver;

  setUp(() async {
    app = Angel();
    driver = AngelHttp(app);
    await driver.startServer('127.0.0.1', 0);
  });

  tearDown(() => driver.close());

  Future<http.Response> create(
    RequestHandler middleware,
    Map<String, dynamic> data,
  ) {
    app
      ..all('/users', middleware)
      ..use('/users', MapService(autoIdAndDateFields: false));
    return http.post(
      driver.uri.replace(path: '/users'),
      headers: {
        'accept': 'application/json',
        'content-type': 'application/json',
      },
      body: json.encode(data),
    );
  }

  test('validate removes the fields that it has no rule for', () async {
    var response = await create(validate(Validator({'name*': isString})), {
      'name': 'a',
      'admin': true,
    });
    expect(response.statusCode, 201);
    expect(json.decode(response.body), {'name': 'a'});
  });

  test('validate adds default values', () async {
    var response = await create(
      validate(Validator({'name*': isString}, defaultValues: {'name': 'b'})),
      {'admin': true},
    );
    expect(response.statusCode, 201);
    expect(json.decode(response.body), {'name': 'b'});
  });

  test('filterBody removes the other fields', () async {
    var response = await create(filterBody(['name']), {
      'name': 'a',
      'admin': true,
    });
    expect(response.statusCode, 201);
    expect(json.decode(response.body), {'name': 'a'});
  });

  test('autoParseBody parses the numbers', () async {
    var response = await create(autoParseBody(['age']), {'age': '24'});
    expect(response.statusCode, 201);
    expect(json.decode(response.body), {'age': 24});
  });
}
