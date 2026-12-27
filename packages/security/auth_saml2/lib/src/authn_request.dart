import 'dart:math';

import 'package:xml/xml.dart';

import 'constants.dart';
import 'options.dart';
import 'redirect_binding.dart';

final _random = Random.secure();

/// A new message ID: an XML name, with 160 random bits.
String newSamlId() =>
    '_${List.generate(20, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';

/// A SAML `<AuthnRequest>`, asking the IdP to sign a user in.
class AuthnRequest {
  /// The request's `ID`, which the response's `InResponseTo` must name.
  final String id;

  /// When the request was made, in UTC.
  final DateTime issueInstant;

  /// The options of the strategy that makes the request.
  final Saml2Options options;

  /// Creates a request, by default with a new random [id], made now.
  AuthnRequest(this.options, {String? id, DateTime? issueInstant})
    : id = id ?? newSamlId(),
      issueInstant = (issueInstant ?? DateTime.now()).toUtc();

  /// The request as XML.
  String toXml() {
    final builder = XmlNodeBuilder();
    final instant = issueInstant
        .copyWith(millisecond: 0, microsecond: 0)
        .toIso8601String();
    builder.element(
      'samlp:AuthnRequest',
      namespaceUris: {
        'samlp': Saml2Namespaces.protocol,
        'saml': Saml2Namespaces.assertion,
      },
      attributes: {
        'ID': id,
        'Version': '2.0',
        'IssueInstant': instant,
        'Destination': '${options.idp.ssoUrl}',
        'AssertionConsumerServiceURL': '${options.acsUrl}',
        'ProtocolBinding': Saml2Bindings.httpPost,
        if (options.forceAuthn) 'ForceAuthn': 'true',
      },
      nest: () {
        builder.element('saml:Issuer', nest: options.spEntityId);
        if (options.nameIdFormat != null) {
          builder.element(
            'samlp:NameIDPolicy',
            attributes: {
              'Format': options.nameIdFormat!,
              'AllowCreate': 'true',
            },
          );
        }
      },
    );
    return builder.buildDocument().toXmlString();
  }

  /// The IdP's sign-in URL, with this request in the HTTP-Redirect binding:
  /// deflated, base64-encoded, as `SAMLRequest`, with [relayState], and
  /// signed if [Saml2Options.signRequests] is set.
  Uri redirectUrl({String? relayState}) => redirectUrlOf(
    options,
    options.idp.ssoUrl,
    'SAMLRequest',
    toXml(),
    relayState: relayState,
  );
}

/// [target] with [xml], a message of this application, in the HTTP-Redirect
/// binding, signed as [options] say.
Uri redirectUrlOf(
  Saml2Options options,
  Uri target,
  String parameter,
  String xml, {
  String? relayState,
}) => redirectUrl(
  target,
  parameter,
  xml,
  relayState: relayState,
  signingKey: options.signRequests ? options.spCredentials : null,
  signatureAlgorithm: options.requestSignatureAlgorithm,
);
