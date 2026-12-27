import 'package:xml/xml.dart';

import 'constants.dart';
import 'exception.dart';
import 'xml_util.dart';

/// The identity provider (IdP) that users sign in with, such as Okta,
/// Microsoft Entra ID, ADFS or Keycloak.
class IdentityProvider {
  /// The IdP's entity ID: the `Issuer` of its responses.
  final String entityId;

  /// Where users are sent to sign in, with the HTTP-Redirect binding.
  final Uri ssoUrl;

  /// Where logout requests are sent, with the HTTP-Redirect binding, for
  /// single logout; `null` if the IdP has no single logout.
  final Uri? sloUrl;

  /// Where logout responses are sent, if not to [sloUrl].
  final Uri? sloResponseUrl;

  /// Whether the IdP asks for signed `<AuthnRequest>`s: set
  /// `Saml2Options.signRequests` then.
  final bool wantAuthnRequestsSigned;

  /// The certificates whose keys may sign the IdP's responses, as PEM.
  ///
  /// List more than one while the IdP changes keys. Only these are trusted:
  /// a certificate inside a response is ignored.
  final List<String> signingCertificates;

  /// Describes the identity provider [entityId], whose certificates may be PEM
  /// or the bare base64 of its metadata.
  IdentityProvider({
    required this.entityId,
    required this.ssoUrl,
    required List<String> signingCertificates,
    this.sloUrl,
    this.sloResponseUrl,
    this.wantAuthnRequestsSigned = false,
  }) : signingCertificates = List.unmodifiable(
         signingCertificates.map(certificateToPem),
       ) {
    if (entityId.isEmpty) {
      throw ArgumentError.value(entityId, 'entityId', 'must not be empty');
    }
    if (this.signingCertificates.isEmpty) {
      throw ArgumentError.value(
        signingCertificates,
        'signingCertificates',
        'must list at least one certificate',
      );
    }
  }

  /// Reads the IdP's settings from its SAML metadata: the `entityID` of its
  /// `<EntityDescriptor>`, the HTTP-Redirect `<SingleSignOnService>` and
  /// `<SingleLogoutService>` of its `<IDPSSODescriptor>`, whether it wants
  /// signed requests, and the certificates of its signing
  /// `<KeyDescriptor>`s.
  ///
  /// Download the metadata over HTTPS, or from the IdP's admin console: it
  /// decides which keys are trusted.
  factory IdentityProvider.fromMetadata(String metadata) {
    final root = parseSamlXml(metadata).rootElement;
    if (!isElement(root, 'EntityDescriptor', Saml2Namespaces.metadata)) {
      throw Saml2Exception('The metadata is not an <EntityDescriptor>.');
    }
    final entityId = attributeOf(root, 'entityID');
    if (entityId == null || entityId.isEmpty) {
      throw Saml2Exception('The metadata has no entityID.');
    }
    final idp = requiredChild(
      root,
      'IDPSSODescriptor',
      Saml2Namespaces.metadata,
    );

    final sso = childrenNamed(
      idp,
      'SingleSignOnService',
      Saml2Namespaces.metadata,
    ).where((e) => attributeOf(e, 'Binding') == Saml2Bindings.httpRedirect);
    final location = sso.isEmpty ? null : attributeOf(sso.first, 'Location');
    if (location == null || location.isEmpty) {
      throw Saml2Exception(
        'The metadata has no HTTP-Redirect <SingleSignOnService>.',
      );
    }

    final slo = childrenNamed(
      idp,
      'SingleLogoutService',
      Saml2Namespaces.metadata,
    ).where((e) => attributeOf(e, 'Binding') == Saml2Bindings.httpRedirect);
    Uri? sloUrl;
    Uri? sloResponseUrl;
    if (slo.isNotEmpty) {
      final sloLocation = attributeOf(slo.first, 'Location');
      if (sloLocation != null && sloLocation.isNotEmpty) {
        sloUrl = Uri.parse(sloLocation);
      }
      final responseLocation = attributeOf(slo.first, 'ResponseLocation');
      if (responseLocation != null && responseLocation.isNotEmpty) {
        sloResponseUrl = Uri.parse(responseLocation);
      }
    }

    final certificates = <String>[];
    for (final key in childrenNamed(
      idp,
      'KeyDescriptor',
      Saml2Namespaces.metadata,
    )) {
      final use = attributeOf(key, 'use');
      if (use != null && use != 'signing') continue;
      certificates.addAll(
        key.descendantElements
            .where(
              (e) => isElement(e, 'X509Certificate', Saml2Namespaces.xmlDsig),
            )
            .map((e) => e.innerText),
      );
    }
    if (certificates.isEmpty) {
      throw Saml2Exception('The metadata has no signing certificate.');
    }

    return IdentityProvider(
      entityId: entityId,
      ssoUrl: Uri.parse(location),
      signingCertificates: certificates,
      sloUrl: sloUrl,
      sloResponseUrl: sloResponseUrl,
      wantAuthnRequestsSigned:
          attributeOf(idp, 'WantAuthnRequestsSigned') == 'true',
    );
  }
}
