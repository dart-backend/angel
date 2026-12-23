# Change Log

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later, where it required 3.13

### Fixes in 10.1.0

* **Callbacks:** A login or callback request whose query string cannot be decoded is a `400`

## 10.0.1

### Fixes in 10.0.1

* **Docs:** The README is rewritten, with a complete GitHub example, and shows how to authenticate to the token endpoint with a TLS client certificate

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** Renamed from `angel3_auth_oauth2`: depend on `angel3_auth_client`, and import `package:angel3_auth_client/angel3_auth_client.dart`
* **Breaking:** Each login has a random `state`, checked on the callback (against login CSRF), and kept with its PKCE verifier in a signed, `HttpOnly` cookie that expires after the new `loginTimeout`. A callback without it goes to `onError` as `invalid_state`

### New in 10.0.0

* New options: `cookieName`, `cookieKey`, `cookieSameSite`, `cookiePath` (as behind a proxy that changes paths), `loginTimeout`, `maxLogins`, `httpClient`, and `tokenTimeout` (30 seconds by default), after which the callback is a 502. `close()` closes the strategy and its HTTP client
* `authorizationParameters`, more query parameters of the authorization URL, such as `access_type`, `prompt` or `response_mode`
* `basicAuth`, `false` to send the client secret to the token endpoint in the form (`client_secret_post`)
* **OpenID Connect:** `openId`, an `OpenIdOptions`, also from `OpenIdOptions.discover`, checks the ID token of each login: its signature (`RS256` or `ES256`), issuer, audience, expiry, `nonce` and `at_hash`. The verifier finds the `IdToken` in `req.container`; a refused one goes to `onError` as `invalid_token`. `OpenIdProvider.endSessionUrl` signs the user out of the provider. The provider's URLs must be `https`

### Fixes in 10.0.0

* **Callback:** Errors are answered consistently. A malformed callback, or one with a wrong `state`, goes to `onError` as `invalid_request` or `invalid_state`; an error of the provider, as when the user refuses, with its own `error`, `error_description` and `error_uri`; a provider that cannot be reached, or gives an unreadable answer, is a 502. `response_mode=form_post` is supported. A request is a callback only if it has an `error`, or a `code` and a `state`, so that a link with a `code` of its own starts a login. Repeated query parameters of the authorization endpoint are kept
* **HTTP clients:** Without an `httpClient`, the strategy's own client is shared by every login, rather than one of each, which the token exchange of a failure left open
* **Login cookies:** A browser keeps the cookies of at most `maxLogins` logins (5 by default), so that the `Cookie` header does not grow too large. A crafted callback does not end the logins in progress. Logins started with `angel3_auth_oauth2` 10.0.0 can still be finished
* **Settings:** Settings that cannot work, or are not safe, throw an `ArgumentError`: `response_mode=form_post` without `SameSite.none`, an invalid `cookieName`, and a `cookieKey` under 16 bytes. Give the key as bytes, as of `utf8.encode`. Others are warned about, as `SameSite.none` with an `http` redirect URI
* **Docs:** The README samples compile, and the example's `parseParamsFromGithub`, of the type of `getParameters` and of JSON values as they are, is passed, as GitHub answers the token request as a form
* **Example:** It reads the GitHub credentials and the `jwtKey` from environment variables, where it had an app's id and secret in its source, and refuses a login without a GitHub user, as does the README's
* **Client without a secret:** Sends its `client_id` alone to the token endpoint, rather than an empty secret, by HTTP Basic or in the form
* **Starting a login:** Redirects to the provider, where it answered `400`: a request with `code` or `error` is now the callback
* **PKCE:** Each login uses its own code verifier for the token exchange, which providers that check PKCE refused
* **`onError`:** Its result is never taken for a user (a declined login signed users in when users are maps), and is sent as the response. A malformed callback is `invalid_request`, and an unreachable provider is a `502`
* **`form_post`:** A posted callback (e.g. Sign in with Apple) is read from its form, with `cookieSameSite: SameSite.none`
* **Cookies:** Logins in two tabs no longer replace each other's, and a client without a secret signs with a random key
* **Client:** Logins share one HTTP client, `httpClient` or the strategy's own, so that connections to the provider are kept. A verifier that closes its `oauth2.Client` does not close it
* **Verifier:** It may return `null`, of a `User` that is not nullable, to refuse a user, which `AngelAuth` answers as any failed login: its type is `FutureOr<User?> Function(...)`, of which a verifier of `FutureOr<User>` is one
* **`onError`:** A response that it writes but does not close is closed, so that `AngelAuth` does not answer it again, as with its `failureRedirect` or a 401, nor try another strategy
* **Docs:** The README tells how to install and use the package, and how to migrate from 9.x, how the routes are told apart and how a login is kept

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
* Issue: `oauth2` does not support `http` 1.0.0

## 7.0.1

* Updated example

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.1.0

* Updated linter to `package:lints`

## 4.0.2

* Updated example

## 4.0.1

* Updated README

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12.x Non NNBD

## 2.1.0

* Angel 2 + Dart 2 update
* Support for handling errors + rejections.
* Use `ExternalAuthOptions`.

## 2.0.0+1

* Meta update to improve Pub score.

## 2.0.0

* Angel 2 + Dart 2 updates.

## 1.0.2

Added `getParameters` to `AngelOAuth2Options`.
