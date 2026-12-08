# Angel3 SAML 2.0

![Pub Version (including pre-releases)](https://img.shields.io/pub/v/angel3_auth_saml2?include_prereleases)
[![Discord](https://img.shields.io/discord/1060322353214660698)](https://discord.gg/3X6bxTUdCM)
[![License](https://img.shields.io/github/license/dart-backend/angel)](https://github.com/dart-backend/angel/tree/master/packages/security/auth_saml2/LICENSE)

Angel3 authentication strategy for SAML 2.0 single sign-on, as a service provider (SP): users sign in with their organisation's identity provider (IdP), such as Okta, Microsoft Entra ID, ADFS, Google Workspace or Keycloak, and `AngelAuth` gives them a JWT as with any other strategy.

## Installation

This package is not published on pub.dev yet. Depend on it from the repository, adding a `ref:` for a branch or a tag:

```yaml
dependencies:
  angel3_auth: ^10.0.0
  angel3_auth_saml2: ^10.0.0

```

## How it works

```text
Browser ── GET /auth/saml ──────────────────────► Saml2Strategy
        ◄── 302 to the IdP, with an AuthnRequest   (HTTP-Redirect binding)
Browser ── signs in at the IdP
Browser ── POST /auth/saml/acs, SAMLResponse ───► Saml2Strategy checks it,
                                                   your verifier finds the user
        ◄── AngelAuth: a JWT, or successRedirect
```

## Usage

```dart
final saml = Saml2Strategy<User>(
  Saml2Options(
    // This application, as registered at the IdP.
    spEntityId: 'https://app.example.com/saml',
    acsUrl: Uri.parse('https://app.example.com/auth/saml/acs'),
    // The IdP, from the metadata its admin console gives.
    idp: IdentityProvider.fromMetadata(
      await File('idp-metadata.xml').readAsString(),
    ),
    nameIdFormat: NameIdFormats.emailAddress,
  ),
  // Find or create the user of a checked assertion, or return null.
  (assertion, req, res) => users.findOrCreate(
    email: assertion.attribute('email') ?? assertion.nameId,
    groups: assertion.attributes['groups'] ?? const [],
  ),
);
auth.strategies['saml'] = saml;

app.get('/auth/saml/metadata', saml.metadataHandler);
app.get('/auth/saml', auth.authenticate('saml'));
app.post(
  '/auth/saml/acs',
  auth.authenticate(
    'saml',
    AngelAuthOptions(successRedirect: '/', failureRedirect: '/login-failed'),
  ),
);
```

See the [example](example/example.dart) for a complete app.

Without metadata, give the IdP's settings yourself:

```dart
IdentityProvider(
  entityId: 'http://www.okta.com/exk1234',
  ssoUrl: Uri.parse('https://acme.okta.com/app/acme_app/exk1234/sso/saml'),
  signingCertificates: [await File('okta.pem').readAsString()],
)
```

### Setting up the IdP

Give the IdP's administrator the metadata at `/auth/saml/metadata`, or these settings:

* **Entity ID** (audience): `spEntityId`
* **ACS URL** (single sign-on URL, reply URL): `acsUrl`, with the HTTP-POST binding
* **Name ID format**: `nameIdFormat`, if set
* **Signing**: the response or the assertion signed, with RSA-SHA256. AuthnRequests are not signed

### Where the user was going

A `RelayState` query parameter on the `GET` route, a path on this site, is sent to the IdP and back: `Saml2Assertion.relayState` has it, for the verifier or a `callback` to redirect to. A `RelayState` that is not a path on this site is dropped, so that it cannot send users elsewhere.

### Errors

A refused response is logged on the `angel3_auth_saml2` logger, with the reason, and passed to `onError` if it is set. `AngelAuth` then answers as for any failed login: `failureRedirect`, or a 401. Don't show the reason to the user: it can help an attacker.

### Cookies

Each login's request is kept in a cookie of the browser that started it, `__Host-saml2-<request ID>`, for `requestLifetime`: the IdP's response is accepted only from that browser, so that an attacker cannot post the response to their own login from someone else's browser and sign them in to the attacker's account. The cookie is `HttpOnly`, and over HTTPS `Secure` and `SameSite=None`, as the IdP's `POST` comes from another site. Serve the ACS URL over HTTPS: over HTTP, as in development, the cookie has no `SameSite`, and browsers may not send it with the IdP's `POST`.

### Several servers

The requests are in the browser's cookies, so any server can receive the IdP's response. `MemorySaml2Store` keeps the used assertions in memory, until they expire, so that each is accepted once: behind a load balancer, implement `Saml2Store` on a store that every instance shares, such as Redis, and pass it as `store:`. When `MemorySaml2Store` holds `maxEntries` assertions that have not expired, it refuses new logins until some expire, rather than forget one that could then be used again.

## What is checked

A response is accepted only if:

* it has no document type declaration, and is a SAML 2.0 `<Response>` with the status `Success`;
* it holds exactly one `<Assertion>`, unencrypted, and no other element of the document has the `ID` of a signed element;
* the `<Response>`, the `<Assertion>` or both carry a valid enveloped signature of themselves, by one of `IdentityProvider.signingCertificates` (never a certificate inside the response), with RSA-SHA256/512 or ECDSA-SHA256 and SHA-256/512 digests, unless `allowedSignatureAlgorithms` and `allowedDigestAlgorithms` say otherwise. `wantResponseSigned` and `wantAssertionsSigned` require either signature;
* its `Destination`, `Recipient` and `Audience` are this SP's, and its issuer is the IdP;
* its `NotBefore` and `NotOnOrAfter` times hold, within `clockSkew`. A time without a time zone is read as UTC;
* it answers a request that the browser posting it started, within `requestLifetime`. IdP-initiated logins, which answer no request, are refused unless `allowIdpInitiated` is set;
* its assertion has not been used before.

## Tested with

* Keycloak 26.4, signing both the response and the assertion with RSA-SHA256: a real response is a test fixture. Logins were also run end to end in Chrome and Firefox, with the ACS URL on HTTPS and Keycloak on another site: both browsers sent the `__Host-` cookie with Keycloak's `POST`, a response posted again was refused, and so was a response posted by a browser that did not start its login

* SimpleSAMLphp 1.19, signing both the response and the assertion with RSA-SHA256: a real response is a test fixture, and the same logins were run end to end in Chrome and Firefox. It sends a transient name ID, whatever `nameIdFormat` asks for, and the user's email as the `email` attribute: read the user from an attribute, as the example does, rather than from `nameId`

Other IdPs, such as Okta, Microsoft Entra ID and ADFS, have not been tried yet.

## Not supported yet

* Encrypted assertions (`<EncryptedAssertion>`): such a response is refused
* Signed AuthnRequests
* Single logout
