# Change Log

## 10.4.1

### Changes in 10.4.1

* **Docs:** The README describes multi-tenancy, with a database for each tenant or with shared tables, and the public API has more comments

## 10.4.0

### Changes in 10.4.0

* **SDK:** Requires Dart 3.14 or later

## 10.3.0

### New in 10.3.0

* **Errors:** `QueryExecutor.classifyError` tells the kind of a database error, such as a unique or foreign key violation, with its column or constraint
* **Migrations:** `ColumnType.uuid` works on every database

### Fixes in 10.3.0

* **JSON queries:** Conditions on JSON columns also work on MySQL, MariaDB and SQLite. On SQLite, `contains` and `containsPair` throw an `UnsupportedError`; `asDateTime` is for PostgreSQL only
* **JSON values:** `List` fields can be stored on MySQL, MariaDB and SQLite

## 10.2.0

### Breaking changes in 10.2.0

* **Breaking:** A class that implements `Dialect` must add `rowLockSupport`, whether a `SELECT` may have `FOR UPDATE`

### New in 10.2.0

* **Dialects:** `SqliteDialect`, for SQLite 3.35 or later, which `angel3_orm_sqlite` uses

## 10.1.0

### Breaking changes in 10.1.0

* **Breaking:** PostgreSQL 16 or later is required
* **Breaking:** An insert or update returns every row it wrote, with `NULL` for the columns of a join that does not match
* **Breaking:** An update with a join other than a `LEFT JOIN` changes only the rows of the join. On MySQL, it throws a `StateError` if the query selects no id
* **Breaking:** `groupBy` and the joins throw an `ArgumentError` for a name that is not an identifier, against SQL injection. Join a `Query` in place of a subquery
* **Breaking:** The `op` of a join must be one of `=`, `!=`, `<>`, `<`, `<=`, `>` and `>=`

### New in 10.1.0

* **Queues:** `skipLocked` makes an update or delete skip the rows that another transaction has locked. It needs MySQL 8 or MariaDB 10.6
* **Sorting:** `orderBy` accepts quoted names. Use the quote of your database: on MySQL, `"order"` is a string

### Fixes in 10.1.0

* **Security:** Keys of JSON properties and of `MapQueryValues` are escaped or checked, against SQL injection
* **Queries:** These now give valid SQL: `isIn` and `isNotIn` of no values, an `offset` without a `limit`, self joins, and expression columns
* **Queries:** A query without `fields` keeps its joins, and a date predicate is combined with those of its parts
* **Updates and deletes:** They return exactly the rows they changed. A `limit` and `offset` apply in the order of `orderBy`, and may use joins
* **Updates and deletes:** Two connections no longer pick the same rows with a `limit`, as for a queue
* **Updates and deletes:** What cannot be done safely throws a `StateError`: a `groupBy`, or, on MySQL, a `limit` or `offset` for a query that selects no id. Some deletes with joins need an id too
* **Updates on MySQL:** Changing the id returns the row, and joined relations are returned
* **Inserts:** Ignore the conditions, `limit` and `offset` of the query, and return the row also with a self join
* **JSON:** `asInt`, `asDouble` and `asDateTime` compare as numbers and dates. A value of another type matches nothing, instead of failing the query
* **Unions:** Load the relations of their rows. A union throws a `StateError` if it cannot tell the values of its queries apart
* **Executors:** A query is not given values that it does not use
* **Values:** `mapToBool` reads `f` and `false` as false, and `defaultDate` is in UTC

## 10.0.2

### New in 10.0.2

* **Logging:** `debugMode` and `logValues`, for executors to log values in debug mode only

### Fixes in 10.0.2

* **Security:** The values of a query are logged only in debug mode, as they may be personal data
* **Executors:** Inserts and deletes on PostgreSQL work with every executor

## 10.0.1

### Breaking changes in 10.0.1

* **Breaking:** A `DateTime` in a `where` clause is sent as a parameter, so a local one matches the rows written with it, but not rows stored as local time before. Your own `QueryExecutor` must accept `DateTime` parameters

### Fixes in 10.0.1

* **Queries:** `isIn` and `isNotIn` of no `DateTime`s give valid SQL
* **Unions:** The queries of a `Union` no longer share values of the same name

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** Relations such as a has-many are loaded with their own queries, so a `limit` or `offset` counts records
* **Breaking:** On MySQL and MariaDB, an insert returns its row by `@angel3_insert_id`, which your own executor must bind to the driver's insert id
* **Breaking:** `Column.precision` and `Column.scale` are `null` unless given, so a `numeric` is unbounded on PostgreSQL

### New in 10.0.0

* **Relations:** `Query.loadRelations`, with `loadsRelations`, `getByKeys`, `pivotKeys`, `valueOf`, `joinedRow`, `JoinBuilder.query` and `JoinBuilder.columnNameFor`
* **Parameters:** `replacePlaceholders` swaps `@name` placeholders for a driver's, and `QueryValues.parameterNameOf` names them
* **Columns:** `Column.defaultLength`, `defaultPrecision` and `defaultScale`

### Fixes in 10.0.0

* **Security:** `like` passes its pattern as a parameter, against SQL injection
* **Updates:** A condition and a new value on the same column no longer mix, which changed the wrong rows. `update()` returns the rows it changed
* **Joins:** A relation of a relation is no longer dropped
* **MySQL and MariaDB:** Inserts without an id, `update` and `delete` return their rows. `QueryValues.compileInsertSelect` is deprecated
* **Conditions:** `notWhere`, nested and JSON conditions are combined correctly
* **Values:** `mapToDouble` and `mapToInt` convert other number types and numeric strings
* **`getOne`:** Fetches one row

## 9.1.1

* Fix analyzer warnings and errors

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.4.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.3.2

* Updated `intl` to 0.20.0

## 8.3.1

* Added support for string to bool conversion in the query results

## 8.3.0

* Set `createdAt` and `updatedAt` default to CURRENT_TIMESTAMP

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

## 7.1.0

* Require Dart >= 2.18

## 7.0.1

* Reduced debugging verbosity

## 7.0.0

* Require Dart >= 2.17

## 6.1.0

* Fixed issue #68: Support for non-nullable type
* Added `defaultValue` to `@Column` annotation

## 6.0.1

* Added `mapToDateTime`

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.1.0

* Added `MySQLDialect` to handle MySQL database specific features
* Updated `insert` and `update` query to support database without writable CTE

## 4.0.6

* Fixed multiple `orderBy` error

## 4.0.5

* Added `where.raw()`
* Added `select(List fields)`

## 4.0.4

* Changed default varchar size to 255
* Changed default primary key to serial
  
## 4.0.3

* Removed debugging messages

## 4.0.2

* Updated linter to `package:lints`
* Set `createdAt` and `updatedAt` to current datetime as default

## 4.0.1

* Fixed expressions parsing error
* Fixed json data type error
* Added debug logging to sql query execution

## 4.0.0

* Updated `Optional` package

## 4.0.0-beta.4

* Added `hasSize` to `ColumnType`

## 4.0.0-beta.3

* Updated README
* Fixed NNBD issues

## 4.0.0-beta.2

* Fixed static analysis warning

## 4.0.0-beta.1

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.1.0-beta.3

* Remove parentheses from `AS` when renaming raw `expressions`.

## 2.1.0-beta.2

* Add `expressions` to `Query`, to support custom SQL expressions that are
read as normal fields.

## 2.1.0-beta.1

* Calls to `leftJoin`, etc. alias all fields in a child query, to prevent
`ambiguous column a0.id` errors.

## 2.1.0-beta

* Split the formerly 600+ line `src/query.dart` up into
separate files.
* **BREAKING**: Add a required `QueryExecutor` argument to `transaction`
callbacks.
* Make `JoinBuilder` take `to` as a `String Function()`. This will allow
ORM queries to reference their joined subqueries.
* Removed deprecated `Join`, `toSql`, `sanitizeExpression`, `isAscii`.
* Always put `ORDER BY` before `LIMIT`.
* `and`, `or`, `not` in `QueryWhere` include parentheses.
* Add `joinType` to `Relationship` class.

## 2.0.2

* Place `LIMIT` and `OFFSET` after `ORDER BY`.

## 2.0.1

* Apply `package:pedantic` fixes.
* `@PrimaryKey()` no longer defaults to `serial`, allowing its type to be
inferenced.

## 2.0.0

* Add `isNull`, `isNotNull` getters to builders.

## 2.0.0-dev.24

* Fix a bug that caused syntax errors on `ORDER BY`.
* Add `pattern` to `like` on string builder. `sanitize` is optional.
* Add `RawSql`.

## 2.0.0-dev.23

* Add `@ManyToMany` annotation, which builds many-to-many relations.

## 2.0.0-dev.22

* `compileInsert` will explicitly never emit a key not belonging to the
associated query.

## 2.0.0-dev.21

* Add tableName to query

## 2.0.0-dev.20

* Join updates.

## 2.0.0-dev.19

* Implement cast-based `double` support.
* Finish `ListSqlExpressionBuilder`.

## 2.0.0-dev.18

* Add `ListSqlExpressionBuilder` (still in development).

## 2.0.0-dev.17

* Add `EnumSqlExpressionBuilder`.

## 2.0.0-dev.16

* Add `MapSqlExpressionBuilder` for JSON/JSONB support.

## 2.0.0-dev.15

* Remove `Column.defaultValue`.
* Deprecate `toSql` and `sanitizeExpression`.
* Refactor builders so that strings are passed through

## 2.0.0-dev.14

* Remove obsolete `@belongsToMany`.

## 2.0.0-dev.13

* Push for consistency with orm_gen @ `2.0.0-dev`.

## 2.0.0-dev.12

* Always apply `toSql` escapes.

## 2.0.0-dev.11

* Remove `limit(1)` except on `getOne`

## 2.0.0-dev.10

* Add `withFields` to `compile()`

## 2.0.0-dev.9

* Permanent preamble fix

## 2.0.0-dev.8

* Escapes

## 2.0.0-dev.7

* Update `toSql`
* Add `isTrue` and `isFalse`

## 2.0.0-dev.6

* Add `delete`, `insert` and `update` methods to `Query`.

## 2.0.0-dev.4

* Add more querying methods.
* Add preamble to `Query.compile`.

## 2.0.0-dev.3

* Brought back old-style query builder.
* Strong-mode updates, revised `Join`.

## 2.0.0-dev.2

* Renamed `ORM` to `Orm`.
* `Orm` now requires a database type.

## 2.0.0-dev.1

* Restored all old PostgreSQL-specific annotations. Rather than a smart runtime,
having a codegen capable of building ORM's for multiple databases can potentially
provide a very fast ORM for everyone.

## 2.0.0-dev

* Removed PostgreSQL-specific functionality, so that the ORM can ultimately
target all services.
* Created a better `Join` model.
* Created a far better `Query` model.
* Removed `lib/server.dart`

## 1.0.0-alpha+10

* Split into `angel_orm.dart` and `server.dart`. Prevents DDC failures.

## 1.0.0-alpha+7

* Added a `@belongsToMany` annotation class.
* Resolved [##20](https://github.com/angel-dart/orm/issues/20). The
`PostgreSQLConnectionPool` keeps track of which connections have been opened now.

## 1.0.0-alpha+6

* `DateTimeSqlExpressionBuilder` will no longer automatically
insert quotation marks around names.

## 1.0.0-alpha+5

* Corrected a typo that was causing the aforementioned test failures.
`==` becomes `=`.

## 1.0.0-alpha+4

* Added a null-check in `lib/src/query.dart##L24` to (hopefully) prevent it from
crashing on Travis.

## 1.0.0-alpha+3

* Added `isIn`, `isNotIn`, `isBetween`, `isNotBetween` to `SqlExpressionBuilder` and its
subclasses.
* Added a dependency on `package:meta`.
