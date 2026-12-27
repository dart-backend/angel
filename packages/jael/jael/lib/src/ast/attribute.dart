import 'package:source_span/source_span.dart';

import 'ast_node.dart';
import 'expression.dart';
import 'identifier.dart';
import 'string.dart';
import 'token.dart';

/// An attribute of an element, such as `class="big"`.
class Attribute extends AstNode {
  /// The name, if it is written without quotes.
  final Identifier? id;

  /// The name, if it is written as a string.
  final StringLiteral? string;

  /// The `=` or the `!=` before the [value], of which at most one is given.
  final Token? equals, nequ;

  /// The value, or `null` for an attribute without one.
  final Expression? value;

  /// Creates an attribute, named by [id] or [string].
  Attribute(this.id, this.string, this.equals, this.nequ, this.value);

  /// Whether the value is written with `!=`, so that it is rendered without
  /// escaping its HTML.
  bool get isRaw => nequ != null;

  /// The name, as it is in the source.
  Expression get nameNode => id ?? string!;

  /// The name.
  String get name => string?.value ?? id!.name;

  @override
  FileSpan get span {
    if (equals == null || value == null) return nameNode.span;
    //return nameNode.span.expand(equals!.span ?? nequ!.span).expand(value!.span);
    return nameNode.span.expand(equals!.span).expand(value!.span);
  }
}
