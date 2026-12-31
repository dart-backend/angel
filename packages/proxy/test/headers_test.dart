import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:angel3_proxy/src/headers.dart';
import 'package:test/test.dart';

/// A request of another driver, such as that of `angel3_shelf`.
class _OtherRequest implements RequestContext {
  @override
  final HttpHeaders headers = MockHttpHeaders()..set('host', 'app.example');

  @override
  final InternetAddress remoteAddress = InternetAddress('10.0.0.1');

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ClosedRequest implements HttpRequest {
  @override
  String get method => 'GET';

  @override
  final HttpHeaders headers = MockHttpHeaders();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  test('have no scheme if the driver does not tell', () {
    expect(forwardedHeaders(_OtherRequest(), trustForwarded: false), {
      'x-forwarded-for': '10.0.0.1',
      'x-forwarded-host': 'app.example',
    });
  });

  test('are a 400 of a client whose address is not known', () async {
    var app = Angel();
    addTearDown(app.close);
    var req = await HttpRequestContext.from(_ClosedRequest(), app, '/');
    expect(
      () => forwardedHeaders(req, trustForwarded: false),
      throwsA(
        isA<AngelHttpException>().having((e) => e.statusCode, 'status', 400),
      ),
    );
  });
}
