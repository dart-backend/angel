# Change Log

## 10.3.0

### Changes in 10.3.0

* **SDK:** Requires Dart 3.14 or later

## 10.2.0

### New in 10.2.0

* **Tenants:** `OrmService.of` chooses the executor of each call with `executorOf`, such as one database per tenant (issue 151)

### Fixes in 10.2.0

* **Dependencies:** No longer depends on `postgres`

## 10.1.0

### New in 10.1.0

* **OpenAPI:** `angel3_openapi` documents the query parameters and errors of an `OrmService`. Requires `angel3_framework` 10.2.0
* **Ids:** `validateId` refuses malformed ids before a query, such as a bad UUID: a `404`, or a `400` in `create` and in queries
* **Errors:** A duplicate or foreign key error is a `409`, and a missing or invalid value a `400`, not a `500`. `OrmService.httpErrorOf` converts a `QueryError`. Requires `angel3_orm` 10.3.0

### Fixes in 10.1.0

* **`create`:** Without an `id`, for a model whose id is text, is a `400`
* **`update` and `modify`:** An `id` in the data no longer changes the record's id

## 10.0.0

### Fixes in 10.0.0

* **Security:** `$sort` accepts only the query's own columns, against SQL injection
* **`remove(null)`:** Removes only the records that match the query, not all of the table
* **`modify`:** Changes only the fields it is given
* **Queries:** Query parameters are converted to their column's type. An invalid one is a `400`
* **One record:** `update`, `modify`, `findOne` and `read` act on one record
* **`readMany`:** Works with a nullable `Id`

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

## 8.2.2

* Updated examples and test cases
* Updated README

## 8.2.1

* Updated dependencies
* [BREAKING] Updated `postgres` to 3.2.0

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

## 3.0.0

* Skipped release

## 2.0.1

* Updated linter to `package:lints`

## 2.0.0

* Fixed NNBD issues

## 2.0.0-beta.1

* Migrated to support Dart >= 2.12 NNBD

## 1.0.0

* First version.
