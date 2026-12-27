import 'package:source_span/source_span.dart';

/// A part of a parsed Jael template.
abstract class AstNode {
  /// Where this part is in the source.
  FileSpan get span;
}
