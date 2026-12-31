import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:test/test.dart';

void main() {
  late Angel app;
  late AngelHttp http;
  late int apiCreations;

  setUp(() {
    apiCreations = 0;
    var router = HostnameRouter(
      apps: {
        'admin.example.com:8443': Angel()..get('/', (req, res) => 'admin'),
        '*.shop.test': Angel()..get('/', (req, res) => 'wildcard'),
      },
      creators: {
        'api.example.com': () async {
          apiCreations++;
          // Yield, so concurrent first requests overlap during creation.
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return Angel()
            ..get('/', (req, res) => 'api')
            ..get('/users/:id', (req, res) => 'user ${req.params['id']}');
        },
      },
    );

    app = Angel()
      ..fallback(router.handleRequest)
      ..fallback((req, res) => 'main');
    http = AngelHttp(app);
  });

  Future<String> get(String path, {required String host}) async {
    var rq = MockHttpRequest('GET', Uri(path: path))..headers.set('host', host);
    await rq.close();
    await http.handleRequest(rq);
    return json.decode(await rq.response.transform(utf8.decoder).join())
        as String;
  }

  test('routes by hostname', () async {
    expect(await get('/', host: 'api.example.com'), 'api');
  });

  test('falls through to the main app for unknown hosts', () async {
    expect(await get('/', host: 'other.test'), 'main');
  });

  test('matches case-insensitively', () async {
    expect(await get('/', host: 'API.Example.com'), 'api');
  });

  test('passes route params to the sub-app', () async {
    expect(await get('/users/7', host: 'api.example.com'), 'user 7');
  });

  test('a path of several slashes is of no route of the sub-app', () async {
    var rq = MockHttpRequest('GET', Uri(path: '//users/7'))
      ..headers.set('host', 'api.example.com');
    await rq.close();
    await http.handleRequest(rq);
    expect(rq.response.statusCode, 404);
  });

  group('ports', () {
    test('a pattern without a port matches a host with one', () async {
      expect(await get('/', host: 'api.example.com:8080'), 'api');
    });

    test('wildcards match a host with a port', () async {
      expect(await get('/', host: 'a.shop.test:3000'), 'wildcard');
    });

    test('a pattern with a port still matches exactly', () async {
      expect(await get('/', host: 'admin.example.com:8443'), 'admin');
    });

    test('a pattern with a port does not match another port', () async {
      // The bare hostname matches no pattern either, so the main app answers.
      expect(await get('/', host: 'admin.example.com:9999'), 'main');
    });
  });

  test('creates each app once under concurrent first requests', () async {
    var results = await Future.wait([
      for (var i = 0; i < 5; i++) get('/', host: 'api.example.com'),
    ]);
    expect(results, everyElement('api'));
    expect(apiCreations, 1);
  });

  group('| alternatives', () {
    for (var (pattern, matches, misses) in [
      (
        'example.com|api.example.com',
        ['example.com', 'api.example.com'],
        ['www.example.com', 'example.org'],
      ),
      ('a|b.com', ['a', 'b.com'], ['a.com']),
      (
        '*.example.com|example.org',
        ['x.example.com', 'example.org'],
        ['x.org'],
      ),
      // A trailing dot (FQDN form) is ignored.
      ('example.com.', ['example.com'], ['example.com.x']),
      ('a.com.|b.com', ['a.com', 'b.com'], ['a.comb.com']),
    ]) {
      test(pattern, () {
        var regex = HostnameSyntaxParser(pattern).parse();
        for (var host in matches) {
          expect(regex.hasMatch(host), isTrue, reason: host);
        }
        for (var host in misses) {
          expect(regex.hasMatch(host), isFalse, reason: host);
        }
      });
    }

    test('says where an empty alternative is', () {
      expect(
        () => HostnameSyntaxParser('a.com||b.com').parse(),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('between'),
          ),
        ),
      );
    });

    for (var pattern in [
      '|a.com',
      'a.com|',
      'a.com||b.com',
      '*..example.com',
    ]) {
      test('rejects "$pattern"', () {
        expect(
          () => HostnameSyntaxParser(pattern).parse(),
          throwsFormatException,
        );
      });
    }
  });

  group('the handlers of an app use its own', () {
    late Angel main;

    Future<MockHttpResponse> send(
      String path, {
      Map<String, String> headers = const {},
    }) async {
      var rq = MockHttpRequest('GET', Uri(path: path))
        ..headers.set('host', 'hosted.test');
      headers.forEach(rq.headers.set);
      await rq.close();
      await AngelHttp(main).handleRequest(rq);
      return rq.response;
    }

    Future<String> body(String path) async =>
        utf8.decoder.bind(await send(path)).join();

    /// An app that the main one has route all requests to, if it is not [bare]
    /// with settings of its own.
    Angel host({bool bare = false}) {
      var hosted = bare
          ? Angel()
          : Angel(
              serializer: (value) => 'hosted $value',
              viewGenerator: (name, [data]) => 'hosted view $name',
            );
      hosted
        ..get('/value', (req, res) => 'v')
        ..get('/view', (req, res) => res.render('a'))
        ..get(
          '/go/:name',
          (req, res) => res.redirectTo('${req.params['name']}'),
        )
        ..get('/list', (req, res) => res.redirect(['theirs']))
        ..get('/theirs', (req, res) => 'x').name = 'theirs'
        ..get('/fails', (req, res) => throw AngelHttpException.forbidden())
        ..get('/buffered', (req, res) {
          res.useBuffer();
          return 'v';
        });
      main =
          Angel(
              serializer: (value) => 'main $value',
              viewGenerator: (name, [data]) => 'main view $name',
            )
            ..fallback(
              HostnameRouter(apps: {'hosted.test': hosted}).handleRequest,
            )
            ..get('/ours', (req, res) => 'x').name = 'ours'
            ..get('/after', (req, res) => 'v')
            ..get('/after-view', (req, res) => res.render('a'))
            ..errorHandler = (e, req, res) => res.render('error');
      return hosted;
    }

    test('views and serializer', () async {
      host();
      expect(await body('/value'), 'hosted v');
      expect(await body('/view'), 'hosted view a');
      // Not once the request goes on, or fails.
      expect(await body('/after'), 'main v');
      expect(await body('/after-view'), 'main view a');
      expect(await body('/fails'), 'main view error');
    });

    test('or those of the main app, if it has none', () async {
      host(bare: true);
      expect(await body('/value'), 'main v');
      expect(await body('/view'), 'main view a');
    });

    test('settings given to HostnameRouter.configure', () async {
      main = Angel()
        ..fallback(
          HostnameRouter.configure(
            {
              'hosted.test': (app) => app
                ..get('/value', (req, res) => 'v')
                ..get('/view', (req, res) => res.render('a')),
            },
            serializer: (value) => 'custom $value',
            viewGenerator: (name, [data]) => 'custom view $name',
          ).handleRequest,
        );
      expect(await body('/value'), 'custom v');
      expect(await body('/view'), 'custom view a');
    });

    test('named routes, and then those of the main app', () async {
      host();
      for (var (path, location) in [
        ('/go/theirs', '/theirs'),
        ('/go/ours', '/ours'),
        ('/list', '/theirs'),
      ]) {
        var response = await send(path);
        expect(response.statusCode, 302, reason: path);
        expect(response.headers.value('location'), location);
      }
    });

    test('encoders, with those of the main app', () async {
      var hosted = host();
      main.encoders['deflate'] = zlib.encoder;
      hosted.encoders['gzip'] = gzip.encoder;
      for (var (path, accepted, used) in [
        ('/value', 'gzip', 'gzip'),
        ('/buffered', 'gzip', 'gzip'),
        ('/value', 'deflate', 'deflate'),
        ('/after', 'gzip', null),
      ]) {
        var response = await send(path, headers: {'accept-encoding': accepted});
        expect(
          response.headers.value('content-encoding'),
          used,
          reason: '$path $accepted',
        );
      }
    });

    test('and the finalizers of the main app run', () async {
      host();
      main.responseFinalizers.add((req, res) => res.headers['x-main'] = '1');
      for (var path in ['/value', '/buffered']) {
        expect((await send(path)).headers.value('x-main'), '1', reason: path);
      }
    });
  });
}
