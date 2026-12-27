# Change Log

## 10.1.1

### Fixes in 10.1.1

* **Reloads:** A slow request no longer holds back a reload. If the code does not compile, or a startup hook fails, the last good server keeps serving
* **`reload()`:** Also reloads the source code, if `hotReload` is on
* **Closing old servers:** Those that take longer than `shutdownGracePeriod` no longer block later reloads
* **`close()`:** Answers the requests in progress first. During `startServer`, it closes the new server too
* **Mounted apps:** Their startup and shutdown hooks run
* **Logging:** A reload keeps the listeners of a logger that the apps share. Attach them once, outside the generator
* **Paths:** An absolute `Glob` works, and a path that cannot be watched no longer fails `startServer`
* **Dependencies:** Requires `angel3_framework` 10.5.0

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** `startServer` throws a `StateError` if called again

### New in 10.0.0

* **Reloading:** `reload()` reloads on demand, and `hotReload: false` only makes the server again
* **Options:** `debounce` (default 200 ms) and `shutdownGracePeriod` (default 10 s)
* **HTTPS:** `securityContext` and `requestClientCertificate`

### Fixes in 10.0.0

* **Reloads:** The old server is closed after a reload, where each one leaked. Reloads run one at a time, and requests wait for them
* **Errors:** A failed reload is logged, and the last good server keeps serving
* **Restart:** `R` makes the server again without adding listeners each time
* **VM service:** `vmServiceHost` and `vmServicePort` are used. Without the VM service, a change still makes the server again
* **`close()`:** Closes everything, and restores the terminal
* **Paths:** A `Glob` also matches files created later
* **Logging:** `sendError` sends the status it is given

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.5.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.4.0

* Updated `vm_service` to 15.0.0

## 8.3.1

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated dependencies to the latest release

## 8.3.0

* Require Dart >= 3.3
* Updated `lints` to 4.0.0

## 8.2.1

* Updated repository link

## 8.2.0

* Updated `lints` to 3.0.0
* Updated `vm_service` to 14.0.0
* Fixed linter warnings

## 8.1.0

* Updated `vm_service` to 13.0.0
* Updated README

## 8.0.0

* Require Dart >= 3.0
* Updated `vm_service` to 11.6.0

## 7.0.1

* Updated `server` header to `angel3`

## 7.0.0

* Require Dart >= 2.17
* Updated `vm_service` to 9.3.0

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.3.0

* Updated to use `vm_service` 8.1.0

## 4.2.2

* Fixed '!' operator warning

## 4.2.1

* Fixed license link

## 4.2.0

* Updated to use `belatuk_html_builder` package
* Upgraded to `lints` linter
  
## 4.1.1

* Fixed NNBD issues
* Updated README
  
## 4.1.0

* Updated `vm_service` to 7.1.x

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.0.6

* Support `--observe=*`, `--enable-vm-service=*` (`startsWith`, instead of `==`).

## 2.0.5

* Use `dart:developer` to find the Observatory URI.
* Use the app's logger when necessary.
* Apply `package:pedantic`.

## 2.0.4

* Forcibly close app loggers on shutdown.

## 2.0.3

* Fixed up manual restart.
* Remove stutter on hotkey press.

## 2.0.2

* Fixed for compatibility with `package:angel_websocket@^2.0.0-alpha.5`.

## 2.0.1

* Add import of `package:angel_framework/http.dart`
  * <https://github.com/angel-dart/hot/pull/7>

## 2.0.0

* Update for Dart 2 + Angel 2.

## 1.1.1+1

* Fix a bug that threw when `--observe` was not present.

## 1.1.1

* Disable the observatory from pausing the isolate
on exceptions, because Angel already handles
all exceptions by itself.
