# Change Log

## 10.1.1

### Fixes in 10.1.1

* **Repeated headers:** A request that repeats a CORS header is no longer a `500`. Several `Origin` headers are refused, unless every origin is allowed

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** `origin: false` disables CORS, where it allowed every origin
* **Breaking:** A refused or missing origin gets no `Access-Control-Allow-Origin` header, instead of `false`
* **Breaking:** `cors` answers only preflights. Other `OPTIONS` requests go on to your handlers
* **Breaking:** `Access-Control-Allow-Headers` is sent on preflights only
* **Breaking:** An `origin` of an unsupported type throws an `ArgumentError`, where it allowed every origin

### New in 10.0.0

* **Origins:** `origin` may be an async predicate, `Future<bool> Function(String)`

### Fixes in 10.0.0

* **No origin:** A request without an `Origin` header no longer fails with a predicate or `origin: true`
* **`preflightContinue`:** Leaves the response open for later handlers
* **`Vary`:** `origin` is added to the `Vary` header, instead of replacing it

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

* Fixed analyze error

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.1.0

* Upgraded to `lints` linter

## 4.0.1

* Updated README
* All 15 unit tests passed

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.0.0

* Updates for Dart 2 and Angel 2.
