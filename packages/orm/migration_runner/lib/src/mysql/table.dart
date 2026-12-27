import 'package:angel3_migration/angel3_migration.dart';
import 'package:logging/logging.dart';

import '../mysql_family.dart';

/// MySQL SQL query generator
abstract class MySqlGenerator {
  static const _generator = MySqlFamilyGenerator(maxScale: 30);

  /// The MySQL type of [column], such as `varchar(255)`.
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

/// A new table of MySQL.
class MysqlTable extends MySqlFamilyTable {
  final _log = Logger('MysqlTable');

  /// Creates a table without columns.
  MysqlTable() : super(MySqlGenerator._generator);

  @override
  void compile(StringBuffer buf, int indent) {
    super.compile(buf, indent);
    _log.fine(buf);
  }
}

/// Changes a table of MySQL.
class MysqlAlterTable extends ModifyingAlterTable {
  /// Creates a change of the table [tableName].
  MysqlAlterTable(String tableName)
    : super(
        tableName,
        MySqlGenerator.compileColumn,
        compileIndex: MySqlGenerator.compileIndex,
        ifExists: false,
      );
}

/// Adds and drops indexes of a table of MySQL.
class MysqlIndexes extends MySqlFamilyIndexes {
  /// Creates changes of the indexes of the table [tableName].
  MysqlIndexes(super.tableName) : super(ifExists: false);
}
