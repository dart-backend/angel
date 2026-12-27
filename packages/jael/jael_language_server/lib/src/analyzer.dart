import 'package:jael3/jael3.dart';
import 'package:logging/logging.dart';
import 'package:belatuk_symbol_table/belatuk_symbol_table.dart';

import 'object.dart';

/// A [Parser] that also checks a template, and finds its variables and custom
/// elements.
class Analyzer extends Parser {
  /// Logs the errors.
  final Logger logger;

  /// Creates an analyzer of the tokens of a scanner.
  Analyzer(super.scanner, this.logger);

  //@override
  //final errors = <JaelError>[];

  SymbolTable<JaelObject>? _scope = SymbolTable<JaelObject>();

  /// The custom elements that the template declares.
  var allDefinitions = <Variable<JaelObject>>[];

  /// The scope around the current one, or the current one if there is none.
  SymbolTable<JaelObject>? get parentScope =>
      _scope!.isRoot ? _scope : _scope!.parent;

  /// The scope of the element being parsed.
  SymbolTable<JaelObject>? get scope => _scope;

  /// Whether [element] has the attribute [name] with a value. Adds an error if
  /// not.
  bool ensureAttributeIsPresent(Element element, String name) {
    if (element.getAttribute(name)?.value == null) {
      addError(
        JaelError(
          JaelErrorSeverity.error,
          'Missing required attribute `$name`.',
          element.span,
        ),
      );
      return false;
    }
    return true;
  }

  /// Adds [e] to the errors, and logs it.
  void addError(JaelError e) {
    errors.add(e);
    logger.severe(e.message, e.span.highlight());
  }

  /// Whether the attribute [name] of [element] is a string literal. Adds a
  /// warning if not.
  bool ensureAttributeIsConstantString(Element element, String name) {
    var a = element.getAttribute(name);
    if (a?.value is! StringLiteral || a?.value == null) {
      var e = JaelError(
        JaelErrorSeverity.warning,
        '`$name` attribute should be a constant string literal.',
        a?.span ?? element.tagName.span,
      );
      addError(e);
      return false;
    }

    return true;
  }

  /// Declares [object] in [scope], or adds an error and returns `null` if its
  /// name is taken there.
  Variable<JaelObject>? _declare(
    SymbolTable<JaelObject> scope,
    JaelObject object, {
    bool constant = false,
  }) {
    try {
      return scope.create(object.name, value: object, constant: constant);
    } on StateError catch (e) {
      addError(JaelError(JaelErrorSeverity.error, e.message, object.span));
      return null;
    }
  }

  @override
  Element? parseElement() {
    try {
      _scope = _scope!.createChild();
      var element = super.parseElement();
      if (element == null) return null;

      // Check if any custom element exists.
      _scope!
          .resolve(element.tagName.name)
          ?.value
          ?.usages
          .add(SymbolUsage(SymbolUsageType.read, element.span));

      // Validate attrs
      var forEach = element.getAttribute('for-each');
      if (forEach != null) {
        var asAttr = element.getAttribute('as');
        if (asAttr != null) {
          if (ensureAttributeIsConstantString(element, 'as')) {
            var asName = (asAttr.value as StringLiteral).value;
            _declare(
              _scope!,
              JaelVariable(asName, asAttr.span),
              constant: true,
            );
          }
        }

        if (forEach.value == null) {
          addError(
            JaelError(
              JaelErrorSeverity.error,
              'Missing value for `for-each` directive.',
              forEach.span,
            ),
          );
        }
      }

      var iff = element.getAttribute('if');
      if (iff != null) {
        if (iff.value == null) {
          addError(
            JaelError(
              JaelErrorSeverity.error,
              'Missing value for `if` directive.',
              iff.span,
            ),
          );
        }
      }

      // Validate the tag itself
      if (element is RegularElement) {
        if (element.tagName.name == 'block') {
          ensureAttributeIsConstantString(element, 'name');
          //logger.info('Found <block> at ${element.span.start.toolString}');
        } else if (element.tagName.name == 'case') {
          ensureAttributeIsPresent(element, 'value');
          //logger.info('Found <case> at ${element.span.start.toolString}');
        } else if (element.tagName.name == 'declare') {
          if (element.attributes.isEmpty) {
            addError(
              JaelError(
                JaelErrorSeverity.warning,
                '`declare` directive does not define any new symbols.',
                element.tagName.span,
              ),
            );
          } else {
            for (var attr in element.attributes) {
              _declare(_scope!, JaelVariable(attr.name, attr.span));
            }
          }
        } else if (element.tagName.name == 'element') {
          if (ensureAttributeIsConstantString(element, 'name')) {
            var nameCtx = element.getAttribute('name')!.value as StringLiteral;
            var name = nameCtx.value;
            //logger.info(
            //    'Found custom element $name at ${element.span.start.toolString}');
            var symbol = _declare(
              parentScope!,
              JaelCustomElement(name, element.tagName.span),
              constant: true,
            );
            if (symbol != null) allDefinitions.add(symbol);
          }
        } else if (element.tagName.name == 'extend') {
          ensureAttributeIsConstantString(element, 'src');
          //logger.info('Found <extend> at ${element.span.start.toolString}');
        }
      } else if (element is SelfClosingElement) {
        if (element.tagName.name == 'include') {
          //logger.info('Found <include> at ${element.span.start.toolString}');
          ensureAttributeIsConstantString(element, 'src');
        }
      }

      return element;
    } finally {
      _scope = _scope!.parent;
    }
  }

  @override
  Expression? parseExpression(int precedence) {
    var expr = super.parseExpression(precedence);
    if (expr == null) return null;

    if (expr is Identifier) {
      var ref = _scope!.resolve(expr.name);
      ref?.value?.usages.add(SymbolUsage(SymbolUsageType.read, expr.span));
    }

    return expr;
  }
}
