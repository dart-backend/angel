import 'dart:convert';

import 'package:angel3_container_mirrors/angel3_container_mirrors.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';

import 'package:test/test.dart';

void main() {
  test('preinjects functions', () async {
    var app = Angel(reflector: MirrorsReflector())
      ..configuration['foo'] = 'bar'
      ..get('/foo', ioc(echoAppFoo));
    app.optimizeForProduction(force: true);
    print(app.preContained);
    expect(app.preContained.keys, contains(echoAppFoo));

    var rq = MockHttpRequest('GET', Uri(path: '/foo'));
    await rq.close();
    await AngelHttp(app).handleRequest(rq);
    var rs = rq.response;
    var body = await rs.transform(utf8.decoder).join();
    expect(body, json.encode('bar'));
  }, skip: 'Angel no longer has to preinject functions');

  test('functions that handlers make do not pile up', () async {
    var app = Angel(reflector: MirrorsReflector())
      ..configuration['foo'] = 'bar';
    // Of the app itself, which stays.
    String own(String foo) => foo;
    app.preContained[own] = preInject(own, app.container.reflector);
    app.get(
      '/foo',
      (req, res) =>
          (String foo) => '$foo ${req.uri}',
    );
    var driver = AngelHttp(app);
    for (var i = 0; i < 1100; i++) {
      var rq = MockHttpRequest('GET', Uri(path: '/foo'));
      await rq.close();
      await driver.handleRequest(rq);
      expect(
        await utf8.decoder.bind(rq.response).join(),
        json.encode('bar /foo'),
      );
    }
    expect(app.preContained, hasLength(1025));
    expect(app.preContained.keys, contains(own));
  });

  test('what the app sets for a reflected function stays', () async {
    var app = Angel(reflector: MirrorsReflector())
      ..configuration.addAll({'foo': 'bar', 'other': 'own'});
    app
      ..get('/own', (req, res) => echoAppFoo)
      ..get(
        '/made',
        (req, res) =>
            (String foo) => '$foo ${req.uri}',
      );
    var driver = AngelHttp(app);
    Future<String> get(String path) async {
      var rq = MockHttpRequest('GET', Uri(path: path));
      await rq.close();
      await driver.handleRequest(rq);
      return utf8.decoder.bind(rq.response).join();
    }

    expect(await get('/own'), '"bar"');
    app.preContained[echoAppFoo] = InjectionRequest.constant(
      required: ['other'],
      parameters: {},
    );
    expect(await get('/own'), '"own"');
    for (var i = 0; i < 1100; i++) {
      await get('/made');
    }
    expect(await get('/own'), '"own"');
    expect(app.preContained.length, lessThanOrEqualTo(1025));
  });

  test('a function is reflected once', () async {
    var app = Angel(reflector: MirrorsReflector())
      ..configuration['foo'] = 'bar';
    app.get('/foo', (req, res) => echoAppFoo);
    var driver = AngelHttp(app);
    InjectionRequest? first;
    for (var i = 0; i < 2; i++) {
      var rq = MockHttpRequest('GET', Uri(path: '/foo'));
      await rq.close();
      await driver.handleRequest(rq);
      first ??= app.preContained[echoAppFoo];
      expect(app.preContained[echoAppFoo], same(first));
    }
    expect(first, isNotNull);
  });
}

String echoAppFoo(String foo) => foo;
