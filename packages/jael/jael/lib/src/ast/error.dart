import 'package:source_span/source_span.dart';

/// A problem in a template.
class JaelError extends Error {
  /// How serious the problem is.
  final JaelErrorSeverity severity;

  /// What the problem is.
  final String message;

  /// Where the problem is in the source.
  final FileSpan span;

  /// Creates an error at [span].
  JaelError(this.severity, this.message, this.span);

  @override
  String toString() {
    var label = severity == JaelErrorSeverity.warning ? 'warning' : 'error';
    return '$label: ${span.start.toolString}: $message\n${span.highlight(color: true)}';
  }
}

/// How serious a [JaelError] is.
enum JaelErrorSeverity {
  /// The template may not do what was meant.
  warning,

  /// The template is not valid.
  error,
}
