import 'dart:io';

import 'package:mysql_dart/mysql_dart.dart';

/// Queries MySQL with the `mysql_dart` driver itself, without the ORM, on the
/// server of `example/main.dart`.
void main() async {
  var connection = await connect();

  await connection.execute(
    'CREATE TEMPORARY TABLE cars (id INT PRIMARY KEY, make VARCHAR(255), '
    'family_friendly TINYINT(1), price DOUBLE)',
  );
  await connection.execute(
    'INSERT INTO cars VALUES (:id, :make, :family_friendly, :price)',
    {'id': 1, 'make': 'Ferrari', 'family_friendly': false, 'price': 1200000.0},
  );

  var result = await connection.execute('SELECT * FROM cars');
  for (var row in result.rows) {
    // The values as Dart types, such as `int`; `assoc` gives them as text.
    print(row.typedAssoc());
  }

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
