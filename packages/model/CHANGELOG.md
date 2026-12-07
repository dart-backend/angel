# Change Log

## 10.2.0

### Changes in 10.2.0

* **SDK:** Requires Dart 3.14 or later, where it required 3.13

## 10.1.0

### Deprecations in 10.1.0

* **Deprecated:** `Model.idAsInt`, which is `-1` for every record of a UUID or other text key, so that a query of it matches nothing. Use `id`, or `int.parse(id!)` of an integer key. It is to be removed in 11.0.0

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** `none` is an instance of `None` (`const None()`), as documented, so `none is None` is true; compare types with `None` (`T == None`), as `T == none` is now false
* **Breaking:** `None` is a `final class` with a `const` constructor; every `None` equals `none`, which can no longer be in constant sets or a constant map key

### Fixes in 10.0.0

* **Docs:** The README tells how to install and use the package, and how to migrate from 9.x


## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.4.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.3.1

* Updated README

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
* Fixed analyser warnings

## 8.0.0

* Require Dart >= 3.0

## 7.1.0

* Return -1 instead of throwing exception when id is null
* Added `idAsString` to return id or "" if null
* Added `AuditableModel`

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.1.1

* Removed `error`

## 3.1.0

* Updated linter to `package:lints`

## 3.0.2

* Updated README
* Updated `idAsInt` to return `-1` instead of `null` for invalid id

## 3.0.1

* Updated README

## 3.0.0

* Migrated to support Dart >= 2.12 NNBD

## 2.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 1.0.3

* `idAsInt` returns `null` when `id` is `null`.

## 1.0.2

* `idAsInt` now uses `int.tryParse`.

## 1.0.1

* Add `idAsInt`.

## 1.0.0+1

* Update constraint to work with Dart 2.
