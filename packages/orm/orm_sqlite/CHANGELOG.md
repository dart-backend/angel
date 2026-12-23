# Change Log

## 10.2.0

### Changes in 10.2.0

* **SDK:** Requires Dart 3.14 or later, where it required 3.13

## 10.1.0

### New in 10.1.0

* **Errors:** `SqliteExecutor` and `SqliteAsyncExecutor` classify the errors of the database (`classifyError`), as a duplicate key, a `NOT NULL` or foreign key violation (with `PRAGMA foreign_keys = ON`), or an invalid value, with the column or constraint where SQLite's message tells it. `classifySqliteError` is the function they use. Requires `angel3_orm` 10.3.0

## 10.0.1

### Fixes in 10.0.1

* **Docs:** The README is rewritten in plain English, with a table of contents, a section on choosing an executor, and the transaction rules split into subsections

## 10.0.0

### New in 10.0.0

* **Executors:** `SqliteAsyncExecutor`, of the `sqlite_async` package, runs queries in background isolates, and reads without waiting for a transaction, as for a server. `SqliteExecutor`, of the `sqlite3` package, runs them synchronously on one connection, as for tests and command-line programs. Both need SQLite 3.35 or later, and `angel3_orm` 10.2.0
* **Transactions:** A transaction holds the write lock of the database, so that queries outside it wait, except reads with `SqliteAsyncExecutor` on a pool. A transaction in a transaction is a savepoint, rolled back alone. An executor throws a `StateError` once its transaction has ended, or SQLite has rolled it back. `close()` refuses new queries, and waits for those in progress
* **Values:** A `DateTime` is stored as UTC text that sorts in time order, of `SqliteDialect.formatDateTime`, a `bool` as `0` or `1`, a `Uint8List` as a BLOB, and a `Map` or a `List` as JSON text. A placeholder with no value throws an `ArgumentError`
* **Reads:** With `SqliteAsyncExecutor`, a `SELECT` outside a transaction, and a union of them, runs on a connection that reads
* **Inserts:** An insert returns its row by the id that SQLite gave it, which may be text. If reading the row fails, it is not inserted
