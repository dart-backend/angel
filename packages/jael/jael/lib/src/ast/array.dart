import 'package:belatuk_symbol_table/belatuk_symbol_table.dart';
import 'package:source_span/source_span.dart';

import 'expression.dart';
import 'token.dart';

/// A list, such as `[1, 2]`.
class Array extends Expression {
  /// The brackets around the items.
  final Token lBracket, rBracket;

  /// The items of the list.
  final List<Expression> items;

  /// Creates a list of [items].
  Array(this.lBracket, this.rBracket, this.items);

  @override
  List compute(scope) => items.map((e) => e.compute(scope)).toList();

  @override
  FileSpan get span {
    return items
        .fold<FileSpan?>(lBracket.span, (out, i) => out!.expand(i.span))!
        .expand(rBracket.span);
  }
}

/// An item of a list or a map, such as `items[0]`.
class IndexerExpression extends ChainExpression {
  /// The list or map, and the index or key in the brackets.
  final Expression target, indexer;

  /// The brackets around the [indexer].
  final Token lBracket, rBracket;

  /// Creates an expression that reads the item [indexer] of [target].
  IndexerExpression(this.target, this.lBracket, this.indexer, this.rBracket);

  @override
  FileSpan get span {
    return target.span
        .expand(lBracket.span)
        .expand(indexer.span)
        .expand(rBracket.span);
  }

  @override
  Object? computeChain(SymbolTable? scope) {
    var a = computeLink(target, scope);
    if (identical(a, nullShorted)) return nullShorted;
    return (a as dynamic)[indexer.compute(scope)];
  }
}
