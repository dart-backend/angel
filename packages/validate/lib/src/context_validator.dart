import 'package:matcher/matcher.dart';

/// A [Matcher] directly invoked by `package:angel3_validate` to validate the context.
class ContextValidator extends Matcher {
  /// Whether the value of a key is valid, given all of the data.
  final bool Function(String, Map) validate;

  /// Describes why the value of a key is not valid.
  final Description Function(Description, String, Map) errorMessage;

  /// Creates a validator that checks a value with [validate].
  ContextValidator(this.validate, this.errorMessage);

  @override
  Description describe(Description description) => description;

  @override
  bool matches(item, Map matchState) => true;
}
