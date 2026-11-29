# Angel3 Configuration Loader

![Pub Version (including pre-releases)](https://img.shields.io/pub/v/angel3_configuration?include_prereleases)
[![Null Safety](https://img.shields.io/badge/null-safety-brightgreen)](https://dart.dev/null-safety)
[![Discord](https://img.shields.io/discord/1060322353214660698)](https://discord.gg/3X6bxTUdCM)
[![License](https://img.shields.io/github/license/dart-backend/angel)](https://github.com/dart-backend/angel/tree/master/packages/configuration/LICENSE)

Automatic YAML configuration loader for [Angel3 framework](https://pub.dev/packages/angel3)

## About

Any web app needs different configuration for development and production. This plugin will search for a `config/default.yaml` file. If it is found, configuration from it is loaded into `app.configuration`. Then, it will look for a `config/$ANGEL_ENV` file. (i.e. config/development.yaml). If this found, all of its configuration be loaded, and will override anything loaded from the `default.yaml` file. This allows for your app to work under different conditions without you re-coding anything. :)

## Installation

In `pubspec.yaml`:

```yaml
dependencies:
    angel3_configuration: ^10.1.0
```

## Usage

Example Configuration

```yaml
# Define normal YAML objects
some_key: foo
this_is_a_map:
  a_string: "string"
  another_string: "string"
  
```

You can also load configuration from the environment:

```yaml
# Loaded from the environment
system_path: $PATH
```

If a `.env` file is present in your configuration directory (i.e. `config/.env`), then it will be loaded before applying YAML configuration.

### Overriding values with environment variables

With `envPrefix`, environment variables override the values of the YAML files, so that a deployment can change them without editing the files. A variable is named after the prefix and the keys, with two underscores between them, as keys often have one:

```yaml
# config/default.yaml
auth:
  enabled: false
  api_keys: []
port: 3000
```

```bash
APP__AUTH__ENABLED=true APP__AUTH__API_KEYS='[key1, key2]' APP__PORT=8080 dart bin/prod.dart
```

```dart
var config = await loadStandaloneConfiguration(
  const LocalFileSystem(),
  envPrefix: 'APP',
);
// config['auth']['enabled'] == true, config['port'] == 8080
```

* **Keys** are matched ignoring case. A key that the files do not have is added, in lowercase.
* **Types**: a value is converted to the type of the one it overrides: a boolean (`true` or `false`), an integer, a number, or a list or map in YAML (`[a, b]`, `{a: 1}`). A string stays a string, so a password of digits is not made a number. A value that cannot be converted is a configuration error, as an undefined `$VARIABLE` is, and the value of the files is kept. A value that the files do not have is read as YAML.
* **Maps** given as a whole replace the map of the files; to change one key of it, name that key.
* **Empty values** are ignored, as a container may pass on a variable that is not set.
* **Precedence**: the process's environment, then `.env`, then `config/$ANGEL_ENV.yaml`, then `config/default.yaml`.
* **Without `envPrefix`**, no variable overrides anything.

`configuration()` takes `envPrefix` too. Both take `environment`, the variables to use instead of the process's, as in tests.

You can also include values from one file into another:

```yaml
_include:
  - "./include-prod.yaml"
  - "./include-misc.yaml"
_include: "just-one-file.yaml"
```

**Server-side**

Call `configuration()` with the `FileSystem` to read the files from. The loaded configuration will be available in your application's `configuration` map.

```dart
import 'package:angel3_configuration/angel3_configuration.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:file/local.dart';

void main() async {
  var app = Angel();
  await app.configure(configuration(const LocalFileSystem()));
}
```

`configuration` also accepts a `directoryPath`, `overrideEnvironmentName` or `envPath` parameter. The first will allow you to search in a directory other than `./config`, the second lets you override `$ANGEL_ENV` by specifying a specific configuration name to look for (i.e. `production`), and the last reads the `.env` file from another path.

This package uses [`package:belatuk_merge_map`](https://pub.dev/packages/belatuk_merge_map) internally, so existing configurations can be deeply merged.

Example:

```yaml
# default.yaml
foo:
  bar: baz
  quux: hello
  
# production.yaml
foo:
  quux: goodbye
  yellow: submarine
  
# Propagates to:
foo:
  bar: baz
  quux: goodbye
  yellow: submarine
```
