# Change Log

## 10.4.0

### New in 10.4.0

* **Overlays:** `Container.overlay` has a container look in another one before its parents, until the function it returns is called. `angel3_framework` 10.7.0 uses it for the apps of a `HostnameRouter`. Lazy singletons made before are set aside meanwhile, and `hasBelow` does not count what the other container has
* **Several reflectors:** `Container.addReflector` has a container construct the types that only another `Reflector` describes, and `makeAsync` find futures of them. `angel3_framework` 10.7.0 uses it for mounted apps. `Container.reflectors` lists them
* **Overlays:** `Container.runWithoutOverlays` runs a function that does not see the other container

## 10.3.0

### Breaking changes in 10.3.0

* **Breaking:** `make` no longer hides an `ArgumentError` or `UnsupportedError` that an optional dependency throws. Handlers of `angel3_framework` with such a parameter fail too. Your own `Reflector` must throw a `ReflectionException` for a type it cannot instantiate

### New in 10.3.0

* **Replacing registrations:** `Container.replaceSingleton`, `unregisterSingleton` and `replaceFactory` change what a container has, never its parents. See also `hasSingleton`, `isOverridable` and the `overridable` parameter
* **Finding registrations:** `hasSingletonUpTo`, `hasUpTo` and `hasBelow` look in a container and its parents, up to a limit. `registrationOf` tells whether a type was registered anew

### Fixes in 10.3.0

* **Lazy singletons:** A child container gets the singleton you registered, not that of a `registerLazySingleton` of the same type
* **Reflected functions:** `ReflectedFunction`s with different parameters are no longer equal

## 10.2.0

### New in 10.2.0

* **Scopes:** `Container.runScoped` runs a function in a scope: what it registers is gone once it is done, and other scopes do not see it
* **Inherited annotations:** `ReflectedClass.inheritedAnnotations` and `ReflectedFunction.inheritedAnnotations`, which `angel3_framework` 10.5.0 uses

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** `MirrorsReflector` moved to the new `angel3_container_mirrors` package, and `package:angel3_container/mirrors.dart` is removed
* **Breaking:** `Container.make` leaves out an optional positional parameter whose type is not registered, instead of constructing it
* **Breaking:** `StaticReflectedInstance.getField` throws a `ReflectionException` for an unknown name. A `StaticMemberReader` returns `noStaticMember` for it

### New in 10.0.0

* **Static reflection:** `@injectable`, `ReflectionData` and `StaticReflector.combine` work without `dart:mirrors`, with data that `angel3_container_generator` generates
* **API:** Added `ReflectedClass.supertypes`, `ReflectedParameter.hasDefaultValue` and `Container.isUnconstructible`

### Fixes in 10.0.0

* **Parameters:** `Container.make` keeps default values, and no longer hides the errors of a constructor
* **`MirrorsReflector`:** Named constructor parameters are passed
* **Cycles:** A circular dependency throws a `ReflectionException`
* **Lazy singletons:** A child container gets its own `registerLazySingleton` instance

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12
* Refactored code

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
* Fixed analyser warnings

## 8.0.0

* Require Dart >= 3.0

## 7.1.0-beta.2

* Require Dart >= 2.19
* Refactored `EmptyReflector`

## 7.1.0-beta.1

* Require Dart >= 2.18
* Moved `defaultErrorMessage` to `ContainerConst` class to resolve reflectatable issue.
* Added `hashCode`

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16
* Removed `error`

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release
  
## 3.1.1

* Updated `_ReflectedMethodMirror` to have optional `returnType` parameter
* Updated `Container` to handle non nullable type

## 3.1.0

* Updated linter to `package:lints`

## 3.0.2

* Resolved static analysis warnings

## 3.0.1

* Updated README

## 3.0.0

* Migrated to support Dart >= 2.12 NNBD

## 2.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 1.1.0

* `pedantic` lints.
* Add `ThrowingReflector`, which throws on all operations.
* `EmptyReflector` uses `Object` instead of `dynamic` as its returned
type, as the `dynamic` type is (apparently?) no longer a valid constant value.
* `registerSingleton` now returns the provided `object`.
* `registerFactory` and `registerLazySingleton` now return the provided function `f`.

## 1.0.4

* Slight patch to prevent annoying segfault.

## 1.0.3

* Added `Future` support to `Reflector`.

## 1.0.2

* Added `makeAsync<T>`.

## 1.0.1

* Added `hasNamed`.

## 1.0.0

* Removed `@GenerateReflector`.

## 1.0.0-alpha.12

* `StaticReflector` now defaults to empty arguments.

## 1.0.0-alpha.11

* Added `StaticReflector`.

## 1.0.0-alpha.10

* Added `Container.registerLazySingleton<T>`.
* Added named singleton support.

## 1.0.0-alpha.9

* Added `Container.has<T>`.

## 1.0.0-alpha.8

* Fixed a bug where `_ReflectedTypeInstance.isAssignableTo` always failed.
* Added `@GenerateReflector` annotation.

## 1.0.0-alpha.7

* Add `EmptyReflector`.
* `ReflectedType.newInstance` now returns a `ReflectedInstance`.
* Moved `ReflectedInstance.invoke` to `ReflectedFunction.invoke`.

## 1.0.0-alpha.6

* Add `getField` to `ReflectedInstance`.

## 1.0.0-alpha.5

* Remove concrete type from `ReflectedTypeParameter`.

## 1.0.0-alpha.4

* Safely handle `void` return types of methods.

## 1.0.0-alpha.3

* Reflecting `void` in `MirrorsReflector` now forwards to `dynamic`.

## 1.0.0-alpha.2

* Added `ReflectedInstance.reflectee`.

## 1.0.0-alpha.1

* Allow omission of the first argument of `Container.make`, to use
a generic type argument instead.
* `singleton` -> `registerSingleton`
* Add `createChild`, and support hierarchical containers.
