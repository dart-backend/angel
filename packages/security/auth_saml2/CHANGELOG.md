# Change Log

## 10.0.0

### New in 10.0.0

* **Strategy:** `Saml2Strategy` signs users in with SAML 2.0 single sign-on, as a service provider (SP), for `AngelAuth`: a `GET` route redirects to the IdP with an `AuthnRequest` (HTTP-Redirect binding), and the ACS route receives its response (HTTP-POST binding) and passes the user's `Saml2Assertion` to a verifier
* **Responses:** `ResponseValidator` accepts a response only if it is signed by one of the IdP's certificates, on the `<Response>`, the `<Assertion>` or both, with SHA-256 or stronger (SHA-1 if allowed); it holds one unencrypted assertion, with no other element sharing its `ID`, against signature wrapping; it is for this SP (`Destination`, `Recipient`, `Audience`), from the IdP (`Issuer`), within its validity times and the clock skew, and answers a waiting request once. A document type declaration is refused
* **Identity provider:** `IdentityProvider.fromMetadata` reads the IdP's entity ID, HTTP-Redirect sign-in URL and signing certificates from its metadata. Several certificates can be trusted at once, for a key change
* **Service provider:** `Saml2Options.spMetadata`, served by `Saml2Strategy.metadataHandler`, describes this application for the IdP
* **Requests:** Each login's request is kept in a cookie of the browser that started it (`__Host-saml2-<ID>`, `HttpOnly`, and `Secure` and `SameSite=None` over HTTPS), for `requestLifetime`, and a response is accepted only if it answers a request of the browser that posts it, against login CSRF. `ResponseValidator.validate` takes the browser's `requestIds`. Nothing is stored on the server for a request, so a flood of logins started does not fill memory or drop other users' requests
* **Store:** `Saml2Store` remembers the used assertions until they expire; `MemorySaml2Store` keeps them in memory, for one server. When it holds `maxEntries` (100000) that have not expired, it refuses new logins rather than forget one, and it drops the expired ones in order of expiry
* **Times:** A time without a time zone, as some IdPs send, is read as UTC, not as the server's local time
* **Signatures:** A signed assertion in a signed response is checked on a copy of the assertion alone, with the namespaces it inherits declared on it, which canonicalizes as in the response. `xml_crypto` takes the namespaces above a `<SignedInfo>`, which a canonicalization with an `<InclusiveNamespaces PrefixList>` adds, from the first `<SignedInfo>` of the document, the response's, so it refused a valid assertion signature whose prefix list names a prefix declared within the response but not on it
* **Interoperability:** Tested with real responses of Keycloak 26.4 and SimpleSAMLphp 1.19, which sign the response and the assertion, kept as test fixtures
* **Relay state:** A `RelayState` that is a path on the site is passed to the IdP and back, in `Saml2Assertion.relayState`; any other is dropped
