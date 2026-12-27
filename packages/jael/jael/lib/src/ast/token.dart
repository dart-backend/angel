import 'package:source_span/source_span.dart';

/// A word or a symbol of the source of a template.
class Token {
  /// The kind of token.
  final TokenType type;

  /// Where the token is in the source.
  final FileSpan span;

  /// The match of the pattern that found the token, if a pattern did.
  final Match? match;

  /// Creates a token.
  Token(this.type, this.span, this.match);

  @override
  String toString() {
    return '${span.start.toolString}: "${span.text}" => $type';
  }
}

/// The kinds of [Token].
enum TokenType {
  /*
   * HTML
   */
  /// The `!doctype` of a document.
  doctype,

  /// An HTML comment.
  htmlComment,

  /// A `<`.
  lt,

  /// A `>`.
  gt,

  /// A `/`.
  slash,

  /// A `=`.
  equals,

  /// A name.
  id,

  /// Text between tags.
  text,

  // Keywords

  /*
   * Expression
   */
  /// A `[`.
  lBracket,

  /// A `]`.
  rBracket,

  /// A `{{` or `{{-`.
  lDoubleCurly,

  /// A `}}`.
  rDoubleCurly,

  /// A `{`.
  lCurly,

  /// A `}`.
  rCurly,

  /// A `(`.
  lParen,

  /// A `)`.
  rParen,

  /// A `*`.
  asterisk,

  /// A `:`.
  colon,

  /// A `,`.
  comma,

  /// A `.`.
  dot,

  /// A `!`.
  exclamation,

  /// A `%`.
  percent,

  /// A `+`.
  plus,

  /// A `-`.
  minus,

  /// A `??`.
  elvis,

  /// A `?.`.
  elvisDot,

  /// A `&&`.
  and,

  /// A `||`.
  or,

  /// A `<=`.
  lte,

  /// A `>=`.
  gte,

  /// A `==`.
  equ,

  /// A `!=`.
  nequ,

  /// A decimal number.
  number,

  /// A hexadecimal number.
  hex,

  /// A string in quotes.
  string,

  /// A `?`.
  question,
}
