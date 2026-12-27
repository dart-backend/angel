import 'builder.dart';
import 'union.dart';

/// Builds a SQL `WHERE` clause.
abstract class QueryWhere {
  final Set<QueryWhere> _and = {};
  final Set<QueryWhere> _not = {};
  final Set<QueryWhere> _or = {};
  final Set<String> _raw = {};

  /// The builders of the conditions, one for each column.
  Iterable<SqlExpressionBuilder> get expressionBuilders;

  /// Requires the conditions of [other] too.
  void and(QueryWhere other) {
    _and.add(other);
  }

  /// Requires the conditions of [other] not to hold.
  void not(QueryWhere other) {
    _not.add(other);
  }

  /// Also accepts rows that match the conditions of [other], whatever the other
  /// conditions are.
  void or(QueryWhere other) {
    _or.add(other);
  }

  /// Adds [whereRaw] to the conditions, as SQL, as it is: it must not hold
  /// values from a request. Bind them as substitution values of the query.
  ///
  /// In a [Union], a value of a name that both of its queries use may be
  /// rejected if it follows a string or a comment here: see [Union].
  void raw(String whereRaw) {
    _raw.add(whereRaw);
  }

  /// The names of the substitution values of these conditions, but those of a
  /// [raw] condition, which are not known.
  Iterable<String> get boundParameterNames => [
    for (var builder in expressionBuilders) ...builder.boundParameterNames,
    for (var other in [..._and, ..._not, ..._or]) ...other.boundParameterNames,
  ];

  /// The conditions, joined with `AND`, followed by those of [or] clauses
  /// joined with `OR`; empty when there are none.
  String compile({String? tableName}) {
    var conditions = <String>[];

    for (var builder in expressionBuilders) {
      if (!builder.hasValue) continue;
      var key = builder.columnName;
      if (tableName != null) key = '$tableName.$key';
      var predicate = builder.compileFor(key);
      if (predicate != null) conditions.add(predicate);
    }

    for (var raw in _raw) {
      conditions.add('($raw)');
    }

    for (var other in _and) {
      var sql = other.compile(tableName: tableName);
      if (sql.isNotEmpty) conditions.add('($sql)');
    }

    for (var other in _not) {
      var sql = other.compile(tableName: tableName);
      if (sql.isNotEmpty) conditions.add('NOT ($sql)');
    }

    var result = conditions.join(' AND ');
    for (var other in _or) {
      var sql = other.compile(tableName: tableName);
      if (sql.isEmpty) continue;
      result = result.isEmpty ? '($sql)' : '$result OR ($sql)';
    }
    return result;
  }
}
