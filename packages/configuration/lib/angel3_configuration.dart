library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:angel3_framework/angel3_framework.dart';
import 'package:dotenv/dotenv.dart';
// Not exported, but needed to read a .env file from any [FileSystem].
// ignore: implementation_imports
import 'package:dotenv/src/parser.dart';
import 'package:file/file.dart';
import 'package:belatuk_merge_map/belatuk_merge_map.dart';
import 'package:yaml/yaml.dart';

Future<void> _loadYamlFile(
  Map map,
  File yamlFile,
  DotEnv env,
  void Function(String msg) warn, [
  Set<String> loading = const {},
]) async {
  // The files being loaded, from the outermost, so a file that includes itself
  // is not loaded for ever. A file may still be included more than once.
  var path = yamlFile.fileSystem.path.normalize(yamlFile.absolute.path);
  loading = {...loading, path};

  if (await yamlFile.exists()) {
    var config = loadYaml(await yamlFile.readAsString());

    if (config is! Map) {
      warn(
        'The configuration at "${yamlFile.absolute.path}" is not a Map. Refusing to load it.',
      );
      return;
    }

    var out = {};

    var configMap = Map.of(config);

    // Check for _include
    if (configMap.containsKey('_include')) {
      var include = configMap.remove('_include');
      var includeList = include is Iterable ? include.toList() : [include];
      for (var inc in includeList) {
        if (inc is! String) {
          warn('Included item $inc is not a String.');
        } else {
          var p = yamlFile.fileSystem.path;
          var includeFilePath = p.join(yamlFile.parent.path, inc);
          var includeFile = yamlFile.fileSystem.file(includeFilePath);
          var includePath = p.normalize(includeFile.absolute.path);
          if (!await includeFile.exists()) {
            warn(
              'Included configuration file "$includeFilePath" does not exist.',
            );
          } else if (loading.contains(includePath)) {
            warn(
              'Configuration file "$includePath" includes itself. Refusing to load it again.',
            );
          } else {
            await _loadYamlFile(out, includeFile, env, warn, loading);
          }
        }
      }
    }

    for (var key in configMap.keys) {
      out[key] = _applyEnv(configMap[key], env, warn);
    }

    map.addAll(mergeMap([map, out], acceptNull: true));
  }
}

Object? _applyEnv(Object? v, DotEnv env, void Function(String msg) warn) {
  if (v is String) {
    if (v.startsWith(r'$') && v.length > 1) {
      var key = v.substring(1);
      if (env.isDefined(key)) {
        return env[key];
      } else {
        // The value is `null`, unless [warn] throws, as the default
        // `onWarning` of [loadStandaloneConfiguration] does.
        warn(
          'Your configuration calls for loading the value of "$key" from the system environment, but it is not defined.',
        );
        return null;
      }
    } else {
      return v;
    }
  } else if (v is Iterable) {
    return v.map((x) => _applyEnv(x, env, warn)).toList();
  } else if (v is Map) {
    return v.keys.fold<Map>(
      {},
      (out, k) => out..[k] = _applyEnv(v[k], env, warn),
    );
  } else {
    return v;
  }
}

/// The separator of the keys in the names of the variables of `envPrefix`:
/// two underscores, as keys often have one (`api_keys`).
const _separator = '__';

/// Overrides the values of [config] with the variables of [variables] whose
/// names start with [prefix] and [_separator], as `APP__AUTH__ENABLED` for
/// `auth.enabled`.
void _applyOverrides(
  Map config,
  String prefix,
  Map<String, String> variables,
  void Function(String msg) warn,
) {
  var start = '${prefix.toUpperCase()}$_separator';
  var overrides = <(String, List<String>, String)>[];
  for (var MapEntry(key: name, :value) in variables.entries) {
    if (!name.toUpperCase().startsWith(start)) continue;
    // Empty, as one that a container passes on unset: not an override.
    if (value.isEmpty) continue;
    var keys = name.substring(start.length).split(_separator);
    if (keys.any((key) => key.isEmpty)) {
      warn(
        'The variable "$name" does not name a configuration key: keys are '
        'separated by "$_separator". Ignoring it.',
      );
      continue;
    }
    overrides.add((name, keys, value));
  }
  // The shorter paths first, so that `APP__AUTH__ENABLED` is applied to the
  // map that `APP__AUTH` may have set; then by name, to be repeatable.
  overrides.sort((a, b) {
    var byLength = a.$2.length.compareTo(b.$2.length);
    return byLength != 0 ? byLength : a.$1.compareTo(b.$1);
  });
  for (var (name, keys, value) in overrides) {
    _override(config, name, keys, value, warn);
  }
}

void _override(
  Map config,
  String name,
  List<String> keys,
  String value,
  void Function(String msg) warn,
) {
  var map = config;
  for (var i = 0; i < keys.length; i++) {
    var key = _matchingKey(map, keys[i]) ?? keys[i].toLowerCase();
    if (i == keys.length - 1) {
      if (!map.containsKey(key)) {
        map[key] = _parse(value);
        return;
      }
      var existing = map[key];
      var converted = _convert(value, existing);
      if (identical(converted, _invalid)) {
        warn(
          'The variable "$name" is not a valid ${_typeName(existing)}: '
          '"$value". Keeping the value of the configuration files.',
        );
      } else {
        map[key] = converted;
      }
      return;
    }
    var child = map[key];
    if (child == null) {
      child = map[key] = {};
    } else if (child is Map) {
      // A copy, so that no map that the files share is changed.
      child = map[key] = Map.of(child);
    } else {
      warn(
        'The variable "$name" overrides a key below "${keys.take(i + 1).join('.').toLowerCase()}", '
        'which is not a map. Ignoring it.',
      );
      return;
    }
    map = child as Map;
  }
}

/// The key of [map] that is [key], ignoring case: [key] itself if [map] has
/// it, as variables are often in capitals.
Object? _matchingKey(Map map, String key) {
  if (map.containsKey(key)) return key;
  var lower = key.toLowerCase();
  for (var candidate in map.keys) {
    if (candidate is String && candidate.toLowerCase() == lower) {
      return candidate;
    }
  }
  return null;
}

const _invalid = Object();

/// [value] as a value of the type of [existing], or [_invalid].
Object? _convert(String value, Object? existing) {
  switch (existing) {
    case null:
      return _parse(value);
    case String():
      return value;
    case bool():
      return switch (value.toLowerCase()) {
        'true' => true,
        'false' => false,
        _ => _invalid,
      };
    case int():
      return int.tryParse(value) ?? _invalid;
    case double():
      return double.tryParse(value) ?? _invalid;
    case List():
      var parsed = _parseYaml(value);
      return parsed is List ? parsed : _invalid;
    case Map():
      var parsed = _parseYaml(value);
      return parsed is Map ? parsed : _invalid;
    default:
      return _parse(value);
  }
}

String _typeName(Object? value) => switch (value) {
  bool() => 'boolean',
  int() => 'integer',
  double() => 'number',
  List() => 'list, in YAML (as "[a, b]")',
  Map() => 'map, in YAML (as "{a: 1}")',
  _ => 'value',
};

/// [value] as YAML, or as a string if it is not valid YAML.
Object? _parse(String value) {
  var parsed = _parseYaml(value);
  return identical(parsed, _invalid) ? value : parsed;
}

Object? _parseYaml(String value) {
  try {
    return _plain(loadYaml(value));
  } on YamlException {
    return _invalid;
  }
}

/// [value] with the maps and lists of `package:yaml`, which cannot be
/// changed, as ordinary ones.
Object? _plain(Object? value) => switch (value) {
  Map() => {for (var e in value.entries) e.key: _plain(e.value)},
  List() => [for (var item in value) _plain(item)],
  _ => value,
};

/// Loads [configuration], and returns a [Map].
///
/// Configuration errors, such as a `$VARIABLE` that is not defined, are passed
/// to [onWarning], and the value is `null`. Without [onWarning], they throw a
/// [StateError].
///
/// With [envPrefix], environment variables override the values of the files:
/// `<envPrefix>__<key>__<key>…`, with two underscores between the keys, as
/// `APP__AUTH__ENABLED=true` for `auth.enabled`. Keys are matched ignoring
/// case, and are made lowercase if the files do not have them. A value is
/// converted to the type of the one it overrides: a boolean (`true` or
/// `false`), an integer, a number, or a list or map in YAML (`[a, b]`); an
/// invalid one is a configuration error, and the value of the files is kept.
/// A value that the files do not have is read as YAML. Variables whose value
/// is empty are ignored. The variables of [environment] take precedence over
/// those of the `.env` file.
///
/// [environment] is the process's environment, [Platform.environment] unless
/// another is given.
Future<Map> loadStandaloneConfiguration(
  FileSystem fileSystem, {
  String directoryPath = './config',
  String? overrideEnvironmentName,
  String? envPath,
  void Function(String message)? onWarning,
  String? envPrefix,
  Map<String, String>? environment,
}) async {
  var sourceDirectory = fileSystem.directory(directoryPath);
  var env = DotEnv(includePlatformEnvironment: environment == null);
  if (environment != null) env.addAll(environment);
  var envFile = sourceDirectory.childFile(envPath ?? '.env');

  var fromEnvFile = <String, String>{};
  if (await envFile.exists()) {
    fromEnvFile = const Parser().parse(await envFile.readAsLines());
    env.addAll(fromEnvFile);
  }

  var environmentName = env['ANGEL_ENV'] ?? 'development';

  if (overrideEnvironmentName != null) {
    environmentName = overrideEnvironmentName;
  }

  onWarning ??= (String message) => throw StateError(message);
  var out = {};

  var defaultYaml = sourceDirectory.childFile('default.yaml');
  await _loadYamlFile(out, defaultYaml, env, onWarning);

  var configFilePath = '$environmentName.yaml';
  var configFile = sourceDirectory.childFile(configFilePath);

  await _loadYamlFile(out, configFile, env, onWarning);

  if (envPrefix != null) {
    _applyOverrides(out, envPrefix, {
      ...fromEnvFile,
      ...(environment ?? Platform.environment),
    }, onWarning);
  }

  return out;
}

/// Dynamically loads application configuration from configuration files.
///
/// You can modify which [directoryPath] to search in, or explicitly
/// load from a [overrideEnvironmentName].
///
/// You can also specify a custom [envPath] to load system configuration from.
///
/// With [envPrefix], environment variables override the values of the files,
/// as `APP__AUTH__ENABLED=true` for `auth.enabled`: see
/// [loadStandaloneConfiguration].
AngelConfigurer configuration(
  FileSystem fileSystem, {
  String directoryPath = './config',
  String? overrideEnvironmentName,
  String? envPath,
  String? envPrefix,
  Map<String, String>? environment,
}) {
  return (Angel app) async {
    var config = await loadStandaloneConfiguration(
      fileSystem,
      directoryPath: directoryPath,
      overrideEnvironmentName: overrideEnvironmentName,
      envPath: envPath,
      onWarning: (msg) => app.logger.warning('WARNING: $msg'),
      envPrefix: envPrefix,
      environment: environment,
    );
    app.configuration.addAll(
      mergeMap([app.configuration, config], acceptNull: true),
    );
  };
}
