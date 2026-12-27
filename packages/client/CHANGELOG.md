# Change Log

## 10.1.1

### Fixes in 10.1.1

* **Security:** A sign-in no longer logs its response headers, which hold the JWT. Delete such entries from logs you keep
* **Security:** In a browser, `logout` also removes the `user` from the `localStorage`
* **Security:** The `authToken` is sent only to the server of the base URL. For another server of yours, set the `authorization` header yourself
* **Relative URLs:** `get`, `post` and the others resolve relative URLs against the client's base URL. `foo` is under its path, `/foo` is at the root of its host
* **Signing in:** The `Rest` of `io.dart` and `flutter.dart` keeps the token of a sign-in for later requests, as in a browser
* **Signing in:** A sign-in with credentials is sent without the earlier token. Of several at once, the last to succeed counts, and none counts after a `logout` or `close`
* **WebSockets clients:** `get`, `post`, `authenticate` and the others work with a `ws` or `wss` base URL
* **`ServiceList`:** Items without an id are no longer mistaken for each other, and an item that cannot be compared is an error of `onChange`
* **`reviveJwt`:** Works in a browser when the `localStorage` has no token
* **Blocked popups:** `authenticateViaPopup` gives a `401` if the browser blocks the popup, instead of never ending

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later
* **Dev dependencies:** `build_web_compilers` 4.10.0

## 10.0.1

### Fixes in 10.0.1

* **Browser:** Apps that import `package:angel3_client/browser.dart` compile to JavaScript

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** All streams are broadcast streams: events are not kept for later listeners
* **Breaking:** A REST service is a `Service<Id, Data>`, so use `service<String, Todo>()`, without `?`. Its methods throw an `AngelHttpException` on an error, instead of returning `null`
* **Breaking:** Removed the `type` parameter of `service()`, which needed `dart:mirrors`. Pass a `deserializer`, such as `(x) => TodoSerializer.fromMap(x as Map)`. Objects sent to the server need a `toJson()`
* **Breaking:** Removed `RestService`: `Rest.service()` returns a `BaseAngelService`
* **Breaking:** Ids are encoded in the URL: `read('a/b')` requests `/todos/a%2Fb`. Pass them unencoded. An empty id, `.` and `..` throw an `ArgumentError`
* **Breaking:** A list param is sent as `?tag=a&tag=b`, not `?tag=[a, b]`. An empty list throws an `ArgumentError`

### Fixes in 10.0.0

* **Errors:** An `AngelHttpException` has the response's status and the server's message, and is reported once. A failure in the client itself, such as in a deserializer, is a `500` with the original `error`
* **Invalid data:** `create`, `modify` and `update` throw an `ArgumentError` for an object without a `toJson()`. The error for undecoded data says to pass a `deserializer`
* **Closing:** A response that arrives after a client or service is closed no longer throws a `StateError`
* **`Rest.service`:** Uses its `deserializer`
* **Mapped services:** `create` passes on its `params`, and `index` a `null` result
* **URLs:** No longer end in `?` without params
* **`ServiceList`:** Passes service errors to `onChange`, and `close` cancels its subscriptions

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.5.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.4.0

* Removed deprecated `dart:html`
* Refactored the code to use `package:web`

## 8.3.0

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated dependencies to the latest release
* Updated error handling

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
* Updated `http` to 1.0.0

## 7.0.0

* Require Dart >= 2.17
  
## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.2.0

* Updated `package:build_runner`
* Updated `package:build_web_compilers`

## 4.1.0

* Updated `package:belatuk_json_serializer`
* Updated linter to `package:lints`

## 4.0.2

* Added logging
* Added unit test for authentication

## 4.0.1

* Updated README
* Refactored NNBD fixes
* Fixed path issue on Windows
* All 13 unit tests passed

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.0.2

* `_join` previously discarded quer parameters, etc.
* Allow any `Map<String, dynamic>` as body, not just `Map<String, String>`.

## 2.0.1

* Change `BaseAngelClient` constructor to accept `dynamic` instead of `String` for `baseUrl.

## 2.0.0

* Deprecate `basePath` in favor of `baseUrl`.
* `Angel` now extends `http.Client`.
* Deprecate `auth_types`.

## 2.0.0-alpha.2

* Make Service `index` always return `List<Data>`.
* Add `Service.map`.

## 2.0.0-alpha.1

* Refactor `params` to `Map<String, dynamic>`.

## 2.0.0-alpha

* Depend on Dart 2.
* Depend on Angel 2.
* Remove `dart2_constant`.

## 1.2.0+2

* Code cleanup + housekeeping, update to `dart2_constant`, and
ensured build works with `2.0.0-dev.64.1`.

## 1.2.0+1

* Removed a type annotation in `authenticateViaPopup` to prevent breaking with DDC.

## 1.2.0

* `ServiceList` now uses `Equality` from `package:collection` to compare items.
* `Service`s will now add service errors to corresponding streams if there is a listener.

## 1.1.0+3

* `ServiceList` no longer ignores empty `index` events.

## 1.1.0+2

* Updated `ServiceList` to also fire on `index`.

## 1.1.0+1

* Added `ServiceList`.
