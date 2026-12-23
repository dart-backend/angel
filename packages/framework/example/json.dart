import 'dart:io';
import 'dart:isolate';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';

void main() async {
  // An instance for each processor: one in this isolate, and the others in an
  // isolate each.
  for (var i = 1; i < Platform.numberOfProcessors; i++) {
    await Isolate.spawn(serverMain, null);
    print('Spawned isolate #${i + 1}...');
  }

  serverMain(null);
}

void serverMain(_) async {
  var app = Angel();
  var http = AngelHttp.custom(
    app,
    startShared,
    useZone: false,
  ); // Run a cluster

  app.get('/', (req, res) {
    return res.serialize({
      'foo': 'bar',
      'one': [2, 'three'],
      'bar': {'baz': 'quux'},
    });
  });

  app.errorHandler = (e, req, res) {
    print(e.message);
    print(e.stackTrace);
  };

  var server = await http.startServer('127.0.0.1', 3000);
  print('Listening at http://${server.address.address}:${server.port}');
}
