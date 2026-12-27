import 'package:angel3_migration/angel3_migration.dart';
import 'package:angel3_migration_runner/mariadb.dart';
import 'package:angel3_migration_runner/mysql.dart';
import 'package:angel3_migration_runner/postgres.dart';
import 'package:angel3_migration_runner/sqlite.dart';
import 'package:angel3_orm/angel3_orm.dart';
import 'package:test/test.dart';

/// `ColumnType.dateTime`, as each database declares it.
void main() {
  var column = MigrationColumn(ColumnType.dateTime);

  test('PostgreSQL: timestamp, as it has no datetime', () {
    expect(PostgresGenerator.columnType(column), 'timestamp');
    expect(
      PostgresGenerator.compileColumn(
        MigrationColumn(ColumnType.dateTime, isNullable: false)
          ..defaultsTo(currentTimestamp),
      ),
      'timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP',
    );
  });

  test('PostgreSQL: a column changed to it is a timestamp', () {
    var schema = PostgresSchema()
      ..alter(
        'events',
        (table) => table.changeColumnType('seen_at', ColumnType.dateTime),
      );
    expect(schema.compile(), contains('ALTER COLUMN "seen_at" TYPE timestamp'));
  });

  test('MySQL and MariaDB: datetime', () {
    expect(MySqlGenerator.columnType(column), 'datetime');
    expect(MariaDbGenerator.columnType(column), 'datetime');
  });

  test('SQLite: TEXT', () {
    expect(SqliteGenerator.columnType(column), 'TEXT');
  });
}
