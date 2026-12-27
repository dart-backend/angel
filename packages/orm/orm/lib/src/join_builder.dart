import 'annotations.dart';
import 'query.dart';

/// Builds a SQL `JOIN` query.
class JoinBuilder {
  /// The type of the join.
  final JoinType type;

  /// The query that is joined to a table or another query.
  final Query from;

  /// The parts of the `ON` condition: the column [key] of [from], the operator
  /// [op], and the column [value] of what is joined, which is called [alias] if
  /// it is given.
  final String? key, value, op, alias;

  /// Whether the names of the joined columns start with [alias] and an
  /// underscore.
  final bool aliasAllFields;

  /// The query joined, when it is one rather than a table or SQL: its own
  /// joins add columns to the rows too.
  final Query? query;

  /// A callback to produces the expression to join against, i.e.
  /// a table name, or the result of compiling a query.
  final String Function() to;

  /// The other columns to select from what is joined.
  final List<String> additionalFields;

  /// Creates a join of [from] with the table or query that [to] returns, where
  /// [key] and [value] match.
  JoinBuilder(
    this.type,
    this.from,
    this.to,
    this.key,
    this.value, {
    this.op = '=',
    this.alias,
    this.additionalFields = const [],
    this.aliasAllFields = false,
    this.query,
  }) {
    //assert(to != null,
    //    'computation of this join threw an error, and returned null.');
  }

  /// The joined column [value], qualified by its table or [alias].
  String get fieldName {
    var v = value;
    if (aliasAllFields) {
      v = '${alias}_$v';
    }
    var right = '${from.tableName}.$v';
    if (alias != null) right = '$alias.$v';
    return right;
  }

  /// The name of the column of [name], in the rows of the query it joins.
  String columnNameFor(String name) => aliasAllFields ? '${alias}_$name' : name;

  /// The joined column [name], qualified by its table or [alias].
  String nameFor(String name) {
    if (aliasAllFields) name = '${alias}_$name';
    var right = '${from.tableName}.$name';
    if (alias != null) right = '$alias.$name';
    return right;
  }

  /// The `JOIN` clause, as a `LEFT JOIN` if [leftJoin], whatever its [type].
  String compile(Set<String>? trampoline, {bool leftJoin = false}) {
    var compiledTo = to();
    //if (compiledTo == null) return null;
    if (compiledTo == '') {
      return '';
    }
    var b = StringBuffer();
    var left = '${from.tableName}.$key';
    var right = fieldName;
    switch (leftJoin ? JoinType.left : type) {
      // SQL has no `SELF JOIN`: it is an `INNER JOIN` of the table, by an alias.
      case JoinType.inner:
      case JoinType.self:
        b.write(' INNER JOIN');
        break;
      case JoinType.left:
        b.write(' LEFT JOIN');
        break;
      case JoinType.right:
        b.write(' RIGHT JOIN');
        break;
      case JoinType.full:
        b.write(' FULL OUTER JOIN');
        break;
    }

    b.write(' $compiledTo');
    if (alias != null) b.write(' $alias');
    b.write(' ON $left$op$right');
    return b.toString();
  }
}
