import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_websocket/server.dart';
import 'package:stream_channel/stream_channel.dart';

/// A server whose route of WebSockets needs a JWT as the socket is upgraded,
/// of the query, which `requireAuthentication` reads before `handleRequest`.
/// It sends each socket a `user` event of its user, and gives the browser
/// test its port and a JWT.
Future<void> hybridMain(StreamChannel channel) async {
  var auth = AngelAuth<Map<String, String>?>(
    jwtKey: 'key',
    serializer: (user) async => user!['name']!,
    deserializer: (id) async => {'name': id},
    enforceIp: false,
    allowTokenInQuery: true,
  );
  var app = Angel();
  await app.configure(auth.configureServer);
  var ws = AngelWebSocket(app);
  await app.configure(ws.configureServer);
  ws.onConnection.listen(
    (socket) => socket.send(
      'user',
      socket.request.container!.make<Map<String, String>?>(),
    ),
  );
  app.get(
    '/ws',
    chain([requireAuthentication<Map<String, String>?>(), ws.handleRequest]),
  );
  var http = AngelHttp(app);
  await http.startServer('127.0.0.1', 0);
  channel.sink.add({
    'port': http.uri.port,
    'jwt': AuthToken(userId: 'foo').serialize(auth.hmac),
  });
  channel.stream.listen((_) {}, onDone: http.close);
}
