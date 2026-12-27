import 'dart:convert';

import 'package:belatuk_code_buffer/belatuk_code_buffer.dart';
import 'package:collection/collection.dart' show IterableExtension;
//import 'package:source_span/source_span.dart';
import 'package:belatuk_symbol_table/belatuk_symbol_table.dart';

import 'ast/ast.dart';
import 'members.dart';
import 'text/parser.dart';
import 'text/scanner.dart';

/// Parses a Jael document.
Document? parseDocument(
  String text, {
  sourceUrl,
  bool asDSX = false,
  void Function(JaelError error)? onError,
}) {
  var scanner = scan(text, sourceUrl: sourceUrl, asDSX: asDSX);

  //scanner.tokens.forEach(print);

  if (scanner.errors.isNotEmpty && onError != null) {
    scanner.errors.forEach(onError);
  } else if (scanner.errors.isNotEmpty) {
    throw scanner.errors.first;
  }

  var parser = Parser(scanner, asDSX: asDSX);
  var doc = parser.parseDocument();

  if (parser.errors.isNotEmpty && onError != null) {
    parser.errors.forEach(onError);
  } else if (parser.errors.isNotEmpty) {
    throw parser.errors.first;
  }

  return doc;
}

/// Renders a [Document] as HTML.
class Renderer {
  /// Creates a renderer, which has no state of its own.
  const Renderer();

  /// Render an error page.
  static void errorDocument(Iterable<JaelError> errors, CodeBuffer buf) {
    buf
      ..writeln('<!DOCTYPE html>')
      ..writeln('<html lang="en">')
      ..indent()
      ..writeln('<head>')
      ..indent()
      ..writeln(
        '<meta name="viewport" content="width=device-width, initial-scale=1">',
      )
      ..writeln('<title>${errors.length} Error(s)</title>')
      ..outdent()
      ..writeln('</head>')
      ..writeln('<body>')
      ..writeln('<h1>${errors.length} Error(s)</h1>')
      ..writeln('<ul>')
      ..indent();

    for (var error in errors) {
      var type = error.severity == JaelErrorSeverity.warning
          ? 'warning'
          : 'error';
      buf
        ..writeln('<li>')
        ..indent()
        ..writeln(
          '<b>$type:</b> ${error.span.start.toolString}: ${error.message}',
        )
        ..writeln('<br>')
        ..writeln(
          '<span style="color: red;">${htmlEscape.convert(error.span.highlight(color: false)).replaceAll('\n', '<br>')}</span>',
        )
        ..outdent()
        ..writeln('</li>');
    }

    buf
      ..outdent()
      ..writeln('</ul>')
      ..writeln('</body>')
      ..writeln('</html>');
  }

  /// Renders a [document] into the [buffer] as HTML.
  ///
  /// If [strictResolution] is `false` (default: `true`), then undefined identifiers will return `null`
  /// instead of throwing.
  ///
  /// A member of a value, `{{ user.name }}`, is read by [memberResolver], if
  /// it knows it, or else as [readMember] reads it: a key of a `Map`, a
  /// common member of a core type, or a key of the value's `toJson()`.
  void render(
    Document document,
    CodeBuffer buffer,
    SymbolTable scope, {
    bool strictResolution = true,
    MemberResolver? memberResolver,
  }) {
    // A scope of its own, so that the same [scope] may be rendered again.
    scope = scope.createChild()
      ..create('!strict!', value: strictResolution != false)
      ..create(jsonCacheKey, value: Expando<Object>('toJson'));
    if (memberResolver != null) {
      scope.create(memberResolverKey, value: memberResolver);
    }

    if (document.doctype != null) _writeln(buffer, document.doctype!.span.text);
    renderElement(
      document.root,
      buffer,
      scope,
      document.doctype?.public == null,
    );
  }

  /// Renders [element], or runs it if it is a directive or a custom element.
  ///
  /// With [html5], a tag that closes itself ends in `>`, and otherwise in `/>`.
  void renderElement(
    Element element,
    CodeBuffer buffer,
    SymbolTable scope,
    bool html5,
  ) {
    var childScope = scope.createChild();

    if (element.attributes.any((a) => a.name == 'for-each')) {
      renderForeach(element, buffer, childScope, html5);
      return;
    } else if (element.attributes.any((a) => a.name == 'if')) {
      renderIf(element, buffer, childScope, html5);
      return;
    } else if (element.tagName.name == 'declare') {
      renderDeclare(element, buffer, childScope, html5);
      return;
    } else if (element.tagName.name == 'switch') {
      renderSwitch(element, buffer, childScope, html5);
      return;
    } else if (element.tagName.name == 'element') {
      registerCustomElement(element, buffer, childScope, html5);
      return;
    } else {
      var customElementValue = scope
          .resolve(customElementName(element.tagName.name))
          ?.value;

      if (customElementValue is Element) {
        renderCustomElement(element, buffer, childScope, html5);
        return;
      }
    }

    buffer
      ..write('<')
      ..write(element.tagName.name);

    for (var attribute in element.attributes) {
      var value = attribute.value?.compute(childScope);

      if (value == false || value == null) continue;

      buffer.write(' ${attribute.name}');

      if (value == true) {
        continue;
      } else {
        buffer.write('="');
      }

      String msg;

      if (value is Iterable) {
        msg = value.join(' ');
      } else if (value is Map) {
        msg = value.keys.fold<StringBuffer>(StringBuffer(), (buf, k) {
          var v = value[k];
          if (v == null) return buf;
          return buf..write('$k: $v;');
        }).toString();
      } else {
        msg = value.toString();
      }

      buffer.write(attribute.isRaw ? msg : htmlEscape.convert(msg));
      buffer.write('"');
    }

    if (element is SelfClosingElement) {
      if (html5) {
        _writeln(buffer, '>');
      } else {
        _writeln(buffer, '/>');
      }
    } else {
      _writeln(buffer, '>');
      buffer.indent();

      for (var i = 0; i < element.children.length; i++) {
        var child = element.children.elementAt(i);
        renderElementChild(
          element,
          child,
          buffer,
          childScope,
          html5,
          i,
          element.children.length,
        );
      }

      _endLine(buffer);
      buffer.outdent();
      _writeln(buffer, '</${element.tagName.name}>');
    }
  }

  /// Renders [element] once for each item of its `for-each`.
  ///
  /// The item is called `item`, or as `as` says, and its index `i`, or as
  /// `index-as` says.
  void renderForeach(
    Element element,
    CodeBuffer buffer,
    SymbolTable scope,
    bool html5,
  ) {
    var attribute = element.attributes.singleWhere((a) => a.name == 'for-each');
    if (attribute.value == null) return;

    var asAttribute = element.attributes.firstWhereOrNull(
      (a) => a.name == 'as',
    );
    var indexAsAttribute = element.attributes.firstWhereOrNull(
      (a) => a.name == 'index-as',
    );
    var alias = asAttribute?.value?.compute(scope)?.toString() ?? 'item';
    var indexAs = indexAsAttribute?.value?.compute(scope)?.toString() ?? 'i';
    var otherAttributes = element.attributes.where(
      (a) => a.name != 'for-each' && a.name != 'as' && a.name != 'index-as',
    );
    late Element strippedElement;

    if (element is SelfClosingElement) {
      strippedElement = SelfClosingElement(
        element.lt,
        element.tagName,
        otherAttributes,
        element.slash,
        element.gt,
      );
    } else if (element is RegularElement) {
      strippedElement = RegularElement(
        element.lt,
        element.tagName,
        otherAttributes,
        element.gt,
        element.children,
        element.lt2,
        element.slash,
        element.tagName2,
        element.gt2,
      );
    }

    var i = 0;
    for (var item in attribute.value!.compute(scope)) {
      var childScope = scope.createChild(values: {alias: item, indexAs: i++});
      renderElement(strippedElement, buffer, childScope, html5);
    }
  }

  /// Renders [element] if the value of its `if` is `true`.
  void renderIf(
    Element element,
    CodeBuffer buffer,
    SymbolTable scope,
    bool html5,
  ) {
    var attribute = element.attributes.singleWhere((a) => a.name == 'if');

    var vv = attribute.value!.compute(scope);

    if (scope.resolve('!strict!')?.value == false) {
      vv = vv == true;
    }

    var v = vv as bool;

    if (!v) return;

    var otherAttributes = element.attributes.where((a) => a.name != 'if');
    late Element strippedElement;

    if (element is SelfClosingElement) {
      strippedElement = SelfClosingElement(
        element.lt,
        element.tagName,
        otherAttributes,
        element.slash,
        element.gt,
      );
    } else if (element is RegularElement) {
      strippedElement = RegularElement(
        element.lt,
        element.tagName,
        otherAttributes,
        element.gt,
        element.children,
        element.lt2,
        element.slash,
        element.tagName2,
        element.gt2,
      );
    }

    renderElement(strippedElement, buffer, scope, html5);
  }

  /// Renders the contents of a `<declare>`, with its attributes as constants.
  void renderDeclare(
    Element element,
    CodeBuffer buffer,
    SymbolTable scope,
    bool html5,
  ) {
    for (var attribute in element.attributes) {
      scope.create(
        attribute.name,
        value: attribute.value?.compute(scope),
        constant: true,
      );
    }

    for (var i = 0; i < element.children.length; i++) {
      var child = element.children.elementAt(i);
      renderElementChild(
        element,
        child,
        buffer,
        scope,
        html5,
        i,
        element.children.length,
      );
    }
  }

  /// Renders the contents of the first `<case>` of a `<switch>` that has its
  /// value, or else of its `<default>`.
  void renderSwitch(
    Element element,
    CodeBuffer buffer,
    SymbolTable scope,
    bool html5,
  ) {
    var value = element.attributes
        .firstWhereOrNull((a) => a.name == 'value')
        ?.value
        ?.compute(scope);

    var cases = element.children.whereType<Element>().where(
      (c) => c.tagName.name == 'case',
    );

    for (var child in cases) {
      var comparison = child.attributes
          .firstWhereOrNull((a) => a.name == 'value')
          ?.value
          ?.compute(scope);
      if (comparison == value) {
        for (var i = 0; i < child.children.length; i++) {
          var c = child.children.elementAt(i);
          renderElementChild(
            element,
            c,
            buffer,
            scope,
            html5,
            i,
            child.children.length,
          );
        }

        return;
      }
    }

    var defaultCase = element.children.firstWhereOrNull(
      (c) => c is Element && c.tagName.name == 'default',
    ) as Element?;
    if (defaultCase != null) {
      for (var i = 0; i < defaultCase.children.length; i++) {
        var child = defaultCase.children.elementAt(i);
        renderElementChild(
          element,
          child,
          buffer,
          scope,
          html5,
          i,
          defaultCase.children.length,
        );
      }
    }
  }

  /// Renders [child], which is number [index] of the [total] children of
  /// [parent].
  void renderElementChild(
    Element parent,
    ElementChild child,
    CodeBuffer buffer,
    SymbolTable scope,
    bool html5,
    int index,
    int total,
  ) {
    if (child is Text && parent.tagName.name != 'textarea') {
      if (index == 0) {
        buffer.write(child.span.text.trimLeft());
      } else if (index == total - 1) {
        buffer.write(child.span.text.trimRight());
      } else {
        buffer.write(child.span.text);
      }
    } else if (child is Interpolation) {
      var value = child.expression.compute(scope);

      if (value != null) {
        if (child.isRaw) {
          buffer.write(value);
        } else {
          buffer.write(htmlEscape.convert(value.toString()));
        }
      }
    } else if (child is Element) {
      _endLine(buffer);
      renderElement(child, buffer, scope, html5);
    }
  }

  /// The name in the scope of the custom element [name].
  static String customElementName(String name) => 'elements@$name';

  /// The line of each buffer that the renderer ended last, by which
  /// [_endLine] tells whether a line is open: [CodeBuffer.writeln] adds a
  /// blank line when none is, and the buffer does not tell.
  static final Expando<CodeBufferLine> _endedLines = Expando();

  /// Writes [text] to the current line, and ends it.
  static void _writeln(CodeBuffer buffer, Object text) {
    buffer.writeln(text);
    _endedLines[buffer] = buffer.lastLine;
  }

  /// Ends the current line, if one is open: if text was written to the
  /// buffer after the line the renderer ended last.
  static void _endLine(CodeBuffer buffer) {
    var last = buffer.lastLine;
    if (last != null && !identical(last, _endedLines[buffer])) {
      buffer.writeln();
      _endedLines[buffer] = buffer.lastLine;
    }
  }

  /// Declares the custom element of an `<element>`.
  ///
  /// Throws a [JaelError] if it closes itself, has no name, or its name is
  /// taken.
  void registerCustomElement(
    Element element,
    CodeBuffer buffer,
    SymbolTable scope,
    bool html5,
  ) {
    if (element is! RegularElement) {
      throw JaelError(
        JaelErrorSeverity.error,
        'Custom elements cannot be self-closing.',
        element.span,
      );
    }

    var name = element.getAttribute('name')?.value?.compute(scope)?.toString();

    if (name == null) {
      throw JaelError(
        JaelErrorSeverity.error,
        "Attribute 'name' is required when registering a custom element.",
        element.tagName.span,
      );
    }

    try {
      var p = scope.isRoot ? scope : scope.parent!;
      p.create(customElementName(name), value: element, constant: true);
    } on StateError {
      throw JaelError(
        JaelErrorSeverity.error,
        "Cannot re-define element '$name' in this scope.",
        element.getAttribute('name')!.span,
      );
    }
  }

  /// Renders a custom element, in a `<div>` or the element that `as` names, or
  /// in none if `as` is `false`.
  ///
  /// Attributes that start with `@` are given to it as constants.
  void renderCustomElement(
    Element element,
    CodeBuffer buffer,
    SymbolTable scope,
    bool html5,
  ) {
    var template =
        scope.resolve(customElementName(element.tagName.name))!.value
            as RegularElement?;
    var renderAs = element.getAttribute('as')?.value?.compute(scope);
    var attrs = element.attributes.where((a) => a.name != 'as');

    for (var attribute in attrs) {
      if (attribute.name.startsWith('@')) {
        scope.create(
          attribute.name.substring(1),
          value: attribute.value?.compute(scope),
          constant: true,
        );
      }
    }

    if (renderAs == false) {
      for (var i = 0; i < template!.children.length; i++) {
        var child = template.children.elementAt(i);
        renderElementChild(
          element,
          child,
          buffer,
          scope,
          html5,
          i,
          element.children.length,
        );
      }
    } else {
      var tagName = renderAs?.toString() ?? 'div';

      var syntheticElement = RegularElement(
        template!.lt,
        SyntheticIdentifier(tagName),
        element.attributes.where(
          (a) => a.name != 'as' && !a.name.startsWith('@'),
        ),
        template.gt,
        template.children,
        template.lt2,
        template.slash,
        SyntheticIdentifier(tagName),
        template.gt2,
      );

      renderElement(syntheticElement, buffer, scope, html5);
    }
  }
}
