# Change Log

## 10.3.1

### Fixes in 10.3.1

* **Date columns:** `ColumnType.dateTime` works on PostgreSQL, as `timestamp`. It was declared as `datetime`, a type that PostgreSQL does not have

## 10.3.0

### Changes in 10.3.0

* **SDK:** Requires Dart 3.14 or later

## 10.2.0

### New in 10.2.0

* **UUID columns:** `ColumnType.uuid` is `uuid` on PostgreSQL, `CHAR(36)` on MySQL and MariaDB, and `TEXT` on SQLite. Requires `angel3_orm` 10.3.0

### Fixes in 10.2.0

* **JSON columns:** `ColumnType.jsonb` works on MySQL and MariaDB, as `json`

## 10.1.0

### New in 10.1.0

* **SQLite:** `SqliteMigrationRunner`, of `package:angel3_migration_runner/sqlite.dart`, for SQLite 3.35 or later. `changeColumnType`, `setNotNull`, `dropNotNull` and changes of a primary key throw an `UnsupportedError`

## 10.0.1

### Breaking changes in 10.0.1

* **Breaking:** The MySQL and MariaDB runners use `mysql_dart` 4, which verifies the server's certificate. For a self-signed one, pass `verifyServerCertificate: false`, or trust your CA with `securityContext`. See the README

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** A migration is recorded by its `Migration.name`, not its source path, so `dart:mirrors` is not needed. Earlier records are renamed on start; an ambiguous one throws a `StateError`. See the README
* **Breaking:** The MySQL and MariaDB runners use [`mysql_dart`](https://pub.dev/packages/mysql_dart): import `package:mysql_dart/mysql_dart.dart`, and pass its `MySQLConnection`
* **Breaking:** `up` throws when a migration fails, and stops there. `MySqlSchema.run` throws when its SQL fails
* **Breaking:** Two migrations of the same name throw a `StateError`
* **Breaking:** A `String` default is always a literal, against SQL injection: write `defaultsTo('active')`, not `"'active'"`. Give SQL as `defaultsTo(RawSql('CURRENT_TIMESTAMP'))`
* **Breaking:** `numeric` and `decimal` columns keep their precision and scale. Without them, they are `numeric(17, 3)` on MySQL and MariaDB, and unbounded on PostgreSQL. Values above a database's limits throw an `ArgumentError`
* **Breaking:** `changeColumnType` takes the `precision`, `scale` and `length` of the new type (default length 255), its constraints, and `using` (PostgreSQL)
* **Breaking:** Table names are quoted per part, such as `"audit"."events"`. Put a PostgreSQL name that itself contains a `.` in double quotes

### New in 10.0.0

* **Runners:** All extend `SqlMigrationRunner<S>`. Those of MySQL and MariaDB share `MySqlFamilyMigrationRunner` and related classes
* **PostgreSQL:** `PostgresSchema.run` also takes a `Session`, such as a transaction
* **Defaults:** `changeColumnType(..., defaultValue: noDefault)` removes a default
* **Removed:** `ModifyingAlterTable.modifications`. The `connected` parameter of the runners is deprecated

### Fixes in 10.0.0

* **`changeColumnType`:** Keeps the column's other properties, and handles PostgreSQL's serial and identity columns
* **Alter tables:** Changes to a column that was added or renamed in the same alter table work, as do `setNotNull` and `dropNotNull` on MySQL and MariaDB, and `renameColumn` on MariaDB
* **Statements:** Schemas of several statements run on every database
* **Quoting:** Columns may be reserved words. Index prefixes (`body(100)`) and expressions work
* **Indexes:** Indexes in a PostgreSQL alter table are created, and `dropIndex` works
* **Recording:** On PostgreSQL, a migration runs and is recorded in one transaction. `rollback` and `reset` undo the newest first
* **Defaults:** Non-finite `double`s, and expression and `bit` defaults of MySQL 8, work
* **`runMigrations`:** Closes the runner when a migration fails, and throws its error

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.5.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.4.1

* [MySQL] Generated `int` primary key as `INT NOT NULL AUTO_INCREMENT`

## 8.4.0

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated dependencies to the latest release
* [MySQL] Fixed foreign key generation for serial primary
* [MySQL] Fixed default value generation
* [MySQL] Fixed `@Column(indexType: IndexType.unique)` generation

## 8.3.0

* Added `addIndex`, `dropIndex` and `dropPrimaryIndex`

## 8.2.2

* Fixed `MariaDbMigrationRunner` migration issues

## 8.2.1

* Updated README
* Updated examples
* Updated `PostgresMigrationRunner` error handling
* Fixed `MySqlMigrationRunner` migration issues
* Added test cases for `PostgreSQL`, `MySQL` and `MariaDB`
* Added auto increment integer primary key suppport to MySQL and MariaDB

## 8.2.0

* Require Dart >= 3.3
* Updated `lints` to 4.0.0
* Fixed MySQL migration column change [PR #127](https://github.com/dart-backend/angel/pull/127)

## 8.1.1

* Updated pubspec

## 8.1.0

* [BREAKING] Updated `postgres` to 3.0.0
* Updated repository link
* Updated `lints` to 3.0.0
* Fixed linter warnings

## 8.0.0

* Require Dart >= 3.0

## 7.1.0

* Require Dart >= 2.18

## 7.0.0

* Require Dart >= 2.17

## 6.1.0

* Fixed issue #70. Incorrectly generated SQL for `defaultsTo('Default Value')`
* Mapped timestamp to datetime for MySQL and MariaDB
* Fixed `MariaDbMigrationRunner` to work with MariaDB
* Fixed `MySqlMigrationRunner` to work with MySQL and MariaDB

## 6.0.1

* Added `MariaDbMigrationRunner` to support MariaDB migration with `mysql1` driver
* Updated `MySqlMigrationRunner` to support MySQL migration with `mysql_client` driver

## 6.0.0

* Require Dart >= 2.16
* Updated to use `mysql_client` package

## 5.0.0

* Skipped release

## 4.1.2

* Updated README

## 4.1.1

* Updated README

## 4.1.0

* Added support for `MySQL` and `MariaDB` database

## 4.0.2

* Updated README

## 4.0.1

* Updated linter to `package:lints`

## 4.0.0

* Fixed NNBD issues

## 4.0.0-beta.4

* Logged exception of the db query execution to console
* Added transaction to data insertion
* Fixed SQL column generator to remove size from none character based data type

## 4.0.0-beta.3

* Updated README
* Fixed NNBD issue
* Default database column to `varchar` type
* Default the `varchar` column size to 256

## 4.0.0-beta.2

* Resolved static analysis warnings

## 4.0.0-beta.1

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.0.0

* Bump to `2.0.0`.

## 2.0.0-beta.1

* Make `reset` reverse migrations.

## 2.0.0-beta.0

* Make `reset` reverse migrations.

## 2.0.0-alpha.5

* Support default values for columns.

## 2.0.0-alpha.4

* Include the names of migration classes when running.

## 2.0.0-alpha.3

* Run migrations in reverse on `rollback`.

## 2.0.0-alpha.2

* Run migrations in reverse on `reset`.

## 2.0.0-alpha.1

* Cast Iterables via `.cast()`, rather than `as`.

## 2.0.0-alpha

* Dart 2 update.

## 1.0.0-alpha+5

`Schema##drop` now has a named `cascade` parameter, of type `bool`.

## 1.0.0-alpha+1

* You can now pass a `connected` parameter.
