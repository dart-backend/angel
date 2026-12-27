# Change Log

## 10.3.0

### Changes in 10.3.0

* **SDK:** Requires Dart 3.14 or later

### Fixes in 10.3.0

* **Reconnecting:** A query on a connection that the server closed is sent again, also with `postgres` 3.7.1

## 10.2.0

### New in 10.2.0

* **Errors:** The executors classify database errors (`classifyError`), such as a unique violation. Requires `angel3_orm` 10.3.0

## 10.1.0

### Breaking changes in 10.1.0

* **Breaking:** PostgreSQL 16 or later is required, not 14

### Fixes in 10.1.0

* **Queries:** A value that a query does not use no longer makes it fail

## 10.0.3

### New in 10.0.3

* **Logging:** `PostgreSqlPoolExecutor` logs its queries and errors at `FINE`

### Fixes in 10.0.3

* **Security:** Values of queries and rows are logged only in debug mode, as they may be personal data. Requires `angel3_orm` 10.0.2
* **Logging:** Query errors are logged at `FINE`, as they are also thrown. Broken connections are logged at `WARNING`
* **Reconnecting:** `PostgreSqlExecutor` with an `endpoint` replaces a broken connection once, also for a `transaction`, and not after `close`. A query that may have run is not sent again
* **Reconnecting:** Without an `endpoint`, it cannot reconnect: a query throws the connection's error. Give the `endpoint` and `settings`

## 10.0.2

### Fixes in 10.0.2

* **`PostgreSqlPoolExecutor`:** Inserts and deletes work, where they failed with `syntax error at or near "RETURNING"`

## 10.0.1

### Breaking changes in 10.0.1

* **Breaking:** A local `DateTime` is stored as UTC. Rows that an app outside UTC wrote before are read shifted. To fix them, `UPDATE` each `timestamp` column with `SET created_at = created_at AT TIME ZONE '<the app's time zone>' AT TIME ZONE 'UTC'`
* **Breaking:** A `DateTime` in a `date` column is the date of its UTC time. Write a date as `DateTime.utc(year, month, day)`

### Fixes in 10.0.1

* **Time zones:** A `where` clause on a local `DateTime` matches the rows written with it. Requires `angel3_orm` 10.0.1

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** A failed `transaction` throws the original error, such as a `PgException`, not a `StateError`
* **Breaking:** Requires `angel3_orm` 10 and `postgres` 3.5.20

### New in 10.0.0

* **Nested transactions:** Call `transaction` on the executor given to the callback: it runs in a savepoint, rolled back alone if it throws

### Fixes in 10.0.0

* **Transactions:** `PostgreSqlPoolExecutor.transaction` works as that of `PostgreSqlExecutor`. A failed one is rolled back once

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.5.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.4.0

* Added support for `<Class>Entity` and `Entity<Class>` as data model
* Migrated data modesl in test cases from `_<Class>` to  `<Class>Entity`

## 8.3.1

* Updated test cases
* Fixed issues due to breaking changes in `analyzer` 7.3.0

## 8.3.0

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated dependencies to the latest release
* Take @SerializableField properties into account when generating `Query.parseRow` (#98)
* Removed dependency on `angel3_orm_test`
* Migrated test cases from `angel3_orm_test`
* Skipped test cases for nullable primary key

## 8.2.2

* Fixed analyzer warnings

## 8.2.1

* Updated dependencies

## 8.2.0

* Require Dart >= 3.3
* Updated `lints` to 4.0.0

## 8.1.0

* Updated repository links
* Updated `lints` to 3.0.0
* Fixed linter warnings
* [BREAKING] Updated `postgres` to 3.0.0

## 8.0.0

* Require Dart >= 3.0

## 7.1.0-beta.1

* Require Dart >= 2.19

## 7.0.1

* Reduced debugging verbosity

## 7.0.0

* Require Dart >= 2.17

## 6.1.0

* Fixed #71. Restablish broken connection automatically.

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.3.0

* Updated test cases
* Fixed test cases failing on terminaless `stdout`

## 3.2.1

* Fixed null safety errors

## 3.2.0

* Added `package:postgres_pool` for connection pooling

## 3.1.0

* Updated linter to `package:lints`

## 3.0.1

* Fixed json data issue

## 3.0.0

* Fixed NNBD issues

## 3.0.0-beta.2

* Updated README

## 3.0.0-beta.1

* Migrated to support Dart >= 2.12 NNBD

## 2.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 1.1.0-beta.1

* Improvements in how transactions are handled; rethrow failed exceptions after rolling back.
* Remove deprecated executor classes.

## 1.1.0-beta

* Updates for `package:angel_orm@2.1.0-beta`.

## 1.0.0

* Bump to `1.0.0`. This package has actually been stable for several months.

## 1.0.0-dev.4

* Port tests to use `angel_orm_test`.

## 1.0.0-dev.3

* Support for `tableName`.

## 1.0.0-dev.2

* Add optional logging.

## 1.0.0-dev.1

* Changes to work with `package:angel_orm@2.0.0-dev.15`.

## 1.0.0-dev

* First version.
