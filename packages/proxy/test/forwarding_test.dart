import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_proxy/angel3_proxy.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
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
          case '/not-modified-length':
            var socket = await rs.detachSocket(writeHeaders: false);
            socket.write(
              'HTTP/1.1 304 Not Modified\r\nContent-Length: 1234\r\n'
              'ETag: "x"\r\nConnection: close\r\n\r\n',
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
          case '/type':
            var type = rq.uri.queryParameters['type'];
            rs.headers.removeAll('content-type');
            if (type != null) rs.headers.set('content-type', type);
            rs.write('typed');
          case '/not-ascii':
            // dart:io does not send these, but many servers do.
            var socket = await rs.detachSocket(writeHeaders: false);
            socket.add(
              utf8.encode(
                'HTTP/1.1 200 OK\r\nConnection: close\r\n'
                'Content-Disposition: attachment; filename="é (1).txt"\r\n'
                'Location: /é\r\nX-Name: é\r\nX-Kept: 1\r\n'
                'Set-Cookie: a=é\r\nSet-Cookie: b=2\r\n'
                'Content-Length: 4\r\n\r\nfile',
              ),
            );
            await socket.flush();
            await socket.close();
            return;
          case '/range':
            rs.headers.set(
              'x-accepts',
              rq.headers.value('accept-encoding') ?? 'none',
            );
            rs.statusCode = 206;
            // One stored compressed is, whatever the client accepts.
            if (rq.uri.hasQuery) rs.headers.set('content-encoding', 'gzip');
            rs.headers
              ..set('content-range', 'bytes 5-9/40')
              ..contentLength = 5;
            rs.add(utf8.encode('slice'));
          case '/session':
            rs.headers
              ..add('set-cookie', 'DARTSESSID=upstream; Path=/api')
              ..add('set-cookie', 'a=1');
          case '/comma-cookie':
            rs.headers
              ..add('set-cookie', 'prefs=a=1,b=2; Path=/')
              ..add('set-cookie', 'c=3');
          case '/endless':
            rs.bufferOutput = false;
            try {
              // Random, as an encoder keeps what it can compress.
              var random = Random(1);
              while (rq.connectionInfo != null) {
                rs.add([for (var i = 0; i < 50000; i++) random.nextInt(256)]);
                await rs.flush();
                await Future<void>.delayed(const Duration(milliseconds: 50));
              }
            } finally {
              events.complete();
            }
            return;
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

  const upgrade = [
    'Connection: Upgrade',
    'Upgrade: websocket',
    'Sec-WebSocket-Version: 13',
    'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==',
  ];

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

    test('has a publicPath that must be encoded', () async {
      for (var publicPath in ['/my päth', '/my%20p%C3%A4th/']) {
        var proxy = Proxy(upstreamUri, publicPath: publicPath);
        expect(await forwarded(proxy, '/my%20p%c3%a4th/a%20b'), '/a%20b');
      }
      var proxy = Proxy(upstreamUri, publicPath: '/my app');
      var uri = await serve(proxy, handler: proxy.pushState('my file.html'));
      expect(
        echoOf(await raw(uri, request('/my%20app/x')))['uri'],
        '/my%20file.html',
      );
      expect(
        await raw(uri, request('/my%20app/my%20file.html')),
        contains('fallback'),
      );
    });

    test('is a 400 if it leaves that of baseUrl by encoded slashes', () async {
      var uri = await serve(
        Proxy(upstreamUri.replace(path: '/base/v1'), publicPath: '/app'),
      );
      for (var target in [
        '/app/..%2f..%2Fsecret',
        '/app/a%2F..%2f..%2fsecret',
        '/app/..%5csecret',
        '/app/%2e%2e%2fsecret',
        '/app/a%2f..',
      ]) {
        expect(statusOf(await raw(uri, request(target))), 400, reason: target);
      }
      expect(received, 0);

      for (var path in ['/a%2Fb', '/a..%2F..b']) {
        expect(
          echoOf(await raw(uri, request('/app$path')))['uri'],
          '/base/v1$path',
        );
      }
    });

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

    test('do not take the scheme from the request line', () async {
      var uri = await serve(Proxy(upstreamUri));
      var echo = echoOf(await raw(uri, request('https://x/abs')));
      expect(echo['uri'], '/abs');
      var headers = echo['headers'] as Map;
      expect(headers, isNot(contains('x-forwarded-proto')));
      expect(headers['x-forwarded-port'], '8080');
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

    test('leave out what is not ASCII', () async {
      var uri = await serve(Proxy(upstreamUri, recoverFromDead: false));
      var response = await raw(
        uri,
        request(
          '/',
          headers: ['X-Name: é', 'X-Kept: 1', 'Cookie: a=1; b=é; c=3'],
        ),
      );
      expect(statusOf(response), 200);
      var headers = headersOf(response);
      expect(headers, isNot(contains('x-name')));
      expect(headers['x-kept'], '1');
      expect(headers['cookie'], 'a=1; c=3');
    });

    test('are sent if a forged one is malformed', () async {
      var uri = await serve(Proxy(upstreamUri));
      var response = await raw(
        uri,
        request('/', headers: ['X-Forwarded-Host: a[b']),
      );
      expect(statusOf(response), 200);
      expect(headersOf(response)['x-forwarded-host'], 'app.example:8080');
    });

    for (var isDefault in [true, false]) {
      test('have the user of baseUrl, with '
          '${isDefault ? 'the default' : 'a custom'} client', () async {
        var uri = await serve(
          Proxy(
            upstreamUri.replace(userInfo: 'user:p%40ss'),
            httpClient: isDefault ? null : IOClient(),
          ),
        );
        var headers = headersOf(await raw(uri, request('/')));
        expect(
          headers['authorization'],
          'Basic ${base64.encode(utf8.encode('user:p@ss'))}',
        );
        headers = headersOf(
          await raw(uri, request('/', headers: ['Authorization: Bearer x'])),
        );
        expect(headers['authorization'], 'Bearer x');
      });
    }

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

    for (var (codings, status) in [
      (['chunked'], 200),
      (['Chunked'], 200),
      // dart:io takes both for one.
      (['chunked', 'chunked'], 200),
      (['chunked, chunked'], 501),
      (['gzip', 'chunked'], 501),
      (['gzip, chunked'], 501),
    ]) {
      test('is a $status for a Transfer-Encoding of $codings', () async {
        var uri = await serve(Proxy(upstreamUri));
        var response = await raw(
          uri,
          request(
            '/',
            method: 'POST',
            headers: [
              for (var coding in codings) 'Transfer-Encoding: $coding',
              '',
              '5\r\nhello\r\n0\r\n',
            ],
          ),
        );
        expect(statusOf(response), status);
        expect(received, status == 200 ? 1 : 0);
        if (status == 200) expect(echoOf(response)['body'], 'hello');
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

    group('of an empty chunked request', () {
      const empty =
          'POST / HTTP/1.1\r\nHost: x\r\nConnection: close\r\n'
          'Transfer-Encoding: chunked\r\n\r\n0\r\n\r\n';

      test('is forwarded with its length', () async {
        var headers = headersOf(
          await raw(await serve(Proxy(upstreamUri)), empty),
        );
        expect(headers, isNot(contains('transfer-encoding')));
        expect(headers['content-length'], '0');
      });

      test('is forwarded if it was parsed', () async {
        var uri = await serve(
          Proxy(upstreamUri),
          before: (app) => app.fallback((req, res) async {
            await req.parseBody();
            return true;
          }),
        );
        expect(echoOf(await raw(uri, empty))['body'], '');
      });
    });

    test('of unknown length is left whole of a dead upstream', () async {
      var uri = await serve(Proxy(await deadUri()));
      var socket = await Socket.connect('127.0.0.1', uri.port);
      addTearDown(socket.destroy);
      socket.write(
        'POST / HTTP/1.1\r\nHost: x\r\nConnection: close\r\n'
        'Content-Type: application/x-www-form-urlencoded\r\n'
        'Transfer-Encoding: chunked\r\n\r\n4\r\na=1&\r\n',
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      socket.write('3\r\nb=2\r\n0\r\n\r\n');
      expect(
        await latin1.decoder.bind(socket).join(),
        contains('fallback {"a":"1","b":"2"}'),
      );
    });

    test('may take longer than the timeout to come', () async {
      var uri = await serve(
        Proxy(upstreamUri, timeout: const Duration(milliseconds: 500)),
      );
      var socket = await Socket.connect('127.0.0.1', uri.port);
      addTearDown(socket.destroy);
      socket.write(
        'POST / HTTP/1.1\r\nHost: x\r\nConnection: close\r\n'
        'Content-Length: 5\r\n\r\n',
      );
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        socket.write('$i');
      }
      expect(echoOf(await latin1.decoder.bind(socket).join())['body'], '01234');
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
        // Relative to `/redirect` of the upstream.
        'final': '/app/final',
        '../../final?b': '/app/final?b',
        'mailto:a@b.example': 'mailto:a@b.example',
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

    test('has the Location for a baseUrl under publicPath', () async {
      for (var (path, to, location) in [
        ('/api/v1', '/api/v1/home', '/api/home'),
        ('/api/v1', 'home', '/api/home'),
        ('/api/v1', '/api/v2', '/api/v2'),
        ('/api', '/api/home', '/api/home'),
      ]) {
        var server = await HttpServer.bind('127.0.0.1', 0);
        addTearDown(() => server.close(force: true));
        server.listen((rq) {
          rq.response
            ..statusCode = 302
            ..headers.set('location', to)
            ..close();
        });
        var uri = await serve(
          Proxy('http://127.0.0.1:${server.port}$path', publicPath: '/api'),
        );
        expect(
          await raw(uri, request('/api/login')),
          contains('location: $location\r\n'),
          reason: '$path $to',
        );
      }
    });

    test('has a relative Location of the upstream path', () async {
      // `/app` is the root of the upstream, whose links are not the client's.
      var server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => server.close(force: true));
      server.listen((rq) {
        rq.response
          ..statusCode = 302
          ..headers.set('location', 'login')
          ..close();
      });
      var uri = await serve(
        Proxy('http://127.0.0.1:${server.port}', publicPath: '/app'),
      );
      expect(
        await raw(uri, request('/app')),
        contains('location: /app/login\r\n'),
      );
    });

    for (var isDefault in [true, false]) {
      var client = isDefault ? 'the default' : 'a custom';

      test(
        'is a part of a gzip body as it came, with $client client',
        () async {
          var uri = await serve(
            Proxy(upstreamUri, httpClient: isDefault ? null : http.Client()),
          );
          var response = await raw(
            uri,
            request(
              isDefault ? '/range?stored' : '/range',
              headers: ['Range: bytes=5-9'],
            ),
          );
          expect(response, contains('x-accepts: identity\r\n'));
          if (isDefault) {
            expect(response, contains('content-encoding: gzip\r\n'));
            expect(response, contains('content-length: 5\r\n'));
            expect(response, endsWith('slice'));
          }
        },
      );
    }

    test('has its cookies where finalizers see and change them', () async {
      var seen = <String>[];
      var uri = await serve(
        Proxy(upstreamUri),
        before: (app) => app.responseFinalizers.add((req, res) {
          for (var cookie in res.cookies) {
            seen.add('${cookie.name}=${cookie.value}');
            if (cookie.name == 'b') cookie.secure = true;
          }
        }),
      );
      var response = await raw(uri, request('/cookies'));
      expect(seen, ['a=1', 'b=2']);
      expect(
        response,
        contains('set-cookie: a=1; Expires=Sun, 06 Nov 2094 08:49:37 GMT\r\n'),
      );
      expect(response, contains('set-cookie: b=2; Path=/; Secure\r\n'));
    });

    for (var isBuffered in [false, true]) {
      test('has the sessions of both servers'
          '${isBuffered ? ', if it is buffered' : ''}', () async {
        var isVisible = false;
        var uri = await serve(
          Proxy(upstreamUri),
          before: (app) => app
            ..fallback((req, res) {
              if (isBuffered) res.useBuffer();
              req.session!['user'] = 1;
              return true;
            })
            ..responseFinalizers.add((req, res) {
              isVisible = res.headers.containsKey('set-cookie');
            }),
        );
        var response = await raw(uri, request('/session'));
        var cookies = [
          for (var match in RegExp('set-cookie: (.*)\r').allMatches(response))
            match[1],
        ];
        expect(cookies, hasLength(3));
        expect(cookies, containsAll(['DARTSESSID=upstream; Path=/api', 'a=1']));
        expect(isVisible, isTrue);
      });
    }

    test('has a cookie with a comma and an equals sign', () async {
      var response = await raw(
        await serve(Proxy(upstreamUri)),
        request('/comma-cookie'),
      );
      expect(response, contains('set-cookie: prefs=a=1,b=2; Path=/\r\n'));
      expect(response, contains('set-cookie: c=3\r\n'));
    });

    for (var isBuffered in [false, true]) {
      var how = isBuffered ? ', if it is buffered' : '';
      Future<Uri> serveAll() => serve(
        Proxy(upstreamUri, recoverFromDead: false),
        before: (app) => app.fallback((req, res) {
          if (isBuffered) res.useBuffer();
          return true;
        }),
      );

      test('has a usable Content-Type, or none$how', () async {
        var uri = await serveAll();
        for (var MapEntry(key: type, value: sent) in {
          'text/html': 'text/html',
          'text/html;': 'text/html',
          'text/html; charset=': 'text/html',
          'text/html; charset=utf-8;': 'text/html; charset=utf-8',
          'text/html; x=; charset=utf-8': 'text/html; charset=utf-8',
          'nonsense': null,
          null: null,
        }.entries) {
          var response = await raw(
            uri,
            request(
              type == null
                  ? '/type'
                  : '/type?type=${Uri.encodeQueryComponent(type)}',
            ),
          );
          expect(statusOf(response), 200, reason: type);
          expect(response, contains('typed'), reason: type);
          expect(
            RegExp('content-type: (.*)\r\n').firstMatch(response)?[1],
            sent,
            reason: type,
          );
        }
      });

      test('has headers that are not ASCII$how', () async {
        var response = await raw(await serveAll(), request('/not-ascii'));
        expect(statusOf(response), 200);
        expect(
          response,
          contains(
            'content-disposition: attachment; filename="_ (1).txt"; '
            "filename*=UTF-8''%C3%A9%20%281%29.txt\r\n",
          ),
        );
        expect(response, contains('location: /%C3%A9\r\n'));
        expect(response, contains('x-kept: 1\r\n'));
        expect(response, isNot(contains('x-name')));
        expect(response, contains('set-cookie: b=2\r\n'));
        expect(response, isNot(contains('set-cookie: a=')));
        expect(response, contains('file'));
      });
    }

    for (var zipped in [false, true]) {
      test('ends once the client has left'
          '${zipped ? ', with encoders' : ''}', () async {
        var uri = await serve(
          Proxy(upstreamUri),
          before: (app) {
            if (zipped) app.encoders['gzip'] = gzip.encoder;
          },
        );
        var socket = await Socket.connect('127.0.0.1', uri.port);
        socket.write(request('/endless', headers: ['Accept-Encoding: gzip']));
        await socket.first;
        socket.destroy();
        await events.future.timeout(const Duration(seconds: 5));
      });
    }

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

    for (var (path, buffered) in [
      for (var path in [
        '/not-modified',
        '/not-modified-length',
        '/no-content',
        '/no-length',
      ])
        for (var buffered in [false, true]) (path, buffered),
    ]) {
      test('has no length and leaves the connection usable, of $path'
          '${buffered ? ', buffered' : ''}', () async {
        var uri = await serve(
          Proxy(upstreamUri),
          before: (app) => app.fallback((req, res) {
            if (buffered) res.useBuffer();
            return true;
          }),
        );
        var response = await raw(
          uri,
          'GET $path HTTP/1.1\r\nHost: x\r\n\r\n${request('/next')}',
        );
        // A cache may take it for that of the file.
        expect(
          response.split('\r\n\r\n').first.toLowerCase(),
          isNot(anyOf(contains('content-length'), contains('chunked'))),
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
      var base = (await deadUri()).replace(
        userInfo: 'user:secret',
        path: '/internal',
      );
      var logged = <String>[];
      var uri = await serve(
        Proxy(base, recoverFromDead: false),
        before: (app) => app.logger.onRecord.listen((r) => logged.add('$r')),
      );
      for (var (headers, what) in [
        (const <String>[], 'could not be reached'),
        (upgrade, 'accepted no WebSocket'),
      ]) {
        logged.clear();
        var response = await raw(
          uri,
          request('/x?q=private', headers: headers),
        );
        expect(statusOf(response), 502);
        for (var secret in [
          'secret',
          '${base.port}',
          '127.0.0.1',
          'internal',
        ]) {
          expect(response, isNot(contains(secret)));
        }
        // The log has the address, but nothing private.
        var log = logged.join('\n');
        expect(log, contains('127.0.0.1:${base.port}/internal/x" $what'));
        expect(log, isNot(contains('user:secret')));
        expect(logged.first, isNot(contains('private')));
      }
    });

    test('is a 504 after the timeout without recoverFromDead', () async {
      var proxy = Proxy(
        upstreamUri,
        recoverFromDead: false,
        timeout: const Duration(milliseconds: 200),
      );
      var logged = <String>[];
      var uri = await serve(
        proxy,
        before: (app) => app.logger.onRecord.listen((r) => logged.add('$r')),
      );
      var response = await raw(uri, request('/slow'));
      expect(statusOf(response), 504);
      expect(response, isNot(contains('${upstreamUri.port}')));
      expect(
        logged.first,
        contains('$upstreamUri/slow" did not answer within 200 ms'),
      );
    });

    test('is a 404 of the upstream without recoverFrom404', () async {
      var proxy = Proxy(upstreamUri, recoverFrom404: false);
      var response = await raw(await serve(proxy), request('/missing'));
      expect(statusOf(response), 404);
      expect(response, contains('upstream 404'));
    });

    {
      const path = '/missing';
      test('is let go if it is not used', () async {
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
