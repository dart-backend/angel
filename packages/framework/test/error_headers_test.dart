import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

/// The headers of a body that its handler set, before it failed.
void main() {
  for (var isBuffered in [false, true]) {
    test('are not those of the error page'
        '${isBuffered ? ', with a buffer' : ''}', () async {
      var app = Angel(logger: Logger.detached('error_headers'));
      app.get('/', (req, res) {
        if (isBuffered) res.useBuffer();
        res.headers['Content-Length'] = '5000';
        res.headers['Content-Encoding'] = 'gzip';
        res.headers['x-other'] = 'kept';
        throw AngelHttpException.notFound();
      });
      var driver = AngelHttp(app);
      await driver.startServer('127.0.0.1', 0);
      addTearDown(driver.close);
      var client = HttpClient()..autoUncompress = false;
      addTearDown(() => client.close(force: true));
      var rs = await (await client.getUrl(driver.uri)).close();
      var body = await utf8.decodeStream(rs);
      expect(rs.statusCode, 404);
      expect(rs.headers.value('content-encoding'), isNull);
      expect(rs.headers.value('x-other'), 'kept');
      expect(rs.contentLength, anyOf(-1, utf8.encode(body).length));
      expect(body, contains('404 Not Found'));
    });
  }
}
