import 'dart:convert';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:test/test.dart';

void main() {
  late Angel app;
  late AngelHttp http;

  setUp(() {
    app = Angel();
    http = AngelHttp(app);
  });

  tearDown(() => http.close());

  /// Adds a handler of [path] with [parameters], and a fallback after it.
  void handle(String path, Map<String, Parameter> parameters) => app
    ..get(
      path,
      ioc(
        (Object? a, Object? b) => 'ran',
        injection: InjectionRequest.constant(
          required: ['a', 'b'],
          parameters: parameters,
        ),
      ),
    )
    ..get(path, (req, res) => 'skipped');

  /// The status and body of a GET of [uri], with [key] as its `x-key`.
  Future<(int, Object?)> get(String uri, {String? key}) async {
    var rq = MockHttpRequest('GET', Uri.parse(uri))
      ..headers.set('accept', 'application/json');
    if (key != null) rq.headers.set('x-key', key);
    await rq.close();
    await http.handleRequest(rq);
    var body = await rq.response.transform(utf8.decoder).join();
    return (rq.response.statusCode, json.decode(body));
  }

  for (var required in [true, false]) {
    group('a handler with two ${required ? 'required' : 'optional'} '
        'parameters to match', () {
      setUp(
        () => handle('/both', {
          'a': Header('x-key', match: 'secret', required: required),
          'b': Query('b', match: 'yes', required: required),
        }),
      );

      test('runs if both match', () async {
        expect(await get('/both?b=yes', key: 'secret'), (200, 'ran'));
      });

      for (var (name, uri, key) in [
        ('the first differs', '/both?b=yes', 'wrong'),
        ('the second differs', '/both?b=no', 'secret'),
        ('the first is missing', '/both?b=yes', null),
        ('the second is missing', '/both', 'secret'),
        ('both differ', '/both?b=no', 'wrong'),
        ('both are missing', '/both', null),
      ]) {
        test('is skipped if $name', () async {
          expect(await get(uri, key: key), (200, 'skipped'));
        });
      }
    });
  }

  group('a handler with one parameter to match and one without', () {
    setUp(
      () => handle('/one', {
        'a': const Header('x-key', match: 'secret'),
        'b': const Query('b'),
      }),
    );

    test('runs if the one matches, whatever the other is', () async {
      expect(await get('/one?b=any', key: 'secret'), (200, 'ran'));
    });

    test('is a 400 if the one matches and the other is missing', () async {
      expect((await get('/one', key: 'secret')).$1, 400);
    });

    test('is skipped if the one differs', () async {
      expect(await get('/one?b=any', key: 'wrong'), (200, 'skipped'));
    });
  });

  test('a default value that matches counts as a match', () async {
    handle('/default', {
      'a': const Header('x-key', match: 'secret'),
      'b': const Query('b', match: 'yes', defaultValue: 'yes'),
    });
    expect(await get('/default', key: 'secret'), (200, 'ran'));
    expect(await get('/default?b=no', key: 'secret'), (200, 'skipped'));
  });
}
