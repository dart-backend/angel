# Change Log

## 10.1.1

### New in 10.1.1

* **Handler annotations:** The generated data has the `HandlerAnnotation`s, such as `@RequireRole`, of superclasses, mixins and overridden methods, so that `angel3_framework` 10.5.0 applies them. The build fails if one cannot be written

### Changes in 10.1.1

* **Dependencies:** Requires `angel3_container` 10.2.0

### Fixes in 10.1.1

* **Security:** The data also has inherited `@Middleware`s and `@Hooks`, without which routes were served unguarded. Regenerate it with `dart run build_runner build`
* **`@noExpose`:** An override of a `@noExpose` method is not a route, unless it has its own `@Expose`. Regenerate the data

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later
* **Dependencies:** Requires `build` 5.0.0

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** Rewritten as a `build_runner` builder for `@injectable` classes and functions, used through `StaticReflector`. It works without `dart:mirrors` or `reflectable`, also in AOT apps
* **Breaking:** Removed `GeneratedReflector`, `ContainedReflectable` and `contained`. To migrate:
  * Replace `@contained` with `@injectable` (from `package:angel3_container`), and add `part '<file>.g.dart';` to each library with such classes
  * Replace `reflectable_builder` with `angel3_container_generator` and `build_runner` in `dev_dependencies`, and run `dart run build_runner build`
  * Replace `GeneratedReflector()` with `StaticReflector.combine([...])`, passing each library's generated variable (e.g. `servicesReflection` for `services.dart`)
* **Breaking:** `ioc` on a closure needs an explicit `injection:`

### New in 10.0.0

* **Supertypes:** The data of a class lists its `supertypes`
* **Members:** `getMember` reads public fields, getters and methods

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.4.0

* Require Dart >= 3.9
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
* Fixed analyser warnings

## 8.0.0

* Require Dart >= 3.0

## 7.1.0-beta.1

* Require Dart >= 2.19
* Upgraded `relectable` to 4.x.x

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.0.1

* Updated `package:angel3_container`

## 3.0.0

* Fixed NNBD issues
* All 9 test cases passed

## 3.0.0-beta.1

* Migrated to support Dart >= 2.12 NNBD
* Updated linter to `package:lints`
* Updated to use `angel3_` packages

## 2.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 1.0.1

* Update for `pkg:angel_container@1.0.3`.
