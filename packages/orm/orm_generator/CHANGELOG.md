# Change Log

## 10.2.1

### Fixes in 10.2.1

* **Column names:** `@Column(name: 'pub')` names the field's column in migrations and queries, where the name was ignored. The model's JSON still uses the field's name. If an earlier version created the table, its column has the field's name: rename it in a migration, or remove the `name`

## 10.2.0

### Changes in 10.2.0

* **SDK:** Requires Dart 3.14 or later, where it required 3.13
* **Dependencies:** Depends on `build` 5.0.0 or later, where it depended on 4.0.0

## 10.1.0

### New in 10.1.0

* **String primary keys:** The `id` of a `Model` may be of a type that is not an integer, as `@Column(type: ColumnType.uuid, indexType: IndexType.primaryKey)`, and foreign keys to it have its type (issue 91). Such an id is not generated: give it on each insert. Requires `angel3_orm` 10.3.0
* **JSON columns:** A field of a `@serializable` class that is not an ORM model is stored as JSON, in a `jsonb` column, and can be queried with a `MapSqlExpressionBuilder`. Requires `angel3_serialize_generator` 10.1.0

### Fixes in 10.1.0

* **Many-to-many:** The columns of a pivot table are named after the pivot's fields, as `owner_id` of `UserEntity get owner`, where they were taken to be named after the classes. For a pivot of a model and itself, give the `foreignKey`; an ambiguous pivot is an error of the generator. A pivot table written by hand, with columns of the class names, needs its `foreignKey` given
* **Defaults:** A `RawSql` default, as `@Column(defaultValue: currentTimestamp)`, is written into the migration, where the build failed. A primary key cannot have one: give the key on each insert
* **JSON columns:** A `Map` or `List` field of a `jsonb` column is read of JSON text too, as MySQL, MariaDB and SQLite give it, where it was cast to a `Map` or a `List` and failed
* **Queries:** The `expressionBuilders` of a query's `where` lists only the builders it has: a field of a type that has none, which is left out with a warning, made the generated code fail to compile, with "The getter ... isn't defined"

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** A many-to-many is loaded with separate queries, not a join, and the relations of its items are loaded too. Generated queries override `loadRelations` and `loadsRelations`, no longer `get`, `update`, `delete` or `canCompile`
* **Breaking:** The key of a relation in `QueryValues`, such as `authorId` of a `@BelongsTo Author author`, is nullable (`int?`), as the relation and its column may be null, where reading it before it was set threw a `TypeError`, and it could not be cleared
* **Breaking:** The generator no longer uses `analyzer` internals, which broke models with `@BelongsTo` on `analyzer` 14.5. `OrmBuildContext.effectiveFields` is a `List<OrmField>`, as are the arguments of the functions that find fields. The generated code is unchanged by this

### Fixes in 10.0.0

* **HasMany:** A `@HasMany` is loaded with one query for all the records, rather than joined, which repeated rows and items. Nested ones are loaded too, where they were always empty. The conditions and order of its query (e.g. `query.todos`) apply to its items
* **Select:** `parseRow` reads each column at its place in `fields`, so a query of some of them (`select`) no longer reads them from the wrong columns or past the end of the row
* **Relations:** `parseRow` parses a `@HasOne` or `@BelongsTo` with the query joined, from the columns `Query.joinedRow` finds at runtime, where fixed offsets ignored the columns of nested joins
* **Names:** Tables, foreign keys and migration classes keep their earlier names (`legacyModelName`), though `angel3_serialize_generator` now names generated classes otherwise: `_UserEntity` is still `user_entities`
* **Column types:** A type given in `@Column` or `@PrimaryKey` is used, instead of one inferred from the Dart type, and the types of enums are inferred. A foreign key to a serial column is an integer
* **Precision:** The `precision` and `scale` of a `@Column` are used; `decimal` columns are created with `table.decimal`
* **Relations:** `copyFrom` converts a related model's `String` id to its `int` column, and sets it only once the model has an id. A many-to-many uses its `through` class's table name, an explicit `foreignTable` works, and a relation whose name contains `Id` gets its where builder
* **Docs:** The README tells how to install and use the package, and how to migrate from 9.x


## 9.1.1

* Fix analyzer warnings and errors

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12
* Updated `analyzer` to 13.0.0

## 8.7.0

* Require Dart >= 3.9
* Updated `analyzer` to 8.4.x
* Updated `build` to 4.0.x
* Updated `source_gen` to 4.0.0
* Updated `RelationFieldImpl`
* Removed `RelationFieldImpl2`

## 8.6.1

* Updated `TypeChecker.fromRuntime()` to `TypeChecker.typeNamed()`

## 8.6.0

* Require Dart >= 3.8.0
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release
* Updated `analyzer` to 7.7.x
* Added `FelationFieldImpl2` due to changes in `analyzer` 7.7.x

## 8.5.0

* Updated initializer `super(parent: parent)` to `super.parent` in the generated `<Model>Query`
* Updated `_fields` to `localFields` in generated `<Model>Query`
* Added support for `<Class>Entity` and `Entity<Class>` as data model

## 8.4.1

* Update `angel3_serialize_generator`

## 8.4.0

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated `analyzer` to 7.x
* Updated dependencies to the latest release
* Fixed ORM `copyFrom` nullability check error
* Fixed issue #98: Take @SerializableField properties into account when generating `Migration`
* Fixed issue #98: Take @SerializableField properties into account when generating `Query.parseRow`

## 8.3.2

* Fixed analyzer warnings

## 8.3.1

* Updated dependencies

## 8.3.0

* Require Dart >= 3.3
* Updated `lints` to 4.0.0

## 8.2.1

* Updated repository link

## 8.2.0

* Updated `lints` to 3.0.0
* Fixed linter warnings

## 8.1.0

* Upgraded to `analyzer` 6.2.x

## 8.0.0

* Require Dart >= 3.0

## 7.2.0-beta.1

* [Breaking] Require Dart >= 2.19
* Use `@SerializableField` properties in `Query.parseRow`

## 7.1.2

* Fixed #88 due to change in `analyzer` 5.3.x

## 7.1.1

* Temporily locked `analyzer` to 5.2.x to resolve undocumented breaking changes in 5.3.x.

## 7.1.0

* [Breaking] Require Dart >= 2.18
* Upgraded to `analyzer` 5.x.x
* Replaced deprecated `element2` with `element`

## 7.0.2

* Fixed deprecated `assignVar` and `assignConst`

## 7.0.1

* Fixed issue #82: Removed casting for numeric fields

## 7.0.0

* Require Dart >= 2.17
* Fixed issue #75: Generated Code of ORM does not compile

## 6.2.0

* Fixed issue #68: Support for non-nullable type
* Generate default value based on `defaultValue` in the `@Column` annotation

## 6.1.0

* Updated to `analyzer` 4.x.x

## 6.0.1

* Fixed timestamp or date field to DateTime mapping
* Fixed double or float field to double mapping

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.3.0

* Added `where.raw()`

## 4.2.0

* Added `select(List fields)`

## 4.1.3

* Fixed issue #24, incorrect class casting
* Fixed `@belongsTo` to generate correct table creation query
  
## 4.1.2

* Updated linter to `package:lints`

## 4.1.1

* Fixed `NumericSqlExpressionBuilder` to handle nullable field
* Fixed `@belongsTo` and `ManyToMany` code generation
* Fixed `copyFrom` to handle nullable relationship

## 4.1.0

* Upgraded to support `analyzer` 2.0.0 major release

## 4.0.2

* Fixed NNBD issues

## 4.0.1

* Added `useNullSafetySyntax: true` to `DartEmitter`
* Updated `*Migration` class generator to produce NNBD code
* Updated `*Query` class generator to produce NNBD code
* Updated `*QueryWhere` class generator to produce NNBD code
* Updated `*QueryValues` class generator to produce NNBD code

## 4.0.0

* Fixed `BuildContext` cast error

## 4.0.0-beta.5

* Fixed `ColumnType` incorrect constructor

## 4.0.0-beta.4

* Fixed `build.yaml`
* Updated generated code to use `angel3` packages

## 4.0.0-beta.3

* Updated README
* Fixed NNBD issues

## 4.0.0-beta.2

* Updated home page link

## 4.0.0-beta.1

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.1.0-beta.2

* Support for custom SQL expressions.

## 2.1.0-beta.1

* `OrmBuildContext` caching is now local to a `Builder`, so `watch`
*should* finally always run when required. Should resolve
[##85](https://github.com/angel-dart/orm/issues/85).

## 2.1.0-beta

* Relationships have always generated subqueries; now these subqueries are
available as `Query` objects on generated classes.
* Support explicitly-defined join types for relations.

## 2.0.5

* Remove `ShimFieldImpl` check, which broke relations.
* Fix bug where primary key type would not be emitted in migrations.
* Fix `ManyToMany` ignoring primary key types.

## 2.0.4

* Fix `reviveColumn` and element finding to properly detect all annotations now.

## 2.0.3

* Remove `targets` in `build.yaml`.

## 2.0.2

* Change `build_config` range to `">=0.3.0 <0.5.0"`.

## 2.0.1

* Gracefully handle `null` in enum fields.
* Add `take` to wherever `skip` is used.

## 2.0.0+2

* Widen `analyzer` dependency range.

## 2.0.0+1

* Restore `build.yaml`, which at some point, got deleted.

## 2.0.0

* `parse` -> `tryParse` where used.

## 2.0.0-dev.7

* Handle `@ManyToMany`.
* Handle cases where the class is not a `Model`.
  * Stop assuming things have `id`, etc.
* Resolve a bug where the `indexType` of `@Column` annotations. would not be found.
* Add `cascade: true` to drops for hasOne/hasMany/ManyToMany migrations.
* Support enum default values in migrations.

## 2.0.0-dev.6

* Fix bug where an extra field would be inserted into joins and botch the result.
* Narrow analyzer dependency.

## 2.0.0-dev.5

* Implement cast-based `double` support.
* Finish `ListSqlExpressionBuilder`.

## 2.0.0-dev.4

* List generation support.

## 2.0.0-dev.3

* Add JSON/JSONB support for Maps.

## 2.0.0-dev.2

* Changes to work with `package:angel_orm@2.0.0-dev.15`.

## 2.0.0-dev.1

* Generate migration files.

## 2.0.0-dev

* Dart 2 updates, and more.

## 1.0.0-alpha+6

* `DateTime` is now `CAST` on insertion and update operations.

## 1.0.0-alpha+3

Implemented `@hasOne`, with tests. Still missing `@hasMany`.
`belongsToMany` will likely be scrapped.

## 1.0.0-alpha+2

* Added support for `belongsTo` relationships. Still missing `hasOne`, `hasMany`, `belongsToMany`.

## 1.0.0-alpha+1

* Closed ##12. `insertX` and `updateX` now use `rc.camelCase`, instead of `rc.snakeCase`.
* Closed ##13. Added `limit` and `offset` properties to `XQuery`.
* Closed ##14. Refined the `or` method (it now takes an `XQueryWhere`), and removed `and` and `not`.
* Closed ##16. Added `sortAscending` and `sortDescending` to `XQuery`.
* Closed ##17. `delete` now uses `toSql` from `XQuery`.
* Closed ##18. `XQuery` now supports `union` and `unionAll`.
