/// Thrown when something cannot be done through reflection, such as making an
/// instance of a type that is not a class.
class ReflectionException implements Exception {
  /// What went wrong.
  final String message;

  /// Creates an exception of [message].
  ReflectionException(this.message);

  @override
  String toString() => message;
}
