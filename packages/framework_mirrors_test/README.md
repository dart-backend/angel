# Angel3 Framework Mirrors Test

Tests of the features of [`angel3_framework`](https://pub.dev/packages/angel3_framework) that need reflection, run with the `MirrorsReflector` of [`angel3_container_mirrors`](https://pub.dev/packages/angel3_container_mirrors): dependency injection, `@Expose` controllers, and the `@Hooks`, `@Middleware` and handler annotations.

They are in a package of their own so that `angel3_framework` doesn't depend on `dart:mirrors`. This package is not published.

## Running the tests

From this directory:

```bash
dart test
```
