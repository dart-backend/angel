import 'dart:io';

import 'package:angel3_migration/angel3_migration.dart';
import 'package:angel3_migration_runner/angel3_migration_runner.dart';
import 'package:angel3_migration_runner/mysql.dart';
import 'package:angel3_migration_runner/postgres.dart';
import 'package:angel3_orm/angel3_orm.dart';
import 'package:mysql_dart/mysql_dart.dart';
import 'package:postgres/postgres.dart';

import 'todo.dart';

/// Runs the migrations on a PostgreSQL or a MySQL server, with the settings of
/// the environment:
///
/// ```sh
/// dart example/main.dart postgres up
/// dart example/main.dart mysql up
/// ```
void main(List<String> args) async {
  var migrations = [UserMigration(), TodoMigration(), FooMigration()];

  MigrationRunner runner;
  switch (args.firstOrNull) {
    case 'postgres':
      runner = PostgresMigrationRunner(
        await connectPostgres(),
        migrations: migrations,
      );
    case 'mysql':
      runner = MySqlMigrationRunner(
        await connectMySql(),
        migrations: migrations,
      );
    default:
      stderr.writeln('Usage: main.dart <postgres|mysql> <command>');
      exit(64);
  }

  // Closes the runner, and its connection, once it is done.
  await runMigrations(runner, args.skip(1).toList());
}

Future<Connection> connectPostgres() {
  var env = Platform.environment;
  return Connection.open(
    Endpoint(
      host: env['POSTGRES_HOST'] ?? 'localhost',
      port: 5432,
      database: env['POSTGRES_DB'] ?? 'orm_test',
      username: env['POSTGRES_USERNAME'] ?? 'test',
      password: env['POSTGRES_PASSWORD'] ?? 'test123',
    ),
    settings: ConnectionSettings(sslMode: SslMode.disable),
  );
}

Future<MySQLConnection> connectMySql() async {
  var env = Platform.environment;
  var connection = await MySQLConnection.createConnection(
    host: env['MYSQL_HOST'] ?? 'localhost',
    port: 3306,
    databaseName: env['MYSQL_DB'] ?? 'orm_test',
    userName: env['MYSQL_USERNAME'] ?? 'test',
    password: env['MYSQL_PASSWORD'] ?? 'Test123',
    secure: env['MYSQL_SECURE'] != 'false',
    // `mysql_dart` 4 verifies the server's TLS certificate. A server in Docker
    // or on the same host has a self-signed one, so accept it here; for a
    // server with a certificate from your own CA, keep verifying and trust the
    // CA in `securityContext` instead.
    verifyServerCertificate: false,
  );
  await connection.connect();
  return connection;
}

class FooMigration extends Migration {
  @override
  void up(Schema schema) {
    schema.create('foos', (table) {
      table
        ..serial('id').primaryKey()
        ..varChar('bar', length: 64)
        ..timeStamp('created_at').defaultsTo(currentTimestamp);
    });
  }

  @override
  void down(Schema schema) => schema.drop('foos');
}
