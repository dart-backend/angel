import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mongo/angel3_mongo.dart';
import 'package:mongo_dart/mongo_dart.dart';

/// Needs a MongoDB server, at `MONGO_HOST` (default `localhost`).
void main() async {
  // MongoService needs no reflection, so the app does not need a reflector
  // (e.g. MirrorsReflector) and can be compiled with `dart compile exe`.
  var app = Angel();
  var host = Platform.environment['MONGO_HOST'] ?? 'localhost';
  var db = Db('mongodb://$host:27017/testDB');
  await db.open();
  app.shutdownHooks.add((_) => db.close());
  await db.authenticate("root", "Qwerty", authDb: "admin");

  var service = app.use('/api/users', MongoService(db.collection('users')));

  service.afterCreated.listen((event) {
    print('New user: ${event.result}');
  });

  var http = AngelHttp(app);
  await http.startServer('127.0.0.1', 3000);
  print('Listening at ${http.uri}');
}
