# Change Log

## 10.1.1

### Fixes in 10.1.1

* **Mixins:** The annotations of a mixin are those of its application, which is among the `supertypes` of a class that uses it. `angel3_framework` therefore applies a `HandlerAnnotation` on a mixin, such as `@RequireRole`, to the routes of a controller that uses it, where it was ignored and the routes were served without it

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later, where it required 3.13

## 10.0.0

### New in 10.0.0

* Initial release: `MirrorsReflector` moved here from `package:angel3_container/mirrors.dart`, so that `angel3_container` no longer depends on `dart:mirrors`
* `MirrorsReflector` gives the `supertypes` of a class

### Fixes in 10.0.0

* **Docs:** The README tells how to install and use the package
