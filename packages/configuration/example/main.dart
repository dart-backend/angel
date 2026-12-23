import 'dart:io';

import 'package:angel3_configuration/angel3_configuration.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:file/local.dart';

/// Reads `config/default.yaml`, then the file of the environment, here
/// `config/development.yaml`, whose values override the default ones:
///
/// ```sh
/// dart example/main.dart
/// APP__PORT=8080 dart example/main.dart
/// ```
Future<void> main() async {
  var app = Angel();

  await app.configure(
    configuration(
      const LocalFileSystem(),
      // The directory beside this file; `./config` by default.
      directoryPath: Platform.script.resolve('config').toFilePath(),
      // Environment variables such as `APP__PORT` override both files.
      envPrefix: 'APP',
    ),
  );

  print('Host: ${app.configuration['host']}');
  print('Port: ${app.configuration['port']}');
}
