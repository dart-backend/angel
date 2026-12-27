import 'dart:collection';

import 'package:source_span/source_span.dart';

/// Something that a template declares.
abstract class JaelObject {
  /// Where it is declared.
  final FileSpan span;

  /// Where it is used.
  final usages = <SymbolUsage>[];

  /// The name it is declared with.
  String get name;

  /// Creates an object declared at [span].
  JaelObject(this.span);
}

/// A custom element, which an `<element>` declares.
class JaelCustomElement extends JaelObject {
  @override
  final String name;

  /// The names of its attributes, sorted.
  final attributes = SplayTreeSet<String>();

  /// Creates a custom element called [name].
  JaelCustomElement(this.name, FileSpan span) : super(span);
}

/// A variable, such as of a `<declare>`.
class JaelVariable extends JaelObject {
  @override
  final String name;

  /// Creates a variable called [name].
  JaelVariable(this.name, FileSpan span) : super(span);
}

/// A use of a [JaelObject].
class SymbolUsage {
  /// How it is used.
  final SymbolUsageType type;

  /// Where it is used.
  final FileSpan span;

  /// Creates a use at [span].
  SymbolUsage(this.type, this.span);
}

/// How a [JaelObject] is used.
enum SymbolUsageType {
  /// It is declared.
  definition,

  /// Its value is read.
  read,
}
