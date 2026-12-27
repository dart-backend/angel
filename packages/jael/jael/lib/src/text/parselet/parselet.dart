library;

import 'package:jael3/jael3.dart';

part 'infix.dart';
part 'prefix.dart';

/// Parses an expression from its first token.
abstract class PrefixParselet {
  /// Parses the expression that starts with [token], or returns `null` if it is
  /// not valid.
  Expression? parse(Parser parser, Token token);
}

/// Parses the rest of an expression, after the part before a token.
abstract class InfixParselet {
  /// How tightly the token binds: a higher number binds more tightly.
  int get precedence;

  /// Parses the expression that [token] makes of [left], or returns `null` if it
  /// is not valid.
  Expression? parse(Parser parser, Expression left, Token token);
}
