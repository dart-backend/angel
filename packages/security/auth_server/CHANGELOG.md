# Change Log

## 10.2.0

### Changes in 10.2.0

* **SDK:** Requires Dart 3.14 or later

### Fixes in 10.2.0

* **Malformed queries:** A query string that cannot be decoded is a `400`, `invalid_request`

## 10.1.0

### New in 10.1.0

* **Mutual TLS:** Clients may authenticate by a TLS certificate (RFC 8705), which `verifyClientCertificate` checks. Behind a proxy, override `clientCertificateOf`. Requires `angel3_framework` 10.2.0
* **Certificate-bound tokens:** With `AccessToken.certificateThumbprint`, `requireToken` accepts a token only with its certificate. Store `ClientCertificate.thumbprint`
* **Metadata:** `ServerMetadata` takes `tlsClientCertificateBoundAccessTokens` and `mtlsEndpointAliases`
* **Registration:** A `tls_client_auth` client registers one certificate subject, and a `self_signed_tls_client_auth` one its `jwks` or `jwks_uri`. Neither gets a secret

### Fixes in 10.1.0

* **Registration:** A `jwks` that is not a JSON object is `invalid_client_metadata`

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** Renamed from `angel3_oauth2`: depend on `angel3_auth_server`, and import `package:angel3_auth_server/angel3_auth_server.dart`
* **Breaking:** Authorization codes require PKCE with `S256` (RFC 7636). Compare the verifier with the stored challenge, using `Pkce.validate`. To relax this, override `requiresPkce` or `allowsPlainPkce`
* **Breaking:** The implicit grant is refused by default, as in OAuth 2.1. Override `allowsImplicitGrant` for clients that still need it
* **Breaking:** `Pkce` is no longer injected into the request's container. Build it from the challenge stored with the code, as the README shows
* **Breaking:** Device code requests need their own `deviceAuthorizationEndpoint` (RFC 8628), instead of the token endpoint. Point device clients at it
* **Breaking:** Device code requests and grants authenticate the client, so confidential clients must send their secret
* **Breaking:** `verifyClient` gets a `null` secret for a public client, or an empty secret, instead of `''`. Return `true` for clients that need none
* **Breaking:** A `client_id` or `client_secret` in the form must match the `Authorization: Basic` header, or it is `invalid_request`
* **Breaking:** The id and secret in the `Authorization: Basic` header are percent-decoded, so clients must encode a secret such as `a%20b`
* **Breaking:** `clientCredentialsGrant` takes the requested scopes: add `Iterable<String> scopes` after its `client` parameter
* **Breaking:** `exchangeAuthorizationCodeForToken` gets a `null` `redirect_uri` if the request has none. Check it against the one stored with the code
* **Breaking:** The `scope` of a token response is a space-separated string, not a JSON list
* **Breaking:** Errors follow the RFCs: a client that cannot be authenticated is `invalid_client` (`401`), an unknown grant is `unsupported_grant_type`, and an unknown `response_type` is `unsupported_response_type`
* **Breaking:** At the authorization endpoint, an unknown `client_id` is `invalid_request` instead of a `500`. A token request without a `grant_type` is `invalid_request`

### New in 10.0.0

* **Client authentication:** Clients may send `client_id` and `client_secret` in the form. Public clients send only their `client_id`, and may not use the client credentials grant
* **Redirect URIs:** `registeredRedirectUri` checks the `redirect_uri` against those registered. `redirectUriProblem` tells why one is not allowed, and `loopbackHosts` is exported
* **Authorization endpoint:** Also accepts POST. `completeAuthorizationCode` gives the redirect with the `code` and `state`, and `checkAuthorizationRequest` checks extra parameters
* **Device authorization:** `deviceAuthorizationEndpoint` calls `requestDeviceCode` (RFC 8628)
* **Protecting resources:** `requireToken` protects routes with access tokens, found by `findAccessToken` (RFC 6750). Read the `AccessToken` from `req.container`
* **Token revocation:** `revocationEndpoint` calls `revokeToken` (RFC 7009)
* **Token introspection:** `introspectionEndpoint` tells the clients that `mayIntrospect` allows whether a token is active (RFC 7662). `introspectionClaims` adds claims
* **Server metadata:** `metadataEndpoint` serves the `ServerMetadata` at `wellKnownPath` (RFC 8414). `ServerMetadata.copyWith` changes it
* **Client registration:** `registrationEndpoint` registers the clients that `mayRegisterClient` accepts (RFC 7591), and `registerClient` stores them. `checkClientMetadata` can change or refuse their metadata
* **Registration management:** With `managesClientRegistrations`, clients manage their registration at `registrationManagementEndpoint` (RFC 7592). Implement `findRegistration`, `updateClient` and `deleteClient`

### Fixes in 10.0.0

* **Security:** Token responses are not cached, PKCE challenges are compared in constant time, and an unknown client gets the same error as a wrong secret
* **Repeated parameters:** A repeated parameter is `invalid_request`. Requires `angel3_framework` 10.1.0
* **PKCE:** Standard clients using `S256` work. An empty `code_verifier` is `invalid_request`
* **Client authentication:** Malformed `Basic` credentials are `invalid_client`, and non-ASCII ones work
* **Implicit grant:** `completeImplicitGrant` leaves out an empty `state`, and form-encodes its fragment
* **Grants:** The password and refresh token grants read `scope`, and the authorization code grant `state`, from the form
* **Client credentials:** The response keeps the fields that a subclass of `AuthorizationTokenResponse` adds
* **Request bodies:** A body that cannot be read is `invalid_request`
* **Extension grants:** One of `extensionGrants` that names a built-in grant logs a warning: override that grant's method instead
* **Dependencies:** Removed `angel3_container` and `angel3_validate`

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
