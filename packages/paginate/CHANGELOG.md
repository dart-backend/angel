# Change Log

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** `Paginator.current` is not nullable: remove the `!` of `current!`
* **Breaking:** A `Paginator` copies its items when it is created, so later changes to them are not seen
* **Breaking:** An `itemsPerPage` below `1` throws an `ArgumentError` at once
* **Breaking:** No longer depends on `angel3_framework`

### Fixes in 10.0.0

* **Last page:** `canGoForward` is `false` there, and `next` does not go past it
* **Empty pages:** Their `endIndex` is `-1`, as is their `startIndex`
* **Lazy items:** An `Iterable` is read once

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

## 8.1.0

* Updated repository link
* Updated `lints` to 3.0.0
* Fixed linter warnings

## 8.0.0

* Require Dart >= 3.0

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.1.0

* Updated linter to `package:lints`

## 3.0.1

* Updated README

## 3.0.0

* Migrated to support Dart >= 2.12 NNBD

## 2.0.0

* Dart2 + Angel2 update.
  