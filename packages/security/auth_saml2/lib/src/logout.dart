import 'dart:convert';

import 'package:xml/xml.dart';

import 'authn_request.dart';
import 'constants.dart';
import 'encryption.dart';
import 'exception.dart';
import 'options.dart';
import 'redirect_binding.dart';
import 'signature.dart';
import 'store.dart';
import 'xml_util.dart';

/// Status codes of a `<LogoutResponse>`.
abstract final class LogoutStatus {
  /// The user was logged out.
  static const success = statusSuccess;

  /// The application that was asked failed.
  static const responder = 'urn:oasis:names:tc:SAML:2.0:status:Responder';

  /// The request was wrong.
  static const requester = 'urn:oasis:names:tc:SAML:2.0:status:Requester';
}

/// The user's session at the IdP: what a `<LogoutRequest>` names, from the
/// assertion they signed in with.
///
/// Keep it with the user's session, as [toJson], to log them out of the IdP
/// with `Saml2Strategy.logoutUrl`.
class Saml2Subject {
  /// The user's `NameID`.
  final String nameId;

  /// The format of [nameId], if the IdP gave it.
  final String? nameIdFormat;

  /// The `NameQualifier` of [nameId], if the IdP gave it.
  final String? nameQualifier;

  /// The `SPNameQualifier` of [nameId], if the IdP gave it.
  final String? spNameQualifier;

  /// The IdP's session, from the assertion's `<AuthnStatement>`.
  final String? sessionIndex;

  /// Creates a subject. `Saml2Assertion.subject` gives that of a login.
  const Saml2Subject({
    required this.nameId,
    this.nameIdFormat,
    this.nameQualifier,
    this.spNameQualifier,
    this.sessionIndex,
  });

  /// Reads a subject of [toJson].
  factory Saml2Subject.fromJson(Map<String, dynamic> json) => Saml2Subject(
    nameId: json['nameId'] as String,
    nameIdFormat: json['nameIdFormat'] as String?,
    nameQualifier: json['nameQualifier'] as String?,
    spNameQualifier: json['spNameQualifier'] as String?,
    sessionIndex: json['sessionIndex'] as String?,
  );

  /// This subject as JSON, to keep in the user's session.
  Map<String, String> toJson() => {
    'nameId': nameId,
    'nameIdFormat': ?nameIdFormat,
    'nameQualifier': ?nameQualifier,
    'spNameQualifier': ?spNameQualifier,
    'sessionIndex': ?sessionIndex,
  };

  @override
  String toString() => 'Saml2Subject($nameId)';
}

/// The `<NameID>` of [subject], built with [builder].
void _nameId(XmlNodeBuilder builder, Saml2Subject subject) => builder.element(
  'saml:NameID',
  attributes: {
    'Format': ?subject.nameIdFormat,
    'NameQualifier': ?subject.nameQualifier,
    'SPNameQualifier': ?subject.spNameQualifier,
  },
  nest: subject.nameId,
);

String _instant(DateTime t) =>
    t.toUtc().copyWith(millisecond: 0, microsecond: 0).toIso8601String();

/// A `<LogoutRequest>` of this application, asking the IdP to end the
/// session of [subject], and the user's sessions at its other SPs.
class LogoutRequest {
  /// The request's `ID`, which the response's `InResponseTo` names.
  final String id;

  /// When the request was made, in UTC.
  final DateTime issueInstant;

  /// The options of the strategy that makes the request.
  final Saml2Options options;

  /// The user to log out.
  final Saml2Subject subject;

  /// Creates a request, by default with a new random [id], made now.
  LogoutRequest(
    this.options,
    this.subject, {
    String? id,
    DateTime? issueInstant,
  }) : id = id ?? newSamlId(),
       issueInstant = (issueInstant ?? DateTime.now()).toUtc();

  Uri get _destination =>
      options.idp.sloUrl ??
      (throw StateError('The IdP has no single logout URL.'));

  /// The request as XML.
  String toXml() {
    final builder = XmlNodeBuilder();
    builder.element(
      'samlp:LogoutRequest',
      namespaceUris: {
        'samlp': Saml2Namespaces.protocol,
        'saml': Saml2Namespaces.assertion,
      },
      attributes: {
        'ID': id,
        'Version': '2.0',
        'IssueInstant': _instant(issueInstant),
        'Destination': '$_destination',
        'NotOnOrAfter': _instant(issueInstant.add(options.requestLifetime)),
      },
      nest: () {
        builder.element('saml:Issuer', nest: options.spEntityId);
        _nameId(builder, subject);
        if (subject.sessionIndex != null) {
          builder.element('samlp:SessionIndex', nest: subject.sessionIndex);
        }
      },
    );
    return builder.buildDocument().toXmlString();
  }

  /// The IdP's logout URL, with this request in the HTTP-Redirect binding,
  /// signed if [Saml2Options.signRequests] is set.
  Uri redirectUrl({String? relayState}) => redirectUrlOf(
    options,
    _destination,
    'SAMLRequest',
    toXml(),
    relayState: relayState,
  );
}

/// The `<LogoutResponse>` of this application to the IdP's
/// `<LogoutRequest>` [inResponseTo].
class LogoutResponse {
  /// The response's `ID`.
  final String id;

  /// When the response was made, in UTC.
  final DateTime issueInstant;

  /// The options of the strategy that makes the response.
  final Saml2Options options;

  /// The `ID` of the request that this answers.
  final String inResponseTo;

  /// A [LogoutStatus].
  final String status;

  /// Creates a response, by default a successful one with a new random [id],
  /// made now.
  LogoutResponse(
    this.options, {
    required this.inResponseTo,
    this.status = LogoutStatus.success,
    String? id,
    DateTime? issueInstant,
  }) : id = id ?? newSamlId(),
       issueInstant = (issueInstant ?? DateTime.now()).toUtc();

  Uri get _destination =>
      options.idp.sloResponseUrl ??
      options.idp.sloUrl ??
      (throw StateError('The IdP has no single logout URL.'));

  /// The response as XML.
  String toXml() {
    final builder = XmlNodeBuilder();
    builder.element(
      'samlp:LogoutResponse',
      namespaceUris: {
        'samlp': Saml2Namespaces.protocol,
        'saml': Saml2Namespaces.assertion,
      },
      attributes: {
        'ID': id,
        'Version': '2.0',
        'IssueInstant': _instant(issueInstant),
        'Destination': '$_destination',
        'InResponseTo': inResponseTo,
      },
      nest: () {
        builder.element('saml:Issuer', nest: options.spEntityId);
        builder.element(
          'samlp:Status',
          nest: () => builder.element(
            'samlp:StatusCode',
            attributes: {'Value': status},
          ),
        );
      },
    );
    return builder.buildDocument().toXmlString();
  }

  /// The IdP's logout URL, with this response in the HTTP-Redirect binding,
  /// signed if [Saml2Options.signRequests] is set.
  Uri redirectUrl({String? relayState}) => redirectUrlOf(
    options,
    _destination,
    'SAMLResponse',
    toXml(),
    relayState: relayState,
  );
}

/// The IdP's `<LogoutRequest>`, checked: the user to log out.
class Saml2LogoutRequest {
  /// The request's `ID`, which the response answers.
  final String id;

  /// The user, without a session index: see [sessionIndexes].
  final Saml2Subject subject;

  /// The IdP's sessions to end; empty for all of the user's.
  final List<String> sessionIndexes;

  /// The IdP's `RelayState`, given back with the response.
  final String? relayState;

  /// Creates a request. [LogoutValidator] does this from one it has checked.
  Saml2LogoutRequest({
    required this.id,
    required this.subject,
    this.sessionIndexes = const [],
    this.relayState,
  });

  @override
  String toString() => 'Saml2LogoutRequest(${subject.nameId})';
}

/// A logout message received from the IdP, in the HTTP-Redirect binding, as
/// the query of a `GET`, or in the HTTP-POST binding, as a form field.
class LogoutMessage {
  /// The raw query of a `GET`, as received.
  final String? query;

  /// The base64 of a `POST`'s `SAMLRequest` or `SAMLResponse`.
  final String? posted;

  /// The `RelayState` of a `POST`.
  final String? postedRelayState;

  /// A message in the query of a `GET` request.
  const LogoutMessage.redirect(String this.query)
    : posted = null,
      postedRelayState = null;

  /// A message in a form that was posted.
  const LogoutMessage.post(String this.posted, {String? relayState})
    : query = null,
      postedRelayState = relayState;
}

/// Checks the IdP's logout messages: its requests, to log a user out, and
/// its responses to this application's requests.
///
/// A message is accepted only if it is signed by one of the IdP's
/// certificates, with an allowed algorithm: in the query, in the
/// HTTP-Redirect binding, or as an enveloped signature, in the HTTP-POST
/// binding; is issued by the IdP; and names [Saml2Options.sloUrl] as its
/// `Destination`, if it names one. A request must also be recent, within
/// [Saml2Options.requestLifetime], and is accepted once; a response must
/// answer a request of the browser that brings it.
class LogoutValidator {
  /// What the messages are checked against.
  final Saml2Options options;

  /// Remembers the requests that were accepted.
  final Saml2Store store;
  final DateTime Function() _now;
  final SignatureChecker _signatures;

  /// Creates a validator. [clock] gives the time, for tests.
  LogoutValidator(this.options, this.store, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now,
      _signatures = SignatureChecker(
        options.idp.signingCertificates,
        signatureAlgorithms: options.allowedSignatureAlgorithms,
        digestAlgorithms: options.allowedDigestAlgorithms,
      );

  /// Checks the IdP's `<LogoutRequest>`.
  Future<Saml2LogoutRequest> validateRequest(LogoutMessage message) async {
    final (root, relayState) = _read(message, 'SAMLRequest', 'LogoutRequest');
    final now = _now().toUtc();

    final id = attributeOf(root, 'ID');
    if (id == null || id.isEmpty) {
      throw Saml2Exception('The <LogoutRequest> has no ID.');
    }
    final issued = dateTimeOf(root, 'IssueInstant');
    if (issued == null) {
      throw Saml2Exception('The <LogoutRequest> has no IssueInstant.');
    }
    final until = issued.add(options.requestLifetime).add(options.clockSkew);
    if (now.isBefore(issued.subtract(options.clockSkew)) ||
        !now.isBefore(until)) {
      throw Saml2Exception('The <LogoutRequest> is not recent.');
    }
    final notOnOrAfter = dateTimeOf(root, 'NotOnOrAfter');
    if (notOnOrAfter != null &&
        !now.isBefore(notOnOrAfter.add(options.clockSkew))) {
      throw Saml2Exception('The <LogoutRequest> has expired.');
    }

    XmlElement? nameId = onlyChild(root, 'NameID', Saml2Namespaces.assertion);
    final encryptedId = onlyChild(
      root,
      'EncryptedID',
      Saml2Namespaces.assertion,
    );
    if (nameId == null && encryptedId != null) {
      final key = options.spCredentials;
      if (key == null) {
        throw Saml2Exception(
          'The <LogoutRequest> has an encrypted name ID, and no '
          'spCredentials decrypt it.',
        );
      }
      nameId = decryptElement(
        encryptedId,
        key: key,
        recipient: options.spEntityId,
        algorithms: options.allowedEncryptionAlgorithms,
      );
      if (!isElement(nameId, 'NameID', Saml2Namespaces.assertion)) {
        throw Saml2Exception('The <EncryptedID> holds no <NameID>.');
      }
    }
    if (nameId == null) {
      throw Saml2Exception('The <LogoutRequest> has no <NameID>.');
    }
    final value = nameId.innerText.trim();
    if (value.isEmpty) throw Saml2Exception('The <NameID> is empty.');

    // Once: the same request again, as replayed, is refused.
    if (!await store.useAssertion('logout-request:$id', until)) {
      throw Saml2Exception('The <LogoutRequest> has been used before.');
    }

    return Saml2LogoutRequest(
      id: id,
      subject: Saml2Subject(
        nameId: value,
        nameIdFormat: attributeOf(nameId, 'Format'),
        nameQualifier: attributeOf(nameId, 'NameQualifier'),
        spNameQualifier: attributeOf(nameId, 'SPNameQualifier'),
      ),
      sessionIndexes: [
        for (final index in childrenNamed(
          root,
          'SessionIndex',
          Saml2Namespaces.protocol,
        ))
          index.innerText.trim(),
      ],
      relayState: relayState,
    );
  }

  /// Checks the IdP's `<LogoutResponse>` to a request of [requestIds], the
  /// requests of the browser that brings it, and returns the request it
  /// answers. Throws if the IdP did not log the user out.
  String validateResponse(
    LogoutMessage message, {
    required Set<String> requestIds,
  }) {
    final (root, _) = _read(message, 'SAMLResponse', 'LogoutResponse');
    final inResponseTo = attributeOf(root, 'InResponseTo');
    if (inResponseTo == null || !requestIds.contains(inResponseTo)) {
      throw Saml2Exception(
        'The <LogoutResponse> answers no request of the browser that '
        'brings it.',
      );
    }
    final status = requiredChild(root, 'Status', Saml2Namespaces.protocol);
    final code = requiredChild(status, 'StatusCode', Saml2Namespaces.protocol);
    final value = attributeOf(code, 'Value');
    if (value != statusSuccess) {
      final detail = [
        ?value,
        ?onlyChild(
          code,
          'StatusCode',
          Saml2Namespaces.protocol,
        )?.getAttribute('Value'),
        ?onlyChild(
          status,
          'StatusMessage',
          Saml2Namespaces.protocol,
        )?.innerText.trim(),
      ].join(', ');
      throw Saml2Exception('The IdP did not log the user out: $detail.');
    }
    return inResponseTo;
  }

  /// Reads [message], checks its signature, and returns its root element
  /// `{protocol}local`, checked, and its `RelayState`.
  (XmlElement, String?) _read(
    LogoutMessage message,
    String parameter,
    String local,
  ) {
    final XmlDocument document;
    final String? relayState;
    final query = message.query;
    final String text;
    if (query != null) {
      final received = RedirectMessage.read(
        query,
        parameter,
        maxLength: options.maxResponseLength,
      );
      text = received.xml;
      document = parseSamlXml(text);
      _checkRoot(document, local);
      _verifyRedirect(received, query, parameter, local);
      relayState = received.relayState;
    } else {
      final posted = message.posted!;
      if (posted.length > options.maxResponseLength) {
        throw Saml2Exception('The <$local> is too long.');
      }
      try {
        text = utf8.decode(base64.decode(posted.replaceAll(RegExp(r'\s'), '')));
      } on FormatException {
        throw Saml2Exception('The <$local> is not base64 of UTF-8.');
      }
      document = parseSamlXml(text);
      _checkRoot(document, local);
      if (!_signatures.verify(text, document, document.rootElement)) {
        throw Saml2Exception('The <$local> is not signed.');
      }
      relayState = message.postedRelayState;
    }
    final root = document.rootElement;
    if (attributeOf(root, 'Version') != '2.0') {
      throw Saml2Exception('The <$local> is not SAML 2.0.');
    }
    final issuer = onlyChild(root, 'Issuer', Saml2Namespaces.assertion);
    if (issuer == null || issuer.innerText.trim() != options.idp.entityId) {
      throw Saml2Exception(
        'The <$local> is issued by ${issuer?.innerText.trim()}.',
      );
    }
    final destination = attributeOf(root, 'Destination');
    if (destination != null && destination != '${options.sloUrl}') {
      throw Saml2Exception('The <$local> is for $destination.');
    }
    return (root, relayState);
  }

  void _checkRoot(XmlDocument document, String local) {
    final root = document.rootElement;
    if (!isElement(root, local, Saml2Namespaces.protocol)) {
      throw Saml2Exception('The message is not a <$local>.');
    }
    if (document.descendantElements.any(
      (e) =>
          isElement(e, 'Signature', Saml2Namespaces.xmlDsig) &&
          e.parent != root,
    )) {
      throw Saml2Exception('The <$local> has a signature out of place.');
    }
  }

  /// Checks the signature of the query. The URL was parsed, which turns the
  /// hex digits of its escapes to upper case: as some IdPs, as ADFS, sign
  /// them in lower case, that is tried too.
  void _verifyRedirect(
    RedirectMessage received,
    String query,
    String parameter,
    String local,
  ) {
    void verify(RedirectMessage m) => m.verify(
      certificates: options.idp.signingCertificates,
      algorithms: options.allowedSignatureAlgorithms,
      name: '<$local>',
    );
    try {
      verify(received);
    } on Saml2Exception {
      final lower = query.replaceAllMapped(
        RegExp(r'%[0-9A-F]{2}'),
        (m) => m[0]!.toLowerCase(),
      );
      if (lower == query) rethrow;
      try {
        verify(
          RedirectMessage.read(
            lower,
            parameter,
            maxLength: options.maxResponseLength,
          ),
        );
      } on Saml2Exception {
        verify(received);
      }
    }
  }
}
