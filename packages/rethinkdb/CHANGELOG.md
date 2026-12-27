# Change Log

## 10.1.1

### Fixes in 10.1.1

* **Security:** Requires `belatuk_rethinkdb` 2.1.0, which uses TLS whenever `ssl` is given, where it connected without encryption if `ssl` had no `ca`. A server with a self-signed certificate now needs its CA certificate as `ca`; see its changelog for the other fixes

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.1

### Fixes in 10.0.1

* **Changefeed:** Clients of `AngelWebSocket` are told once of a change, not twice
* **`create`:** Works with a key that is not a string
* **Primary key:** `update` and `modify` work with a primary key other than `id`

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** `read`, `modify`, `update` and `remove` of one record ignore `query`
* **Breaking:** `modify` and `update` use the id in the path, not one in the body. `modify` of a missing id is a `404`, and `update` creates it
* **Breaking:** Requires `belatuk_rethinkdb` 2.0.0. Queries on a closed connection fail; see its changelog

### New in 10.0.0

* **Queries:** A service over a query, such as a `filter`, can read and write by id
* **Changefeed:** `changefeedStarted` completes when the changefeed listens

### Fixes in 10.0.0

* **`index`:** No longer always fails
* **Changefeed:** Updates and removals fire `afterUpdated` and `afterRemoved`. It also works over a single record or limited query, and stops on `close`
* **`remove(null)`:** Removes only the matching records, unless `allowRemoveAll` is `true`
* **`create`:** Returns the created record. A duplicate id is a `409`
* **Callbacks:** Any function works as a `query` or `reql` callback, where some were ignored, so that `remove(null)` could remove every record
* **Dependencies:** Removed `angel3_container` and `belatuk_json_serializer`

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.3.0

* Require Dart >= 3.9
* Updated dependencies to the latest release

## 8.2.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.1.0

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated dependencies to the latest release

## 8.0.1

* Updated README
* Fixed warnings

## 8.0.0

* Require Dart >= 3.3
* Updated `lints` to 4.0.0

## 7.0.0

* Skipped release

## 6.0.0

* Skipped release

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.0.0

* Skipped release

## 2.0.0

* Migrated to support Dart >= 2.12 NNBD

## 1.1.0

* Moved to `package:rethinkdb_driver`
* Fixed references to old hooked event names
