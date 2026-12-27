import 'dart:async';

import 'package:angel3_migration/angel3_migration.dart';
import 'package:postgres/postgres.dart';
import 'package:logging/logging.dart';

import '../sql_migration_runner.dart';
import 'schema.dart';

/// A PostgreSQL database migration runner
///
/// Each migration is run, and recorded in the `migrations` table, in one
/// transaction, as PostgreSQL changes its tables in one, so that a migration
/// that fails, or is cut off, is neither run nor recorded.
class PostgresMigrationRunner extends SqlMigrationRunner<PostgresSchema> {
  /// The connection the migrations run on, which [close] closes.
  final Connection connection;

  /// Creates a runner of [migrations] on [connection], which must be open.
  PostgresMigrationRunner(
    this.connection, {
    Iterable<Migration> migrations = const [],
    @Deprecated(
      'Not used: the runner uses the connection as it is given, and close() closes it.',
    )
    bool connected = false,
  }) : super(Logger('PostgresMigrationRunner'), migrations);

  @override
  Future<void> createMigrationsTable() async {
    if (!connection.isOpen) {
      throw Exception("PostgreSQL connection is not open");
    }
    await connection.execute('''
    CREATE TABLE IF NOT EXISTS "migrations" (
      id serial,
      batch integer,
      path varchar(500),
      PRIMARY KEY(id)
    );
    ''');
  }

  @override
  Future<List<Object?>> queryColumn(String sql) async => [
    for (var row in await connection.execute(sql)) row[0],
  ];

  @override
  Future<void> renamePath(String path, String name) => connection.execute(
    Sql.named('UPDATE migrations SET path = @name WHERE path = @path'),
    parameters: {'name': name, 'path': path},
  );

  @override
  Future<void> deletePath(String path) => _deletePath(connection, path);

  Future<void> _deletePath(Session session, String path) => session.execute(
    Sql.named('DELETE FROM migrations WHERE path = @path'),
    parameters: {'path': path},
  );

  @override
  PostgresSchema newSchema() => PostgresSchema();

  @override
  String compileSchema(PostgresSchema schema) => schema.compile();

  @override
  Future<void> runAndRecord(PostgresSchema schema, String name, int batch) =>
      connection.runTx((ctx) async {
        await schema.run(ctx);
        await ctx.execute(
          Sql.named(
            'INSERT INTO migrations (batch, path) VALUES (@batch, @path)',
          ),
          parameters: {'batch': batch, 'path': name},
        );
      });

  @override
  Future<void> runAndRemove(PostgresSchema schema, String name) =>
      connection.runTx((ctx) async {
        await schema.run(ctx);
        await _deletePath(ctx, name);
      });

  @override
  Future close() {
    return connection.close();
  }
}
