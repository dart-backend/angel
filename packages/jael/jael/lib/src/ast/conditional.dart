import 'package:source_span/source_span.dart';

import 'expression.dart';
import 'token.dart';

/// A choice between two expressions, `condition ? ifTrue : ifFalse`.
class Conditional extends Expression {
  /// The condition, and the expressions it chooses between.
  final Expression condition, ifTrue, ifFalse;

  /// The `?` and the `:` between the expressions.
  final Token question, colon;

  /// Creates a choice between [ifTrue] and [ifFalse].
  Conditional(
    this.condition,
    this.question,
    this.ifTrue,
    this.colon,
    this.ifFalse,
  );

  @override
  FileSpan get span {
    return condition.span
        .expand(question.span)
        .expand(ifTrue.span)
        .expand(colon.span)
        .expand(ifFalse.span);
  }

  @override
  dynamic compute(scope) {
    var v = condition.compute(scope) as bool;

    if (scope?.resolve('!strict!')?.value == false) {
      v = v == true;
    }

    return v ? ifTrue.compute(scope) : ifFalse.compute(scope);
  }
}
