# Change Log

## 10.0.1

### Fixes in 10.0.1

* **Logout:** A logout message whose query string cannot be decoded is refused with a `400`, as other invalid messages are, and given to `onError`. It was a `500` if a parameter's name was not URL-encoded, and with `angel3_framework` 10.5.0 would be one if it was not UTF-8

## 10.0.0

### New in 10.0.0

* **Strategy:** `Saml2Strategy` signs users in with SAML 2.0 single sign-on, as a service provider (SP), for `AngelAuth`: a `GET` route redirects to the IdP with an `AuthnRequest` (HTTP-Redirect binding), and the ACS route receives its response (HTTP-POST binding) and passes the user's `Saml2Assertion` to a verifier
* **Responses:** `ResponseValidator` accepts a response only if it is signed by the IdP, with SHA-256 or stronger (SHA-1 if allowed), holds a single assertion (against signature wrapping), is meant for this SP, is within its validity times, and answers a waiting request, once
* **Identity provider:** `IdentityProvider.fromMetadata` reads the IdP's entity ID, HTTP-Redirect sign-in URL and signing certificates from its metadata. Several certificates can be trusted at once, for a key change
* **Service provider:** `Saml2Options.spMetadata`, served by `Saml2Strategy.metadataHandler`, describes this application for the IdP
* **Requests:** Each login's request is kept in a cookie of the browser that started it, for `requestLifetime`, and a response is accepted only from that browser, against login CSRF. Nothing is stored on the server, so a flood of logins does not fill its memory
* **Store:** `Saml2Store` remembers the used assertions until they expire; `MemorySaml2Store` keeps them in memory, for one server. When it holds `maxEntries` (100000) that have not expired, it refuses new logins rather than forget one, and it drops the expired ones in order of expiry
* **Times:** A time without a time zone, as some IdPs send, is read as UTC, not as the server's local time
* **Signatures:** A signed assertion in a signed response is checked on a copy of its own, as `xml_crypto` refused some valid signatures
* **Interoperability:** Tested with real responses of Keycloak 26.4 and SimpleSAMLphp 1.19, which sign the response and the assertion, kept as test fixtures
* **Relay state:** A `RelayState` that is a path on the site is passed to the IdP and back, in `Saml2Assertion.relayState`; any other is dropped
* **Encrypted assertions:** With `Saml2Options.spCredentials`, the SP's RSA key and certificate, an encrypted assertion (AES-GCM or AES-CBC, with RSA-OAEP) is decrypted. RSA 1.5 and Triple DES are refused. `wantAssertionsEncrypted` refuses plain assertions, and `allowedEncryptionAlgorithms` narrows the algorithms
* **Signed requests:** `signRequests` signs login and logout requests, with RSA-SHA256 or RSA-SHA512 (`requestSignatureAlgorithm`). The strategy warns if the IdP wants signed requests and it is not set. The SP's metadata publishes its certificates
* **Single logout:** With `Saml2Options.sloUrl`, routed to `Saml2Strategy.logoutHandler`, `logoutUrl` logs a user out at the IdP, with the `Saml2Assertion.subject` of their login, and the IdP's own logout requests call `onLogoutRequest`. Logout messages must be signed by the IdP
* **Redirect binding:** A deflated message is inflated up to a size limit, and duplicate SAML parameters are refused. A query signature is checked on the parameters as received, and again with lowercase escapes, as ADFS signs them
