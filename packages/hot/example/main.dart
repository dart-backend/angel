import 'dart:io';

import 'package:angel3_hot/angel3_hot.dart';

import 'server.dart';

/// Run it with the VM service, to hot reload:
///
/// ```sh
/// dart --enable-vm-service example/main.dart
/// ```
void main() async {
  var hot = HotReloader(createServer, [
    // The files beside this one. A path of a `String` or a `Directory` that is
    // relative is of the current directory.
    Directory.fromUri(Platform.script.resolve('src')),
    Platform.script.resolve('server.dart'),
    Uri.parse('package:angel3_hot/angel3_hot.dart'),
  ]);
  await hot.startServer('127.0.0.1', 3000);
}
