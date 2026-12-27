import 'package:source_span/source_span.dart';

import 'ast_node.dart';
import 'expression.dart';
import 'identifier.dart';
import 'token.dart';

/// A map, such as `{'a': 1, b}`.
class MapLiteral extends Literal {
  /// The braces around the pairs.
  final Token lCurly, rCurly;

  /// The keys and values.
  final List<KeyValuePair> pairs;

  /// Creates a map of [pairs].
  MapLiteral(this.lCurly, this.pairs, this.rCurly);

  @override
  Map compute(scope) {
    return pairs.fold<Map>({}, (out, p) {
      dynamic key;
      dynamic value;

      if (p.colon == null) {
        if (p.key is! Identifier) {
          key = value = p.key.compute(scope);
        } else {
          key = (p.key as Identifier).name;
          value = p.key.compute(scope);
        }
      } else {
        key = p.key.compute(scope);
        value = p.value?.compute(scope);
      }

      return out..[key] = value;
    });
  }

  @override
  FileSpan get span {
    return pairs
        .fold<FileSpan?>(lCurly.span, (out, p) => out?.expand(p.span))!
        .expand(rCurly.span);
  }
}

/// A key of a [MapLiteral] and its value.
class KeyValuePair extends AstNode {
  /// The key.
  final Expression key;

  /// The value, or `null` if only a key is given: then it is that of the [key]
  /// itself.
  final Expression? value;

  /// The `:` between them, if a value is given.
  final Token? colon;

  /// Creates a pair of [key] and [value].
  KeyValuePair(this.key, this.colon, this.value);

  @override
  FileSpan get span {
    if (colon == null || value == null) return key.span;
    return key.span.expand(colon!.span).expand(value!.span);
  }
}
