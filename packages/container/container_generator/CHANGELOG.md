# Change Log

## 10.1.1

### Fixes in 10.1.1

* **Mixins:** The `HandlerAnnotation`s of the mixins that a class, or a superclass, uses, and of the mixin methods it overrides, are part of the generated data, so that `angel3_framework` applies them. They were left out, and the routes served without them. Regenerate the data. The build fails if one cannot be written, as for a superclass
* **`@Middleware`:** The `@Middleware`s of a controller's superclasses and mixins, and of the methods it overrides, are part of the generated data, so that `angel3_framework` 10.5.0 applies them. Regenerate the data. The build fails if one cannot be written, as for a `HandlerAnnotation`
* **Inherited service methods:** The `HandlerAnnotation`s, `@Middleware`s and `@Hooks` of a service method that a class inherits without overriding it, from a mixin, or from a generic, private or not `@injectable` base, are part of the generated data, so that `angel3_framework` applies them. They were left out, and the routes served without them. Regenerate the data. The build fails if one cannot be written, as for a superclass
* **`@noExpose`:** The `@noExpose` of a method that a controller overrides is part of the generated data, so that `angel3_framework` 10.5.0 keeps the override off the routes, unless it has its own `@Expose`. Regenerate the data with `dart run build_runner build`

### New in 10.1.1

* **Handler annotations:** The `HandlerAnnotation`s of a class's superclasses, and of the methods it overrides, are part of the generated data, so that `angel3_framework` 10.5.0 applies them, as `@RequireRole` on a base controller. The build fails if one cannot be written, as when it uses a private declaration of another library, or one that the class's library does not import

### Changes in 10.1.1

* **Dependencies:** Requires `angel3_container` 10.2.0, whose `inheritedAnnotations` the generated data uses

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later, where it required 3.13
* **Dependencies:** Depends on `build` 5.0.0 or later, where it depended on 4.0.0

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** Rewritten as a `build_runner` builder of reflection data for `@injectable` classes and functions, used through `StaticReflector`, so that injection, controllers and annotations work without `dart:mirrors`, also in AOT and obfuscated apps. It no longer depends on `reflectable`
* **Breaking:** Removed `GeneratedReflector`, `ContainedReflectable` and `contained`. To migrate:
  * Replace `@contained` with `@injectable` (from `package:angel3_container`), and add `part '<file>.g.dart';` to each library with such classes
  * Replace `reflectable_builder` with `angel3_container_generator` and `build_runner` in `dev_dependencies`, and run `dart run build_runner build`
  * Replace `GeneratedReflector()` with `StaticReflector.combine([...])`, passing each library's generated variable (e.g. `servicesReflection` for `services.dart`)
* **Breaking:** Closures cannot be described: `ioc` on a closure needs an explicit `injection:`

### New in 10.0.0

* The data of a class lists its `supertypes` (e.g. so a `WebSocketController` finds inherited `@ExposeWs` methods)
* `getMember` reads public fields, getters and methods, declared or inherited, and returns `noStaticMember` for other names. Regenerate the data with `dart run build_runner build`

### Fixes in 10.0.0

* **Docs:** The README tells how to install and use the package, and how to migrate from 9.x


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
