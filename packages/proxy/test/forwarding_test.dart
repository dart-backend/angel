import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_proxy/angel3_proxy.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:test/test.dart';

/// A client that records whether the response bodies it gives are let go.
class _WatchingClient extends http.BaseClient {
  final http.Client _inner = http.Client();
  final Completer<void> released = Completer<void>();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    var rs = await _inner.send(request);
    void release() {
      if (!released.isCompleted) released.complete();
    }

    late StreamSubscription<List<int>> sub;
    late StreamController<List<int>> body;
    body = StreamController(
      onListen: () => sub = rs.stream.listen(
        body.add,
        onDone: () {
          release();
          body.close();
        },
      ),
      onCancel: () {
        release();
        return sub.cancel();
      },
    );
    return http.StreamedResponse(
      body.stream,
      rs.statusCode,
      contentLength: rs.contentLength,
      headers: rs.headers,
    );
  }

  @override
  void close() => _inner.close();
}

void main() {
  late HttpServer upstream;
  late Uri upstreamUri;
  // How many requests reached the upstream.
  late int received;
  var events = Completer<void>();

  setUp(() async {
    received = 0;
    events = Completer<void>();
    upstream = await HttpServer.bind('127.0.0.1', 0);
    upstreamUri = Uri.parse('http://127.0.0.1:${upstream.port}');
    upstream.listen((rq) async {
      received++;
      var rs = rq.response;
      try {
        switch (rq.uri.path) {
          case '/br':
            rs.headers.set('content-encoding', 'br');
            rs.add([1, 2, 3]);
          case '/gzip':
            rs.headers
              ..set('content-encoding', 'gzip')
              ..set('x-accepts', '${rq.headers['accept-encoding']}');
            rs.add(gzip.encode(utf8.encode('zipped')));
          case '/gzip-length':
            var bytes = gzip.encode(utf8.encode('zipped' * 100));
            rs.headers
              ..set('content-encoding', 'gzip')
              ..contentLength = bytes.length;
            rs.add(bytes);
          case '/no-content':
            rs.statusCode = 204;
          case '/no-length':
            // As some servers answer, with neither header for a length.
            var socket = await rs.detachSocket(writeHeaders: false);
            socket.write(
              'HTTP/1.1 304 Not Modified\r\nConnection: close\r\n\r\n',
            );
            await socket.flush();
            await socket.close();
            return;
          case '/redirect':
            rs.statusCode = 302;
            rs.headers.set('location', rq.uri.queryParameters['to']!);
          case '/cookies':
            rs.headers
              ..add('set-cookie', 'a=1; Expires=Sun, 06 Nov 2094 08:49:37 GMT')
              ..add('set-cookie', 'b=2; Path=/');
          case '/created':
            rs.statusCode = 201;
            rs.headers.contentLength = 0;
          case '/not-modified':
            rs.statusCode = 304;
          case '/hop':
            rs.headers
              ..set('connection', 'x-secret')
              ..set('x-secret', '1')
              ..set('keep-alive', 'timeout=5')
              ..set('proxy-authenticate', 'Basic')
              ..set('x-kept', '1');
          case '/events':
            rs.headers.contentType = ContentType('text', 'event-stream');
            rs.bufferOutput = false;
            rs.write('data: 1\n\n');
            await events.future;
            rs.write('data: 2\n\n');
          case '/missing':
            await rq.drain<void>();
            rs.statusCode = 404;
            rs.write('upstream 404');
          case '/bad-type':
            rs.headers.set('content-type', 'nonsense');
          case '/slow':
            await rq.drain<void>();
            await Future<void>.delayed(const Duration(seconds: 1));
          default:
            var body = await utf8.decoder.bind(rq).join();
            var headers = <String, String>{};
            rq.headers.forEach((k, v) => headers[k] = v.join('|'));
            rs.headers.contentType = ContentType.json;
            rs.write(
              json.encode({
                'method': rq.method,
                'uri': '${rq.uri}',
                'headers': headers,
                'body': body,
              }),
            );
        }
        await rs.close();
      } catch (_) {
        // The proxy closed the connection.
      }
    });
    addTearDown(() => upstream.close(force: true));
  });

  /// Serves [proxy], after [before], and before a handler that answers with
  /// the body it can read.
  Future<Uri> serve(
    Proxy proxy, {
    void Function(Angel app)? before,
    RequestHandler? handler,
  }) async {
    var app = Angel(logger: Logger.detached('proxy_test'));
    before?.call(app);
    app.fallback(handler ?? proxy.handleRequest);
    app.fallback((req, res) async {
      await req.parseBody();
      res.write(
        'fallback ${json.encode(req.bodyAsMap)} '
        '${[for (var f in req.uploadedFiles!) f.filename]}',
      );
    });
    var server = AngelHttp(app);
    await server.startServer('127.0.0.1', 0);
    addTearDown(() async {
      proxy.close();
      await server.close();
    });
    return server.uri;
  }

  /// Sends [request] as it is, and returns the raw response.
  Future<String> raw(Uri uri, String request) async {
    var socket = await Socket.connect('127.0.0.1', uri.port);
    try {
      socket.write(request);
      return await latin1.decoder
          .bind(socket)
          .join()
          .timeout(const Duration(seconds: 10));
    } finally {
      socket.destroy();
    }
  }

  String request(
    String target, {
    String method = 'GET',
    List<String> headers = const [],
    String host = 'app.example:8080',
    String? body,
  }) => [
    '$method $target HTTP/1.1',
    'Host: $host',
    'Connection: close',
    if (body != null) 'Content-Length: ${utf8.encode(body).length}',
    ...headers,
    '',
    body ?? '',
  ].join('\r\n');

  int statusOf(String response) => int.parse(response.split(' ')[1]);

  /// What the upstream received, of a [response] of its default handler.
  Map<String, dynamic> echoOf(String response) {
    var start = response.indexOf('{"method"');
    expect(start, isNot(-1), reason: response);
    var body = response.substring(start, response.lastIndexOf('}') + 1);
    // `raw` reads the bytes as Latin-1.
    return json.decode(utf8.decode(latin1.encode(body)))
        as Map<String, dynamic>;
  }

  Map<String, dynamic> headersOf(String response) =>
      echoOf(response)['headers'] as Map<String, dynamic>;

  Future<Uri> deadUri() async {
    var server = await ServerSocket.bind('127.0.0.1', 0);
    var uri = Uri.parse('http://127.0.0.1:${server.port}');
    await server.close();
    return uri;
  }

  group('the URL', () {
    Future<String> forwarded(Proxy proxy, String target) async =>
        echoOf(await raw(await serve(proxy), request(target)))['uri'] as String;

    test('keeps the query', () async {
      expect(
        await forwarded(Proxy(upstreamUri), '/a?x=1&y=%26'),
        '/a?x=1&y=%26',
      );
    });

    test('adds the query to that of baseUrl', () async {
      var base = upstreamUri.replace(query: 'key=1');
      expect(await forwarded(Proxy(base), '/a?x=1'), '/a?key=1&x=1');
    });

    test('keeps a trailing slash', () async {
      expect(await forwarded(Proxy(upstreamUri), '/a/b/'), '/a/b/');
      expect(
        await forwarded(Proxy(upstreamUri, publicPath: '/app'), '/app/a/'),
        '/a/',
      );
    });

    test('is that of baseUrl for the root', () async {
      var base = upstreamUri.replace(path: '/base');
      expect(await forwarded(Proxy(base), '/'), '/base');
      expect(await forwarded(Proxy(base, publicPath: '/app'), '/app'), '/base');
      expect(
        await forwarded(Proxy(base, publicPath: '/app'), '/app/'),
        '/base/',
      );
    });

    for (var target in ['/http://e/x', '/../x', '/%2e%2e/x', '/a/../../x']) {
      test('stays under that of baseUrl for $target', () async {
        var base = upstreamUri.replace(path: '/base');
        expect(await forwarded(Proxy(base), target), startsWith('/base/'));
      });
    }

    test('is not forwarded once it leaves publicPath', () async {
      var uri = await serve(Proxy(upstreamUri, publicPath: '/app'));
      for (var target in ['/app/../x', '/application']) {
        expect(await raw(uri, request(target)), contains('fallback'));
      }
    });
  });

  group('request headers', () {
    test('tell the client, host, port and scheme, not forged ones', () async {
      var uri = await serve(Proxy(upstreamUri));
      var headers = headersOf(await raw(uri, request('/')));
      expect(headers, containsPair('x-forwarded-for', '127.0.0.1'));
      expect(headers, containsPair('x-forwarded-host', 'app.example:8080'));
      expect(headers, containsPair('x-forwarded-port', '8080'));
      expect(headers, containsPair('x-forwarded-proto', 'http'));

      headers = headersOf(
        await raw(
          uri,
          request(
            '/',
            host: 'app.example',
            headers: [
              'X-Forwarded-For: 6.6.6.6',
              'X-Forwarded-Host: evil.example',
              'X-Forwarded-Port: 666',
              'X-Forwarded-Proto: https',
            ],
          ),
        ),
      );
      expect(headers, containsPair('x-forwarded-for', '6.6.6.6, 127.0.0.1'));
      expect(headers, containsPair('x-forwarded-host', 'app.example'));
      // The scheme cannot be told then.
      expect(headers, isNot(contains('x-forwarded-proto')));
      expect(headers, isNot(contains('x-forwarded-port')));
    });

    test('leave out other ones that tell the client, unless trusted', () async {
      var forged = request(
        '/',
        headers: [
          'Forwarded: for=127.0.0.1;host=evil.example',
          'X-Real-IP: 127.0.0.1',
          'X-Forwarded-Prefix: /evil',
        ],
      );
      var names = ['forwarded', 'x-real-ip', 'x-forwarded-prefix'];

      var uri = await serve(Proxy(upstreamUri));
      var headers = headersOf(await raw(uri, forged));
      for (var name in names) {
        expect(headers, isNot(contains(name)));
      }

      uri = await serve(Proxy(upstreamUri, trustForwardedHeaders: true));
      headers = headersOf(await raw(uri, forged));
      for (var name in names) {
        expect(headers, contains(name));
      }
    });

    test('keep those of a trusted proxy', () async {
      var uri = await serve(Proxy(upstreamUri, trustForwardedHeaders: true));
      var headers = headersOf(
        await raw(
          uri,
          request(
            '/',
            headers: [
              'X-Forwarded-For: 10.0.0.1',
              'X-Forwarded-Host: public.example',
              'X-Forwarded-Proto: https',
            ],
          ),
        ),
      );
      expect(headers, containsPair('x-forwarded-for', '10.0.0.1, 127.0.0.1'));
      expect(headers, containsPair('x-forwarded-host', 'public.example'));
      expect(headers, containsPair('x-forwarded-port', '443'));
      expect(headers, containsPair('x-forwarded-proto', 'https'));
    });

    test('leave out those of the connection', () async {
      var headers = headersOf(
        await raw(
          await serve(Proxy(upstreamUri)),
          [
            'GET / HTTP/1.1',
            'Host: app.example',
            'Connection: close, X-Hop',
            'X-Hop: 1',
            'X-Kept: 1',
            'Keep-Alive: timeout=5',
            'Proxy-Authorization: Basic eDp5',
            'TE: trailers',
            '\r\n',
          ].join('\r\n'),
        ),
      );
      for (var name in ['x-hop', 'keep-alive', 'proxy-authorization', 'te']) {
        expect(headers, isNot(contains(name)));
      }
      expect(headers, containsPair('x-kept', '1'));
    });

    test('keep the cookies as they are', () async {
      var uri = await serve(Proxy(upstreamUri));
      var headers = headersOf(
        await raw(
          uri,
          request(
            '/',
            headers: ['Cookie: b=hello world; c="1"', 'Cookie: d=2'],
          ),
        ),
      );
      expect(headers['cookie'], 'b=hello world; c="1"; d=2');

      headers = headersOf(await raw(uri, request('/')));
      expect(headers, isNot(contains('cookie')));
    });

    test('have the host of the upstream, with its port', () async {
      var headers = headersOf(
        await raw(await serve(Proxy(upstreamUri)), request('/')),
      );
      expect(headers['host'], '127.0.0.1:${upstream.port}');
    });
  });

  group('the request body', () {
    test('is forwarded', () async {
      var uri = await serve(Proxy(upstreamUri));
      var echo = echoOf(
        await raw(uri, request('/', method: 'POST', body: 'héllo')),
      );
      expect(echo['body'], 'héllo');
      expect((echo['headers'] as Map)['content-length'], '6');
    });

    for (var method in ['POST', 'GET']) {
      test('is forwarded if it is chunked, of a $method', () async {
        var uri = await serve(Proxy(upstreamUri));
        var echo = echoOf(
          await raw(
            uri,
            '$method / HTTP/1.1\r\nHost: x\r\nConnection: close\r\n'
            'Transfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n2\r\nde\r\n0\r\n\r\n',
          ),
        );
        expect(echo['body'], 'abcde');
      });
    }

    test('is a 413 over maxBodySize', () async {
      var uri = await serve(
        Proxy(upstreamUri),
        before: (app) => app.maxBodySize = 10,
      );
      expect(
        statusOf(await raw(uri, request('/', method: 'POST', body: 'x' * 11))),
        413,
      );
      expect(received, 0);
      expect(
        statusOf(await raw(uri, request('/', method: 'POST', body: 'x' * 10))),
        200,
      );
    });

    test('is a 413 over maxBodySize without a Content-Length', () async {
      var uri = await serve(
        Proxy(upstreamUri),
        before: (app) => app.maxBodySize = 10,
      );
      var response = await raw(
        uri,
        'POST / HTTP/1.1\r\nHost: x\r\nConnection: close\r\n'
        'Transfer-Encoding: chunked\r\n\r\nb\r\n${'x' * 11}\r\n0\r\n\r\n',
      );
      expect(statusOf(response), 413);
    });

    group('already parsed', () {
      Future<String> send(String type, String body) async {
        var uri = await serve(
          Proxy(upstreamUri, recoverFromDead: false),
          before: (app) => app.fallback((req, res) async {
            await req.parseBody();
            return true;
          }),
        );
        return raw(
          uri,
          request(
            '/',
            method: 'POST',
            headers: ['Content-Type: $type'],
            body: body,
          ),
        );
      }

      test('is encoded again as JSON', () async {
        var echo = echoOf(await send('application/json', '{ "a": [ "é" ] }'));
        expect(echo['body'], '{"a":["é"]}');
      });

      test('is encoded again as a form, with every value', () async {
        var echo = echoOf(
          await send('application/x-www-form-urlencoded', 'a=1&a=2&b=x%26y'),
        );
        expect(echo['body'], 'a=1&a=2&b=x%26y');
      });

      test('is an error of any other type', () async {
        expect(statusOf(await send('text/plain', 'x')), 500);
        expect(received, 0);
      });
    });

    group('is left to the next handlers', () {
      var form = request(
        '/missing',
        method: 'POST',
        headers: ['Content-Type: application/x-www-form-urlencoded'],
        body: 'a=1',
      );

      test('of a dead upstream', () async {
        var uri = await serve(Proxy(await deadUri()));
        expect(await raw(uri, form), contains('fallback {"a":"1"}'));
      });

      test('of a 404', () async {
        var uri = await serve(Proxy(upstreamUri));
        expect(await raw(uri, form), contains('fallback {"a":"1"}'));
        expect(received, 1);
      });

      test('of a 404, with its files', () async {
        var uri = await serve(Proxy(upstreamUri));
        var response = await raw(
          uri,
          request(
            '/missing',
            method: 'POST',
            headers: ['Content-Type: multipart/form-data; boundary=B'],
            body:
                '--B\r\nContent-Disposition: form-data; name="a"\r\n\r\n1\r\n'
                '--B\r\nContent-Disposition: form-data; name="f"; '
                'filename="f.txt"\r\n\r\nfile\r\n--B--\r\n',
          ),
        );
        expect(response, contains('fallback {"a":"1"} [f.txt]'));
      });

      test('of a timeout', () async {
        var uri = await serve(
          Proxy(upstreamUri, timeout: const Duration(milliseconds: 200)),
        );
        expect(
          await raw(uri, form.replaceFirst('/missing', '/slow')),
          contains('fallback {"a":"1"}'),
        );
      });
    });

    group('is sent by a second proxy', () {
      /// Sends [body] through a proxy whose upstream has no such path, then
      /// [between], then another proxy.
      Future<String> send(
        String type,
        String body, {
        RequestHandler? between,
      }) async {
        var first = Proxy(upstreamUri.replace(path: '/missing'));
        var second = Proxy(upstreamUri);
        addTearDown(second.close);
        var uri = await serve(
          first,
          before: (app) {
            app.fallback(first.handleRequest);
            if (between != null) app.fallback(between);
          },
          handler: second.handleRequest,
        );
        // The path of the first is `/missing` itself.
        var response = await raw(
          uri,
          request(
            '/',
            method: 'POST',
            headers: ['Content-Type: $type'],
            body: body,
          ),
        );
        expect(received, 2);
        return echoOf(response)['body'] as String;
      }

      for (var MapEntry(key: type, value: body) in {
        'application/x-www-form-urlencoded': 'a=1&a=2&b=%7e',
        'application/json': '{ "a": 1 }',
        'text/plain': 'hi',
        'multipart/form-data; boundary=B':
            '--B\r\nContent-Disposition: form-data; name="f"; '
            'filename="f.txt"\r\n\r\nfile\r\n--B--\r\n',
      }.entries) {
        test('as it came, of $type', () async {
          expect(await send(type, body), body);
        });
      }

      test('with the changes of a handler', () async {
        expect(
          await send(
            'application/x-www-form-urlencoded',
            'a=1&a=2&secret=x',
            between: (req, res) {
              req.bodyAsMap.remove('secret');
              return true;
            },
          ),
          'a=1&a=2',
        );
      });
    });

    test('is a 504 if it was only read in part', () async {
      var uri = await serve(
        Proxy(upstreamUri, timeout: const Duration(milliseconds: 200)),
      );
      var response = await raw(
        uri,
        'POST /slow HTTP/1.1\r\nHost: x\r\nConnection: close\r\n'
        'Content-Length: 10\r\n\r\nabc',
      );
      expect(statusOf(response), 504);
    });
  });

  group('the response', () {
    test('is a redirect that is not followed', () async {
      var uri = await serve(Proxy(upstreamUri));
      var response = await raw(uri, request('/redirect?to=/final'));
      expect(statusOf(response), 302);
      expect(response, contains('location: /final\r\n'));
      expect(received, 1);
    });

    test('has the Location that the proxy serves', () async {
      var base = upstreamUri.replace(path: '/');
      var uri = await serve(Proxy(base, publicPath: '/app'));
      for (var MapEntry(key: to, value: location) in {
        '/final?a=1%23b': '/app/final?a=1%23b',
        '$upstreamUri/final': '/app/final',
        '/app/final': '/app/final',
        'final': 'final',
        'http://other.example/x': 'http://other.example/x',
        '$upstreamUri//evil.example': '/app//evil.example',
      }.entries) {
        var response = await raw(
          uri,
          request('/app/redirect?to=${Uri.encodeQueryComponent(to)}'),
        );
        expect(response, contains('location: $location\r\n'), reason: to);
      }
    });

    test('has each cookie in a header of its own', () async {
      var response = await raw(
        await serve(Proxy(upstreamUri)),
        request('/cookies'),
      );
      expect(
        response,
        contains('set-cookie: a=1; Expires=Sun, 06 Nov 2094 08:49:37 GMT\r\n'),
      );
      expect(response, contains('set-cookie: b=2; Path=/\r\n'));
    });

    test('is sent if it is empty', () async {
      var response = await raw(
        await serve(Proxy(upstreamUri)),
        request('/created', method: 'POST', body: 'x'),
      );
      expect(statusOf(response), 201);
      expect(response, isNot(contains('fallback')));
    });

    test('is sent without a body for a 304', () async {
      var response = await raw(
        await serve(Proxy(upstreamUri)),
        request('/not-modified'),
      );
      expect(statusOf(response), 304);
    });

    test('is sent without a body for HEAD', () async {
      var response = await raw(
        await serve(Proxy(upstreamUri)),
        request('/', method: 'HEAD'),
      );
      expect(statusOf(response), 200);
      expect(response, endsWith('\r\n\r\n'));
    });

    test('keeps an encoding that is not decoded', () async {
      var response = await raw(
        await serve(Proxy(upstreamUri)),
        request('/br', headers: ['Accept-Encoding: br']),
      );
      expect(response, contains('content-encoding: br\r\n'));
      expect(response, contains('\x01\x02\x03'));
    });

    test('is decoded if it is gzip', () async {
      var response = await raw(
        await serve(Proxy(upstreamUri)),
        request('/gzip'),
      );
      expect(response, isNot(contains('content-encoding')));
      expect(response, contains('zipped'));
    });

    test('is decoded if it is gzip with a length', () async {
      var uri = await serve(Proxy(upstreamUri));
      var response = await raw(uri, request('/gzip-length'));
      expect(statusOf(response), 200);
      expect(response, isNot(contains('content-encoding')));
      expect(response, contains('zipped' * 100));

      response = await raw(uri, request('/gzip-length', method: 'HEAD'));
      expect(statusOf(response), 200);
      expect(response, endsWith('\r\n\r\n'));
    });

    for (var path in ['/not-modified', '/no-content', '/no-length']) {
      test('leaves the connection usable, of $path', () async {
        var uri = await serve(Proxy(upstreamUri));
        var response = await raw(
          uri,
          'GET $path HTTP/1.1\r\nHost: x\r\n\r\n${request('/next')}',
        );
        // The next response comes right after the headers.
        var next = response.split('\r\n\r\n')[1];
        expect(next, startsWith('HTTP/1.1 200'));
        expect(response, isNot(contains('chunked\r\n\r\n0')));
        expect(echoOf(response)['uri'], '/next');
      });
    }

    test('leaves out the headers of the connection', () async {
      var response = await raw(
        await serve(Proxy(upstreamUri)),
        request('/hop'),
      );
      expect(response, contains('x-kept: 1\r\n'));
      expect(response, isNot(contains('x-secret')));
      expect(response, isNot(contains('timeout=5')));
      expect(response, isNot(contains('proxy-authenticate')));
    });

    for (var zipped in [false, true]) {
      test('is sent as it comes${zipped ? ', with encoders' : ''}', () async {
        var uri = await serve(
          Proxy(upstreamUri),
          before: (app) {
            if (zipped) app.encoders['gzip'] = gzip.encoder;
          },
        );
        var client = HttpClient();
        addTearDown(() => client.close(force: true));
        var rs = await (await client.getUrl(uri.replace(path: '/events')))
            .close()
            .timeout(const Duration(seconds: 5));
        var chunks = StreamIterator(utf8.decoder.bind(rs));
        expect(
          await chunks.moveNext().timeout(const Duration(seconds: 5)),
          isTrue,
        );
        expect(chunks.current, 'data: 1\n\n');
        events.complete();
        expect(await chunks.moveNext(), isTrue);
        expect(chunks.current, 'data: 2\n\n');
        await chunks.cancel();
      });
    }

    test('is a 502 of a dead upstream without recoverFromDead', () async {
      var base = (await deadUri()).replace(userInfo: 'user:secret');
      var response = await raw(
        await serve(Proxy(base, recoverFromDead: false)),
        request('/'),
      );
      expect(statusOf(response), 502);
      expect(response, isNot(contains('secret')));
    });

    test('is a 504 after the timeout without recoverFromDead', () async {
      var proxy = Proxy(
        upstreamUri,
        recoverFromDead: false,
        timeout: const Duration(milliseconds: 200),
      );
      expect(statusOf(await raw(await serve(proxy), request('/slow'))), 504);
    });

    test('is a 404 of the upstream without recoverFrom404', () async {
      var proxy = Proxy(upstreamUri, recoverFrom404: false);
      var response = await raw(await serve(proxy), request('/missing'));
      expect(statusOf(response), 404);
      expect(response, contains('upstream 404'));
    });

    for (var path in ['/missing', '/bad-type']) {
      test('is let go if it is not used, of $path', () async {
        var client = _WatchingClient();
        var uri = await serve(Proxy(upstreamUri, httpClient: client));
        expect(await raw(uri, request(path)), contains('fallback'));
        await client.released.future.timeout(const Duration(seconds: 2));
      });
    }
  });

  group('pushState', () {
    test('serves the file of the upstream, without publicPath', () async {
      var proxy = Proxy(upstreamUri, publicPath: '/app');
      var uri = await serve(proxy, handler: proxy.pushState('index.html'));
      expect(
        echoOf(await raw(uri, request('/app/users/1')))['uri'],
        '/index.html',
      );
      // The file itself is left to the next handlers.
      expect(await raw(uri, request('/app/index.html')), contains('fallback'));
    });
  });
}
