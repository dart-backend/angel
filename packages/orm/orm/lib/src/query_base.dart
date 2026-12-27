import 'dart:async';

import 'package:logging/logging.dart';

import 'logging.dart';

import 'dialect/current.dart';
import 'query_executor.dart';
import 'union.dart';

import 'package:optional/optional.dart';

/// A base class for objects that compile to SQL queries, typically within an ORM.
abstract class QueryBase<T> {
  final _log = Logger('QueryBase');

  /// Casts to perform when querying the database.
  Map<String, String> get casts => {};

  /// `AS` aliases to inject into the query, if any.
  Map<String, String> aliases = {};

  /// Values to insert into a prepared statement.
  final Map<String, dynamic> substitutionValues = {};

  /// The table against which to execute this query.
  String get tableName;

  /// The list of fields returned by this query.
  ///
  /// @deprecated If it's `null`, then this query will perform a `SELECT *`.
  /// If it's empty, then this query will perform a `SELECT *`.
  List<String> get fields;

  /// A String of all [fields], joined by a comma (`,`).
  String get fieldSet => fields
      .map((k) {
        var cast = casts[k];
        if (!aliases.containsKey(k)) {
          return cast == null ? k : 'CAST ($k AS $cast)';
        } else {
          var inner = cast == null ? k : '(CAST ($k AS $cast))';
          return '$inner AS ${aliases[k]}';
        }
      })
      .join(', ');

  /// The SQL of this query.
  ///
  /// [trampoline] holds the tables and aliases used so far, so that relations
  /// that refer to each other are not joined forever. With [includeTableName],
  /// columns are qualified by their table. [preamble] replaces the `SELECT`, and
  /// with [withFields] `false` the columns are left out.
  String compile(
    Set<String> trampoline, {
    bool includeTableName = false,
    String preamble = '',
    bool withFields = true,
  });

  /// The record of [row], a row of this query, or empty if it has none.
  Optional<T> deserialize(List row);

  /// The records of the rows [it], without those that [deserialize] finds empty.
  List<T> deserializeList(List<List<dynamic>> it) {
    var optResult = it.map(deserialize).toList();
    var result = <T>[];
    for (var element in optResult) {
      element.ifPresent((item) {
        result.add(item);
      });
    }

    return result;
  }

  /// Runs this query on [executor], and returns its records.
  Future<List<T>> get(QueryExecutor executor) =>
      inDialectOf(executor, () => _get(executor));

  Future<List<T>> _get(QueryExecutor executor) async {
    var sql = compile({});

    _log.fine(() => 'sql = $sql');
    logValues(_log, substitutionValues);

    return parseRows(
      executor,
      await executor.query(tableName, sql, substitutionValues),
    );
  }

  /// The records of [rows], rows of this query, with any relations it loads.
  Future<List<T>> parseRows(QueryExecutor executor, List<List> rows) async =>
      deserializeList(rows);

  /// Runs this query as [get] does, and returns the first record, if any.
  ///
  /// It does not limit the query to one row.
  Future<Optional<T>> getOne(QueryExecutor executor) {
    //return get(executor).then((it) => it.isEmpty ?  : it.first);
    return get(executor).then(
      (it) => it.isEmpty ? Optional.empty() : Optional.ofNullable(it.first),
    );
  }

  /// The `UNION` of this query and [other], which leaves out duplicate rows.
  Union<T> union(QueryBase<T> other) {
    return Union(this, other);
  }

  /// The `UNION ALL` of this query and [other], which keeps duplicate rows.
  Union<T> unionAll(QueryBase<T> other) {
    return Union(this, other, all: true);
  }
}
