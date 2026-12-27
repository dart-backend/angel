/// The various types of OAuth2 authorization tokens.
abstract class AuthorizationTokenType {
  /// The types of tokens: `bearer`, which whoever holds it may use (RFC 6750),
  /// and `mac`, whose key signs each request.
  static const String bearer = 'bearer', mac = 'mac';
}
