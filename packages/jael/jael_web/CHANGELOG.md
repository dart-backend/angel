# Change Log

## 10.0.0

* Released with the other Angel3 packages at 10.0.0

### Fixes in 10.0.0

* **Docs:** The README tells how to install and use the package
* **Builder:** The generated template mixin compiles. A generic type, as the mixin's `Component<State>`, was written with its type arguments twice, as `Component<dynamic><dynamic>`, which could not be parsed, so the build failed and deleted the generated files; and a nullable type, as `Timer?`, lost its `?`
* **Builder:** The mixin declares the public instance fields and methods of its class, for the template, with `@override` on those that override an inherited member, as `beforeDestroy`. It declared the private and static ones too, which it does not use
* **Example:** `LabeledInput.name` is a required `String`, and its placeholder is `"Enter \$name..."`, so the generated `using_components.g.dart` compiles without hand edits

### Changes in 10.0.0

* **SDK:** Requires Dart 3.14 or later, where it required 3.13
* **Dependencies:** Depends on `build` 5.0.0 or later, where it depended on 4.0.0
* **Dev dependencies:** `build_web_compilers` 4.10.0 or later, where it was 4.8.0

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12
* Updated `analyzer` to 13.0.0

## 8.0.0

* Require Dart >= 3.9
* Updated `lints` to 6.0.0
* Updated `analyzer` to 8.4.x
* Updated `build` to 4.0.x
* Updated `source_gen` to 4.0.0
* Fixed linter warnings
* Updated repository link

## 7.1.1

* Added `exclusive` parameter to `createSync`

## 7.1.0

* Upgraded to `analyzer` 5.x.x
* Fixed deprecation

## 7.0.0

* Require Dart >= 2.17

## 6.0.1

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

* Skipped release

## 1.0.0

* Skipped release
