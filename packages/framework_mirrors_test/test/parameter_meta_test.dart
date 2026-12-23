import 'dart:async';
import 'dart:convert';
import 'dart:io' show Cookie;

import 'package:angel3_container_mirrors/angel3_container_mirrors.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:logging/logging.dart';

import 'package:test/test.dart';

Future<String> readResponse(MockHttpResponse rs) {
  return rs.transform(utf8.decoder).join();
}

Future printResponse(MockHttpResponse rs) {
  return readResponse(rs).then((text) {
    print(text.isEmpty ? '<empty response>' : text);
  });
}

void main() {
  group('parameter_meta', parameterMetaTests);
}

void parameterMetaTests() {
  late Angel app;
  late AngelHttp http;

  setUp(() {
    app = Angel(reflector: MirrorsReflector());
    http = AngelHttp(app);

    app.get(
      '/cookie',
      ioc((@CookieValue('token') String jwt) {
        return jwt;
      }),
    );

    app.get(
      '/header',
      ioc((@Header('x-foo') String header) {
        return header;
      }),
    );

    app.get(
      '/query',
      ioc((@Query('q') String query) {
        return query;
      }),
    );

    app.get(
      '/session',
      ioc((@Session('foo') String foo) {
        return foo;
      }),
    );

    app.get(
      '/match',
      ioc((@Query('mode', match: 'pos') String mode) {
        return 'YES $mode';
      }),
    );

    app.get(
      '/match',
      ioc((@Query('mode', match: 'neg') String mode) {
        return 'NO $mode';
      }),
    );

    app.get(
      '/match',
      ioc((@Query('mode') String mode) {
        return 'DEFAULT $mode';
      }),
    );

    app.logger = Logger('parameter_meta_test')
      ..onRecord.listen((rec) {
        print(rec);
        if (rec.error != null) print(rec.error);
        if (rec.stackTrace != null) print(rec.stackTrace);
      });
  });

  test('injects header or throws', () async {
    // Invalid request
    var rq = MockHttpRequest('GET', Uri.parse('/header'));
    await rq.close();
    var rs = rq.response;
    await http.handleRequest(rq);

    await printResponse(rs);
    expect(rs.statusCode, 400);

    // Valid request
    rq = MockHttpRequest('GET', Uri.parse('/header'))
      ..headers.add('x-foo', 'bar');
    await rq.close();
    rs = rq.response;
    http.handleRequest(rq);

    var body = await readResponse(rs);
    print('Body: $body');
    expect(rs.statusCode, 200);
    expect(body, json.encode('bar'));
  });

  test('injects cookie or throws 400', () async {
    // Missing cookie
    var rq = MockHttpRequest('GET', Uri.parse('/cookie'));
    await rq.close();
    var rs = rq.response;
    await http.handleRequest(rq);

    await printResponse(rs);
    expect(rs.statusCode, 400);

    // Valid request
    rq = MockHttpRequest('GET', Uri.parse('/cookie'))
      ..cookies.add(Cookie('token', 'abc'));
    await rq.close();
    rs = rq.response;
    await http.handleRequest(rq);

    var body = await readResponse(rs);
    expect(rs.statusCode, 200);
    expect(body, json.encode('abc'));
  });

  test('injects session or throws', () async {
    // Invalid request
    var rq = MockHttpRequest('GET', Uri.parse('/session'));
    await rq.close();
    var rs = rq.response;
    http
        .handleRequest(rq)
        .timeout(const Duration(seconds: 5))
        .catchError((_) => null);

    await printResponse(rs);
    expect(rs.statusCode, 500);

    rq = MockHttpRequest('GET', Uri.parse('/session'));
    rq.session['foo'] = 'bar';
    await rq.close();
    rs = rq.response;
    http.handleRequest(rq);

    await printResponse(rs);
    expect(rs.statusCode, 200);
  });

  // Originally, the plan was to test cookie, session, header, etc.,
  // but that behavior has been consolidated into `getValue`. Thus,
  // they will all function the same way.

  test('a query that cannot be decoded is a 400', () async {
    var rq = MockHttpRequest('GET', Uri.parse('/query?q=%C3'));
    await rq.close();
    var rs = rq.response;
    http.handleRequest(rq);
    await readResponse(rs);
    expect(rs.statusCode, 400);
  });

  test('a handler with several parameters to match runs only if all '
      'do', () async {
    app
      ..get(
        '/match-all',
        ioc((
          @Header('x-key', match: 'secret') String key,
          @Query('mode', match: 'pos') String mode,
        ) {
          return 'ran';
        }),
      )
      ..get('/match-all', (req, res) => 'skipped');

    for (var (key, mode, expected) in [
      ('secret', 'pos', 'ran'),
      ('wrong', 'pos', 'skipped'),
      ('secret', 'neg', 'skipped'),
    ]) {
      var rq = MockHttpRequest('GET', Uri.parse('/match-all?mode=$mode'))
        ..headers.add('x-key', key);
      await rq.close();
      await http.handleRequest(rq);
      expect(await readResponse(rq.response), json.encode(expected));
    }
  });

  test('pattern matching', () async {
    var rq = MockHttpRequest('GET', Uri.parse('/match?mode=pos'));
    await rq.close();
    var rs = rq.response;
    http.handleRequest(rq);
    var body = await readResponse(rs);
    print('Body: $body');
    expect(rs.statusCode, 200);
    expect(body, json.encode('YES pos'));

    rq = MockHttpRequest('GET', Uri.parse('/match?mode=neg'));
    await rq.close();
    rs = rq.response;
    http.handleRequest(rq);
    body = await readResponse(rs);
    print('Body: $body');
    expect(rs.statusCode, 200);
    expect(body, json.encode('NO neg'));

    // Fallback
    rq = MockHttpRequest('GET', Uri.parse('/match?mode=ambi'));
    await rq.close();
    rs = rq.response;
    http.handleRequest(rq);
    body = await readResponse(rs);
    print('Body: $body');
    expect(rs.statusCode, 200);
    expect(body, json.encode('DEFAULT ambi'));
  });
}
