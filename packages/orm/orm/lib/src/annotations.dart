/// A raw SQL statement that specifies a date/time default to the
/// current time.
const RawSql currentTimestamp = RawSql('CURRENT_TIMESTAMP');

/// Can be passed to a `MigrationColumn` to default to a raw SQL expression.
class RawSql {
  /// The raw SQL text.
  final String value;

  /// Creates SQL that is used as it is, without quoting or escaping [value].
  const RawSql(this.value);
}

/// Canonical instance of [Orm]. Implies all defaults.
const Orm orm = Orm();

/// Marks a model that `angel3_orm_generator` generates a query class for, and,
/// by default, a migration.
class Orm {
  /// The name of the table to query.
  ///
  /// Inferred if not present.
  final String? tableName;

  /// Whether to generate migrations for this model.
  ///
  /// Defaults to `true`.
  final bool generateMigrations;

  /// Creates an annotation for a model of the table [tableName].
  const Orm({this.tableName, this.generateMigrations = true});
}

/// The various types of join.
enum JoinType {
  /// An `INNER JOIN`: only the rows that match on both sides.
  inner,

  /// A `LEFT JOIN`: every row of the query, with `NULL`s where nothing matches.
  left,

  /// A `RIGHT JOIN`: every row of the table joined, with `NULL`s where nothing
  /// matches.
  right,

  /// A `FULL OUTER JOIN`: every row of both sides. MySQL and MariaDB have none.
  full,

  /// A join of a table with itself. SQL has no keyword for it, so it is an
  /// `INNER JOIN` that needs an alias.
  self,
}
