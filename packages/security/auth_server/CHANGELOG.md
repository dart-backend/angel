# Change Log

## 10.2.0

### Changes in 10.2.0

* **SDK:** Requires Dart 3.14 or later, where it required 3.13

### Fixes in 10.2.0

* **Malformed queries:** A request whose query string cannot be decoded is a `400`, with `invalid_request` from the endpoints that read the query

## 10.1.0

### New in 10.1.0

* **Mutual TLS:** Clients may authenticate by a TLS client certificate (RFC 8705), which `verifyClientCertificate` accepts or refuses. Such a client is confidential. Override `clientCertificateOf` to read a certificate that a reverse proxy forwards, with `ClientCertificate.fromPem`. Requires `angel3_framework` 10.2.0
* **Certificate-bound access tokens:** `AccessToken.certificateThumbprint` binds a token to a client certificate: `requireToken` refuses it without that certificate, and introspection gives it. Store `ClientCertificate.thumbprint`
* **Metadata:** `ServerMetadata` takes `tlsClientCertificateBoundAccessTokens` and `mtlsEndpointAliases`, given as `tls_client_certificate_bound_access_tokens` and `mtls_endpoint_aliases`
* **Registration:** A client of `tls_client_auth` must register exactly one subject (`tls_client_auth_subject_dn` or `tls_client_auth_san_*`), and one of `self_signed_tls_client_auth` its `jwks` or `jwks_uri`. Neither is issued a secret

### Fixes in 10.1.0

* **Registration:** A `jwks` that is not a JSON object is `invalid_client_metadata`, where it was registered as it was
* **Docs:** The README is rewritten, with sections on client authentication and mutual TLS, including nginx and Apache httpd configurations that forward the client certificate. Requires `angel3_framework` 10.2.0

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** Renamed from `angel3_oauth2`: depend on `angel3_auth_server`, and import `package:angel3_auth_server/angel3_auth_server.dart`
* **Breaking:** A client that cannot be authenticated at the token endpoint is `invalid_client`, a 401 with `WWW-Authenticate: Basic`, where it was `unauthorized_client`, a 400. So is an unknown `client_id` of a device code request or grant
* **Breaking:** A grant type that the server does not support is `unsupported_grant_type`, where it was `invalid_request` or `unsupported_response_type`
* **Breaking:** A device code request is no longer taken at the token endpoint: route a `deviceAuthorizationEndpoint` (RFC 8628), and point device clients at it. A token request without a `grant_type` is `invalid_request`. Without `requestDeviceCode`, a device request is `unsupported_grant_type`
* **Breaking:** An empty client secret, of `Basic id:` or `client_secret=`, is given to `verifyClient` as `null`, as no secret is, where it was `''`: a `verifyClient` that compares it with a stored `''` must accept `null`
* **Breaking:** A device code request or grant authenticates its client, where the secret was ignored: a confidential client must give its secret. A public client gives its `client_id` alone, and `verifyClient` gets a `null` secret, for which it must return `true` for that client. A request without a client is `invalid_client`
* **Breaking:** A `client_id` or `client_secret` in the form of a request with an `Authorization: Basic` header must be that of the header, or it is `invalid_request`, where it was ignored; once the header's credentials are verified, so that wrong ones are still `invalid_client`
* **Breaking:** The `scope` of a token response is a string of space-separated scopes, as RFC 6749 requires, where it was a JSON list, which clients such as `package:oauth2` refused
* **Breaking:** The token request of an authorization code grant may leave out its `redirect_uri` (RFC 6749 §4.1.3): `exchangeAuthorizationCodeForToken` is given `null`, and must check it against the one stored with the code, which the token request must then give
* **Breaking:** At the authorization endpoint, an unknown `response_type` is `unsupported_response_type`, where it was `invalid_request`, and an unknown `client_id` is `invalid_request`, where it was a 500
* **Breaking:** `clientCredentialsGrant` is given the `scopes` of the request (RFC 6749 §4.4.2), as the password and refresh token grants are: add `Iterable<String> scopes` after its `client` parameter
* **Breaking:** An authorization code grant must use PKCE with `S256` (RFC 7636): the authorization request needs a `code_challenge` and `code_challenge_method=S256`, and the token request a `code_verifier`. Override `requiresPkce` for clients that cannot use PKCE, and `allowsPlainPkce` to accept `plain`. `exchangeAuthorizationCodeForToken` must still compare the verifier with the stored challenge, with `Pkce.validate`
* **Breaking:** The implicit grant, of `response_type=token`, is refused by default, as `unsupported_response_type`, as OAuth 2.1 and RFC 9700 have it, where every request was given to `requestAuthorizationCode`. Override the new `allowsImplicitGrant` to return `true` for clients that still use it
* **Breaking:** The token endpoint no longer injects a `Pkce` into the request's container, as it trusted a challenge sent with the verifier. Build the `Pkce` from the challenge stored with the code, as the README shows
* **Breaking:** The client id and secret of the `Authorization: Basic` header are percent-decoded (RFC 6749). A client whose secret holds a valid `%XX`, such as `a%20b`, must encode it, as `package:oauth2` does

### New in 10.0.0

* **Client authentication:** A client may give its `client_id` and `client_secret` in the form, without an `Authorization` header. A public client gives its `client_id` alone, and `verifyClient` gets a `null` secret. A client without a secret may not use the client credentials grant

* **Redirect URIs:** `registeredRedirectUri` checks the `redirect_uri` of an authorization request against those registered for the client. Once it returns one, the request may leave out its `redirect_uri`, and errors are redirected to it. By default, it returns `null`, and the endpoint behaves as before
* **Authorization endpoint:** It also reads its parameters from the form of a POST; route both GET and POST to it. `completeAuthorizationCode` gives the redirect URI with the `code` and `state`

* **Device authorization:** `deviceAuthorizationEndpoint` handles device authorization requests at an endpoint of their own (RFC 8628), as standard device clients expect: route a POST to it. It calls `requestDeviceCode`

* **Protecting resources:** `requireToken` protects the handlers after it with the server's access tokens (RFC 6750). It finds the token with `findAccessToken`, refuses one that is missing, unknown, expired, or without the required scopes, and puts the `AccessToken` in `req.container`

* **Token revocation:** `revocationEndpoint` lets a client revoke a token, as when its user logs out (RFC 7009), with `revokeToken`. It answers a 200 whether the token was revoked or not

* **Server metadata:** `metadataEndpoint` serves the `ServerMetadata` (RFC 8414), from which clients find the server's endpoints, grants and PKCE methods. Route it at `wellKnownPath`

* **Token introspection:** `introspectionEndpoint` tells a resource server whether a token is active, with its scope and expiry (RFC 7662). The caller must be a client with a secret, which `mayIntrospect` allows; by default, none is. `introspectionClaims` adds claims

* **Client registration:** `registrationEndpoint` lets a client register itself (RFC 7591), if `mayRegisterClient` accepts it. Its metadata is checked against the `ServerMetadata`, and it is issued an id, and a secret unless it is public. `registerClient` stores the `ClientRegistration`. Redirect URIs must be `https`, `http` of loopback, or of a native app's scheme, such as `com.example.app:`
* **Registration management:** With `managesClientRegistrations`, a registered client can read, update and delete its registration at the `registrationManagementEndpoint` (RFC 7592). Implement `findRegistration`, `updateClient` and `deleteClient`; the last two refuse by default
* **Client metadata:** `checkClientMetadata` is given the metadata of a registration, or of an update, before the server checks it: to refuse metadata of its own, as of OpenID Connect, or to add defaults. On an update it is also given the `current` registration, so a change can be refused
* **Server metadata:** `ServerMetadata.copyWith`, in which a `null` keeps the current value
* **Authorization requests:** `checkAuthorizationRequest` is given each authorization request's parameters, before `requestAuthorizationCode`, to check those the server does not know, as of OpenID Connect; its errors are redirected as the endpoint's others
* **Redirect URIs:** `redirectUriProblem` gives why a URI may not be a redirect URI, by the rules of registration, and `loopbackHosts` is exported

### Fixes in 10.0.0

* **Repeated parameters:** A request that gives a parameter more than once is `invalid_request`, instead of using the last value. `requireToken` refuses only a repeated `access_token`. Requires `angel3_framework` 10.1.0
* **Implicit grant:** `completeImplicitGrant` gives no `state` of a request without one, where it gave an empty `state=` (RFC 6749 §4.2.2), and form-encodes its fragment, as its error redirects are, a space as `+` (RFC 6749 Appendix B)
* **PKCE verifier:** `getPkceCodeVerifier` throws `invalid_request` of an empty `code_verifier=`, as of a missing one, where it gave `''`
* **Client credentials:** A refresh token is left out of the JSON of the response, where the response was rebuilt without it, and lost what a subclass of `AuthorizationTokenResponse` adds
* **Token responses:** The responses of the token endpoint have `Cache-Control: no-store` and `Pragma: no-cache`, as RFC 6749 §5.1 requires, so that tokens are not cached
* **Request bodies:** A body that cannot be read, such as malformed JSON, is `invalid_request`, a 400, where it could be a 500
* **Extension grants:** One of `extensionGrants` that names a grant type the server implements itself, such as `password`, which is never called, is warned about once: override the grant's method instead

* **Scopes:** The password and refresh token grants read `scope` from the form of the request, where they read the query and got none. Scopes are separated by any spaces, and empty ones are dropped
* **Authorization code:** The default `exchangeAuthorizationCodeForToken` reads `state` from the form, as the other grants do
* **PKCE:** `code_challenge_method=S256` is accepted, and the challenge is compared without its padding, and in constant time, so that standard clients are no longer refused with `invalid_grant`
* **Client authentication:** Malformed `Basic` credentials are `invalid_client`, not a 500, and non-ASCII ones, or a secret with a `$`, work. Other `Authorization` schemes, as of a proxy, are ignored. An unknown client and a wrong secret get the same error, so that guessing a secret does not confirm the client id
* **Example:** `example1.dart` starts a server, without importing from `test/`, and answers an error of its status code, where it was a 200
* **Dependencies:** Removed the unused `angel3_container` and `angel3_validate`, and moved `collection`, which only the tests use, to `dev_dependencies`
* **Tests:** The tests and example no longer use `MirrorsReflector`; `AuthorizationServer` needs no reflection

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.4.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.3.0

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated dependencies to the latest release

## 8.2.0

* Require Dart >= 3.3
* Updated `lints` to 4.0.0

## 8.1.1

* Updated repository link

## 8.1.0

* Updated `lints` to 3.0.0
* Fixed linter warnings

## 8.0.0

* Require Dart >= 3.0
* Updated to `uuid`

## 7.0.0

* Require Dart >= 2.17

## 6.0.1

* Fixed AngelHttpException error
* [Breaking] Renamed `error` to `authError` for `AuthorizationException`

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.1.1

* Updated README

## 4.1.0

* Updated linter to `package:lints`

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.3.0

* Remove `implicitGrant`, and inline it into `requestAuthorizationCode`.

## 2.2.0+1

* Parse+verify client for `authorization_code`.

## 2.2.0

* Pass `client` to `exchangeAuthorizationCodeForToken`.
* Apply `package:pedantic`.

## 2.1.0

* Updates
* Support `device_code` grants.
* Add support for [PKCE](https://tools.ietf.org/html/rfc7636).

## 2.0.0

* Angel 2 support.

## 1.0.0+1

* Dart2 updates + backwards compatibility assurance.
