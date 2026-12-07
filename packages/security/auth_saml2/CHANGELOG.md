# Change Log

## 10.0.0

### New in 10.0.0

* **Strategy:** `Saml2Strategy` signs users in with SAML 2.0 single sign-on, as a service provider (SP), for `AngelAuth`: a `GET` route redirects to the IdP with an `AuthnRequest` (HTTP-Redirect binding), and the ACS route receives its response (HTTP-POST binding) and passes the user's `Saml2Assertion` to a verifier
* **Responses:** `ResponseValidator` accepts a response only if it is signed by one of the IdP's certificates, on the `<Response>`, the `<Assertion>` or both, with SHA-256 or stronger (SHA-1 if allowed); it holds one unencrypted assertion, with no other element sharing its `ID`, against signature wrapping; it is for this SP (`Destination`, `Recipient`, `Audience`), from the IdP (`Issuer`), within its validity times and the clock skew, and answers a waiting request once. A document type declaration is refused
* **Identity provider:** `IdentityProvider.fromMetadata` reads the IdP's entity ID, HTTP-Redirect sign-in URL and signing certificates from its metadata. Several certificates can be trusted at once, for a key change
* **Service provider:** `Saml2Options.spMetadata`, served by `Saml2Strategy.metadataHandler`, describes this application for the IdP
* **Store:** `Saml2Store` remembers requests and used assertions; `MemorySaml2Store` keeps them in memory, for one server
* **Interoperability:** Tested with a real response of Keycloak 26.4, which signs the response and the assertion, kept as a test fixture
* **Relay state:** A `RelayState` that is a path on the site is passed to the IdP and back, in `Saml2Assertion.relayState`; any other is dropped
