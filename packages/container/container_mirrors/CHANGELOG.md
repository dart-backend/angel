# Change Log

## 10.1.1

### Fixes in 10.1.1

* **Security:** A `HandlerAnnotation` on a mixin, such as `@RequireRole`, guards the controllers that use the mixin, where it was ignored

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### New in 10.0.0

* **Initial release:** `MirrorsReflector` moved here from `package:angel3_container/mirrors.dart`
* **Supertypes:** `MirrorsReflector` gives the `supertypes` of a class
