import 'dart:convert';
import 'dart:io' as io;

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:angel3_static/angel3_static.dart';
import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:file/memory.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

/// Which files are served, with what headers, and the links of a listing.
void main() {
  const local = LocalFileSystem();
  late Directory tmp, root;
  late Angel app;

  setUp(() {
    hierarchicalLoggingEnabled = true;
    tmp = local.directory(
      io.Directory.systemTemp.createTempSync('angel3_static').path,
    );
    root = tmp.childDirectory('root')..createSync();
    root.childFile('a.txt').writeAsStringSync('0123456789');
    app = Angel(logger: Logger.detached('serving'));
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  /// The response of [app], where what no handler answers is a 404.
  Future<({int status, String body, io.HttpHeaders headers})> send(
    String path, {
    String method = 'GET',
    Map<String, String> headers = const {},
  }) async {
    var request = MockHttpRequest(method, Uri.parse(path));
    headers.forEach(request.headers.add);
    await request.close();
    await AngelHttp(app).handleRequest(request);
    var response = request.response;
    var bytes = await response.fold<List<int>>([], (a, b) => a..addAll(b));
    return (
      status: response.statusCode,
      body: latin1.decode(bytes),
      headers: response.headers,
    );
  }

  Future<(int, String)> get(String path) async {
    var response = await send(path);
    return (response.status, response.status == 200 ? response.body : '');
  }

  void serve({
    String publicPath = '/',
    Function(File file, RequestContext req, ResponseContext res)? callback,
    bool listing = false,
    bool follow = false,
  }) => app.fallback(
    VirtualDirectory(
      app,
      local,
      source: root,
      publicPath: publicPath,
      callback: callback,
      allowDirectoryListing: listing,
      followLinksOutsideSource: follow,
    ).handleRequest,
  );

  CachingVirtualDirectory serveCached({
    Function(File file, RequestContext req, ResponseContext res)? callback,
  }) {
    var directory = CachingVirtualDirectory(
      app,
      local,
      source: root,
      maxAge: 60,
      callback: callback,
    );
    app.fallback(directory.handleRequest);
    return directory;
  }

  group('an index file that is a link out of the source', () {
    late MemoryFileSystem fs;
    setUp(() {
      fs = MemoryFileSystem();
      fs.file('/secret.txt').writeAsStringSync('SECRET');
      fs.directory('/root/dir').createSync(recursive: true);
      fs.file('/root/dir/index.htm').writeAsStringSync('second');
      fs.link('/root/dir/index.html').createSync('/secret.txt');
    });

    for (var (follow, body) in [(false, 'second'), (true, 'SECRET')]) {
      test(follow ? 'is served if it may be' : 'is passed over', () async {
        app.fallback(
          VirtualDirectory(
            app,
            fs,
            source: fs.directory('/root'),
            indexFileNames: ['index.html', 'index.htm'],
            followLinksOutsideSource: follow,
          ).handleRequest,
        );
        expect(await get('/dir/'), (200, body));
      });
    }
  });

  test('paths that no file can have are not found', () async {
    serve(listing: true);
    for (var path in [
      '/a.txt%00.html',
      '/%00',
      '/a.txt%00',
      '/%FF',
      '/x/%C3%28',
    ]) {
      expect((await send(path)).status, 404, reason: path);
    }
  });

  test('a name with a colon is served', () async {
    root.childFile('a:b.txt').writeAsStringSync('colon');
    root.childFile('http:x').writeAsStringSync('scheme');
    serve();
    expect(await get('/a:b.txt'), (200, 'colon'));
    expect(await get('/a%3Ab.txt'), (200, 'colon'));
    expect(await get('/http:x'), (200, 'scheme'));
  }, testOn: '!windows');

  for (var (publicPath, request) in [
    ('/my files', '/my%20files'),
    ('/my%20files/', '/my%20files'),
    ('/é', '/%C3%A9'),
    ('/c++', '/c++'),
    ('/a.b(c)', '/a.b(c)'),
    ('x/y', '/x/y'),
  ]) {
    test('the public path "$publicPath" is served', () async {
      root.childFile('index.html').writeAsStringSync('index');
      serve(publicPath: publicPath);
      expect(await get('$request/a.txt'), (200, '0123456789'));
      expect(await get(request), (200, 'index'));
      expect((await send('/a.txt')).status, 404);
      expect((await send('${request}z/a.txt')).status, 404);
    });
  }

  test('a dot of the public path is only a dot', () async {
    serve(publicPath: '/a.b');
    expect((await send('/axb/a.txt')).status, 404);
  });

  group('the links of a listing', () {
    for (var publicPath in ['/', '/my files']) {
      test('lead to its entries, of "$publicPath"', () async {
        var names = {
          'plain.txt', 'a b.txt', 'a#b.txt', 'a?b.txt', '50%.txt', //
          'é.txt', '"q"&.txt',
        };
        var directory = root.childDirectory('dir #1')..createSync();
        for (var name in names) {
          directory.childFile(name).writeAsStringSync(name);
        }
        serve(publicPath: publicPath, listing: true);

        List<Uri> linksOf(String html, Uri page) => [
          for (var match in RegExp('href="([^"]*)"').allMatches(html))
            if (match[1] != '..')
              page.resolve(match[1]!.replaceAll('&amp;', '&')),
        ];

        var start = publicPath == '/' ? '/' : '/my%20files/';
        var top = linksOf((await send(start)).body, Uri.parse(start));
        var folder = top.singleWhere((link) => link.path.endsWith('/'));
        expect(folder.toString(), '${start}dir%20%231/');

        var links = linksOf((await send('$folder')).body, folder);
        expect(links, hasLength(names.length));
        expect({
          for (var link in links)
            utf8.decode(latin1.encode((await send('$link')).body)),
        }, names);
      }, testOn: '!windows');
    }
  });

  group('a callback', () {
    for (var result in [null, true]) {
      test('that returns $result has the file sent', () async {
        serve(
          callback: (file, req, res) {
            res.headers['x-name'] = file.basename;
            return result;
          },
        );
        var response = await send('/a.txt');
        expect((response.status, response.body), (200, '0123456789'));
        expect(response.headers.value('x-name'), 'a.txt');
        response = await send('/a.txt', headers: {'range': 'bytes=1-2'});
        expect((response.status, response.body), (206, '12'));
      });
    }

    test('that returns something else has that sent, uncached', () async {
      serveCached(callback: (file, req, res) async => {'no': file.basename});
      var response = await send('/a.txt');
      expect(json.decode(response.body), {'no': 'a.txt'});
      for (var name in ['etag', 'cache-control', 'last-modified', 'expires']) {
        expect(response.headers.value(name), isNull, reason: name);
      }
    });

    test('that answers itself has that sent, uncached', () async {
      for (var buffered in [false, true]) {
        for (var (answer, status) in [
          ((ResponseContext res) => res.redirect('/login'), 302),
          (
            (ResponseContext res) => res
              ..statusCode = 403
              ..write('denied'),
            403,
          ),
          (
            (ResponseContext res) {
              res.statusCode = 401;
              return false;
            },
            401,
          ),
          ((ResponseContext res) => throw AngelHttpException.forbidden(), 403),
        ]) {
          app = Angel(logger: Logger.detached('serving'));
          serveCached(
            callback: (file, req, res) {
              if (buffered) res.useBuffer();
              res.headers['x-by'] = 'callback';
              return answer(res);
            },
          );
          var response = await send('/a.txt');
          expect(response.status, status);
          expect(response.headers.value('x-by'), 'callback');
          for (var name in [
            'accept-ranges',
            'etag',
            'cache-control',
            'last-modified',
            'expires',
          ]) {
            expect(
              response.headers.value(name),
              isNull,
              reason: '$name of a $status, buffered: $buffered',
            );
          }
        }
      }
    });

    test('has its caching headers kept, also by a 304', () async {
      app.fallback((req, res) {
        res.headers['cache-control'] = 'no-store';
        res.headers['expires'] = '0';
        return true;
      });
      serveCached(
        callback: (file, req, res) {
          // The same as it was, but set for this file.
          res.headers['cache-control'] = 'no-store';
          res.headers['etag'] = '"mine"';
          res.headers.remove('expires');
          return true;
        },
      );
      var modified = (await send('/a.txt')).headers.value('last-modified');
      expect(modified, isNotNull);
      for (var (headers, status) in [
        (const <String, String>{}, 200),
        ({'range': 'bytes=1-2'}, 206),
        ({'if-modified-since': modified!}, 304),
        ({'accept': 'image/png'}, 406),
        ({'range': 'bytes=50-'}, 416),
      ]) {
        var response = await send('/a.txt', headers: headers);
        expect(response.status, status);
        expect(response.headers.value('cache-control'), 'no-store');
        // An error has none of those set for the file.
        expect(
          response.headers.value('etag'),
          status < 400 ? '"mine"' : isNull,
        );
        expect(response.headers.value('expires'), status < 400 ? isNull : '0');
        expect(
          response.headers.value('last-modified'),
          status < 400 ? modified : isNull,
        );
      }
    });

    test('has an error not cached as it has the file', () async {
      const year = 'max-age=31536000';
      for (var caching in [false, true]) {
        for (var (before, set, kept) in [
          (null, 'public, $year', null),
          (null, 'Private, $year', 'private'),
          (null, 'no-store', 'no-store'),
          (null, 'no-cache, private="x-a", $year', 'no-cache, private'),
          ('no-store', 'public, $year', 'no-store'),
          ('no-store', null, 'no-store'),
        ]) {
          for (var (headers, isRefused, status) in [
            ({'accept': 'image/png'}, false, 406),
            ({'range': 'bytes=50-'}, false, 416),
            (const <String, String>{}, true, 403),
          ]) {
            app = Angel(logger: Logger.detached('serving'))
              ..fallback((req, res) {
                if (before != null) res.headers['cache-control'] = before;
                return true;
              });
            Object? callback(
              File file,
              RequestContext req,
              ResponseContext res,
            ) {
              if (set == null) {
                res.headers.remove('cache-control');
              } else {
                res.headers['cache-control'] = set;
              }
              res.headers['etag'] = '"mine"';
              res.headers['expires'] = 'Fri, 31 Dec 2100 00:00:00 GMT';
              if (isRefused) throw AngelHttpException.forbidden();
              return true;
            }

            caching
                ? serveCached(callback: callback)
                : serve(callback: callback);
            var response = await send('/a.txt', headers: headers);
            var reason = '$status after $before and $set, caching: $caching';
            expect(response.status, status, reason: reason);
            expect(
              response.headers.value('cache-control'),
              kept,
              reason: reason,
            );
            for (var name in ['etag', 'expires', 'last-modified']) {
              expect(response.headers.value(name), isNull, reason: reason);
            }
          }
        }
      }
    });

    test('does not keep the headers set before it', () async {
      app.fallback((req, res) {
        res.headers['cache-control'] = 'no-store';
        return true;
      });
      serveCached(callback: (file, req, res) => true);
      var response = await send('/a.txt');
      expect(response.headers.value('cache-control'), 'public, max-age=60');
      expect(response.headers.value('accept-ranges'), 'bytes');
    });

    test('can set the caching headers', () async {
      serveCached(
        callback: (file, req, res) {
          res.headers['cache-control'] = 'private';
          return null;
        },
      );
      var response = await send('/a.txt');
      expect(response.headers.value('cache-control'), 'private');
      expect(response.headers.value('etag'), isNotNull);
    });

    test('that writes the response, or fails, is all that is sent', () async {
      for (var (answer, status, body) in [
        ((ResponseContext res) => res.write('mine'), 200, 'mine'),
        ((ResponseContext res) => res.redirect('/x'), 302, null),
        ((ResponseContext res) => false, 200, ''),
        (
          (ResponseContext res) => throw AngelHttpException.forbidden(),
          403,
          null,
        ),
      ]) {
        app = Angel(logger: Logger.detached('serving'));
        serve(callback: (file, req, res) => answer(res));
        var response = await send('/a.txt');
        expect(response.status, status);
        if (body != null) expect(response.body, body);
        expect(response.body, isNot(contains('0123456789')));
      }
    });
  });

  group('caching', () {
    test('an error is not cached as the file is', () async {
      app.fallback((req, res) {
        res.headers['cache-control'] = 'no-store';
        res.headers['vary'] = 'Origin';
        return true;
      });
      serveCached();
      for (var (headers, status) in [
        ({'accept': 'image/png'}, 406),
        ({'range': 'bytes=50-'}, 416),
      ]) {
        var response = await send('/a.txt', headers: headers);
        expect(response.status, status);
        expect(response.headers.value('cache-control'), 'no-store');
        for (var name in ['etag', 'last-modified', 'expires']) {
          expect(response.headers.value(name), isNull, reason: name);
        }
        if (status == 406) {
          expect(response.headers.value('vary'), 'Origin, Accept');
        } else {
          expect(response.headers.value('content-range'), 'bytes */10');
        }
      }
      var file = await send('/a.txt');
      expect(file.headers.value('cache-control'), 'public, max-age=60');
    });

    test(
      'an encoded file has a weak ETag, of which no range is sent',
      () async {
        app.encoders['gzip'] = io.gzip.encoder;
        serveCached();
        const gzip = {'accept-encoding': 'gzip'};
        var plain = (await send('/a.txt')).headers.value('etag')!;
        expect(plain, startsWith('"'));

        var encoded = await send('/a.txt', headers: gzip);
        expect(encoded.headers.value('content-encoding'), 'gzip');
        expect(encoded.headers.value('etag'), 'W/$plain');

        for (var (etag, status, sent) in [
          ('W/$plain', 200, 'W/$plain'),
          (plain, 206, plain),
        ]) {
          var rest = await send(
            '/a.txt',
            headers: {...gzip, 'range': 'bytes=5-', 'if-range': etag},
          );
          expect(rest.status, status);
          expect(rest.headers.value('etag'), sent);
        }

        for (var (headers, sent) in [
          (gzip, 'W/$plain'),
          (const <String, String>{}, plain),
        ]) {
          var response = await send(
            '/a.txt',
            headers: {...headers, 'if-none-match': 'W/$plain'},
          );
          expect(response.status, 304);
          expect(response.headers.value('etag'), sent);
        }
      },
    );
  });

  test('a source that is a link is served as it is pointed', () async {
    for (var name in ['r1', 'r2']) {
      tmp.childDirectory(name).createSync();
      tmp.childFile('$name/a.txt').writeAsStringSync(name);
    }
    var current = tmp.childLink('current')
      ..createSync(tmp.childDirectory('r1').path);
    app.fallback(
      VirtualDirectory(
        app,
        local,
        source: local.directory(current.path),
      ).handleRequest,
    );
    expect(await get('/a.txt'), (200, 'r1'));
    current.updateSync(tmp.childDirectory('r2').path);
    expect(await get('/a.txt'), (200, 'r2'));
  }, testOn: '!windows');

  test('a path of several slashes at its start is not found', () async {
    serve();
    for (var path in ['//x/a.txt', '//a.txt']) {
      expect((await send(path)).status, 404, reason: path);
    }
  });

  group('a 304', () {
    test('has the type of the file', () async {
      root.childFile('a.css').writeAsStringSync('a {}');
      serveCached();
      var etag = (await send('/a.css')).headers.value('etag')!;
      var response = await send('/a.css', headers: {'if-none-match': etag});
      expect(response.status, 304);
      expect(response.headers.value('content-type'), startsWith('text/css'));
    });

    test('has the headers of the callback', () async {
      serveCached(
        callback: (file, req, res) {
          res.headers['cache-control'] = 'no-store';
          return true;
        },
      );
      var response = await send('/a.txt', headers: {'if-none-match': '*'});
      expect(response.status, 304);
      expect(response.headers.value('cache-control'), 'no-store');
    });

    test('is not sent if the callback refuses the request', () async {
      serveCached(
        callback: (file, req, res) => throw AngelHttpException.forbidden(),
      );
      var response = await send('/a.txt', headers: {'if-none-match': '*'});
      expect(response.status, 403);
      expect(response.headers.value('etag'), isNull);
    });
  });

  for (var type in ['text/html; charset=utf-8', 'text/plain']) {
    test('a callback can set the type $type', () async {
      root.childFile('a.html').writeAsStringSync('<p>');
      serveCached(
        callback: (file, req, res) {
          res.headers['content-type'] = type;
          return null;
        },
      );
      for (var (headers, status, body) in [
        (const <String, String>{}, 200, '<p>'),
        ({'range': 'bytes=1-1'}, 206, 'p'),
      ]) {
        var response = await send('/a.html', headers: headers);
        expect((response.status, response.body), (status, body));
        expect(response.headers.value('content-type'), type);
        expect(response.headers.value('content-length'), '${body.length}');
      }
    });
  }

  test('no range is sent of a file with another status', () async {
    const range = {'range': 'bytes=0-3'};
    serveCached(
      callback: (file, req, res) {
        res.statusCode = 404;
        return true;
      },
    );
    var response = await send('/a.txt', headers: range);
    expect((response.status, response.body), (404, '0123456789'));
    expect(response.headers.value('content-range'), isNull);

    // As an error page.
    app = Angel(logger: Logger.detached('serving'));
    app
      ..fallback((req, res) {
        res.statusCode = 404;
        return true;
      })
      ..fallback(VirtualDirectory(app, local, source: root).pushState('a.txt'));
    response = await send('/nope', headers: range);
    expect((response.status, response.body), (404, '0123456789'));
  });

  test('a fault that may pass is a 500, not a 403', () async {
    root.childDirectory('dir').createSync();
    app.fallback(
      _Failing(
        app,
        local,
        source: root,
        allowDirectoryListing: true,
      ).handleRequest,
    );
    for (var path in ['/a.txt', '/dir/']) {
      expect((await send(path)).status, 500, reason: path);
    }
  });

  group(
    'what the server may not read is a 403',
    () {
      for (var buffer in [false, true]) {
        test(buffer ? 'with useBuffer' : 'without useBuffer', () async {
          root.childDirectory('dir').createSync();
          for (var name in ['a.txt', 'dir']) {
            io.Process.runSync('chmod', ['000', root.childFile(name).path]);
          }
          addTearDown(
            () => io.Process.runSync('chmod', [
              '700',
              root.childDirectory('dir').path,
            ]),
          );
          app.fallback(
            CachingVirtualDirectory(
              app,
              local,
              source: root,
              useBuffer: buffer,
              allowDirectoryListing: true,
            ).handleRequest,
          );
          for (var (path, headers) in [
            ('/a.txt', const <String, String>{}),
            ('/a.txt', {'range': 'bytes=0-1'}),
            ('/dir/', const <String, String>{}),
          ]) {
            var response = await send(path, headers: headers);
            expect(response.status, 403, reason: '$path $headers');
            for (var name in ['content-range', 'etag', 'cache-control']) {
              expect(response.headers.value(name), isNull, reason: name);
            }
          }
        });
      }
    },
    testOn: '!windows',
    skip: _isRoot ? 'root can read any file' : false,
  );

  test('pushState answers GET and HEAD only', () async {
    root.childFile('index.html').writeAsStringSync('index');
    var directory = VirtualDirectory(app, local, source: root);
    app.fallback(directory.pushState('index.html'));
    for (var (method, status) in [
      ('GET', 200),
      ('HEAD', 200),
      ('POST', 404),
      ('DELETE', 404),
    ]) {
      expect((await send('/page', method: method)).status, status);
    }
  });

  test('an encoded backslash is not a separator', () async {
    tmp.childFile('secret.txt').writeAsStringSync('SECRET');
    root.childDirectory('private').createSync();
    root.childFile('private/x.txt').writeAsStringSync('PRIVATE');
    root.childFile(r'a\b.txt').writeAsStringSync('name');
    for (var follow in [false, true]) {
      app = Angel(logger: Logger.detached('serving'));
      serve(follow: follow, listing: true);
      for (var path in [
        '/..%5Csecret.txt',
        '/private/..%5C..%5Csecret.txt',
        '/private%5Cx.txt',
        '/private%5C',
        '/%5C',
      ]) {
        expect((await send(path)).status, 404, reason: '$path $follow');
      }
      expect(await get('/private/x.txt'), (200, 'PRIVATE'));
      // One of a name.
      expect(await get('/a%5Cb.txt'), (200, 'name'));
    }
  }, testOn: '!windows');

  test('nor is one of a Windows file system', () async {
    var fs = MemoryFileSystem(style: FileSystemStyle.windows);
    fs.directory(r'C:\root\private').createSync(recursive: true);
    fs.file(r'C:\root\private\x.txt').writeAsStringSync('PRIVATE');
    fs.file(r'C:\secret.txt').writeAsStringSync('SECRET');
    app.fallback(
      VirtualDirectory(
        app,
        fs,
        source: fs.directory(r'C:\root'),
        followLinksOutsideSource: true,
      ).handleRequest,
    );
    for (var path in ['/..%5Csecret.txt', '/private%5Cx.txt']) {
      expect((await send(path)).status, 404, reason: path);
    }
  });

  test('pushState by the Accept header has a Vary', () async {
    root.childFile('index.html').writeAsStringSync('page');
    var directory = CachingVirtualDirectory(app, local, source: root);
    app
      ..fallback(directory.pushState('index.html', accepts: ['text/html']))
      ..fallback((req, res) => 'api');
    for (var (accept, body) in [
      ('text/html', 'page'),
      ('application/json', '"api"'),
    ]) {
      var response = await send('/items/1', headers: {'accept': accept});
      expect(response.body, body);
      expect(response.headers.value('vary'), 'Accept');
    }

    app = Angel(logger: Logger.detached('serving'))
      ..fallback(
        CachingVirtualDirectory(
          app,
          local,
          source: root,
        ).pushState('index.html'),
      );
    var response = await send('/items/1');
    expect(response.body, 'page');
    expect(response.headers.value('vary'), isNull);
  });
}

final bool _isRoot =
    !io.Platform.isWindows &&
    '${io.Process.runSync('id', ['-u']).stdout}'.trim() == '0';

/// Serves files and directories that fail to open, as with too many open.
class _Failing extends VirtualDirectory {
  _Failing(
    super.app,
    super.fileSystem, {
    super.source,
    super.allowDirectoryListing,
  });

  @override
  Future<bool> serveFile(
    File file,
    FileStat stat,
    RequestContext req,
    ResponseContext res,
  ) => super.serveFile(_BusyFile(file), stat, req, res);

  @override
  Future<bool> serveDirectory(
    Directory directory,
    String relative,
    FileStat stat,
    RequestContext req,
    ResponseContext res,
  ) =>
      super.serveDirectory(_BusyDirectory(directory), relative, stat, req, res);
}

const _tooManyOpen = io.FileSystemException(
  'Cannot open',
  '',
  io.OSError('Too many open files', 24),
);

class _BusyFile implements File {
  final File _file;
  _BusyFile(this._file);

  @override
  String get path => _file.path;

  @override
  Future<bool> exists() => _file.exists();

  @override
  Future<io.RandomAccessFile> open({io.FileMode mode = io.FileMode.read}) =>
      Future.error(_tooManyOpen);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BusyDirectory implements Directory {
  final Directory _directory;
  _BusyDirectory(this._directory);

  @override
  String get path => _directory.path;

  @override
  Directory get absolute => _directory.absolute;

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) => Stream.error(_tooManyOpen);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
