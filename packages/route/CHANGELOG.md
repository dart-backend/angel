# Change Log

## 10.4.1

### Fixes in 10.4.1

* **`Route.makeUri`:** It fills in typed parameters, such as `int:id`, where it left them out, so `navigate` and the redirects of `angel3_framework` lead to the right path. A missing one is an `ArgumentError`
* **`Route.makeUri`:** The text around a parameter, as in `file-:id.json`, is kept, and an optional parameter may be missing

## 10.4.0

### New in 10.4.0

* **Router factories:** A subclass of `Router` can override `createChain` and `createGroup`
* **Change count:** `Router.changeCount` tells whether routes were added to any router

## 10.3.0

### Changes in 10.3.0

* **SDK:** Requires Dart 3.14 or later
* **Dev dependencies:** `build_web_compilers` 4.10.0

### Fixes in 10.3.0

* **Browser:** Apps that import `package:angel3_route/browser.dart` compile to JavaScript
* **Hash routing:** The route is resolved each time the hash changes
* **Push state:** The back and forward buttons work. A path without a route resolves nothing, and a page without a `<base href>` gives a clear error. `handleState` takes a `JSAny?`
* **Links:** `prepareAnchors` leaves alone links without an `href`, or with `download`, `target` or `rel="external"`
* **Listening:** `BrowserRouter(listen: true)` works
* **Parameters:** Going to the same route with other parameters fires `onResolve` and `onRoute`

## 10.2.0

### New in 10.2.0

* **Caching:** `LruMap`, a `Map` of at most `maxSize` entries that evicts the least recently used one

### Fixes in 10.2.0

* **Performance:** Uncached paths resolve 2 to 6 times faster, and a full cache no longer slows down
* **Paths:** `stripStraySlashes` accepts an empty string, and `stripStray` and `stripRegexStraySlashes` strip longer needles

## 10.1.0

### New in 10.1.0

* **Links:** `Router.links` gives the routers mounted, grouped or chained in a router

### Fixes in 10.1.0

* **Names:** Routes in a group or mounted router keep their `name`, so `navigate` finds them
* **Performance:** Resolving a path outside production is much faster, such as 13 µs instead of 2.3 ms with 122 routes

## 10.0.1

### Fixes in 10.0.1

* **Performance:** Resolving route groups outside production is about 20 times faster. The list of `Router.routes` is unmodifiable

## 10.0.0

### New in 10.0.0

* **API:** Added `SymlinkRoute.middleware`, `enableCache(maxSize: ...)` and `Router.cacheLength`

### Fixes in 10.0.0

* **Security:** Middleware of a mounted router or group runs, where the routes were served without it
* **Middleware:** Middleware of `chain(...)` applies only to that mount of a router
* **Parameters:** Parameters with a RegExp or text around them (`:id([0-9]+)`, `file-:id`), and optional ones (`/x/:id?`), work
* **Bad input:** A parameter that cannot be read makes the route not match, instead of throwing
* **Cache:** Holds at most `maxSize` results (default 1024), and no longer mixes up paths

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.5.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.4.0

* Remoeved deprecated `dart:html`
* Refactored the code to use `package:web`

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
* Updated `build_web_compilers` to 4.0.0
* Updated `http` to 1.0.0

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Updated to 2.16.x

## 5.2.0

* Updated `package:build_runner`
* Updated `package:build_web_compiler`

## 5.1.0

* Updated to use `package:belatuk_combinator`
* Updated linter to `package:lints`

## 5.0.1

* Updated README

## 5.0.0

* Migrated to support Dart >= 2.12 NNBD

## 4.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 3.1.0+1

* Accidentally hit `CTRL-C` while uploading `3.1.0`; this version ensures everything is ok.

## 3.1.0

* Add `Router.groupAsync`

## 3.0.6

* Remove static default values for `middleware`.

## 3.0.5

* Add `MiddlewarePipelineIterator`.

## 3.0.4

* Add `RouteResult` class, which allows segments (i.e. wildcard) to
modify the `tail`.
* Add more wildcard tests.

## 3.0.3

* Support trailing text after parameters with custom Regexes.

## 3.0.2

* Support leading and trailing text for both `:parameters` and `*`

## 3.0.1

* Make the callback in `Router.group` generically-typed.

## 3.0.0

* Make `Router` and `Route` single-parameter generic.
* Remove `package:browser` dependency.
* `BrowserRouter.on` now only accepts a `String`.
* `MiddlewarePipeline.routingResults` now accepts
an `Iterable<RoutingResult>`, instead of just a `List`.
* Removed deprecated `Route.as`, as well as `Router.registerMiddleware`.
* Completely removed `Route.requestMiddleware`.

## 2.0.7

* Minor strong mode updates to work with stricter Dart 2.

## 2.0.5

* Patch to work with `combinator@1.0.0`.
