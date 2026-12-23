import 'dart:async';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_proxy/angel3_proxy.dart';
import 'package:logging/logging.dart';

/// Forwards requests to another server, here one that it starts on port 3001:
///
/// ```sh
/// curl http://127.0.0.1:3000/hello      # this app
/// curl http://127.0.0.1:3000/api/hello  # the other server's /hello
/// ```
///
/// WebSockets are forwarded too: connect to `ws://127.0.0.1:3000/api/echo`.
void main() async {
  await startUpstream();

  var app = Angel(logger: Logger('proxy')..onRecord.listen(print));

  app.get('/hello', (req, res) => 'Hello from the app!');

  // `/api/hello` is `/hello` of the other server.
  //
  // By default, the next handlers run if the server cannot be reached, or
  // answers with a 404. Without `recoverFromDead`, the first is a 502, or a
  // 504 after `timeout`.
  var proxy = Proxy(
    'http://127.0.0.1:3001',
    publicPath: '/api',
    recoverFromDead: false,
    timeout: const Duration(seconds: 5),
  );
  app.all('/api/*', proxy.handleRequest);
  app.shutdownHooks.add((_) => proxy.close());

  app.fallback((req, res) => throw AngelHttpException.notFound());

  var http = AngelHttp(app);
  await http.startServer('127.0.0.1', 3000);
  print('Listening at ${http.uri}');
}

/// The other server, of any kind: it answers `/hello`, and echoes what the
/// WebSockets of `/echo` send.
Future<void> startUpstream() async {
  var server = await HttpServer.bind('127.0.0.1', 3001);

  server.listen((request) async {
    switch (request.uri.path) {
      case '/hello':
        request.response.write('Hello from the other server!');
      case '/echo' when WebSocketTransformer.isUpgradeRequest(request):
        var socket = await WebSocketTransformer.upgrade(request);
        socket.listen(socket.add);
        return;
      default:
        request.response.statusCode = HttpStatus.notFound;
    }
    await request.response.close();
  });
}
