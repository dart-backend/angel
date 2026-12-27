# Change Log

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

### Fixes in 10.1.0

* **Callbacks:** A query string that cannot be decoded is a `400`

## 10.0.1

### Fixes in 10.0.1

* **Docs:** Rewrote the README, with a complete GitHub example

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** Renamed from `angel3_auth_oauth2`: depend on `angel3_auth_client`, and import `package:angel3_auth_client/angel3_auth_client.dart`
* **Breaking:** Each login has a random `state`, kept in a signed cookie until `loginTimeout`. A callback without it goes to `onError` as `invalid_state`

### New in 10.0.0

* **OpenID Connect:** `openId`, such as from `OpenIdOptions.discover`, checks the ID token of each login. The verifier finds the `IdToken` in `req.container`. `OpenIdProvider.endSessionUrl` signs the user out of the provider
* **Cookies:** `cookieName`, `cookieKey`, `cookieSameSite`, `cookiePath` and `maxLogins` set up the login cookies
* **Requests:** `httpClient` and `tokenTimeout` (30 seconds by default) apply to requests to the provider. `close()` closes the strategy and its client
* **Provider options:** `authorizationParameters` adds parameters to the authorization URL, such as `prompt`. `basicAuth: false` sends the client secret in the form

### Fixes in 10.0.0

* **Security:** The result of `onError` is never taken for a user, where a declined login could sign one in. It is sent as the response
* **Starting a login:** Redirects to the provider, where it answered `400`
* **PKCE:** Each login uses its own code verifier
* **Callback:** A malformed callback is `invalid_request`, an error of the provider keeps its `error`, and an unreachable provider is a `502`. A link with only a `code` starts a login
* **`form_post`:** A posted callback, as of Sign in with Apple, works with `cookieSameSite: SameSite.none`
* **Login cookies:** Logins in several tabs no longer replace each other. A browser keeps at most `maxLogins` (5 by default)
* **Settings:** Unsafe settings throw an `ArgumentError`, such as a `cookieKey` under 16 bytes. Give the key as bytes, as from `utf8.encode`
* **Client without a secret:** Sends only its `client_id`
* **Verifier:** May return `null` to refuse a user
* **HTTP client:** Logins share one client, which stays open if a verifier closes its `oauth2.Client`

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
