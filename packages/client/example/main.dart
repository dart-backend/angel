import 'dart:async';

import 'package:angel3_client/io.dart';
import 'package:angel3_framework/angel3_framework.dart' as server;
import 'package:angel3_framework/http.dart' as server;

/// Starts a server with a `users` service, and calls it with the client.
void main() async {
  var backend = server.Angel()..use('/api/users', server.MapService());
  var http = server.AngelHttp(backend);
  await http.startServer('127.0.0.1', 0);

  var app = Rest(http.uri.toString());
  await doSomething(app);

  await app.close();
  await http.close();
}

/// Takes any client: [Rest] of `io.dart`, `browser.dart` or `flutter.dart`.
Future<void> doSomething(Angel app) async {
  var userService = app
      .service<String, Map<String, dynamic>>('api/users')
      .map(User.fromMap, User.toMap);

  await userService.create(User(name: 'Alice'));

  var users = await userService.index() ?? [];
  print('Name: ${users.first.name}');
}

class User {
  final String? name;

  User({this.name});

  static User fromMap(Map data) => User(name: data['name'] as String?);

  static Map<String, String?> toMap(User user) => {'name': user.name};
}
