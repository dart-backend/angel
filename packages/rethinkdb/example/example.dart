import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_rethinkdb/angel3_rethinkdb.dart';
import 'package:belatuk_rethinkdb/belatuk_rethinkdb.dart';
import 'package:logging/logging.dart';

/// Needs a RethinkDB server, at `RETHINKDB_HOST` (default `localhost`), with a
/// `todos` table in the `testDB` database: `dart test/bootstrap.dart` makes it.
void main() async {
  RethinkDb r = RethinkDb();
  var conn = await r.connect(
    db: 'testDB',
    host: Platform.environment['RETHINKDB_HOST'] ?? 'localhost',
    port: 28015,
    user: "admin",
    password: "",
  );

  Angel app = Angel();
  app.logger = Logger.detached('angel')..onRecord.listen(print);
  app.use('/todos', RethinkService(conn, r.table('todos')));
  app.shutdownHooks.add((_) => conn.close());

  var http = AngelHttp(app);
  await http.startServer('127.0.0.1', 3000);
  print('Todos API: ${http.uri}/todos');
}
