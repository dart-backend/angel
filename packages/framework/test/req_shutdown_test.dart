import 'dart:async';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:http/io_client.dart' as http;
import 'package:logging/logging.dart';
import 'package:test/test.dart';

import 'pretty_log.dart';

void main() {
  late http.IOClient client;
  late AngelHttp driver;
  late Logger logger;
  late StringBuffer buf;

  setUp(() async {
    buf = StringBuffer();
    client = http.IOClient();
    hierarchicalLoggingEnabled = true;

    logger = Logger.detached('req_shutdown')
      ..level = Level.ALL
      ..onRecord.listen(prettyLog);

    var app = Angel(logger: logger);

    app.fallback((req, res) {
      req.shutdownHooks.add(() => buf.write('Hello, '));
      req.shutdownHooks.add(() => buf.write('world!'));
    });

    driver = AngelHttp(app);
    await driver.startServer();
  });

  tearDown(() {
    logger.clearListeners();
    client.close();
    scheduleMicrotask(driver.close);
  });

  test('does not continue processing after streaming', () async {
    await client.get(driver.uri);
    await Future.delayed(Duration(milliseconds: 100));
    expect(buf.toString(), 'Hello, world!');
  });

  test('a hook that fails does not keep the others from running', () async {
    var ran = <int>[];
    var req = await driver.createRequestContext(
      MockHttpRequest('GET', Uri(path: '/')),
      MockHttpRequest('GET', Uri(path: '/')).response,
    );
    req.shutdownHooks
      ..add(() => throw StateError('first'))
      ..add(() => ran.add(1))
      ..add(() async => throw ArgumentError('second'))
      ..add(() {
        ran.add(2);
        req.shutdownHooks.add(() => ran.add(3));
      });
    await expectLater(req.close(), throwsStateError);
    expect(ran, [1, 2, 3]);
    await req.close();
    expect(ran, [1, 2, 3]);
  });
}
