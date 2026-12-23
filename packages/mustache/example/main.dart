import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mustache/angel3_mustache.dart';
import 'package:file/local.dart';

void main() async {
  var app = Angel();

  // Render the views beside this file, whatever directory it is run from.
  var views = const LocalFileSystem().directory(
    Platform.script.resolve('views'),
  );
  await app.configure(mustache(views));

  // Render `hello.mustache`, which includes `partials/footer.mustache`.
  app.get('/', (req, res) => res.render('hello', {'name': 'world'}));

  var http = AngelHttp(app);
  await http.startServer('127.0.0.1', 3000);
  print('Listening at ${http.uri}');
}
