import 'package:source_span/source_span.dart';
import 'package:belatuk_symbol_table/belatuk_symbol_table.dart';

import 'ast_node.dart';
import 'expression.dart';
import 'identifier.dart';
import 'token.dart';

/// A call of a function or constructor, such as `f(1, name: 2)`.
class Call extends ChainExpression {
  /// What is called.
  final Expression target;

  /// The parentheses around the arguments.
  final Token lParen, rParen;

  /// The positional arguments.
  final List<Expression> arguments;

  /// The named arguments.
  final List<NamedArgument> namedArguments;

  /// Creates a call of [target].
  Call(
    this.target,
    this.lParen,
    this.rParen,
    this.arguments,
    this.namedArguments,
  );

  @override
  FileSpan get span {
    return arguments
        .fold<FileSpan?>(target.span, (out, a) => out!.expand(a.span))!
        .expand(
          namedArguments.fold<FileSpan?>(
            lParen.span,
            (out, a) => out!.expand(a.span),
          )!,
        )
        .expand(rParen.span);
  }

  /// The values of the positional arguments in [scope].
  List computePositional(SymbolTable? scope) =>
      arguments.map((e) => e.compute(scope)).toList();

  /// The values of the named arguments in [scope], by name.
  Map<Symbol, dynamic> computeNamed(SymbolTable? scope) {
    return namedArguments.fold<Map<Symbol, dynamic>>({}, (out, a) {
      return out..[Symbol(a.name.name)] = a.value.compute(scope);
    });
  }

  @override
  Object? computeChain(SymbolTable? scope) {
    var callee = computeLink(target, scope);
    if (identical(callee, nullShorted)) return nullShorted;
    var args = computePositional(scope);
    var named = computeNamed(scope);

    return Function.apply(callee as Function, args, named);
  }
}

/// A named argument of a [Call], such as `name: 2`.
class NamedArgument extends AstNode {
  /// The name of the argument.
  final Identifier name;

  /// The `:` after the name.
  final Token colon;

  /// The value of the argument.
  final Expression value;

  /// Creates an argument called [name], of [value].
  NamedArgument(this.name, this.colon, this.value);

  @override
  FileSpan get span {
    return name.span.expand(colon.span).expand(value.span);
  }
}
