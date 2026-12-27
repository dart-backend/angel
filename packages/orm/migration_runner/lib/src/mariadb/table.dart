import 'package:angel3_migration/angel3_migration.dart';

import '../mysql_family.dart';

/// MariaDB SQL query generator
abstract class MariaDbGenerator {
  static const _generator = MySqlFamilyGenerator(maxScale: 38);

  /// The MariaDB type of [column], such as `varchar(255)`.
  static String columnType(MigrationColumn column) =>
      _generator.columnType(column);

  /// The definition of [column] after its name: its type, constraints and
  /// references.
  static String compileColumn(MigrationColumn column) =>
      _generator.compileColumn(column);

  /// The index of [column], called [name], in a `CREATE TABLE`, or `null` if it
  /// has none.
  static String? compileIndex(String name, MigrationColumn column) =>
      MySqlFamilyGenerator.compileIndex(name, column);

  /// The `REFERENCES` clause of [ref].
  static String compileReference(MigrationColumnReference ref) =>
      MySqlFamilyGenerator.compileReference(ref);
}

/// A new table of MariaDB.
class MariaDbTable extends MySqlFamilyTable {
  /// Creates a table without columns.
  MariaDbTable() : super(MariaDbGenerator._generator);
}

/// Changes a table of MariaDB.
class MariaDbAlterTable extends ModifyingAlterTable {
  /// Creates a change of the table [tableName].
  MariaDbAlterTable(String tableName)
    : super(
        tableName,
        MariaDbGenerator.compileColumn,
        compileIndex: MariaDbGenerator.compileIndex,
        ifExists: true,
      );
}

/// Adds and drops indexes of a table of MariaDB.
class MariaDbIndexes extends MySqlFamilyIndexes {
  /// Creates changes of the indexes of the table [tableName].
  MariaDbIndexes(super.tableName) : super(ifExists: true);
}
