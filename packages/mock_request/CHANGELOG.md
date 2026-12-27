# Change Log

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

The mocks now behave as `dart:io`'s `HttpRequest`, `HttpResponse` and `HttpHeaders` do.

### Breaking changes in 10.0.0

* **Breaking:** `MockHttpRequest` extends `Stream<Uint8List>`
* **Breaking:** `write` throws an `ArgumentError` for a character that its encoding cannot represent

### New in 10.0.0

* **Headers:** `MockHttpHeaders.tryParseContentLength`

### Fixes in 10.0.0

* **Encoding:** `write` uses the charset of the `content-type` header, or UTF-8
* **Headers:** Properties such as `contentType`, `contentLength` and `date` read and write their headers
* **Content length:** `close` sets `content-length` to the bytes written, and the constructor's `contentLength` is optional
* **Streams:** Errors keep their place among the data, and no empty chunks are sent
* **`close` and `addStream`:** `close` may be called more than once. During `addStream`, other writes throw a `StateError`
* **Responses:** `MockHttpResponse` keeps its `statusCode` and `bufferOutput`

## 9.2.0

* fix: `MockHttpHeaders.date`, `expires` and `ifModifiedSince` now return `null` when the header is absent, as in `dart:io`, instead of the current time (which made every mock request look like a conditional request)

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

## 8.0.0

* Require Dart >= 3.0
* Updated `http` to 1.0.0

## 7.0.1

* Fixed `BytesBuilder` warnings

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.0.0

* Skipped release

## 2.1.0

* Updated linter to `package:lints`

## 2.0.2

* Updated README
* Updated test cases

## 2.0.1

* Updated README

## 2.0.0

* Migrated to work with Dart >= 2.12 NNBD

## 1.0.7

* Prepare for upcoming Dart SDK change where `HttpHeaders` methods
`add` and `set` take an additional optional parameter `preserveHeaderCase` (thanks @domesticmouse!).

## 1.0.6

* Prepare for upcoming Dart SDK change whereby `HttpRequest` implements
  `Stream<Uint8List>` rather than `Stream<List<int>>`.

## 1.0.5

* Add `toString` to `MockHttpHeaders`.

## 1.0.4

* Fix for `ifModifiedSince`

## 1.0.3

* Dart2 fixes
* Apparently fix hangs that break Angel tests
