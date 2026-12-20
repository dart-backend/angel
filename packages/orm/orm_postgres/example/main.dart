import 'dart:io';

import 'package:angel3_orm_postgres/angel3_orm_postgres.dart';
import 'package:postgres/postgres.dart';

/// Needs a PostgreSQL server, with the settings of the environment.
void main() async {
  var executor = PostgreSqlPoolExecutor(
    Pool.withEndpoints(
      [
        Endpoint(
          host: Platform.environment['POSTGRES_HOST'] ?? 'localhost',
          port: 5432,
          database: Platform.environment['POSTGRES_DB'] ?? 'postgres',
          username: Platform.environment['POSTGRES_USERNAME'] ?? 'postgres',
          password: Platform.environment['POSTGRES_PASSWORD'] ?? 'postgres',
        ),
      ],
      settings: PoolSettings(
        maxConnectionAge: Duration(hours: 1),
        maxConnectionCount: 5,
        // As for a local server, which has no certificate. `SslMode.require`
        // is the default.
        sslMode: SslMode.disable,
      ),
    ),
  );

  var rows = await executor.query(
    'pg_tables',
    'SELECT tablename FROM pg_tables WHERE schemaname = @schema LIMIT 3',
    {'schema': 'pg_catalog'},
  );
  print(rows);

  await executor.close();
}
