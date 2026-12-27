import 'package:source_span/source_span.dart';

import 'element.dart';
import 'expression.dart';
import 'token.dart';

/// A value rendered in the contents of an element, `{{ expression }}`.
class Interpolation extends ElementChild {
  /// The braces around the expression.
  final Token doubleCurlyL, doubleCurlyR;

  /// The expression whose value is rendered.
  final Expression expression;

  /// Creates an interpolation of [expression].
  Interpolation(this.doubleCurlyL, this.expression, this.doubleCurlyR);

  /// Whether it is written with `{{-`, so that the value is rendered without
  /// escaping its HTML.
  bool get isRaw => doubleCurlyL.span.text.endsWith('-');

  @override
  FileSpan get span {
    return doubleCurlyL.span.expand(expression.span).expand(doubleCurlyR.span);
  }
}
