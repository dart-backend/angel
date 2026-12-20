import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http2.dart';
import 'package:logging/logging.dart';

import 'common.dart';

void main() async {
  var app = Angel()
    ..encoders.addAll({'gzip': gzip.encoder, 'deflate': zlib.encoder});
  app.logger = Logger('angel')..onRecord.listen(dumpError);

  app.get('/', (req, res) => 'Hello HTTP/2!!!');

  app.fallback(
    (req, res) => throw AngelHttpException.notFound(
      message: 'No file exists at ${req.uri}',
    ),
  );

  var ctx = SecurityContext()
    ..useCertificateChain(Platform.script.resolve('dev.pem').toFilePath())
    ..usePrivateKey(
      Platform.script.resolve('dev.key').toFilePath(),
      password: 'dartdart',
    );

  try {
    ctx.setAlpnProtocols(['h2'], true);
  } catch (e, st) {
    app.logger.severe(
      'Cannot set ALPN protocol on server to `h2`. The server will only serve HTTP/1.x.',
      e,
      st,
    );
  }

  // Clients that do not support HTTP/2 are served over HTTP/1.x.
  var http2 = AngelHttp2(app, ctx, allowHttp1: true);

  await http2.startServer('127.0.0.1', 3000);
  print('Listening at ${http2.uri}');
}
