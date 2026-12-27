/// The XML namespaces of SAML 2.0 and XML Signature.
abstract final class Saml2Namespaces {
  /// SAML requests and responses.
  static const protocol = 'urn:oasis:names:tc:SAML:2.0:protocol';

  /// SAML assertions.
  static const assertion = 'urn:oasis:names:tc:SAML:2.0:assertion';

  /// SAML metadata.
  static const metadata = 'urn:oasis:names:tc:SAML:2.0:metadata';

  /// XML Signature.
  static const xmlDsig = 'http://www.w3.org/2000/09/xmldsig#';

  /// XML Encryption.
  static const xmlEnc = 'http://www.w3.org/2001/04/xmlenc#';

  /// XML Encryption 1.1.
  static const xmlEnc11 = 'http://www.w3.org/2009/xmlenc11#';
}

/// The SAML 2.0 bindings this package uses: requests go to the IdP by
/// redirect, and responses come back as a form `POST`.
abstract final class Saml2Bindings {
  /// A message in the query of a `GET` request.
  static const httpRedirect =
      'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect';

  /// A message in a form that is posted.
  static const httpPost = 'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST';
}

/// Common formats of a subject's `NameID`.
abstract final class NameIdFormats {
  /// The identity provider decides what the `NameID` is.
  static const unspecified =
      'urn:oasis:names:tc:SAML:1.1:nameid-format:unspecified';

  /// An email address.
  static const emailAddress =
      'urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress';

  /// An opaque id that stays the same for this application.
  static const persistent =
      'urn:oasis:names:tc:SAML:2.0:nameid-format:persistent';

  /// An opaque id of one session only.
  static const transient =
      'urn:oasis:names:tc:SAML:2.0:nameid-format:transient';
}

/// XML Signature algorithms, by their URIs.
abstract final class SignatureAlgorithms {
  /// RSA with SHA-256.
  static const rsaSha256 = 'http://www.w3.org/2001/04/xmldsig-more#rsa-sha256';

  /// RSA with SHA-512.
  static const rsaSha512 = 'http://www.w3.org/2001/04/xmldsig-more#rsa-sha512';

  /// ECDSA with SHA-256.
  static const ecdsaSha256 =
      'http://www.w3.org/2001/04/xmldsig-more#ecdsa-sha256';

  /// Weak: accepted only when listed in
  /// `Saml2Options.allowedSignatureAlgorithms`.
  static const rsaSha1 = 'http://www.w3.org/2000/09/xmldsig#rsa-sha1';

  /// The algorithms accepted by default.
  static const secure = {rsaSha256, rsaSha512, ecdsaSha256};
}

/// XML Signature digest algorithms, by their URIs.
abstract final class DigestAlgorithms {
  /// SHA-256.
  static const sha256 = 'http://www.w3.org/2001/04/xmlenc#sha256';

  /// SHA-512.
  static const sha512 = 'http://www.w3.org/2001/04/xmlenc#sha512';

  /// Weak: accepted only when listed in
  /// `Saml2Options.allowedDigestAlgorithms`.
  static const sha1 = 'http://www.w3.org/2000/09/xmldsig#sha1';

  /// The algorithms accepted by default.
  static const secure = {sha256, sha512};
}

/// XML Encryption algorithms, by their URIs: of the data, and of the key
/// that encrypts it for this application.
abstract final class EncryptionAlgorithms {
  /// AES-128 in CBC mode.
  static const aes128Cbc = 'http://www.w3.org/2001/04/xmlenc#aes128-cbc';

  /// AES-192 in CBC mode.
  static const aes192Cbc = 'http://www.w3.org/2001/04/xmlenc#aes192-cbc';

  /// AES-256 in CBC mode.
  static const aes256Cbc = 'http://www.w3.org/2001/04/xmlenc#aes256-cbc';

  /// AES-128 in GCM mode.
  static const aes128Gcm = 'http://www.w3.org/2009/xmlenc11#aes128-gcm';

  /// AES-192 in GCM mode.
  static const aes192Gcm = 'http://www.w3.org/2009/xmlenc11#aes192-gcm';

  /// AES-256 in GCM mode.
  static const aes256Gcm = 'http://www.w3.org/2009/xmlenc11#aes256-gcm';

  /// RSA-OAEP, with MGF1 of SHA-1, and SHA-1 or the digest of its
  /// `<DigestMethod>`.
  static const rsaOaepMgf1p = 'http://www.w3.org/2001/04/xmlenc#rsa-oaep-mgf1p';

  /// RSA-OAEP, with the digest of its `<DigestMethod>` and the MGF1 of its
  /// `<MGF>`, both SHA-1 by default.
  static const rsaOaep = 'http://www.w3.org/2009/xmlenc11#rsa-oaep';

  /// The algorithms accepted by default: every one this package supports.
  /// RSA 1.5 (`xmlenc#rsa-1_5`), open to Bleichenbacher's attack, and
  /// Triple DES are never accepted.
  static const secure = {
    aes128Cbc,
    aes192Cbc,
    aes256Cbc,
    aes128Gcm,
    aes192Gcm,
    aes256Gcm,
    rsaOaepMgf1p,
    rsaOaep,
  };
}

/// The canonicalization and transform algorithms a signature may use.
abstract final class TransformAlgorithms {
  /// Exclusive XML Canonicalization, without comments.
  static const exclusiveC14n = 'http://www.w3.org/2001/10/xml-exc-c14n#';

  /// Leaves the signature out of the element that contains it.
  static const envelopedSignature =
      'http://www.w3.org/2000/09/xmldsig#enveloped-signature';
}

/// The status code of a request that succeeded.
const statusSuccess = 'urn:oasis:names:tc:SAML:2.0:status:Success';

/// The confirmation method of an assertion that whoever holds it may use, as a
/// browser does.
const bearerConfirmation = 'urn:oasis:names:tc:SAML:2.0:cm:bearer';
