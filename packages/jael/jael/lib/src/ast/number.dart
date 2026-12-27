import 'dart:math' as math;

import 'package:source_span/source_span.dart';

import 'expression.dart';
import 'token.dart';

/// A decimal number, such as `1`, `2.5` or `1e3`.
class NumberLiteral extends Literal {
  /// The number in the source.
  final Token number;
  num? _value;

  /// Creates a number.
  NumberLiteral(this.number);

  @override
  FileSpan get span => number.span;

  /// The number that [value] stands for, which may have an exponent.
  ///
  /// Throws a [FormatException] if it is not a number.
  static num parse(String value) {
    var e = value.indexOf('E');
    e != -1 ? e : e = value.indexOf('e');

    if (e == -1) return num.parse(value);

    var plainNumber = num.parse(value.substring(0, e));
    var exp = value.substring(e + 1);
    return plainNumber * math.pow(10, num.parse(exp));
  }

  @override
  num compute(scope) {
    return _value ??= parse(number.span.text);
  }
}

/// A hexadecimal number, such as `0xff`.
class HexLiteral extends Literal {
  /// The number in the source.
  final Token hex;
  num? _value;

  /// Creates a number.
  HexLiteral(this.hex);

  @override
  FileSpan get span => hex.span;

  /// The number that [value] stands for, which must start with `0x`.
  static num parse(String value) => int.parse(value.substring(2), radix: 16);

  @override
  num compute(scope) {
    return _value ??= parse(hex.span.text);
  }
}
