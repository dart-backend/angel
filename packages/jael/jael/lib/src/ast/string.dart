import 'package:charcode/charcode.dart';
import 'package:source_span/source_span.dart';
import 'package:belatuk_symbol_table/belatuk_symbol_table.dart';

import '../ast/ast.dart';

/// A string in quotes.
class StringLiteral extends Literal {
  /// The string in the source, with its quotes.
  final Token string;

  /// The text, with its escapes replaced.
  final String value;

  /// Creates a string of the text [value].
  StringLiteral(this.string, this.value);

  /// The text of [string], without its quotes, and with escapes such as `\n` and
  /// `\u0041` replaced.
  static String parseValue(Token string) {
    var buf = StringBuffer();

    var text = string.span.text.substring(1, string.span.text.length - 1);
    var codeUnits = text.codeUnits;

    for (var i = 0; i < codeUnits.length; i++) {
      var ch = codeUnits[i];

      if (ch == $backslash) {
        if (i < codeUnits.length - 5 && codeUnits[i + 1] == $u) {
          var c1 = codeUnits[i += 2],
              c2 = codeUnits[++i],
              c3 = codeUnits[++i],
              c4 = codeUnits[++i];
          var hexString = String.fromCharCodes([c1, c2, c3, c4]);
          var hexNumber = int.parse(hexString, radix: 16);
          buf.write(String.fromCharCode(hexNumber));
          continue;
        }

        if (i < codeUnits.length - 1) {
          var next = codeUnits[++i];

          switch (next) {
            case $b:
              buf.write('\b');
              break;
            case $f:
              buf.write('\f');
              break;
            case $n:
              buf.writeCharCode($lf);
              break;
            case $r:
              buf.writeCharCode($cr);
              break;
            case $t:
              buf.writeCharCode($tab);
              break;
            default:
              buf.writeCharCode(next);
          }
        } else {
          throw JaelError(
            JaelErrorSeverity.error,
            'Unexpected "\\" in string literal.',
            string.span,
          );
        }
      } else {
        buf.writeCharCode(ch);
      }
    }

    return buf.toString();
  }

  @override
  String compute(SymbolTable? scope) {
    return value;
  }

  @override
  FileSpan get span => string.span;
}
