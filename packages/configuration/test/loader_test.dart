import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_configuration/angel3_configuration.dart';
import 'package:file/memory.dart';
import 'package:test/test.dart';

void main() {
  late MemoryFileSystem fileSystem;
  late List<String> warnings;

  setUp(() {
    fileSystem = MemoryFileSystem();
    fileSystem.directory('config').createSync();
    warnings = [];
  });

  void write(String name, String contents) =>
      fileSystem.file('config/$name').writeAsStringSync(contents);

  Future<Map> load() => loadStandaloneConfiguration(
    fileSystem,
    directoryPath: 'config',
    overrideEnvironmentName: 'development',
    onWarning: warnings.add,
  );

  test('null values are loaded', () async {
    write('default.yaml', 'empty:\ntilde: ~\nlist: [a, null]\nmap: {a: }\n');
    expect(await load(), {
      'empty': null,
      'tilde': null,
      'list': ['a', null],
      'map': {'a': null},
    });
    expect(warnings, isEmpty);
  });

  test('a file that includes itself is loaded once', () async {
    write('default.yaml', '_include: ["./default.yaml"]\na: 1\n');
    expect(await load(), {'a': 1});
    expect(warnings, [contains('includes itself')]);
  });

  test('files that include each other are loaded once each', () async {
    write('default.yaml', '_include: ["./other.yaml"]\na: 1\n');
    write('other.yaml', '_include: ["./default.yaml"]\nb: 2\n');
    expect(await load(), {'a': 1, 'b': 2});
    expect(warnings, [contains('includes itself')]);
  });

  test('a file may be included more than once', () async {
    write('default.yaml', '_include: ["./shared.yaml"]\na: 1\n');
    write('development.yaml', '_include: ["./shared.yaml"]\nb: 2\n');
    write('shared.yaml', 'shared: true\n');
    expect(await load(), {'a': 1, 'b': 2, 'shared': true});
    expect(warnings, isEmpty);
  });

  test('.env is read from the file system given', () async {
    write('.env', 'ANGEL3_CONFIGURATION_TEST_VALUE=from-memory\n');
    write('default.yaml', 'value: \$ANGEL3_CONFIGURATION_TEST_VALUE\n');
    expect(await load(), {'value': 'from-memory'});
    expect(warnings, isEmpty);
  });

  test('an undefined variable is null, after a warning', () async {
    write('default.yaml', 'value: \$ANGEL3_CONFIGURATION_TEST_UNDEFINED\n');
    expect(await load(), {'value': null});
    expect(warnings, [contains('ANGEL3_CONFIGURATION_TEST_UNDEFINED')]);
  });

  test('an undefined variable throws without onWarning', () async {
    write('default.yaml', 'value: \$ANGEL3_CONFIGURATION_TEST_UNDEFINED\n');
    expect(
      loadStandaloneConfiguration(fileSystem, directoryPath: 'config'),
      throwsStateError,
    );
  });

  test('environment gives the variables of \$VARIABLE', () async {
    write('default.yaml', 'value: \$GIVEN\n');
    expect(
      await loadStandaloneConfiguration(
        fileSystem,
        directoryPath: 'config',
        overrideEnvironmentName: 'development',
        environment: {'GIVEN': 'given'},
      ),
      {'value': 'given'},
    );
  });

  group('envPrefix', () {
    Future<Map> loadWith(
      Map<String, String> environment, {
      String? envPrefix = 'APP',
    }) => loadStandaloneConfiguration(
      fileSystem,
      directoryPath: 'config',
      overrideEnvironmentName: 'development',
      onWarning: warnings.add,
      envPrefix: envPrefix,
      environment: environment,
    );

    test('overrides nested values, after both files', () async {
      write('default.yaml', 'auth:\n  issuer: a\n  project_id: p\nport: 1\n');
      write('development.yaml', 'auth:\n  issuer: b\n');
      expect(await loadWith({'APP__AUTH__ISSUER': 'c'}), {
        'auth': {'issuer': 'c', 'project_id': 'p'},
        'port': 1,
      });
      expect(warnings, isEmpty);
    });

    test('matches keys ignoring case, and keeps their case', () async {
      write('default.yaml', 'Auth:\n  apiKey: a\n');
      expect(await loadWith({'APP__AUTH__APIKEY': 'b'}), {
        'Auth': {'apiKey': 'b'},
      });
    });

    test('the prefix ignores case', () async {
      write('default.yaml', 'a: 1\n');
      expect(await loadWith({'app__A': '2'}), {'a': 2});
    });

    test('converts values to the types of the files', () async {
      write(
        'default.yaml',
        'enabled: false\nport: 1\nratio: 0.5\nname: x\nkeys: [a]\n'
            'map: {a: 1}\npassword: secret\n',
      );
      expect(
        await loadWith({
          'APP__ENABLED': 'TRUE',
          'APP__PORT': '3000',
          'APP__RATIO': '1.5',
          'APP__NAME': 'true',
          'APP__KEYS': '[b, c]',
          'APP__MAP': '{b: 2}',
          // A string stays a string, though it looks like a number.
          'APP__PASSWORD': '123456',
        }),
        {
          'enabled': true,
          'port': 3000,
          'ratio': 1.5,
          'name': 'true',
          'keys': ['b', 'c'],
          'map': {'b': 2},
          'password': '123456',
        },
      );
      expect(warnings, isEmpty);
    });

    test('keeps the value of the files, after a warning, for one of another '
        'type', () async {
      write('default.yaml', 'enabled: false\nport: 1\nkeys: [a]\n');
      expect(
        await loadWith({
          'APP__ENABLED': 'yes',
          'APP__PORT': 'many',
          'APP__KEYS': 'b',
        }),
        {
          'enabled': false,
          'port': 1,
          'keys': ['a'],
        },
      );
      expect(warnings, [
        allOf(contains('APP__ENABLED'), contains('boolean')),
        allOf(contains('APP__KEYS'), contains('list')),
        allOf(contains('APP__PORT'), contains('integer')),
      ]);
    });

    test('an invalid value throws without onWarning', () async {
      write('default.yaml', 'port: 1\n');
      expect(
        loadStandaloneConfiguration(
          fileSystem,
          directoryPath: 'config',
          overrideEnvironmentName: 'development',
          envPrefix: 'APP',
          environment: {'APP__PORT': 'many'},
        ),
        throwsStateError,
      );
    });

    test('reads values that the files do not have as YAML, under lowercase '
        'keys', () async {
      write('default.yaml', 'empty:\nauth:\n  issuer: a\n');
      expect(
        await loadWith({
          'APP__EMPTY': '5',
          'APP__AUTH__ENABLED': 'true',
          'APP__DATABASE__MAX_BODY_BYTES': '1024',
          'APP__DATABASE__NAME': 'main',
          'APP__LIST': '[a, b]',
          'APP__INVALID': '[a',
        }),
        {
          'empty': 5,
          'auth': {'issuer': 'a', 'enabled': true},
          'database': {'max_body_bytes': 1024, 'name': 'main'},
          'list': ['a', 'b'],
          'invalid': '[a',
        },
      );
      expect(warnings, isEmpty);
    });

    test('ignores empty values', () async {
      write('default.yaml', 'password: secret\nkeys: [a]\n');
      expect(await loadWith({'APP__PASSWORD': '', 'APP__KEYS': ''}), {
        'password': 'secret',
        'keys': ['a'],
      });
      expect(warnings, isEmpty);
    });

    test('ignores other variables', () async {
      write('default.yaml', 'a: 1\n');
      expect(
        await loadWith({'APP_A': '2', 'APPA': '3', 'OTHER__A': '4', 'A': '5'}),
        {'a': 1},
      );
      expect(warnings, isEmpty);
    });

    test('changes nothing without a prefix', () async {
      write('default.yaml', 'a: 1\n');
      expect(await loadWith({'APP__A': '2'}, envPrefix: null), {'a': 1});
    });

    test('warns of names without a key', () async {
      write('default.yaml', 'a: {b: 1}\n');
      expect(await loadWith({'APP__': 'x', 'APP__A____B': '2'}), {
        'a': {'b': 1},
      });
      expect(warnings, [contains('APP__'), contains('APP__A____B')]);
    });

    test('warns of keys below a value that is not a map', () async {
      write('default.yaml', 'a: 1\n');
      expect(await loadWith({'APP__A__B': '2'}), {'a': 1});
      expect(warnings, [allOf(contains('APP__A__B'), contains('"a"'))]);
    });

    test('applies a map before the keys below it', () async {
      write('default.yaml', 'a: {b: 1, c: 2}\n');
      expect(await loadWith({'APP__A__B': '3', 'APP__A': '{b: 4, d: 5}'}), {
        'a': {'b': 3, 'd': 5},
      });
    });

    test('the environment takes precedence over .env', () async {
      write('.env', 'APP__A=from-env-file\nAPP__B=from-env-file\n');
      write('default.yaml', 'a: x\nb: x\n');
      expect(await loadWith({'APP__A': 'from-environment'}), {
        'a': 'from-environment',
        'b': 'from-env-file',
      });
    });

    test(
      'does not change the maps of an include shared by both files',
      () async {
        write('shared.yaml', 'shared: {a: 1}\n');
        write('default.yaml', '_include: ["./shared.yaml"]\n');
        var first = await loadWith({'APP__SHARED__A': '2'});
        expect(first, {
          'shared': {'a': 2},
        });
        expect(await loadWith({}), {
          'shared': {'a': 1},
        });
      },
    );

    test('configuration() passes them on', () async {
      write('default.yaml', 'enabled: false\n');
      var app = Angel();
      await app.configure(
        configuration(
          fileSystem,
          directoryPath: 'config',
          overrideEnvironmentName: 'development',
          envPrefix: 'APP',
          environment: {'APP__ENABLED': 'true'},
        ),
      );
      expect(app.configuration['enabled'], true);
    });
  });
}
