# Change Log

## 10.2.0

### Changes in 10.2.0

* **SDK:** Requires Dart 3.14 or later

## 10.1.0

### New in 10.1.0

* **Errors:** The executors classify database errors (`classifyError`), such as a duplicate key. Requires `angel3_orm` 10.3.0

## 10.0.1

### Breaking changes in 10.0.1

* **Breaking:** Requires `mysql_dart` 4.0.0

### Fixes in 10.0.1

* **Time zones:** With `MariaDbExecutor`, a `where` clause on a local `DateTime` matches the rows written with it. Requires `angel3_orm` 10.0.1

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** `MySqlExecutor` uses [`mysql_dart`](https://pub.dev/packages/mysql_dart), instead of `mysql_client`: import `package:mysql_dart/mysql_dart.dart`, and pass its `MySQLConnection`
* **Breaking:** `MariaDbExecutor` uses `mysql_dart` instead of `mysql1`, and works with MySQL too. Import `package:angel3_orm_mysql/angel3_orm_mysql.dart`, not `src/orm_mariadb.dart`

### New in 10.0.0

* **Logging:** `MySqlExecutor` has a public `logger`

### Fixes in 10.0.0

* **Connections:** Commands of a connection run one at a time, and `close` waits for them
* **Transactions:** All queries of a transaction finish before its `COMMIT` or `ROLLBACK`. A nested transaction is part of the outer one
* **Inserts:** Return their own row, not one of another connection
* **Parameters:** Non-ASCII column names work
* **Values:** An invalid date, such as `0000-00-00`, is `null`. `MariaDbExecutor` reads times right around daylight saving changes

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.5.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release
* Changed `_` prefix in the models to `Entity` suffix. `_` prefix is still maintained for backward compatibility.

## 8.4.0

* Added support for `<Class>Entity` and `Entity<Class>` as data model
* Updated test cases to use `<Class>Entity` as data model

## 8.3.1

* Updated test cases
* Updated deletion to return deleted record(s)
* Fixed select and insert query returning incorrect data when the joined tables have same field names
* Fixed issues due to breaking changes in `analyzer` 7.3.0

## 8.3.0

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated dependencies to the latest releases
* Fixed issue #98: Take `@SerializableField` properties into account when generating `Query.parseRow`
* Migrated test cases from `angel3_orm_test` into the package
* Removed dependency on `angel3_orm_test`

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

## 7.1.0-beta.1

* [Breaking] Require Dart >= 2.19
* Added type check on "batch" column

## 7.0.1

* Reduced debugging verbosity

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Fixed temporal data type
* Fixed `MariaDbExcutor` transaction
* Updated to `lints` 2.0.0

## 6.0.0-beta.3

* Fixed transaction for `MariaDbExecutor`
* Fixed transaction for `MySqlExecutor`
* Fixed error for non `id` primary key
* Changed test cases to use tables instead of temporary tables to overcome limitations

## 6.0.0-beta.2

* Updated README

## 6.0.0-beta.1

* Require Dart >= 2.16
* Added support for MariaDB 10.2.x with `mysql1` driver
* Added support for MySQL 8.x.x with `mysql_client` driver

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.0.0

* Skipped release

## 2.0.0

* Skipped release

## 2.0.0-beta.3

* Updated linter to `package:lints`

## 2.0.0-beta.2

* Fixed NNBD issues

## 2.0.0-beta.1

* Migrated to support Dart >= 2.12 NNBD

## 1.0.0

* First version.
