# Change Log

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** `RateLimiter.handleRequest` returns the result of `rejectRequest`, not always `false`. The default still throws a `429`

### New in 10.0.0

* **`CsrfFilter`:** A middleware against cross-site request forgery, which checks the origin and a token, sent in the `X-XSRF-TOKEN` header or a `_csrf` form field. See `example/csrf.dart`
* **`CookieSigner.readPayload`:** Gives the payload of a properly signed cookie

### Fixes in 10.0.0

* **Security:** `CookieSigner` compares signatures in constant time
* **`CookieSigner`:** Values containing `.` work, and a signed cookie keeps its `SameSite`
* **`InMemoryRateLimiter`:** Removes ended windows from memory
* **`Retry-After`:** Is at least 1 second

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

## 7.0.0

* Require Dart >= 2.17

## 6.0.1

* Fixed AngelHttpException error

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.1.0

* Updated linter to `package:lints`

## 3.0.1

* Run `dartfmt -w .` to correct the formating
* Updated example

## 3.0.0

* Migrated to support Dart >= 2.12 NNBD

## 2.0.0-alpha.1

* Make `ServiceRateLimiter` more fail-proof.

## 2.0.0-alpha

* Angel 2 updates. Remove previous functionality.
* Add `CookieSigner`, `RateLimiter`/`InMemoryRateLimiter`/`ServiceRateLimiter`
