import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_seo/angel3_seo.dart';
import 'package:angel3_static/angel3_static.dart';
import 'package:file/local.dart';
import 'package:http_parser/http_parser.dart';

void main() async {
  var app = Angel();
  var fs = const LocalFileSystem();
  var http = AngelHttp(app);

  // The files beside this one, whatever directory it is run from.
  var web = fs.directory(Platform.script.resolve('web'));

  // You can wrap a [VirtualDirectory]
  var vDir = inlineAssetsFromVirtualDirectory(
    VirtualDirectory(app, fs, source: web),
  );

  app.fallback(vDir.handleRequest);

  // OR, just add a finalizer. Note that [VirtualDirectory] *streams* its response,
  // so a response finalizer does not touch its contents.
  //
  // You likely won't need to use both; it just depends on your use case.
  app.responseFinalizers.add(inlineAssets(web));

  app.get('/using_response_buffer', (req, res) async {
    // Keep the response in `res.buffer`, for the finalizer to change.
    res.useBuffer();

    var indexHtml = web.childFile('index.html');
    var contents = await indexHtml.readAsString();
    res
      ..contentType = MediaType('text', 'html', {'charset': 'utf-8'})
      ..buffer!.add(utf8.encode(contents));
  });

  app.fallback((req, res) => throw AngelHttpException.notFound());

  var server = await http.startServer('127.0.0.1', 3000);
  print('Listening at http://${server.address.address}:${server.port}');
}
