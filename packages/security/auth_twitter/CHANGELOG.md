# Change Log

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** `TwitterStrategy` uses the OAuth 1.0a redirect flow, not a PIN on `stdin`. The new `authorization` replaces the `client` getter
* **Breaking:** `authenticateCallback` throws a `TwitterAuthorizationException`, instead of returning the result of `onError`

### Changes in 10.0.0

* **SDK:** Requires Dart 3.14 or later
* **Dependencies:** Requires `dart_twitter_api` 0.6.0

### Fixes in 10.0.0

* **Flow:** Requests are redirected to Twitter, except its callback
* **Request tokens:** Each is used once, and kept until the callback (`requestTokenLifetime`, `maxPendingRequestTokens`)
* **Errors:** A callback without parameters, or an error page of Twitter, goes to `onError`
* **Client:** The `client` argument is used for requests to Twitter

## 9.0.0

* Require Dart >= 3.12

## 8.0.0

* Require Dart >= 3.8
* Updated `oauth1` to `belatuk_oauth1`
* Updated `lints` to 6.0.0
* Updated repository link
* Fixed linter warnings

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.0.0

* Angel 2 + Dart 2 suppport.
* Use `package:twitter` instead of `package:twit`.
* Add `TwitterAuthorizationException`.
* Add `onError` callback.
