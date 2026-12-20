import 'package:angel3_container_generator/angel3_container_generator.dart';
import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:test/test.dart';

void main() {
  /// Runs the builder on `lib/input.dart` with [source] (and [others]),
  /// returning the error messages it logged and whether it produced an output.
  Future<(List<String>, bool)> build(
    String source, [
    Map<String, String> others = const {},
  ]) async {
    var readerWriter = TestReaderWriter(rootPackage: 'a');
    await readerWriter.testing.loadIsolateSources();
    var errors = <String>[];
    var result = await testBuilder(
      staticReflectionBuilder(BuilderOptions.empty),
      {'a|lib/input.dart': source, ...others},
      generateFor: {'a|lib/input.dart'},
      rootPackage: 'a',
      readerWriter: readerWriter,
      onLog: (log) {
        if (log.level.value >= 1000) {
          errors.add('${log.message} ${log.error ?? ''}');
        }
      },
    );
    var output = result.outputs.any((id) => id.path.endsWith('.g.part'));
    return (errors, output);
  }

  const header = '''
import 'package:angel3_container/angel3_container.dart';
part 'input.g.dart';
''';

  test('a library with an @injectable class gets output', () async {
    var (errors, output) = await build('$header@injectable class A {}');
    expect(errors, isEmpty);
    expect(output, isTrue);
  });

  test('a library without @injectable classes gets no output', () async {
    var (errors, output) = await build('${header}class A {}');
    expect(errors, isEmpty);
    expect(output, isFalse);
  });

  test('a generic class is rejected', () async {
    var (errors, _) = await build('$header@injectable class Box<T> {}');
    expect(errors.join(), contains('does not support generic classes'));
  });

  test('a private class is rejected', () async {
    var (errors, _) = await build('$header@injectable class _Hidden {}');
    expect(errors.join(), contains('does not support private classes'));
  });

  test('the annotation on a variable is rejected', () async {
    var (errors, _) = await build('$header@injectable var x = 1;');
    expect(
      errors.join(),
      contains('can only be applied to classes and top-level functions'),
    );
  });

  test('a generic function is rejected', () async {
    var (errors, _) = await build('$header@injectable void f<T>() {}');
    expect(errors.join(), contains('does not support generic functions'));
  });

  test('a top-level function gets output', () async {
    var (errors, output) = await build('$header@injectable void f(int x) {}');
    expect(errors, isEmpty);
    expect(output, isTrue);
  });

  test('a type that this library does not import is rejected', () async {
    var (errors, _) = await build(
      '''
import 'base.dart';
$header
@injectable class Sub extends Base { Sub(super.ids); }
''',
      {
        'a|lib/base.dart': '''
import 'dart:collection';
class Base { final HashSet<int> ids; Base(this.ids); }
''',
      },
    );
    expect(errors.join(), contains('HashSet, in the type of this parameter'));
  });

  group('the handler annotations of a base controller', () {
    const refuse = '''
import 'package:angel3_framework/angel3_framework.dart';

class Refuse extends HandlerAnnotation {
  final String reason;
  const Refuse([this.reason = 'refused']);
  @override
  RequestHandler get handler =>
      (req, res) => throw AngelHttpException.forbidden(message: reason);
}
''';

    /// `lib/base.dart`, with [annotation] on a base controller [base].
    String baseLibrary(String annotation, String base) =>
        '''
import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'refuse.dart';
const _reason = 'hidden';
$annotation
$base extends Controller {}
''';

    /// A controller of `lib/input.dart` that extends [base], with [imports].
    String input(String base, [String imports = '']) =>
        '''
import 'package:angel3_framework/angel3_framework.dart';
import 'base.dart';
$imports
$header
@injectable
@Expose('/x')
class X extends $base {}
''';

    test('of another library that names what this one does not import fail '
        'the build', () async {
      var (errors, _) = await build(input('Base<int>'), {
        'a|lib/refuse.dart': refuse,
        'a|lib/base.dart': baseLibrary('@Refuse()', 'abstract class Base<T>'),
      });
      expect(
        errors.join(),
        contains('names what this library does not import'),
      );
    });

    test('of another library that names a private constant fail the '
        'build', () async {
      var (errors, _) = await build(
        input('Base<int>', "import 'refuse.dart';"),
        {
          'a|lib/refuse.dart': refuse,
          'a|lib/base.dart': baseLibrary(
            '@Refuse(_reason)',
            'abstract class Base<T>',
          ),
        },
      );
      expect(
        errors.join(),
        contains('names what this library does not import'),
      );
    });

    test('of another library that this one can write are copied', () async {
      var (errors, output) = await build(
        input('Base<int>', "import 'refuse.dart';"),
        {
          'a|lib/refuse.dart': refuse,
          'a|lib/base.dart': baseLibrary('@Refuse()', 'abstract class Base<T>'),
        },
      );
      expect(errors, isEmpty);
      expect(output, isTrue);
    });

    test('of an @injectable base, that the reflector describes, are left out '
        'when this library cannot write them', () async {
      var (errors, output) = await build(input('Base'), {
        'a|lib/refuse.dart': refuse,
        'a|lib/base.dart': baseLibrary(
          '@injectable\n@Refuse()',
          'abstract class Base',
        ),
      });
      expect(errors, isEmpty);
      expect(output, isTrue);
    });

    test('of a mixin of another library that names what this one does not '
        'import fail the build', () async {
      var (errors, _) = await build(input('Controller with Guarded'), {
        'a|lib/refuse.dart': refuse,
        'a|lib/base.dart': '''
import 'package:angel3_framework/angel3_framework.dart';
import 'refuse.dart';
@Refuse()
mixin Guarded on Controller {}
''',
      });
      expect(errors.join(), contains('Guarded, which X mixes in'));
    });

    test('of a method of another library that names what this one does not '
        'import fail the build', () async {
      var (errors, _) = await build(
        '''
import 'package:angel3_framework/angel3_framework.dart';
import 'base.dart';
$header
@injectable
@Expose('/x')
class X extends Base<int> {
  @override
  String remove() => 'x';
}
''',
        {
          'a|lib/refuse.dart': refuse,
          'a|lib/base.dart': '''
import 'package:angel3_framework/angel3_framework.dart';
import 'refuse.dart';
abstract class Base<T> extends Controller {
  @Refuse()
  String remove() => 'base';
}
''',
        },
      );
      expect(errors.join(), contains('Base.remove, which X.remove overrides'));
    });

    test('as its @Middleware, of a function that this one does not import, '
        'fail the build', () async {
      var (errors, _) = await build(input('Base<int>'), {
        'a|lib/guard.dart': '''
import 'package:angel3_framework/angel3_framework.dart';
bool guard(RequestContext req, ResponseContext res) => false;
''',
        'a|lib/base.dart': '''
import 'package:angel3_framework/angel3_framework.dart';
import 'guard.dart';
@Middleware([guard])
abstract class Base<T> extends Controller {}
''',
      });
      expect(
        errors.join(),
        contains('names what this library does not import'),
      );
    });

    for (var injectable in [false, true]) {
      test(
        'of a method that a service inherits, of another library, that '
        'names what this one does not import, '
        '${injectable ? 'are left out if the base is @injectable' : 'fail the build'}',
        () async {
          var (errors, output) = await build(
            '''
import 'package:angel3_framework/angel3_framework.dart';
import 'base.dart';
$header
@injectable
class X extends Base {}
''',
            {
              'a|lib/refuse.dart': refuse,
              'a|lib/base.dart':
                  '''
import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'refuse.dart';
${injectable ? '@injectable' : ''}
abstract class Base extends Service {
  @override
  @Refuse()
  Future<List> index([params]) async => [];
}
''',
            },
          );
          if (injectable) {
            expect(errors, isEmpty);
            expect(output, isTrue);
          } else {
            expect(errors.join(), contains('Base.index, which X inherits'));
          }
        },
      );
    }

    test('are the only annotations of a base that are copied', () async {
      var (errors, output) = await build(input('Base<int>'), {
        'a|lib/refuse.dart': refuse,
        'a|lib/base.dart': baseLibrary(
          '@Deprecated(_reason)',
          'abstract class Base<T>',
        ),
      });
      expect(errors, isEmpty);
      expect(output, isTrue);
    });
  });

  test('the variable is named after the file', () {
    expect(reflectionVariableName('lib/services.dart'), 'servicesReflection');
    expect(
      reflectionVariableName('lib/src/user_service.dart'),
      'userServiceReflection',
    );
    expect(
      reflectionVariableName('lib/2fa_codes.dart'),
      r'$2faCodesReflection',
    );
    expect(reflectionVariableName('lib/_.dart'), 'reflection');
  });
}
