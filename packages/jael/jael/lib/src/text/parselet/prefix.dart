part of 'parselet.dart';

/// The parselets of tokens that start an expression.
const Map<TokenType, PrefixParselet> prefixParselets = {
  TokenType.exclamation: NotParselet(),
  TokenType.number: NumberParselet(),
  TokenType.hex: HexParselet(),
  TokenType.string: StringParselet(),
  TokenType.lCurly: MapParselet(),
  TokenType.lBracket: ArrayParselet(),
  TokenType.id: IdentifierParselet(),
  TokenType.lParen: ParenthesisParselet(),
};

/// Parses a negation, `!expression`.
class NotParselet implements PrefixParselet {
  /// Creates the parselet.
  const NotParselet();

  @override
  Expression parse(Parser parser, Token token) {
    var expression = parser.parseExpression(0);

    if (expression == null) {
      parser.errors.add(
        JaelError(
          JaelErrorSeverity.error,
          'Missing expression after "!" in negation expression.',
          token.span,
        ),
      );
    }

    return Negation(token, expression!);
  }
}

/// Parses a decimal number.
class NumberParselet implements PrefixParselet {
  /// Creates the parselet.
  const NumberParselet();

  @override
  Expression parse(Parser parser, Token token) => NumberLiteral(token);
}

/// Parses a hexadecimal number.
class HexParselet implements PrefixParselet {
  /// Creates the parselet.
  const HexParselet();

  @override
  Expression parse(Parser parser, Token token) => HexLiteral(token);
}

/// Parses a string.
class StringParselet implements PrefixParselet {
  /// Creates the parselet.
  const StringParselet();

  @override
  Expression parse(Parser parser, Token token) =>
      StringLiteral(token, StringLiteral.parseValue(token));
}

/// Parses a list.
class ArrayParselet implements PrefixParselet {
  /// Creates the parselet.
  const ArrayParselet();

  @override
  Expression? parse(Parser parser, Token token) {
    var items = <Expression>[];
    var item = parser.parseExpression(0);

    while (item != null) {
      items.add(item);
      if (!parser.next(TokenType.comma)) break;
      parser.skipExtraneous(TokenType.comma);
      item = parser.parseExpression(0);
    }

    if (!parser.next(TokenType.rBracket)) {
      var lastSpan = items.isEmpty ? null : items.last.span;
      lastSpan ??= token.span;
      parser.errors.add(
        JaelError(
          JaelErrorSeverity.error,
          'Missing "]" to terminate array literal.',
          lastSpan,
        ),
      );
      return null;
    }

    return Array(token, parser.current, items);
  }
}

/// Parses a map.
class MapParselet implements PrefixParselet {
  /// Creates the parselet.
  const MapParselet();

  @override
  Expression? parse(Parser parser, Token token) {
    var pairs = <KeyValuePair>[];
    var pair = parser.parseKeyValuePair();

    while (pair != null) {
      pairs.add(pair);
      if (!parser.next(TokenType.comma)) break;
      parser.skipExtraneous(TokenType.comma);
      pair = parser.parseKeyValuePair();
    }

    if (!parser.next(TokenType.rCurly)) {
      var lastSpan = pairs.isEmpty ? token.span : pairs.last.span;
      parser.errors.add(
        JaelError(
          JaelErrorSeverity.error,
          'Missing "}" in map literal.',
          lastSpan,
        ),
      );
      return null;
    }

    return MapLiteral(token, pairs, parser.current);
  }
}

/// Parses a name.
class IdentifierParselet implements PrefixParselet {
  /// Creates the parselet.
  const IdentifierParselet();

  @override
  Expression parse(Parser parser, Token token) => Identifier(token);
}

/// Parses an expression in parentheses.
class ParenthesisParselet implements PrefixParselet {
  /// Creates the parselet.
  const ParenthesisParselet();

  @override
  Expression? parse(Parser parser, Token? token) {
    var expression = parser.parseExpression(0);

    if (expression == null) {
      parser.errors.add(
        JaelError(
          JaelErrorSeverity.error,
          'Missing expression after "(".',
          token!.span,
        ),
      );
      return null;
    }

    if (!parser.next(TokenType.rParen)) {
      parser.errors.add(
        JaelError(JaelErrorSeverity.error, 'Missing ")".', expression.span),
      );
      return null;
    }

    return expression;
  }
}
