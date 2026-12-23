import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

Map<String, dynamic> _same(Map<String, dynamic> data) => data;

void main() {
  late Angel app;
  late AngelHttp driver;

  setUp(() async {
    app = Angel();
    driver = AngelHttp(app);
    await driver.startServer('127.0.0.1', 0);
  });

  tearDown(() => driver.close());

  Future<http.Response> post(
    String path,
    String body, {
    String type = 'application/json',
    String method = 'POST',
  }) async {
    var request = http.Request(method, driver.uri.replace(path: path))
      ..headers.addAll({'accept': 'application/json', 'content-type': type})
      ..body = body;
    return http.Response.fromStream(await request.send());
  }

  group('a middleware that changes bodyAsMap', () {
    setUp(() {
      app
        ..all('/todos*', (req, res) async {
          await req.parseBody();
          req.bodyAsMap
            ..remove('admin')
            ..['seen'] = true;
          return true;
        })
        ..use('/todos', MapService(autoIdAndDateFields: false));
    });

    for (var (method, path) in [
      ('POST', '/todos'),
      ('PATCH', '/todos/0'),
      ('PUT', '/todos/0'),
      ('POST', '/todos/0'),
    ]) {
      test('changes what a service stores: $method $path', () async {
        await (app.findService('todos')!).create({'id': '0'});
        var response = await post(
          path,
          '{"text":"a","admin":true}',
          method: method,
        );
        expect(response.statusCode, anyOf(200, 201));
        expect(response.body, contains('"text":"a"'));
        expect(response.body, contains('"seen":true'));
        expect(response.body, isNot(contains('admin')));
      });
    }
  });

  group('a body that is not JSON', () {
    const form = 'application/x-www-form-urlencoded';

    for (var (name, mount) in <(String, void Function())>[
      ('a service of maps', () => app.use('/todos', MapService())),
      (
        'a service of dynamic data',
        () => app.use(
          '/todos',
          AnonymousService<String, dynamic>(create: (data, [params]) => data),
        ),
      ),
    ]) {
      test('is a 400 that says so, of $name', () async {
        mount();
        var response = await post('/todos', 'text=a', type: form);
        expect(response.statusCode, 400);
        expect(response.body, contains('Expected JSON'));
        expect(response.body, contains('found $form instead'));

        response = await post('/todos', '{"text":"a"}', type: 'text/plain');
        expect(response.statusCode, 400);
        expect(response.body, contains('found text/plain instead'));
      });

      test('a JSON null is a 400, of $name', () async {
        mount();
        var response = await post('/todos', 'null');
        expect(response.statusCode, 400);
        expect(response.body, contains('found null instead'));
      });
    }

    test('is read by readData', () async {
      app.use(
        '/todos',
        MapService().map(_same, _same, readData: (req, res) => req.bodyAsMap),
      );
      var response = await post('/todos', 'text=a', type: form);
      expect(response.statusCode, 201);
      expect(response.body, contains('"text":"a"'));
    });

    test('is taken if a middleware sets bodyAsObject', () async {
      app
        ..all('/todos', (req, res) async {
          await req.parseBody();
          req.bodyAsObject = <String, dynamic>{'text': 'custom'};
          return true;
        })
        ..use('/todos', MapService());
      var response = await post('/todos', 'x', type: 'application/x-custom');
      expect(response.statusCode, 201);
      expect(response.body, contains('"text":"custom"'));
    });
  });
}
