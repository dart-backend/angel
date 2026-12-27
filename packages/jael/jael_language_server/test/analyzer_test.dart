import 'package:jael3/jael3.dart';
import 'package:jael3_language_server/src/analyzer.dart';
import 'package:jael3_language_server/src/protocol/language_server/messages.dart';
import 'package:jael3_language_server/src/server.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

void main() {
  List<JaelError> errorsOf(String template) {
    var analyzer = Analyzer(scan(template), Logger.detached('test'));
    analyzer.parseDocument();
    return analyzer.errors;
  }

  Iterable<String> messagesOf(String template) =>
      errorsOf(template).map((e) => e.message);

  group('for-each', () {
    test('with a value is no error', () {
      expect(messagesOf('<ul><li for-each=items>a</li></ul>'), isEmpty);
    });

    test('without a value is an error', () {
      expect(messagesOf('<ul><li for-each>a</li></ul>'), [
        'Missing value for `for-each` directive.',
      ]);
    });

    test('takes a name with as', () {
      expect(
        messagesOf('<ul><li for-each=items as="x">{{ x }}</li></ul>'),
        isEmpty,
      );
    });

    test('warns of an as that is not a string', () {
      var errors = errorsOf('<ul><li for-each=items as=x>a</li></ul>');
      expect(errors.single.severity, JaelErrorSeverity.warning);
    });
  });

  group('if', () {
    test('with a value is no error', () {
      expect(messagesOf('<p if=true>a</p>'), isEmpty);
    });

    test('without a value is an error', () {
      expect(messagesOf('<p if>a</p>'), ['Missing value for `if` directive.']);
    });
  });

  test('a symbol declared twice is an error, not a crash', () {
    expect(messagesOf('<declare a=1 a=2><p>a</p></declare>'), hasLength(1));
    expect(
      messagesOf('<declare for-each=items as="x" x=1><p>a</p></declare>'),
      hasLength(1),
    );
  });

  test('severities are those of the Language Server Protocol', () {
    var server = JaelLanguageServer();
    Diagnostic of(String template) =>
        server.toDiagnostic(errorsOf(template).single);
    expect(of('<p if>a</p>').toJson()['severity'], 1);
    expect(of('<declare><p>a</p></declare>').toJson()['severity'], 2);
    expect(DiagnosticSeverity.information, 3);
    expect(DiagnosticSeverity.hint, 4);
  });
}
