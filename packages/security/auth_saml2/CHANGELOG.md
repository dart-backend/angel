# Change Log

## 10.0.2

### Changes in 10.0.2

* **Dependencies:** Requires `xml` 7.4.0

## 10.0.1

### Fixes in 10.0.1

* **Logout:** A logout message whose query string cannot be decoded is a `400`, and is given to `onError`

## 10.0.0

### New in 10.0.0

* **Strategy:** `Saml2Strategy` signs users in with SAML 2.0 single sign-on, as a service provider for `AngelAuth`. The verifier gets the user's `Saml2Assertion`
* **Responses:** `ResponseValidator` accepts only responses signed by the IdP with SHA-256 or stronger (SHA-1 if allowed), meant for this app, within their validity times and used once
* **Identity provider:** `IdentityProvider.fromMetadata` reads the IdP's metadata. Several certificates can be trusted, for a key change
* **Service provider:** `Saml2Strategy.metadataHandler` serves your app's metadata for the IdP
* **Requests:** Each login is kept in a cookie for `requestLifetime`, and only the browser that started it can finish it
* **Store:** `Saml2Store` remembers used assertions. `MemorySaml2Store` is for one server, and refuses new logins once it holds `maxEntries` (100000)
* **Relay state:** A `RelayState` that is a path on the site comes back in `Saml2Assertion.relayState`; any other is dropped
* **Encrypted assertions:** `Saml2Options.spCredentials` decrypts them (AES with RSA-OAEP; RSA 1.5 and Triple DES are refused). `wantAssertionsEncrypted` requires encryption, and `allowedEncryptionAlgorithms` limits the algorithms
* **Signed requests:** `signRequests` signs login and logout requests, with the `requestSignatureAlgorithm`
* **Single logout:** Set `Saml2Options.sloUrl` and route it to `Saml2Strategy.logoutHandler`. `logoutUrl` logs a user out at the IdP, whose own requests call `onLogoutRequest`
* **Interoperability:** Tested with Keycloak 26.4 and SimpleSAMLphp 1.19. Supports the redirect signatures of ADFS, and reads times without a time zone as UTC
