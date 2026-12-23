import 'dart:async';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_shelf/angel3_shelf.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:test/test.dart';

/// A handler that detaches its response, then fails.
void main() {
  late Angel app;
  late List<String> hooks;

  setUp(() {
    app = Angel();
    hooks = [];
  });

  Future<void> detach(RequestContext req, ResponseContext res) async {
    req.shutdownHooks.add(() => hooks.add('closed'));
    await res.detach();
  }

  final request = shelf.Request('GET', Uri.parse('http://localhost/'));

  Future<String> read(shelf.Response response) =>
      response.readAsString().timeout(const Duration(seconds: 5));

  Future<void> expect500(shelf.Response response) async {
    expect(response.statusCode, 500);
    expect(await read(response), '500 Internal Server Error');
    expect(response.headers['content-type'], startsWith('text/plain'));
    expect(response.headers['cache-control'], 'no-store');
    expect(response.headers, isNot(contains('x-foo')));
    expect(hooks, ['closed']);
  }

  test('is answered with a 500', () async {
    app.get('/', (req, res) async {
      res.headers['x-foo'] = 'bar';
      await detach(req, res);
      throw StateError('failed');
    });
    await expect500(await AngelShelf(app).handler(request));
  });

  test('is answered with a 500, as a middleware', () async {
    app.get('/', (req, res) async {
      await detach(req, res);
      throw StateError('failed');
    });
    var handler = AngelShelf(app)
        .middleware((_) => shelf.Response.ok('inner handler'));
    await expect500(await handler(request));
  });

  test('is answered with a 500, without what it wrote', () async {
    late ResponseContext response;
    app.get('/', (req, res) async {
      response = res;
      await detach(req, res);
      res.write('partial');
      throw StateError('failed');
    });
    var answer = await AngelShelf(app).handler(request);
    // What it left running may still write, and close the response.
    response.write('late');
    await response.addStream(Stream.value([1]));
    await response.close();
    await expect500(answer);
  });

  test('cancels the stream it was adding', () async {
    var canceled = Completer<void>();
    var source = StreamController<List<int>>(onCancel: canceled.complete);
    app.get('/', (req, res) async {
      await detach(req, res);
      unawaited(res.addStream(source.stream));
      throw StateError('failed');
    });
    await expect500(await AngelShelf(app).handler(request));
    await canceled.future.timeout(const Duration(seconds: 5));
  });

  test('keeps a response it had closed', () async {
    app.get('/', (req, res) async {
      await detach(req, res);
      res.write('complete');
      await res.close();
      throw StateError('failed');
    });
    var response = await AngelShelf(app).handler(request);
    expect(response.statusCode, 200);
    expect(await read(response), 'complete');
    expect(hooks, ['closed']);
  });
}
