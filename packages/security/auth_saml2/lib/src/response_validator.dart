import 'dart:convert';

import 'package:xml/xml.dart';

import 'assertion.dart';
import 'constants.dart';
import 'encryption.dart';
import 'exception.dart';
import 'options.dart';
import 'signature.dart';
import 'store.dart';
import 'xml_util.dart';

/// Checks an IdP's `<Response>`, and reads the user's identity from it.
///
/// It accepts a response only if:
///
/// * it is a `<Response>` of SAML 2.0, without a document type declaration;
/// * its status is `Success`;
/// * it holds exactly one `<Assertion>` or `<EncryptedAssertion>`, as a
///   child, and no other element of the document shares the assertion's
///   `ID`. An encrypted assertion is decrypted with
///   [Saml2Options.spCredentials], once the response's signature, which
///   covers it, has been checked; [Saml2Options.wantAssertionsEncrypted]
///   requires one;
/// * the `<Response>`, the `<Assertion>`, or both are signed, as
///   [Saml2Options.wantResponseSigned] and [Saml2Options.wantAssertionsSigned]
///   require, with an allowed algorithm and a certificate of the IdP, and
///   every signature in it is valid;
/// * its `Destination`, if any, is [Saml2Options.acsUrl], and its `Issuer`
///   and the assertion's are the IdP's entity ID;
/// * it answers a request that the browser posting it started, one of the
///   `requestIds` given to [validate], or IdP-initiated logins are allowed;
/// * a bearer `<SubjectConfirmation>` names [Saml2Options.acsUrl] as its
///   `Recipient` and the same request, and has not expired;
/// * its `<Conditions>` are met, with an `<AudienceRestriction>` that names
///   [Saml2Options.spEntityId];
/// * its assertion has not been used before.
class ResponseValidator {
  /// What the responses are checked against.
  final Saml2Options options;

  /// Remembers the assertions that were accepted.
  final Saml2Store store;
  final DateTime Function() _now;
  final SignatureChecker _signatures;

  /// Creates a validator. [clock] gives the time, for tests.
  ResponseValidator(this.options, this.store, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now,
      _signatures = SignatureChecker(
        options.idp.signingCertificates,
        signatureAlgorithms: options.allowedSignatureAlgorithms,
        digestAlgorithms: options.allowedDigestAlgorithms,
      );

  /// Checks [samlResponse], the base64 `SAMLResponse` of the IdP's form.
  ///
  /// [requestIds] are the requests that the browser posting the response is
  /// waiting for, as `Saml2Strategy` keeps them in its cookies: the response
  /// must answer one of them, so that a response cannot be posted from
  /// another browser, as to sign its user in to the attacker's account.
  ///
  /// Throws a [Saml2Exception] that says why a response is refused.
  Future<Saml2Assertion> validate(
    String samlResponse, {
    Set<String> requestIds = const {},
  }) async {
    if (samlResponse.length > options.maxResponseLength) {
      throw Saml2Exception('The response is too long.');
    }
    final String text;
    try {
      text = utf8.decode(
        base64.decode(samlResponse.replaceAll(RegExp(r'\s'), '')),
      );
    } on FormatException {
      throw Saml2Exception('The response is not base64 of UTF-8.');
    }

    final document = parseSamlXml(text);
    final response = document.rootElement;
    if (!isElement(response, 'Response', Saml2Namespaces.protocol)) {
      throw Saml2Exception('The message is not a <Response>.');
    }
    _checkVersion(response);

    final destination = attributeOf(response, 'Destination');
    if (destination != null && destination != '${options.acsUrl}') {
      throw Saml2Exception('The response is for $destination.');
    }
    _checkIssuer(response, required: false);
    _checkStatus(response);

    final encrypted = document.descendantElements
        .where(
          (e) => isElement(e, 'EncryptedAssertion', Saml2Namespaces.assertion),
        )
        .toList();
    final plain = document.descendantElements
        .where((e) => isElement(e, 'Assertion', Saml2Namespaces.assertion))
        .toList();
    final found = [...encrypted, ...plain];
    if (found.length != 1 || found.single.parent != response) {
      throw Saml2Exception('The response must hold one <Assertion>.');
    }
    final wasEncrypted = encrypted.isNotEmpty;
    if (options.wantAssertionsEncrypted && !wasEncrypted) {
      throw Saml2Exception('The <Assertion> is not encrypted.');
    }

    // Signatures elsewhere would not be checked: refuse them.
    final signatures = document.descendantElements.where(
      (e) => isElement(e, 'Signature', Saml2Namespaces.xmlDsig),
    );
    if (signatures.any(
      (s) => s.parent != response && s.parent != found.single,
    )) {
      throw Saml2Exception('The response has a signature out of place.');
    }
    // Checked before anything is decrypted: it covers the encrypted
    // assertion as received.
    final responseSigned = _signatures.verify(text, document, response);

    final XmlElement assertion;
    if (wasEncrypted) {
      final key = options.spCredentials;
      if (key == null) {
        throw Saml2Exception(
          'The assertion is encrypted, and no spCredentials decrypt it.',
        );
      }
      assertion = decryptElement(
        encrypted.single,
        key: key,
        recipient: options.spEntityId,
        algorithms: options.allowedEncryptionAlgorithms,
      );
      if (!isElement(assertion, 'Assertion', Saml2Namespaces.assertion) ||
          assertion.descendantElements.any(
            (e) =>
                isElement(e, 'Assertion', Saml2Namespaces.assertion) ||
                isElement(e, 'EncryptedAssertion', Saml2Namespaces.assertion),
          )) {
        throw Saml2Exception('The response must hold one <Assertion>.');
      }
      if (assertion.descendantElements.any(
        (e) =>
            isElement(e, 'Signature', Saml2Namespaces.xmlDsig) &&
            e.parent != assertion,
      )) {
        throw Saml2Exception('The response has a signature out of place.');
      }
      // In its place, so that the checks below, as of its ID, see it in the
      // document.
      encrypted.single.replace(assertion);
    } else {
      assertion = plain.single;
    }
    final assertionSigned = _signatures.verify(text, document, assertion);
    if (!responseSigned && !assertionSigned) {
      throw Saml2Exception('The response is not signed.');
    }
    if (options.wantResponseSigned && !responseSigned) {
      throw Saml2Exception('The <Response> is not signed.');
    }
    if (options.wantAssertionsSigned && !assertionSigned) {
      throw Saml2Exception('The <Assertion> is not signed.');
    }

    // Signed: what follows is the IdP's word.
    _checkVersion(assertion);
    final issuer = _checkIssuer(assertion, required: true)!;
    final assertionId = attributeOf(assertion, 'ID');
    if (assertionId == null || assertionId.isEmpty) {
      throw Saml2Exception('The <Assertion> has no ID.');
    }

    final inResponseTo = attributeOf(response, 'InResponseTo');
    final now = _now().toUtc();
    final subject = requiredChild(
      assertion,
      'Subject',
      Saml2Namespaces.assertion,
    );
    final confirmedUntil = _checkSubjectConfirmation(
      subject,
      inResponseTo,
      now,
    );
    final conditionsUntil = _checkConditions(assertion, now);

    if (inResponseTo == null) {
      if (!options.allowIdpInitiated) {
        throw Saml2Exception('The response answers no request.');
      }
    } else if (!requestIds.contains(inResponseTo)) {
      throw Saml2Exception(
        'The response answers no request of the browser that posted it.',
      );
    }

    final expires = conditionsUntil == null
        ? confirmedUntil
        : (conditionsUntil.isBefore(confirmedUntil)
              ? conditionsUntil
              : confirmedUntil);
    if (!await store.useAssertion(
      assertionId,
      expires.add(options.clockSkew),
    )) {
      throw Saml2Exception('The assertion has been used before.');
    }

    final nameId = onlyChild(subject, 'NameID', Saml2Namespaces.assertion);
    if (nameId == null) {
      throw Saml2Exception('The subject has no <NameID>.');
    }
    // innerText joins every text node, so a comment inside the NameID does
    // not cut it short: the signature covers the whole value.
    final nameIdValue = nameId.innerText.trim();
    if (nameIdValue.isEmpty) {
      throw Saml2Exception('The <NameID> is empty.');
    }

    final authn = onlyChild(
      assertion,
      'AuthnStatement',
      Saml2Namespaces.assertion,
    );
    final sessionNotOnOrAfter = authn == null
        ? null
        : dateTimeOf(authn, 'SessionNotOnOrAfter');
    if (sessionNotOnOrAfter != null &&
        !now.isBefore(sessionNotOnOrAfter.add(options.clockSkew))) {
      throw Saml2Exception('The IdP session has ended.');
    }

    return Saml2Assertion(
      id: assertionId,
      issuer: issuer,
      nameId: nameIdValue,
      nameIdFormat: attributeOf(nameId, 'Format'),
      nameQualifier: attributeOf(nameId, 'NameQualifier'),
      spNameQualifier: attributeOf(nameId, 'SPNameQualifier'),
      sessionIndex: authn == null ? null : attributeOf(authn, 'SessionIndex'),
      authnInstant: authn == null ? null : dateTimeOf(authn, 'AuthnInstant'),
      sessionNotOnOrAfter: sessionNotOnOrAfter,
      attributes: _attributes(assertion),
      inResponseTo: inResponseTo,
    );
  }

  void _checkVersion(XmlElement element) {
    if (attributeOf(element, 'Version') != '2.0') {
      throw Saml2Exception('<${element.name.local}> is not SAML 2.0.');
    }
  }

  String? _checkIssuer(XmlElement element, {required bool required}) {
    final issuer = onlyChild(element, 'Issuer', Saml2Namespaces.assertion);
    if (issuer == null) {
      if (required) {
        throw Saml2Exception('<${element.name.local}> has no <Issuer>.');
      }
      return null;
    }
    final value = issuer.innerText.trim();
    if (value != options.idp.entityId) {
      throw Saml2Exception('<${element.name.local}> is issued by $value.');
    }
    return value;
  }

  void _checkStatus(XmlElement response) {
    final status = requiredChild(response, 'Status', Saml2Namespaces.protocol);
    final code = requiredChild(status, 'StatusCode', Saml2Namespaces.protocol);
    final value = attributeOf(code, 'Value');
    if (value == statusSuccess) return;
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
    throw Saml2Exception('The IdP did not sign the user in: $detail.');
  }

  /// Returns until when the subject is confirmed.
  DateTime _checkSubjectConfirmation(
    XmlElement subject,
    String? inResponseTo,
    DateTime now,
  ) {
    final reasons = <String>[];
    for (final confirmation in childrenNamed(
      subject,
      'SubjectConfirmation',
      Saml2Namespaces.assertion,
    )) {
      if (attributeOf(confirmation, 'Method') != bearerConfirmation) {
        reasons.add('not bearer');
        continue;
      }
      final data = onlyChild(
        confirmation,
        'SubjectConfirmationData',
        Saml2Namespaces.assertion,
      );
      if (data == null) {
        reasons.add('no data');
        continue;
      }
      if (attributeOf(data, 'Recipient') != '${options.acsUrl}') {
        reasons.add('for ${attributeOf(data, 'Recipient')}');
        continue;
      }
      if (attributeOf(data, 'InResponseTo') != inResponseTo) {
        reasons.add('for another request');
        continue;
      }
      final notBefore = dateTimeOf(data, 'NotBefore');
      if (notBefore != null &&
          now.isBefore(notBefore.subtract(options.clockSkew))) {
        reasons.add('not yet valid');
        continue;
      }
      final notOnOrAfter = dateTimeOf(data, 'NotOnOrAfter');
      if (notOnOrAfter == null) {
        reasons.add('without NotOnOrAfter');
        continue;
      }
      if (!now.isBefore(notOnOrAfter.add(options.clockSkew))) {
        reasons.add('expired');
        continue;
      }
      return notOnOrAfter;
    }
    throw Saml2Exception(
      'The subject is not confirmed'
      '${reasons.isEmpty ? '' : ': ${reasons.join('; ')}'}.',
    );
  }

  /// Returns until when the conditions hold, if they say.
  DateTime? _checkConditions(XmlElement assertion, DateTime now) {
    final conditions = onlyChild(
      assertion,
      'Conditions',
      Saml2Namespaces.assertion,
    );
    if (conditions == null) {
      throw Saml2Exception('The assertion has no <Conditions>.');
    }
    final notBefore = dateTimeOf(conditions, 'NotBefore');
    if (notBefore != null &&
        now.isBefore(notBefore.subtract(options.clockSkew))) {
      throw Saml2Exception('The assertion is not valid yet.');
    }
    final notOnOrAfter = dateTimeOf(conditions, 'NotOnOrAfter');
    if (notOnOrAfter != null &&
        !now.isBefore(notOnOrAfter.add(options.clockSkew))) {
      throw Saml2Exception('The assertion has expired.');
    }

    final restrictions = childrenNamed(
      conditions,
      'AudienceRestriction',
      Saml2Namespaces.assertion,
    ).toList();
    if (restrictions.isEmpty) {
      throw Saml2Exception('The assertion names no audience.');
    }
    // Each restriction must be met: it lists the audiences it allows.
    for (final restriction in restrictions) {
      final audiences = childrenNamed(
        restriction,
        'Audience',
        Saml2Namespaces.assertion,
      ).map((a) => a.innerText.trim());
      if (!audiences.contains(options.spEntityId)) {
        throw Saml2Exception('The assertion is for ${audiences.join(', ')}.');
      }
    }
    return notOnOrAfter;
  }

  Map<String, List<String>> _attributes(XmlElement assertion) {
    final result = <String, List<String>>{};
    for (final statement in childrenNamed(
      assertion,
      'AttributeStatement',
      Saml2Namespaces.assertion,
    )) {
      for (final attribute in childrenNamed(
        statement,
        'Attribute',
        Saml2Namespaces.assertion,
      )) {
        final name = attributeOf(attribute, 'Name');
        if (name == null) continue;
        (result[name] ??= []).addAll(
          childrenNamed(
            attribute,
            'AttributeValue',
            Saml2Namespaces.assertion,
          ).map((v) => v.innerText),
        );
      }
    }
    return result;
  }
}
