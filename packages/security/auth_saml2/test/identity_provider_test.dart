import 'package:angel3_auth_saml2/angel3_auth_saml2.dart';
import 'package:test/test.dart';

import 'common.dart';

String metadata({
  String binding = 'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect',
  String keys = '',
}) {
  final base64 = fixture('idp.crt')
      .replaceAll(RegExp(r'-----(BEGIN|END) CERTIFICATE-----'), '')
      .trim();
  return '<?xml version="1.0"?>'
      '<md:EntityDescriptor xmlns:md="urn:oasis:names:tc:SAML:2.0:metadata" '
      'xmlns:ds="http://www.w3.org/2000/09/xmldsig#" entityID="$idpEntityId">'
      '<md:IDPSSODescriptor protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol">'
      '${keys.isEmpty ? '<md:KeyDescriptor use="signing"><ds:KeyInfo><ds:X509Data><ds:X509Certificate>$base64</ds:X509Certificate></ds:X509Data></ds:KeyInfo></md:KeyDescriptor>' : keys}'
      '<md:SingleSignOnService Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST" '
      'Location="https://idp.example.com/sso/post"/>'
      '<md:SingleSignOnService Binding="$binding" Location="$ssoUrl"/>'
      '</md:IDPSSODescriptor></md:EntityDescriptor>';
}

void main() {
  test('reads the entity ID, redirect URL and signing certificates', () {
    final idp = IdentityProvider.fromMetadata(metadata());
    expect(idp.entityId, idpEntityId);
    expect(idp.ssoUrl, ssoUrl);
    expect(
      idp.signingCertificates.single.replaceAll(RegExp(r'\s'), ''),
      fixture('idp.crt').replaceAll(RegExp(r'\s'), ''),
    );
  });

  test('ignores encryption keys', () {
    final keys =
        '<md:KeyDescriptor use="encryption"><ds:KeyInfo><ds:X509Data>'
        '<ds:X509Certificate>QUJD</ds:X509Certificate></ds:X509Data></ds:KeyInfo>'
        '</md:KeyDescriptor>';
    expect(
      () => IdentityProvider.fromMetadata(metadata(keys: keys)),
      throwsA(isA<Saml2Exception>()),
    );
  });

  test('refuses metadata without an HTTP-Redirect sign-in URL', () {
    expect(
      () => IdentityProvider.fromMetadata(
        metadata(binding: 'urn:oasis:names:tc:SAML:2.0:bindings:SOAP'),
      ),
      throwsA(isA<Saml2Exception>()),
    );
  });

  test('refuses metadata with a document type declaration', () {
    expect(
      () => IdentityProvider.fromMetadata(
        '<!DOCTYPE x [<!ENTITY e SYSTEM "file:///etc/passwd">]>${metadata()}',
      ),
      throwsA(isA<Saml2Exception>()),
    );
  });

  test('takes a certificate as PEM or as base64', () {
    final pem = fixture('idp.crt');
    final bare = pem
        .replaceAll(RegExp(r'-----(BEGIN|END) CERTIFICATE-----'), '')
        .replaceAll('\n', '');
    final a = IdentityProvider(
      entityId: idpEntityId,
      ssoUrl: ssoUrl,
      signingCertificates: [pem],
    );
    final b = IdentityProvider(
      entityId: idpEntityId,
      ssoUrl: ssoUrl,
      signingCertificates: [bare],
    );
    expect(a.signingCertificates, b.signingCertificates);
  });

  test('needs a certificate', () {
    expect(
      () => IdentityProvider(
        entityId: idpEntityId,
        ssoUrl: ssoUrl,
        signingCertificates: [],
      ),
      throwsArgumentError,
    );
  });
}
