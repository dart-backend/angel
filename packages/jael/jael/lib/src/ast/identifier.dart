import 'package:source_span/source_span.dart';
import 'package:belatuk_symbol_table/belatuk_symbol_table.dart';

import 'expression.dart';
import 'token.dart';

/// A name, whose value is that of the variable in the scope.
class Identifier extends Expression {
  /// The name in the source.
  late Token id;

  /// Creates a name.
  Identifier(this.id);

  // TODO: Fix for SyntheticIdentifier
  /// Creates a name that may not be in the source.
  ///
  /// Without a [token], [id] is not set, and reading it throws an error.
  Identifier.noToken(Token? token) {
    if (token != null) {
      id = token;
    }
  }

  @override
  dynamic compute(SymbolTable? scope) {
    switch (name) {
      case 'null':
        return null;
      case 'true':
        return true;
      case 'false':
        return false;
      default:
        var symbol = scope?.resolve(name);
        if (symbol == null) {
          if (isLenient(scope)) return null;
          throw ArgumentError('The name "$name" does not exist in this scope.');
        }
        return symbol.value;
    }
  }

  /// The name.
  String get name => id.span.text;

  @override
  FileSpan get span => id.span;
}

/// A name that is not in the source.
class SyntheticIdentifier extends Identifier {
  @override
  final String name;

  final Token? _token;

  /// Creates a name, placed where the token given is, if any.
  SyntheticIdentifier(this.name, [Token? token])
    : _token = token,
      super.noToken(token);

  /// That of its token, if it has one, or else of its [name], in a file of
  /// its own, as it is not in the template.
  @override
  FileSpan get span =>
      _token?.span ??
      SourceFile.fromString(name, url: 'synthetic').span(0, name.length);
}
