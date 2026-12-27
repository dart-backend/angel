# Change Log

## 10.2.0

### Changes in 10.2.0

* **SDK:** Requires Dart 3.14 or later

## 10.1.0

### New in 10.1.0

* **Errors:** The executors classify database errors (`classifyError`), such as a duplicate key. Foreign keys need `PRAGMA foreign_keys = ON`. Requires `angel3_orm` 10.3.0

## 10.0.1

### Fixes in 10.0.1

* **Docs:** Rewrote the README

## 10.0.0

### New in 10.0.0

* **Executors:** `SqliteAsyncExecutor` (`sqlite_async`) runs queries in the background, for servers. `SqliteExecutor` (`sqlite3`) runs them synchronously, for tests and command-line programs. Both need SQLite 3.35 and `angel3_orm` 10.2.0
* **Transactions:** A transaction locks the database for writing. Nested ones are savepoints, rolled back alone
* **Values:** A `DateTime` is stored as UTC text that sorts in time order, a `bool` as `0` or `1`, a `Uint8List` as a BLOB, and a `Map` or `List` as JSON
* **Inserts:** An insert returns its row, whose id may be text
