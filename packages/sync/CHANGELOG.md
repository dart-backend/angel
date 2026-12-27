# Change Log

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### New in 10.0.0

* **Closing:** `PubSubSynchronizationChannel(closeTimeout: ...)`, 5 seconds by default

### Fixes in 10.0.0

* **Closing:** Closing the channel's `sink` also closes its `pub_sub` client. Later events are dropped, without a `StateError`
* **Errors:** The end of the subscription ends the stream, and an event without a name is an error of it
* **Dependencies:** `angel3_framework` is only a dev dependency

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.4.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.3.0

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated dependencies to the latest release

## 8.2.0

* Require Dart >= 3.3
* Updated `lints` to 4.0.0

## 8.1.1

* Updated repository link

## 8.1.0

* Updated `lints` to 3.0.0
* Fixed linter warnings

## 8.0.0

* Require Dart >= 3.0

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.1.1

* Fixed license link

## 4.1.0

* Updated to use `belatuk_pub_sub` package
* Upgraded from `pendantic` to `lints` linter

## 4.0.0

* Updated to use `angel3` packages
* Published with `angel3` prefix

## 3.0.0

* Migrated to support Dart >= 2.12 NNBD

## 2.0.0

* Dart 2 + Angel 2 updates.
* Extend `StreamChannel`, instead of the defunct `WebSocketSynchronizer`.
