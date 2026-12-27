import 'package:collection/collection.dart' show IterableExtension;
import 'package:source_span/source_span.dart';

import 'ast_node.dart';
import 'attribute.dart';
import 'identifier.dart';
import 'token.dart';

/// What an [Element] can hold: another element, text, an `Interpolation` or a
/// comment.
abstract class ElementChild extends AstNode {}

/// Text in an element.
///
/// The parser creates a `Text` instead.
class TextNode extends ElementChild {
  /// The text.
  final Token text;

  /// Creates a text.
  TextNode(this.text);

  @override
  FileSpan get span => text.span;
}

/// An HTML element, or a directive such as `<include>`.
abstract class Element extends ElementChild {
  /// The names of the elements that have no closing tag.
  static const List<String> selfClosing = [
    'include',
    'base',
    'basefont',
    'frame',
    'link',
    'meta',
    'area',
    'br',
    'col',
    'hr',
    'img',
    'input',
    'param',
  ];

  /// The name of the element.
  Identifier get tagName;

  /// The attributes, in the order of the source.
  Iterable<Attribute> get attributes;

  /// The contents of the element.
  Iterable<ElementChild> get children;

  /// The first attribute called [name], or `null` if there is none.
  Attribute? getAttribute(String name) =>
      attributes.firstWhereOrNull((a) => a.name == name);
}

/// An element without contents and without a closing tag, such as `<br>` or
/// `<img />`.
class SelfClosingElement extends Element {
  /// The `/` before the `>`, if there is one.
  final Token? slash;

  /// The `<` and the `>`.
  final Token lt, gt;

  @override
  final Identifier tagName;

  @override
  final Iterable<Attribute> attributes;

  @override
  Iterable<ElementChild> get children => [];

  /// Creates an element called [tagName].
  SelfClosingElement(
    this.lt,
    this.tagName,
    this.attributes,
    this.slash,
    this.gt,
  );

  @override
  FileSpan get span {
    var start = attributes.fold<FileSpan>(
      lt.span.expand(tagName.span),
      (out, a) => out.expand(a.span),
    );
    return slash != null
        ? start.expand(slash!.span).expand(gt.span)
        : start.expand(gt.span);
  }
}

/// An element with a closing tag, such as `<p>text</p>`.
class RegularElement extends Element {
  /// The `>` of the closing tag.
  final Token? gt2;

  /// The `<` and `/` of the closing tag, and the `<` and `>` of the opening tag.
  final Token lt2, slash, lt, gt;

  @override
  final Identifier tagName;

  /// The name in the closing tag.
  final Identifier tagName2;
  @override
  final Iterable<Attribute> attributes;
  @override
  final Iterable<ElementChild> children;

  /// Creates an element called [tagName], with [children].
  RegularElement(
    this.lt,
    this.tagName,
    this.attributes,
    this.gt,
    this.children,
    this.lt2,
    this.slash,
    this.tagName2,
    this.gt2,
  );

  @override
  FileSpan get span {
    var openingTag = attributes
        .fold<FileSpan>(
          lt.span.expand(tagName.span),
          (out, a) => out.expand(a.span),
        )
        .expand(gt.span);

    if (gt2 == null) return openingTag;

    return children
        .fold<FileSpan>(openingTag, (out, c) => out.expand(c.span))
        .expand(lt2.span)
        .expand(slash.span)
        .expand(tagName2.span)
        .expand(gt2!.span);
  }
}
