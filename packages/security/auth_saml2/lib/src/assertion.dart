/// A user's identity, from an IdP's response that a [Saml2Strategy] has
/// checked.
class Saml2Assertion {
  /// The assertion's `ID`.
  final String id;

  /// The IdP's entity ID.
  final String issuer;

  /// The user's identifier at the IdP: the `NameID` of the subject.
  final String nameId;

  /// The format of [nameId], such as `NameIdFormats.emailAddress`, if the IdP
  /// gives it.
  final String? nameIdFormat;

  /// The IdP's session, for single logout, if the IdP gives it.
  final String? sessionIndex;

  /// When the user signed in at the IdP.
  final DateTime? authnInstant;

  /// When the IdP's session ends, if it says.
  final DateTime? sessionNotOnOrAfter;

  /// The user's attributes, such as their email address, name or groups, by
  /// `Name`. Each attribute can have several values.
  final Map<String, List<String>> attributes;

  /// The request that the response answers, or `null` for an IdP-initiated
  /// login.
  final String? inResponseTo;

  /// Where the user was going when they were sent to sign in: a path on this
  /// site, from the `RelayState`, or `null`.
  final String? relayState;

  Saml2Assertion({
    required this.id,
    required this.issuer,
    required this.nameId,
    this.nameIdFormat,
    this.sessionIndex,
    this.authnInstant,
    this.sessionNotOnOrAfter,
    Map<String, List<String>> attributes = const {},
    this.inResponseTo,
    this.relayState,
  }) : attributes = Map<String, List<String>>.unmodifiable({
         for (final e in attributes.entries)
           e.key: List<String>.unmodifiable(e.value),
       });

  /// The first value of the attribute [name], or `null`.
  String? attribute(String name) {
    final values = attributes[name];
    return values == null || values.isEmpty ? null : values.first;
  }

  /// This assertion, with [relayState].
  Saml2Assertion withRelayState(String? relayState) => Saml2Assertion(
    id: id,
    issuer: issuer,
    nameId: nameId,
    nameIdFormat: nameIdFormat,
    sessionIndex: sessionIndex,
    authnInstant: authnInstant,
    sessionNotOnOrAfter: sessionNotOnOrAfter,
    attributes: attributes,
    inResponseTo: inResponseTo,
    relayState: relayState,
  );

  @override
  String toString() => 'Saml2Assertion($nameId from $issuer)';
}
