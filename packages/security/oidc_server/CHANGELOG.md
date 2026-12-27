# Change Log

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.1

### Fixes in 10.0.1

* **Docs:** Rewrote the README

## 10.0.0

### New in 10.0.0

* **OpenID Provider:** `OpenIdServer` extends the `AuthorizationServer` of `angel3_auth_server` into an OpenID Provider (OpenID Connect Core 1.0). Implement `subjectOf`, `clientIdOf` and `claimsOf`
* **Signing keys:** `OpenIdSigningKey` is an `RS256` or `ES256` key. Generate one, store its `toJson()` as a secret, and load it with `fromJwk`. A server needs at least one RS256 key, of 2048 bits or more
* **ID tokens:** `issueIdToken` signs an ID token, valid for `idTokenLifetime` (10 minutes by default), and `IdTokenResponse` returns it. Pass the `OpenIdRequest` and `OpenIdClientMetadata`, from which it takes the `nonce`, algorithm and `auth_time` rule
* **Authorization requests:** `requestAuthorizationCode` gets the parsed `OpenIdRequest`, with its `nonce`, `prompt` and `max_age`. A malformed one is `invalid_request`
* **Signing in:** `OpenIdRequest.interactions` tells whether the user must sign in, pick an account or consent before a code is issued. Ask it once, then finish with `completeAuthorizationCode`, as the README shows
* **Requests without a scope:** They may get an ID token too. Decide from the scopes you grant, not from `OpenIdRequest.isOpenId`
* **JWKS:** `jwksEndpoint` publishes the public `signingKeys`, so keys can be rotated
* **UserInfo:** `userInfoEndpoint` returns the claims that the token's scopes allow, by `standardScopeClaims` or your own `scopeClaims`
* **Logout:** `endSessionEndpoint` signs a user out at a client's request. Implement `endSession`, which refuses by default, and `postLogoutRedirectUrisOf`
* **Client registration:** `checkClientMetadata` checks the OpenID Connect metadata of clients, and `OpenIdClientMetadata` reads it back
* **Configuration:** `openIdConfigurationEndpoint` serves the OpenID Provider configuration at `openIdConfigurationPath`
