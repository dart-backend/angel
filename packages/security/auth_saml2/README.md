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
    roles: roleMapping.rolesOf(assertion.attributes['groups'] ?? const []),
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

`roleMapping` maps the IdP's groups to the app's roles, for the role checks of `angel3_auth` 10.3.0, such as `requireRole('admin')`. Groups it doesn't name give no role, so a group created at the IdP can't grant one by its name:

```dart
const roleMapping = RoleMapping({
  'cn=app-admins,ou=groups,dc=example,dc=com': {'admin'},
  'Engineering': {'editor'},
});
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
* **Signing**: the response or the assertion signed, with RSA-SHA256. AuthnRequests are signed if `signRequests` is set
* **Encryption**: the assertion encrypted for the certificate of `spCredentials`, if you want it encrypted
* **Single logout URL**: `sloUrl`, with the HTTP-Redirect or HTTP-POST binding, if you use single logout

### The SP's key

Signed requests, encrypted assertions and single logout need a key of the SP, an RSA key of 2048 bits or more, with its certificate, which the metadata publishes:

```bash
openssl req -x509 -newkey rsa:3072 -nodes -keyout sp.key -out sp.crt -days 3650 -subj "/CN=app.example.com"
```

```dart
Saml2Options(
  // ...
  spCredentials: SpCredentials(
    privateKey: await File('sp.key').readAsString(), // PKCS#8 or PKCS#1 PEM
    certificate: await File('sp.crt').readAsString(),
  ),
  signRequests: true,            // sign AuthnRequests and LogoutRequests
  wantAssertionsEncrypted: true, // refuse an assertion that isn't encrypted
)
```

Keep the key out of the repository, as any secret. With `spCredentials`, an encrypted assertion (`<EncryptedAssertion>`) is decrypted, with AES-GCM or AES-CBC, its key with RSA-OAEP, unless `allowedEncryptionAlgorithms` says otherwise; RSA 1.5 and Triple DES are refused. `wantAssertionsEncrypted` refuses an assertion that isn't encrypted. Requests are signed with RSA-SHA256 (`requestSignatureAlgorithm`) in the HTTP-Redirect binding. Set `signRequests` when the IdP's metadata has `WantAuthnRequestsSigned="true"`: the strategy logs a warning otherwise.

### Single logout

Set `sloUrl`, and route it, as a `GET` and a `POST`, to `logoutHandler`. Keep `Saml2Assertion.subject` (its `toJson()`) in the user's session when they sign in, to log them out with:

```dart
final saml = Saml2Strategy<User>(
  Saml2Options(
    // ...
    sloUrl: Uri.parse('https://app.example.com/auth/saml/slo'),
    spCredentials: credentials,
    signRequests: true,
  ),
  verifier,
  // The IdP asks to log a user out: end their sessions here.
  onLogoutRequest: (request, req, res) =>
      sessions.endFor(request.subject.nameId, request.sessionIndexes),
);

app.get('/auth/saml/slo', saml.logoutHandler);
app.post('/auth/saml/slo', saml.logoutHandler);

// The user logs out: end their session here, then at the IdP.
app.post('/logout', (req, res) async {
  final subject = Saml2Subject.fromJson(await sessions.end(req));
  return res.redirect(saml.logoutUrl(res, subject, relayState: '/bye'));
});
```

The IdP logs the user out of itself and of its other applications, then sends its answer to `logoutHandler`, which calls `onLoggedOut`, or redirects to the `relayState`. When the user logs out at the IdP, or at another of its applications, the IdP sends `logoutHandler` a logout request, which calls `onLogoutRequest` and answers the IdP with a signed `<LogoutResponse>`: without `onLogoutRequest`, or if it throws, the answer says that logout failed here. Logout messages are accepted only if signed by the IdP (signed queries in the HTTP-Redirect binding, enveloped signatures in HTTP-POST), sent to `sloUrl`, recent, and, for a response, answering a request of the browser; a logout request is accepted once.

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
* it holds exactly one `<Assertion>` or `<EncryptedAssertion>`, and no other element of the document has the `ID` of a signed element. An encrypted assertion is decrypted with the key of `spCredentials`, once the response's signature, if any, is checked, with an algorithm of `allowedEncryptionAlgorithms`, and must hold one `<Assertion>` and nothing else signed; every failure to decrypt it gives the same error. `wantAssertionsEncrypted` requires it encrypted;
* the `<Response>`, the `<Assertion>` or both carry a valid enveloped signature of themselves, by one of `IdentityProvider.signingCertificates` (never a certificate inside the response), with RSA-SHA256/512 or ECDSA-SHA256 and SHA-256/512 digests, unless `allowedSignatureAlgorithms` and `allowedDigestAlgorithms` say otherwise. `wantResponseSigned` and `wantAssertionsSigned` require either signature;
* its `Destination`, `Recipient` and `Audience` are this SP's, and its issuer is the IdP;
* its `NotBefore` and `NotOnOrAfter` times hold, within `clockSkew`. A time without a time zone is read as UTC;
* it answers a request that the browser posting it started, within `requestLifetime`. IdP-initiated logins, which answer no request, are refused unless `allowIdpInitiated` is set;
* its assertion has not been used before.

## Tested with

* Keycloak 26.4, signing both the response and the assertion with RSA-SHA256: a real response is a test fixture. Logins were also run end to end in Chrome and Firefox, with the ACS URL on HTTPS and Keycloak on another site: both browsers sent the `__Host-` cookie with Keycloak's `POST`, a response posted again was refused, and so was a response posted by a browser that did not start its login. In Chrome, Keycloak required and accepted signed AuthnRequests, its encrypted assertions (AES-256-GCM, RSA-OAEP with SHA-256) were decrypted, one of them is a test fixture, and single logout started at either end worked in both bindings

* SimpleSAMLphp 1.19, signing both the response and the assertion with RSA-SHA256: a real response is a test fixture, and the same logins were run end to end in Chrome and Firefox. It sends a transient name ID, whatever `nameIdFormat` asks for, and the user's email as the `email` attribute: read the user from an attribute, as the example does, rather than from `nameId`. In Chrome, it accepted signed AuthnRequests, its encrypted assertions (AES-128-CBC, RSA-OAEP) were decrypted, one of them is a test fixture, and single logout started at either end worked in the HTTP-Redirect binding

Other IdPs, such as Okta, Microsoft Entra ID and ADFS, have not been tried yet.
