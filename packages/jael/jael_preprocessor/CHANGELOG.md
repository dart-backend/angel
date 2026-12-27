# Change Log

## 10.1.1

### Fixes in 10.1.1

* **Patchers:** A `Patcher` may return a `Document?`, or a `Future` of one

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** The parent of an `extend` and the includes of a template are read relative to its own directory, not that of the first template
* **Breaking:** Requires `jael3` 10, `belatuk_code_buffer` 6 and `belatuk_symbol_table` 6

### Fixes in 10.0.0

* **Blocks:** Nested blocks get their default content. One with the name of the block it overrides no longer recurses forever
* **Errors:** Without an `onError`, errors are thrown as a `JaelError`. A missing or invalid parent or include is reported
* **Cycles:** Templates that extend or include themselves are reported, instead of looping
* **Paths:** Works with file systems such as that of `jael_web`

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.3.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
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
* Updated `file` to 7.0.0

## 7.0.0

* Require Dart >= 2.17

## 6.0.1

* Fixed `jael3` version

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.2.0

* Updated to use `package:belatuk_code_buffer`

## 4.1.0

* Updated to use `package:belatuk_symbol_table`
* Updated linter to `package:lints`

## 4.0.1

* Resolved static analysis warnings

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.0.1

* Fixed a bug where failed file resolutions would not become proper errors.

## 2.0.0+1

* Homepage update for Pub.

## 2.0.0

* Dart 2 updates.
* Fix a templating bug where multiple inheritance did not work.

## 1.0.0+1

* Minor change to `Patcher` signature for Dart 2 compatibility.
