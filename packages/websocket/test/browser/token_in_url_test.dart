@TestOn('browser')
library;

import 'dart:async';

import 'package:angel3_websocket/browser.dart';
import 'package:test/test.dart';

/// `tokenInUrl` of the browser client, for a server that checks the JWT as
/// the socket is upgraded (see `token_server.dart`).
void main() {
  late int port;
  late String jwt;

  setUpAll(() async {
    var server = spawnHybridUri('token_server.dart');
    var started = await server.stream.first as Map;
    port = started['port'] as int;
    jwt = started['jwt'] as String;
  });

  WebSockets client({required bool tokenInUrl}) =>
      WebSockets('http://127.0.0.1:$port/ws', tokenInUrl: tokenInUrl)
        ..authToken = jwt;

  test(
    'sends the token in the URL, and not in an authenticate action',
    () async {
      var ws = client(tokenInUrl: true);
      addTearDown(ws.close);
      var errors = [];
      ws.onError.listen(errors.add);
      var user = ws.on['user'].first;
      await ws.connect(timeout: const Duration(seconds: 5));
      expect((await user.timeout(const Duration(seconds: 5))).data, {
        'name': 'foo',
      });
      // Signed in by the server's handler, it would refuse another sign-in.
      await Future.delayed(const Duration(milliseconds: 300));
      expect(errors, isEmpty);
    },
  );

  test('without it, a server that checks the upgrade refuses it', () async {
    var ws = client(tokenInUrl: false);
    addTearDown(ws.close);
    await expectLater(
      ws.connect(timeout: const Duration(seconds: 5)),
      throwsA(anything),
    );
  });
}
