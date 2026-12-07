import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:xml/xml.dart';

import 'constants.dart';
import 'options.dart';

final _random = Random.secure();

/// A new message ID: an XML name, with 160 random bits.
String newSamlId() =>
    '_${List.generate(20, (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';

/// A SAML `<AuthnRequest>`, asking the IdP to sign a user in.
class AuthnRequest {
  /// The request's `ID`, which the response's `InResponseTo` must name.
  final String id;

  final DateTime issueInstant;

  final Saml2Options options;

  AuthnRequest(this.options, {String? id, DateTime? issueInstant})
    : id = id ?? newSamlId(),
      issueInstant = (issueInstant ?? DateTime.now()).toUtc();

  /// The request as XML.
  String toXml() {
    final builder = XmlBuilder();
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
  /// deflated, base64-encoded, as `SAMLRequest`, and with [relayState].
  Uri redirectUrl({String? relayState}) {
    final deflated = ZLibCodec(
      raw: true,
      level: 9,
    ).encode(utf8.encode(toXml()));
    final sso = options.idp.ssoUrl;
    return sso.replace(
      queryParameters: {
        ...sso.queryParameters,
        'SAMLRequest': base64.encode(deflated),
        'RelayState': ?relayState,
      },
    );
  }
}
