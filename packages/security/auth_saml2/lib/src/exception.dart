/// Thrown when a SAML message is refused, or cannot be read.
///
/// The [message] says why, for the application's log: don't show it to the
/// user, as it can help an attacker.
class Saml2Exception implements Exception {
  /// Why the message was refused.
  final String message;

  /// Creates an exception of [message].
  Saml2Exception(this.message);

  @override
  String toString() => 'Saml2Exception: $message';
}
