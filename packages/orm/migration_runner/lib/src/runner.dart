import 'dart:async';

import 'package:angel3_migration/angel3_migration.dart';

/// Runs migrations on a database, and records which it has run, in batches.
abstract class MigrationRunner {
  /// Adds [migration], to run after those added before it.
  void addMigration(Migration migration);

  /// Runs the migrations that have not run yet, in the order they were added, as
  /// one batch.
  Future up();

  /// Undoes the migrations of the last batch, newest first.
  Future rollback();

  /// Undoes every migration that has run, newest first.
  Future reset();

  /// Closes the connection to the database.
  Future close();
}
