# Change Log

## 10.1.1

### Fixes in 10.1.1

* **Hooks:** `connectTo` runs the startup hooks of mounted apps, and `TestClient.close` the shutdown hooks. It fails if one fails
* **WebSockets:** `close` closes the server that `websocket` started
* **Dependencies:** Requires `angel3_framework` 10.5.0

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** `contentLength` of a response is the one the handler set, or `null`, not `0`
* **Breaking:** `TestClient.service()` no longer takes a `type`. Pass a `deserializer`

### Fixes in 10.0.0

* **`isAngelHttpException()`:** Recognises the errors of `AngelHttpException.toJson`
* **Matchers:** `isJson`, `hasValidBody` and `isAngelHttpException` no longer throw on other bodies, and describe the response on a mismatch
* **Cookies:** The cookies a handler sets are in the response's `set-cookie` header
* **Basic auth:** A malformed `Basic` header is sent as it is
* **Gzip:** Several encodings, or another case, are decompressed
* **`TestClient.service`:** Returns a new service for each call
* **`TestClient.close`:** Closes its services
* **Dependencies:** Removed `angel3_container`

## 9.1.1

* Fix analyzer warnings and errors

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

## 8.0.1

* Fixed `hasStatus` mismatch message
* Fixed `hasContentType` mismatch message
* Fixed `hasValidBody` mismatch message
* Fixed `hasHeader` mismatch message
* Fixed `hasHeader` failed test case

## 8.0.0

* Require Dart >= 3.0
* Upgraded `http` to 1.0.0

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.1.1

* Fixed NNBD issues

## 4.1.0

* Updated linter to `package:lints`

## 4.0.3

* Updated README
* Fixed NNBD issue

## 4.0.2

* Resolved static analysis warnings

## 4.0.1

* Updated AUTHORS and LICENSE

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.0.1

* Update badge.
* Handle userInfo + basic auth.

## 2.0.0

* Update to work with `client@2`.

## 2.0.0-alpha.4

## 2.0.0-alpha.3

* Update `http` dependency.

## 2.0.0-alpha.2

* Explicitly import `package:angel_framework/http.dart`.

## 2.0.0-alpha.1

* Update for compliance with newer `angel_client`.

## 2.0.0-alpha

* Depend on Dart 2 and Angel 2.

## 1.1.0+1

* Dart 2/strong mode fixes.
* Pass a `useZone` flag to `AngelHttp` through `TestServer`.
