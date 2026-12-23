import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:test/test.dart';

/// What an unexpected error tells that clients should not know.
const _secret = 'postgres://admin:hunter2@db';

void main() {
  for (var useZone in [true, false]) {
    group('${useZone ? 'with' : 'without'} a zone,', () {
      late AngelHttp driver;
      late List<LogRecord> logged;

      Future<void> start(String environment) async {
        var app = Angel(environment: AngelEnvironment(environment));
        logged = [];
        app.logger.onRecord.listen(logged.add);
        app
          ..get('/bug', (req, res) => throw StateError('connect to $_secret'))
          ..get(
            '/refused',
            (req, res) =>
                throw AngelHttpException.forbidden(message: 'Not yours.'),
          )
          // Of the server's own data, not of the request.
          ..get(
            '/config',
            (req, res) => throw FormatException('Bad URL $_secret'),
          )
          ..post('/body', (req, res) async {
            await req.parseBody();
            return 'parsed';
          })
          ..post(
            '/model',
            (req, res) => req.deserializeBody(
              (map) => throw FormatException('Required field [name]'),
            ),
          )
          ..get('/query', (req, res) => req.queryParameters)
          ..get(
            '/id/:id',
            (req, res) => Service.parseId<int>(req.params['id']),
          );
        driver = AngelHttp(app, useZone: useZone);
        await driver.startServer('127.0.0.1', 0);
      }

      tearDown(() => driver.close());

      Future<http.Response> get(String path, String accept) =>
          http.get(driver.uri.resolve(path), headers: {'accept': accept});

      test('in production, an unexpected error tells nothing, but is '
          'logged', () async {
        await start('production');
        for (var accept in ['application/json', 'text/html']) {
          var response = await get('/bug', accept);
          expect(response.statusCode, 500);
          expect(response.body, isNot(contains('hunter2')));
          expect(response.body, contains('500 Internal Server Error'));
        }
        expect(logged.map((r) => '${r.error}'), contains(contains('hunter2')));
      });

      test('in production, an AngelHttpException keeps its message', () async {
        await start('production');
        var response = await get('/refused', 'application/json');
        expect(response.statusCode, 403);
        expect(response.body, contains('Not yours.'));
      });

      test('in production, a FormatException of the server tells nothing, '
          'and is a 500', () async {
        await start('production');
        var response = await get('/config', 'application/json');
        expect(response.statusCode, 500);
        expect(response.body, isNot(contains('hunter2')));
        expect(logged.map((r) => '${r.error}'), contains(contains('hunter2')));
      });

      test('in production, a body that does not parse is a 400 that tells '
          'why', () async {
        await start('production');
        var response = await http.post(
          driver.uri.resolve('/body'),
          headers: {
            'accept': 'application/json',
            'content-type': 'application/json',
          },
          body: '{bad',
        );
        expect(response.statusCode, 400);
        expect(response.body, contains('Invalid request body'));
      });

      test('in production, a body that deserializeBody cannot read is a 400 '
          'that tells why', () async {
        await start('production');
        var response = await http.post(
          driver.uri.resolve('/model'),
          headers: {
            'accept': 'application/json',
            'content-type': 'application/json',
          },
          body: '{}',
        );
        expect(response.statusCode, 400);
        expect(response.body, contains('Required field [name]'));
      });

      test('in production, a query that cannot be decoded is a 400', () async {
        await start('production');
        var response = await get('/query?x=%C3', 'application/json');
        expect(response.statusCode, 400);
        expect(response.body, contains('Invalid query string'));
      });

      test('in production, an id that is not one is a 400 that tells '
          'why', () async {
        await start('production');
        var response = await get('/id/abc', 'application/json');
        expect(response.statusCode, 400);
        expect(response.body, contains('Invalid ID \\"abc\\".'));
      });

      test('in development, an unexpected error tells its message', () async {
        await start('development');
        var response = await get('/bug', 'application/json');
        expect(response.statusCode, 500);
        expect(response.body, contains('hunter2'));
      });
    });
  }
}
