import 'dart:io';

import 'package:angel3_migration/angel3_migration.dart';
import 'package:angel3_migration_runner/mariadb.dart';
import 'package:angel3_migration_runner/mysql.dart';
import 'package:angel3_orm/angel3_orm.dart';
import 'package:angel3_orm_mysql/angel3_orm_mysql.dart';
import 'package:angel3_serialize/angel3_serialize.dart';
import 'package:mysql_dart/mysql_dart.dart';
import 'package:logging/logging.dart';
import 'package:optional/optional.dart';
part 'main.g.dart';

/// Needs a MySQL server, or a MariaDB one with the argument `mariadb`, with the
/// settings of the environment.
void main(List<String> args) async {
  Logger.root
    ..level = Level.ALL
    ..onRecord.listen(print);

  var connection = await connect();
  var migrations = [TodoMigration()];

  QueryExecutor executor;
  if (args.contains('mariadb')) {
    executor = MariaDbExecutor(connection, logger: Logger('orm_mariadb'));
    await MariaDbMigrationRunner(connection, migrations: migrations).up();
  } else {
    executor = MySqlExecutor(connection, logger: Logger('orm_mysql'));
    await MySqlMigrationRunner(connection, migrations: migrations).up();
  }

  var query = TodoQuery();
  query.values
    ..text = 'Clean your room!'
    ..updatedAt = DateTime.now().toUtc()
    ..isComplete = false;

  var todo = await query.insert(executor);
  print(todo.value.toJson());

  var query2 = TodoQuery()..where!.id.equals(int.parse(todo.value.id!));
  var todo2 = await query2.getOne(executor);
  print(todo2.value.toJson());

  await connection.close();
}

Future<MySQLConnection> connect() async {
  var env = Platform.environment;
  var connection = await MySQLConnection.createConnection(
    host: env['MYSQL_HOST'] ?? 'localhost',
    port: 3306,
    databaseName: env['MYSQL_DB'] ?? 'orm_test',
    userName: env['MYSQL_USERNAME'] ?? 'test',
    password: env['MYSQL_PASSWORD'] ?? 'Test123',
    secure: env['MYSQL_SECURE'] != 'false',
    // `mysql_dart` verifies the server's TLS certificate, and that of a local
    // server is self-signed. For another server, keep verifying.
    verifyServerCertificate: false,
  );
  await connection.connect(timeoutMs: 10000);
  return connection;
}

@serializable
@orm
abstract class TodoEntity extends Model {
  String? get text;

  @DefaultsTo(false)
  bool? isComplete;
}
