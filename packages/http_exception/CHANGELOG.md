# Change Log

## 10.0.1

### Changes in 10.0.1

* **SDK:** Requires Dart 3.14 or later, where it required 3.13

## 10.0.0

### New in 10.0.0

* `fromMap` and `fromJson` take an optional `fallbackStatusCode`, used when the map has no valid status code

### Fixes in 10.0.0

* **`fromMap`:** Accepts a status code as digits (`"404"`) or a whole double (`404.0`), uses only codes 100–599 (else 500), and defaults the message by status (e.g. `404`)
* **`fromJson`:** Throws `FormatException` for JSON that is not an object
* **`toJson`:** Returns a copy of `errors`
* **Docs:** The README tells how to install and use the package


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

## 8.0.0

* Require Dart >= 3.0

## 7.0.0

* Require Dart >= 2.17

## 6.0.1

* Updated README

## 6.0.0

* Require Dart >= 2.16
* [**Breaking**] `error` for `AngelHttpException` is no longer mandatory

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.1.0

* Upgraded to `lints` linter

## 3.0.2

* Updated LICENSE link

## 3.0.1

* Updated README

## 3.0.0

* Migrated to support Dart >= 2.12 NNBD

## 2.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 1.1.0

* Emit `is_error` and `status_code` in `toJson()`.
* No more `camelCase` at all.

## 1.0.0+3

* Slightly relax the deserialization of `errors`.

## 1.0.0+2

* Added a backwards-compatible way to cast the `errors` List.

## 1.0.0+1

* Dart 2 updates.
