import 'package:source_span/source_span.dart';

import 'ast_node.dart';
import 'element.dart';
import 'identifier.dart';
import 'string.dart';
import 'token.dart';

/// A parsed Jael template.
class Document extends AstNode {
  /// The `<!doctype>`, if the template has one.
  final Doctype? doctype;

  /// The element that holds all others.
  final Element root;

  /// Creates a template of the element [root].
  Document(this.doctype, this.root);

  @override
  FileSpan get span {
    if (doctype == null) return root.span;
    return doctype!.span.expand(root.span);
  }
}

/// An HTML comment, `<!-- ... -->`, which is not rendered.
class HtmlComment extends ElementChild {
  /// The whole comment.
  final Token htmlComment;

  /// Creates a comment.
  HtmlComment(this.htmlComment);

  @override
  FileSpan get span => htmlComment.span;
}

/// Text in an element.
class Text extends ElementChild {
  /// The text.
  final Token text;

  /// Creates a text.
  Text(this.text);

  @override
  FileSpan get span => text.span;
}

/// The `<!doctype>` of a template.
class Doctype extends AstNode {
  /// The `<`, the `!doctype` and the `>`.
  final Token lt, doctype, gt;

  /// The word `html`.
  final Identifier html;

  /// The word `public`, if it is given.
  final Identifier? public;

  /// The public name and the URL after [public], if they are given.
  final StringLiteral? name, url;

  /// Creates a doctype.
  Doctype(
    this.lt,
    this.doctype,
    this.html,
    this.public,
    this.name,
    this.url,
    this.gt,
  );

  @override
  FileSpan get span {
    if (public == null || name == null || url == null) {
      return lt.span.expand(doctype.span).expand(html.span).expand(gt.span);
    }
    return lt.span
        .expand(doctype.span)
        .expand(html.span)
        .expand(public!.span)
        .expand(name!.span)
        .expand(url!.span)
        .expand(gt.span);
  }
}
