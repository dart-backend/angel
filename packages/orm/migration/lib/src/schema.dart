import 'table.dart';

/// The schema of a database, which a `Migration` changes.
abstract class Schema {
  /// Drops the table [tableName]. With [cascade], the objects that depend on it
  /// are dropped too, where the database supports it.
  void drop(String tableName, {bool cascade = false});

  /// Drops each table of [tableNames], in their order, as [drop] does.
  void dropAll(Iterable<String> tableNames, {bool cascade = false}) {
    for (var n in tableNames) {
      drop(n, cascade: cascade);
    }
  }

  /// Creates the table [tableName], with the columns that [callback] declares.
  void create(String tableName, void Function(Table table) callback);

  /// Creates the table [tableName] as [create] does, unless it exists.
  void createIfNotExists(String tableName, void Function(Table table) callback);

  /// Changes the table [tableName], as [callback] does.
  void alter(String tableName, void Function(MutableTable table) callback);

  /// Adds and drops indexes of the table [tableName], as [callback] does.
  void indexes(
    String tableName,
    void Function(MutableIndexes indexes) callback,
  );
}
