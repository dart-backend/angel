import 'package:angel3_file_service/angel3_file_service.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:file/local.dart';

void main() async {
  var app = Angel();

  // Just like a normal service, but its data is kept in `todos_db.json`, in
  // the current directory.
  app.use(
    '/api/todos',
    JsonFileService(const LocalFileSystem().file('todos_db.json')),
  );

  var http = AngelHttp(app);
  await http.startServer('127.0.0.1', 3000);
  print('Todos API: ${http.uri}/api/todos');
}
