# Angel3 ORM

![Pub Version (including pre-releases)](https://img.shields.io/pub/v/angel3_orm?include_prereleases)
[![Null Safety](https://img.shields.io/badge/null-safety-brightgreen)](https://dart.dev/null-safety)
[![Discord](https://img.shields.io/discord/1060322353214660698)](https://discord.gg/3X6bxTUdCM)
[![License](https://img.shields.io/github/license/dart-backend/angel)](https://github.com/dart-backend/angel/tree/master/packages/orm/orm/LICENSE)

Runtime support for Angel3 ORM. Includes a clean, database-agnostic query builder and the loading of relations:

* `@HasOne` and `@BelongsTo` are joined, as each record is one row.
* `@HasMany` and `@ManyToMany` are loaded after the records, with one query for all of them, as a join would return a row per item.

See [Loading Relations](https://github.com/dart-backend/angel/tree/master/packages/orm#loading-relations) for details.

## Installation

In your `pubspec.yaml`:

```yaml
dependencies:
  angel3_orm: ^10.4.1
```

## Usage

Models are annotated with `@orm`, and `angel3_orm_generator` generates a query class for each, here `EmployeeQuery` of `EmployeeEntity`:

```dart
@serializable
@orm
abstract class EmployeeEntity extends Model {
  String? get firstName;

  String? get lastName;

  double? get salary;
}
```

Run the queries with the executor of a database, such as the `PostgreSqlExecutor` of [`angel3_orm_postgres`](https://pub.dev/packages/angel3_orm_postgres), the `MySqlExecutor` of [`angel3_orm_mysql`](https://pub.dev/packages/angel3_orm_mysql) or the `SqliteAsyncExecutor` of [`angel3_orm_sqlite`](https://pub.dev/packages/angel3_orm_sqlite):

```dart
var query = EmployeeQuery()
  ..where!.firstName.equals('Rich')
  ..orWhere((w) => w.salary.greaterThanOrEqualTo(75000));
List<Employee> employees = await query.get(executor);

var insert = EmployeeQuery();
insert.values
  ..firstName = 'Jane'
  ..salary = 90000;
Optional<Employee> jane = await insert.insert(executor);
```

See [Angel3 ORM](https://github.com/dart-backend/angel/tree/master/packages/orm) for models, relations and columns.

## Multi-tenancy

A query runs on the executor that it is given, so an app can keep each tenant in a database of its own. Open a pool for each tenant when it is first needed, here with `angel3_orm_postgres`:

```dart
final pools = <String, PostgreSqlPoolExecutor>{};

PostgreSqlPoolExecutor executorOf(String tenant) {
  // Never make a database name of what a client sends.
  if (!knownTenants.contains(tenant)) {
    throw ArgumentError.value(tenant, 'tenant', 'No such tenant');
  }
  return pools[tenant] ??= PostgreSqlPoolExecutor(
    Pool.withEndpoints([
      Endpoint(
        host: 'localhost',
        database: 'app_$tenant',
        username: 'app',
        password: password,
      ),
    ], settings: PoolSettings(maxConnectionCount: 5)),
  );
}

List<Employee> employees = await EmployeeQuery().get(executorOf('acme'));
```

* **The tenant of a request:** take it from something the client cannot forge, such as a claim of its signed-in user, not from a query parameter or a header.
* **Services:** `OrmService.of` of [`angel3_orm_service`](https://pub.dev/packages/angel3_orm_service) 10.2.0 or later chooses the executor of each call, such as by the tenant of the request. See [A database of each tenant](https://github.com/dart-backend/angel/tree/master/packages/orm/orm_service#a-database-of-each-tenant).
* **Migrations:** run them on the database of each tenant, with a `MigrationRunner` for each.
* **Transactions:** one is of a single database, so it cannot span tenants.
* **Connections:** each tenant has a pool, and each isolate of `angel3_production` has its own pools, so keep `maxConnectionCount` within what the server allows. Close the pools when the app shuts down.

### Tenants in shared tables

Tenants can also share tables, with a column that names the tenant of each row. The ORM does not add the condition for you: give it in every query, including updates and deletes, and set the column in every insert.

```dart
var query = InvoiceQuery()
  ..where!.tenantId.equals(tenant)
  ..where!.paid.isFalse;
```

Beware of `orWhere`: `where.tenantId.equals(tenant)` followed by `orWhere(...)` also returns the rows of other tenants that meet the second condition. Repeat the tenant in each `orWhere`.

## Errors

A query that the database refuses throws the error of its driver. `executor.classifyError(e)` tells what it is, without depending on the driver: a `QueryError` with its `kind`, such as `QueryErrorKind.uniqueViolation`, and its column or constraint if the database names them, or `null` for any other error. See [Errors](https://github.com/dart-backend/angel/tree/master/packages/orm#errors) for an example.

## Logging

Queries are logged at `FINE`. Their values, which may be passwords or personal data, are logged only in debug mode, when assertions are enabled. An executor of your own can do the same with `logValues`.

## Supported database

* PostgreSQL version 16 or later
* MariaDB 10.2.x or later
* MySQL 8.x or later
* SQLite 3.35 or later

For documentation about the ORM, see [Developer Guide](https://angel3-docs.dukefirehawk.com/guides/orm)

## Known limitations

* **`limit` on an update or a delete under concurrency on PostgreSQL:** a connection that waits for a row that another one is writing may return no rows, even though others are free. For a queue that several workers take from at once, use `query..limit(1)..skipLocked()`, so that each takes the next free row. On those databases, it needs MySQL 8 or MariaDB 10.6 or later, a query that selects an id, and an index on the conditions and the order of the query, as they lock every row that they scan, so that one worker would hold them all
* **Raw SQL in a union:** a `Union` renames the values that both of its queries name alike, by reading the SQL of its right query, which can misread `where.raw`: a string such as `$$it's$$` or, on PostgreSQL, `'a\'`, or a comment such as `-- don't`, can hide a placeholder after it. A placeholder that is left would bind the value of the left query, so the union throws a `StateError` instead. So does most of a `@name` in a string of the right query, which is not a placeholder. Give the value another name in either query. One in a string it misreads, such as `$$@name$$`, is renamed instead, without an error, which changes the string

## Migrating from 9.x to 10.0.0

The breaking changes of each release are listed in the [CHANGELOG](CHANGELOG.md). Those of 10.0.0 that need changes in an app:

### Regenerate your models

Upgrade `angel3_orm_generator` to 10.0.0 too, and regenerate the models:

```bash
dart run build_runner build --delete-conflicting-outputs
```

The generated queries load relations as described below, and the key of a relation in `QueryValues`, such as `authorId` of a `@BelongsTo AuthorEntity author`, is nullable (`int?`). See the [CHANGELOG of `angel3_orm_generator`](https://pub.dev/packages/angel3_orm_generator/changelog).

### Relations are loaded with a query each

`@HasMany` and `@ManyToMany` are no longer joined. After the records, each is loaded with one query for all of them (`WHERE author_id IN (...)`); `@HasOne` and `@BelongsTo` are still joined. As a record is one row:

* `limit` and `offset` count records, where they counted the rows of the joins, so a record with several items was cut short, or counted more than once.
* `getOne` fetches one row (`LIMIT 1`).
* `get`, `update`, `delete` and `insert` return records with their relations, so `insert` makes a query for each `@HasMany` too.

The query of a `@HasMany` is the one its items are loaded with, so its conditions and order apply to them:

```dart
var query = AuthorQuery();
query.books
  ..where!.published.isTrue
  ..orderBy('title');
```

A relation back to a table that is being loaded is not loaded again, and is left empty. The records of a `@ManyToMany` have their own relations loaded, where they were always empty.

### Inserts on MySQL and MariaDB

An insert's `returningQuery` selects the inserted row by the id given, or by the parameter `@angel3_insert_id` (`insertIdParameter`), instead of the last row by id. A `QueryExecutor` of your own for MySQL or MariaDB must bind that parameter to the driver's insert id, as `angel3_orm_mysql` does. `QueryValues.compileInsertSelect` is deprecated.

### `numeric` and `decimal` columns

`Column.precision` and `Column.scale` are `int?`, and `null` unless given, where they were 17 and 3. On PostgreSQL, a `numeric` or `decimal` without them is unbounded. To keep the columns as they were created, give them:

```dart
@Column(type: ColumnType.decimal, precision: 17, scale: 3)
double? get price;
```
