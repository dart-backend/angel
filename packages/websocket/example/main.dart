import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_websocket/server.dart';
import 'package:file/local.dart';
import 'package:logging/logging.dart';

void main() async {
  var app = Angel();
  var http = AngelHttp(app);
  var ws = AngelWebSocket(app, sendErrors: !app.environment.isProduction);
  var fs = const LocalFileSystem();
  app.logger = Logger('angel3_websocket');

  // This is a plug-in. It hooks all your services,
  // to automatically broadcast events.
  await app.configure(ws.configureServer);

  var indexHtml = fs.file(Platform.script.resolve('index.html'));
  app.get('/', (req, res) => res.streamFile(indexHtml));

  // Listen for requests at `/ws`.
  app.get('/ws', ws.handleRequest);

  app.fallback((req, res) => throw AngelHttpException.notFound());

  ws.onConnection.listen((socket) {
    var h = socket.request.headers;
    print('WebSocket onConnection  $h');

    // Answer each `ping` action with a `pong` event.
    socket.on['ping'].listen((data) {
      socket.send('pong', data);
    });
  });

  await http.startServer('127.0.0.1', 3000);
  print('Listening at ${http.uri}');
}
