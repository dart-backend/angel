import 'package:xml/xml.dart';

import 'constants.dart';
import 'identity_provider.dart';

/// How a [Saml2Strategy] signs users in: this application, the service
/// provider (SP), and the [idp] it trusts.
class Saml2Options {
  /// This application's entity ID, as registered at the IdP. It is the
  /// `Issuer` of its requests, and the `Audience` its assertions must name.
  final String spEntityId;

  /// The assertion consumer service (ACS) URL: the route that receives the
  /// IdP's responses, as a `POST`. Responses must name it as their
  /// `Destination` and `Recipient`.
  final Uri acsUrl;

  /// The identity provider that users sign in with.
  final IdentityProvider idp;

  /// The `NameID` format to ask the IdP for, such as
  /// [NameIdFormats.emailAddress], or `null` to let it choose.
  final String? nameIdFormat;

  /// Whether to ask the IdP to sign the user in again, even if they have a
  /// session there.
  final bool forceAuthn;

  /// Whether the `<Assertion>` must be signed. A response must always have a
  /// valid signature, on the `<Response>` or on the `<Assertion>`.
  final bool wantAssertionsSigned;

  /// Whether the `<Response>` must be signed.
  final bool wantResponseSigned;

  /// Whether to accept a response that answers no request of this
  /// application: an "IdP-initiated" login, as from a tile in the IdP's
  /// portal. Off by default, as such a response can be replayed into another
  /// user's browser: allow it only if your IdP's portal needs it.
  final bool allowIdpInitiated;

  /// How far the clocks of this server and the IdP's may differ.
  final Duration clockSkew;

  /// How long a request waits for its response: the lifetime of the cookie
  /// that keeps it in the browser that started the login.
  final Duration requestLifetime;

  /// The signature algorithms accepted, by URI.
  final Set<String> allowedSignatureAlgorithms;

  /// The digest algorithms accepted, by URI.
  final Set<String> allowedDigestAlgorithms;

  /// The largest `SAMLResponse` accepted, in bytes of base64.
  final int maxResponseLength;

  Saml2Options({
    required this.spEntityId,
    required this.acsUrl,
    required this.idp,
    this.nameIdFormat,
    this.forceAuthn = false,
    this.wantAssertionsSigned = false,
    this.wantResponseSigned = false,
    this.allowIdpInitiated = false,
    this.clockSkew = const Duration(minutes: 2),
    this.requestLifetime = const Duration(minutes: 10),
    this.allowedSignatureAlgorithms = SignatureAlgorithms.secure,
    this.allowedDigestAlgorithms = DigestAlgorithms.secure,
    this.maxResponseLength = 512 * 1024,
  }) {
    if (spEntityId.isEmpty) {
      throw ArgumentError.value(spEntityId, 'spEntityId', 'must not be empty');
    }
    if (!acsUrl.isAbsolute) {
      throw ArgumentError.value(acsUrl, 'acsUrl', 'must be an absolute URL');
    }
  }

  /// This application's SAML metadata, for the IdP's administrator: its
  /// entity ID and ACS URL, and what it asks of assertions.
  String spMetadata() {
    final builder = XmlBuilder()..processing('xml', 'version="1.0"');
    builder.element(
      'md:EntityDescriptor',
      namespaceUris: {'md': Saml2Namespaces.metadata},
      attributes: {'entityID': spEntityId},
      nest: () {
        builder.element(
          'md:SPSSODescriptor',
          attributes: {
            'AuthnRequestsSigned': 'false',
            'WantAssertionsSigned': '$wantAssertionsSigned',
            'protocolSupportEnumeration': Saml2Namespaces.protocol,
          },
          nest: () {
            if (nameIdFormat != null) {
              builder.element('md:NameIDFormat', nest: nameIdFormat);
            }
            builder.element(
              'md:AssertionConsumerService',
              attributes: {
                'Binding': Saml2Bindings.httpPost,
                'Location': '$acsUrl',
                'index': '0',
                'isDefault': 'true',
              },
            );
          },
        );
      },
    );
    return builder.buildDocument().toXmlString(pretty: true);
  }
}
