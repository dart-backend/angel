# Change Log

## 10.3.0

### Changes in 10.3.0

* **SDK:** Requires Dart 3.14 or later

## 10.2.0

### New in 10.2.0

* **Environment:** `Runner` runs in production mode unless `ANGEL_ENV` is set, so add all routes in `configureServer`. Set `ANGEL_ENV=development` for development. See `Runner.environment`

## 10.1.0

### New in 10.1.0

* **Mutual TLS:** `--client-ca-file` asks clients for a certificate, and `--require-client-certificate` refuses those without one. Read it with `req.clientCertificate`. Requires `angel3_framework` 10.2.0

### Fixes in 10.1.0

* **Options:** `RunnerOptions` throws an `ArgumentError` for `ssl` or `http2` without a `certificateFile` and a `keyFile`

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** An instance that fails to start ends `run` with exit code 70
* **Breaking:** `InstanceInfo.id` is a non-nullable `int`
* **Breaking:** `Runner.isolateMain` sends the runner's own messages, not `LogRecord`s. Start instances with `run` or `spawnIsolate`

### New in 10.0.0

* **Graceful shutdown:** On `SIGINT`, `SIGTERM` and `Runner.stop()`, requests in progress finish and shutdown hooks run, within `shutdownTimeout`
* **Passwords:** Read from `ANGEL_KEY_PASSWORD` and `ANGEL_CERTIFICATE_PASSWORD`

### Fixes in 10.0.0

* **Logs:** Each record is printed once, at its own level. Do not print them yourself in `configureServer`
* **Respawn:** Crashed instances are respawned, after 1 s to 30 s
* **Arguments:** An invalid `--port` or `--concurrency` is a usage error
* **HTTP/2:** `responseHeaders` and `removeResponseHeaders` also apply with `--http2`
* **`removeResponseHeaders`:** A list removes each of its values, and `null` the whole header

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.5.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.4.1

* Updated `intl` to 0.20.0

## 8.4.0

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
* Updated `intl` to 0.19.0
* Fixed linter warnings

## 8.1.0

* Added optional `responseHeaders` and `removeResponseHeaders` to `Runner`

## 8.0.0

* Require Dart >= 3.0

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.1.2

* Updated repo link
* Fixed null safety warnings

## 3.1.1

* Fixed license link

## 3.1.0

* Updated to use `belatuk_pub_sub` package

## 3.0.3

* Upgraded from `pendantic` to `lints` linter

## 3.0.2

* Fixed NNBD issues
* Updated references to `angel3` framework
* Updated README

## 3.0.1

* Fixed static analysis warnings

## 3.0.0

* Migrated to support Dart >= 2.12 NNBD

## 2.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 1.0.0

* Support SSL/HTTP2.
* Support muting the logger via `--quiet`.

## 1.0.0-alpha.1

* Import `framework/http`.

## 1.0.0-alpha

* Initial version.
