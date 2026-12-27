# Change Log

## 10.2.0

### Changes in 10.2.0

* **SDK:** Requires Dart 3.14 or later

## 10.1.0

### New in 10.1.0

* **Environment overrides:** With `envPrefix`, environment variables override the YAML values, such as `APP__AUTH__ENABLED=true` for `auth.enabled`. See the README
* **`environment`:** `loadStandaloneConfiguration` and `configuration` can take the variables to use

## 10.0.0

### Fixes in 10.0.0

* **Null values:** Keys without a value are loaded as `null`
* **Includes:** A file that includes itself logs a warning, instead of loading forever
* **`.env`:** Read from the given `FileSystem`
* **Dependencies:** Requires `belatuk_merge_map` 6, which also merges nested maps of different types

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

## 7.0.0

* Require Dart >= 2.17
* Updated `dotenv` to 4.0.x

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.1.0

* Updated to use `package:belatuk_merge_map`
* Updated to use `package:belatuk_pretty_logging`
* Updated linter to `package:lints`

## 4.0.1

* Updated README
* All 8 unit tests passed

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.2.0

* Allow including one configuration within another.
* Badly-formatted `.env` files will no longer issue a warning,
but instead throw an exception.

## 2.1.0

* Add `loadStandaloneConfiguration`.

## 2.0.0

* Use Angel 2.

## 1.2.0-rc.0

* Removed the `Configuration` class.
* Removed the `ConfigurationTransformer` class.
* Use `Map` casting to prevent runtime cast errors.

## 1.1.0 (Retroactive changelog)

* Use `package:file`.

## 1.0.5

* Now using `package:merge_map` to merge configurations. Resolves
[#5](https://github.com/angel-dart/configuration/issues/5).
* You can now specify a custom `envPath`.
