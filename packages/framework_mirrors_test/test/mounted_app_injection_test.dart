import 'dart:convert';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_container_mirrors/angel3_container_mirrors.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

class Db {
  final String name;

  Db(this.name);
}

/// Registered nowhere, so that only a reflector can make one.
class Repo {
  final Db db;

  Repo(this.db);
}

@Expose('/pages')
class Pages extends Controller {
  @Expose('/repo')
  String repo(Repo repo) => repo.db.name;
}

/// The handlers of a mounted, or a hosted, app that only its own reflector
/// describes.
void main() {
  Future<(int, String)> get(Angel app, String path) async {
    var rq = MockHttpRequest('GET', Uri.parse(path))
      ..headers.set('host', 'api.test');
    await rq.close();
    await AngelHttp(app).handleRequest(rq);
    return (
      rq.response.statusCode,
      await utf8.decoder.bind(rq.response).join(),
    );
  }

  for (var (kind, reflector) in <(String, Reflector)>[
    ('no reflector', const ThrowingReflector()),
    ('an empty one', const EmptyReflector()),
    ('one that does not describe them', StaticReflector.combine([])),
  ]) {
    for (var (way, serve) in <(String, void Function(Angel, Angel))>[
      ('mounted on', (outer, inner) => outer.mount('/api', inner)),
      (
        'hosted by',
        (outer, inner) => outer.fallback(
          HostnameRouter(apps: {'api.test': Angel()..mount('/api', inner)})
              .handleRequest,
        ),
      ),
    ]) {
      group('of an app $way one with $kind', () {
        late Angel outer, inner;

        setUp(() async {
          inner = Angel(reflector: const MirrorsReflector());
          outer = Angel(
            reflector: reflector,
            logger: Logger.detached('injection'),
          )..container.registerSingleton(Db('main'));
          await inner.configure(Pages().configureServer);
          inner
            ..get('/db', ioc((Db other) => other.name))
            ..get('/repo', ioc((Repo repo) => repo.db.name))
            ..get(
              '/returned',
              (req, res) =>
                  (Repo repo) => repo.db.name,
            )
            ..get('/made', (req, res) => req.container!.make<Repo>().db.name)
            ..get('/future', ioc((Uri uri) => uri.host))
            ..get(
              '/async',
              (req, res) async =>
                  ((await req.container!.makeAsync(Uri)) as Uri).host,
            );
          outer.container.registerSingleton<Future<Uri>>(
            Future.value(Uri.parse('http://future.test')),
          );
          serve(outer, inner);
        });

        for (var path in [
          '/db',
          '/repo',
          '/returned',
          '/made',
          '/pages/repo',
        ]) {
          test('$path is injected', () async {
            expect(await get(outer, '/api$path'), (200, '"main"'));
          });
        }

        test('a future of a type is injected', () async {
          expect(await get(outer, '/api/future'), (200, '"future.test"'));
          expect(await get(outer, '/api/async'), (200, '"future.test"'));
        });
      });
    }
  }

  test('a registered object goes before a configuration of its name', () async {
    var app = Angel(reflector: const MirrorsReflector())
      ..configuration.addAll({
        'db': {'host': 'localhost'},
        'uri': 'x',
      })
      ..container.registerSingleton(Db('ok'))
      ..container.registerSingleton<Future<Uri>>(
        Future.value(Uri.parse('http://future.test')),
      )
      ..get('/db', ioc((Db db) => db.name))
      ..get('/named', ioc(({Db? db}) => db?.name))
      ..get('/map', ioc((Map<String, dynamic> db) => db))
      ..get('/uri', ioc((Uri uri) => uri.host));
    expect(await get(app, '/db'), (200, '"ok"'));
    expect(await get(app, '/named'), (200, '"ok"'));
    expect((await get(app, '/map')).$1, isNot(404));
    expect(await get(app, '/uri'), (200, '"future.test"'));
  });
}
