/// The XML namespaces of SAML 2.0 and XML Signature.
abstract final class Saml2Namespaces {
  static const protocol = 'urn:oasis:names:tc:SAML:2.0:protocol';
  static const assertion = 'urn:oasis:names:tc:SAML:2.0:assertion';
  static const metadata = 'urn:oasis:names:tc:SAML:2.0:metadata';
  static const xmlDsig = 'http://www.w3.org/2000/09/xmldsig#';
}

/// The SAML 2.0 bindings this package uses: requests go to the IdP by
/// redirect, and responses come back as a form `POST`.
abstract final class Saml2Bindings {
  static const httpRedirect =
      'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect';
  static const httpPost = 'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST';
}

/// Common formats of a subject's `NameID`.
abstract final class NameIdFormats {
  static const unspecified =
      'urn:oasis:names:tc:SAML:1.1:nameid-format:unspecified';
  static const emailAddress =
      'urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress';
  static const persistent =
      'urn:oasis:names:tc:SAML:2.0:nameid-format:persistent';
  static const transient =
      'urn:oasis:names:tc:SAML:2.0:nameid-format:transient';
}

/// XML Signature algorithms, by their URIs.
abstract final class SignatureAlgorithms {
  static const rsaSha256 = 'http://www.w3.org/2001/04/xmldsig-more#rsa-sha256';
  static const rsaSha512 = 'http://www.w3.org/2001/04/xmldsig-more#rsa-sha512';
  static const ecdsaSha256 =
      'http://www.w3.org/2001/04/xmldsig-more#ecdsa-sha256';

  /// Weak: accepted only when listed in
  /// [Saml2Options.allowedSignatureAlgorithms].
  static const rsaSha1 = 'http://www.w3.org/2000/09/xmldsig#rsa-sha1';

  /// The algorithms accepted by default.
  static const secure = {rsaSha256, rsaSha512, ecdsaSha256};
}

/// XML Signature digest algorithms, by their URIs.
abstract final class DigestAlgorithms {
  static const sha256 = 'http://www.w3.org/2001/04/xmlenc#sha256';
  static const sha512 = 'http://www.w3.org/2001/04/xmlenc#sha512';

  /// Weak: accepted only when listed in
  /// [Saml2Options.allowedDigestAlgorithms].
  static const sha1 = 'http://www.w3.org/2000/09/xmldsig#sha1';

  /// The algorithms accepted by default.
  static const secure = {sha256, sha512};
}

/// The canonicalization and transform algorithms a signature may use.
abstract final class TransformAlgorithms {
  static const exclusiveC14n = 'http://www.w3.org/2001/10/xml-exc-c14n#';
  static const envelopedSignature =
      'http://www.w3.org/2000/09/xmldsig#enveloped-signature';
}

const statusSuccess = 'urn:oasis:names:tc:SAML:2.0:status:Success';
const bearerConfirmation = 'urn:oasis:names:tc:SAML:2.0:cm:bearer';
