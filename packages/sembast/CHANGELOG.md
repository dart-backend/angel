# Change Log

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later, where it required 3.13

### Fixes in 10.1.0

* **IDs:** `read`, `modify`, `update` and `remove` of an ID that is not an integer fail with a 400 `AngelHttpException`, where they failed with a plain `FormatException`, which `angel3_framework` 10.5.0 answers with a `500`. It is still a `FormatException` too

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** A record matches a query only if it matches every field of it, where matching any field was enough
* **Breaking:** A `$sort` of `-1` sorts in descending order and `1` in ascending order, where they were the other way round
* **Breaking:** Removing all records removes only those that match the query, if there is one, where it removed every record
* **Breaking:** `findOne` throws a 404 `AngelHttpException` when no record matches, where it returned `{}`
* **Breaking:** `modify` and `update` of an id with no record throw a 404 `AngelHttpException`, where they created the record
* **Breaking:** The `id` of the data given to `create`, `modify` and `update` is not stored, as it is the key of the record; `id` in a query matches the key
* **Breaking:** Requires `angel3_framework` 10

### Fixes in 10.0.0

* **Query:** `$sort` in the query of a request sorts the records, where it was taken for a field and matched none
* **`findOne`:** The record it returns has its `id`
* **Docs:** The README tells how to migrate from 9.x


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

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.0.1

* Updated README

## 3.0.0

* Updated linter to `package:lints`
* Updated min SDK to 2.14.x

## 2.0.1

* Updated pubspec description
* Updated README

## 2.0.0

* Migrated to support Dart >= 2.12 NNBD

## 1.0.1

* Fix flaw where clients could remove all records, even if `allowRemoveAll` were `false`.

## 1.0.0

* First release
