# Change Log

## 10.7.0

### Breaking changes in 10.7.0

* **Breaking:** The apps of a `HostnameRouter` start on the first request for their hostname, and stop with the app that uses the router. Remove any code that does this itself, unless it starts the app before the first request. A request gets a `503` if its app takes over 10 seconds to start, or is closed
* **Breaking:** The apps of a `HostnameRouter` no longer share the lazy singletons that a request made in the main app's container. To share an object, register it in `req.container` with `registerSingleton`
* **Breaking:** `redirectTo` and `redirectToAction` encode the values of `params`. Do not encode them yourself
* **Breaking:** `redirectTo` and `redirectToAction` throw an `ArgumentError` if a value of `params` makes a part of the path empty, `.` or `..`, which could lead users to another route
* **Breaking:** A handler parameter gets the object registered for its type before a configuration value of its name. Strings, numbers, booleans, maps and lists still come from the configuration
* **Breaking:** `HttpResponseContext.rawResponse` and `detach()` return a wrapper, not the `response` of the raw request. Write to the wrapper, as the other may refuse writes while a large response is sent

### Changes in 10.7.0

* **Dependencies:** Requires `angel3_container` 10.4.0

### New in 10.7.0

* **Slow clients:** `stallTimeout` of `AngelHttp` and `AngelHttp2` sets how long a client may take nothing of a response before it is cut off. The default is a minute; `null` means no limit
* **`HostnameRouter.start`:** Add it to an app's `startupHooks` to start the router's `apps` before the server accepts requests
* **`HostnameRouter`:** A router with `creators`, or made by `HostnameRouter.configure`, can be used again once its app has closed. Its creators may then run more than once
* **`ResponseContext.isHead`:** Tells whether a response answers a `HEAD` request
* **HTTP/2:** `req.headers` has the `cookie` header, as over HTTP/1
* **Custom drivers:** Override `ResponseContext.mountPath` if the whole app is served under a path, and `Driver.removeHeader` to leave out a default header

### Fixes in 10.7.0

* **Security:** A path that starts with `//` is a `404`, and one without its first `/` a `400`. Both could get past a proxy that blocks some paths
* **Security:** `req.hostname` is of the `:authority` over HTTP/2, and of a full URL in the request over HTTP/1, even if `Host` differs. A client could reach another app of a `HostnameRouter` than a proxy had checked
* **Security:** `req.ip` and `req.remoteAddress` keep the client's address once it disconnects. Over HTTP/1, they became `127.0.0.1`. If it left before its request was handled, they are `0.0.0.0`
* **Security:** A client that stops reading a response is cut off after the `stallTimeout`. It could hold the connection, and what `shutdownHooks` release, for ever
* **Security:** Over HTTP/2, a stream is read as fast as the client takes it, not all into memory. A stream is cancelled if the client leaves, also if compressed over HTTP/1
* **Security:** All `shutdownHooks` of a request run, even if one fails or the response cannot be sent
* **Security:** Over HTTP/2, a client that picks an unsupported ALPN protocol is disconnected. It could end the server's process
* **Security:** Over HTTP/2, `req.session.destroy()` ends the session, so users are logged out. `isNew` and `onTimeout` work too
* **Security:** With `autoIdAndDateFields: false`, `modify` and `update` of `MapService` ignore an `id` in the data. A client could give a record the id of another
* **Security:** A response with a header that cannot be sent is a `500`, even if the handler has closed it. The error page has none of the headers that your `errorHandler` removes
* **Security:** If a response finalizer fails after a handler with `useBuffer` returned a value, the client gets the error, not the value
* **Security:** The `headers` of `AngelHttp.custom`, and a `server` header given to `addResponseHeader`, replace the defaults. They were ignored
* **`HostnameRouter`:** The handlers of an app use its own views, serializer, encoders, controllers, named routes, `container` and `configuration`, and the main app's for what it does not have. They always used the main app's
* **`HostnameRouter`:** The `responseFinalizers` and `errorHandler` of an app are used for its requests. They were ignored
* **`HostnameRouter`:** If creating an app fails, every request that waits for it is answered
* **Injection:** The handlers of a mounted app, or of one of a `HostnameRouter`, are injected if only that app has a `reflector`
* **Injection:** Returning a new function with injected parameters for each request no longer leaks memory
* **Streams:** Over HTTP/1, a response ends if its handler did not wait for `res.addStream`, or gave it a stream that was listened to already. The client waited for ever
* **Failing a response:** Over HTTP/1, `res.addError` and `res.abort` close the connection also while a stream is sent
* **Error pages:** If the `errorHandler` itself fails, the client gets a `500`, not an empty `200`
* **Error pages:** If the handler of a buffered response fails, what it wrote is dropped
* **Files:** `streamFile` and `download` of a file that cannot be read give an error page
* **`useBuffer`:** Calling it again keeps what was written
* **Response finalizers:** They can rewrite `res.buffer` after a handler returned a value or closed the response
* **Redirects:** `redirectTo` and `redirectToAction` send a path that starts with `/`. Without it, they could lead to the wrong page
* **Redirects:** `redirectToAction` without `params` leads to the action, and fills in parameters of the controller's own path. It throws an `ArgumentError` if one is missing
* **`HEAD`:** The answer for a file has the file's length with `useBuffer` too
* **`204` and `304`:** They are sent without a body or `Content-Length`
* **`Content-Type`:** Removing it from `res.headers` sends a response without it, also over HTTP/1
* **Repeated headers:** `@Header`, `req.isXhr` and compression accept several headers of one name. They were a `500`
* **Method overrides:** `X-HTTP-Method-Override` works over HTTP/2, and an override to `HEAD` is answered without a body
* **HTTP/2 sessions:** The session cookie is for all paths. Users who logged in at `/auth/login` looked logged out elsewhere
* **HTTP/2 requests:** A handler runs once the headers have come, so it can refuse an upload before the body
* **HTTP/2 requests:** `req.body` ends with an error if the client cancels an upload, and a malformed `Content-Type` is a `400`
* **HTTP/2 responses:** Headers that HTTP/2 forbids, such as `connection`, are left out
* **HTTP/2 push:** `push` accepts a path with a query, and sends the body also while answering a `HEAD` request
* **HTTP/2 server:** `AngelHttp2` starts on a hostname, such as `localhost`

## 10.6.0

### Breaking changes in 10.6.0

* **Breaking:** In a `multipart/form-data` body, a part without a `name` is a `400`, as RFC 7578 requires. Clients must name every part; `name=""` is still accepted

### New in 10.6.0

* **Discarding a body:** `ResponseContext.discardUnsent` drops what a handler wrote but has not been sent yet, and `unsentLength` tells how much that is. With `angel3_shelf`, this needs its version 10.1.2
* **Passing requests on:** A custom driver can override `leaveUnanswered` to pass on a request that no handler answers

### Fixes in 10.6.0

* **Multipart bodies:** A part whose `Content-Disposition` is not `form-data` is a `400`, as RFC 7578 requires ([#232](https://github.com/dart-backend/angel/issues/232))
* **Error pages:** The error page of a failed handler no longer has the `Content-Length` or `Content-Encoding` that the handler set for its own body
* **Security:** Requires `http2` 3.2.1, which ends an HTTP/2 connection that floods the server with resets, pings or settings (such as CVE-2023-44487, "Rapid Reset")

## 10.5.0

### Breaking changes in 10.5.0

* **Breaking:** A handler that `detach`es a response must call `req.close()` when it is done, or the request stays in memory and its `shutdownHooks` never run. If the handler fails, this is done for it. Use `angel3_websocket` 10.2.0, and `angel3_proxy` and `angel3_shelf` 10.1.1, or later
* **Breaking:** An app that is closing or closed cannot be started again: `startServer` and `Angel.runStartupHooks` throw a `StateError`. Make a new app instead
* **Breaking:** A driver serves one server: a second `startServer` throws a `StateError`. Make another driver for another server. A failed start may be tried again
* **Breaking:** A mounted app starts and closes with the app it is mounted on, including its hooks and services. Remove any code that does this itself, and close the running app, not the mounted one
* **Breaking:** An app with several drivers closes with the last of them, not the first. Close each driver yourself, but not in a shutdown hook of the app
* **Breaking:** `Angel.close`, and a driver's `close`, fail if a service fails to close
* **Breaking:** `Angel.children` also lists the apps mounted through `chain`, `group` or your own router
* **Breaking:** Routes added in a controller's `configureRoutes` run the controller's middleware, as those of its methods do. If `configureRoutes` adds that middleware itself, remove it, or it runs twice
* **Breaking:** The controller's middleware runs before any that `configureRoutes` adds. If it needs what that one sets, such as the user, put that one first in `Controller.middleware`
* **Breaking:** A wildcard route in `configureRoutes` runs the controller's middleware for every request under its path, and logs a warning. Add middleware meant for other routes to the app instead
* **Breaking:** A controller method that overrides a `@noExpose` one is not a route, unless it has its own `@Expose`. With a `StaticReflector`, regenerate its data with `angel3_container_generator` 10.1.1
* **Breaking:** A `FormatException` in a handler is a `500`, not a `400`. Throw `AngelHttpException.badRequest` for invalid input. Bodies, queries and ids that the framework reads are still a `400`
* **Breaking:** A handler with several `match` parameters, such as `@Header('x-key', match: 'secret')`, runs only if all of them match, not any one
* **Breaking:** `@Middleware` works on controllers, their methods and functions given to `ioc`, where it was ignored. It also applies to subclasses and overrides. With a `StaticReflector`, regenerate its data with `angel3_container_generator` 10.1.1
* **Breaking:** `@Middleware` on a handler applies however its route is added, such as through `chain`, `group` or a mounted router. If there are several, all of them run
* **Breaking:** `@Hooks` on a service or its methods runs once the service is given to `app.use`, without calling `addHooks`. With a `StaticReflector`, the service must be `@injectable`
* **Breaking:** If a `before` hook cancels an `index`, its `after` hooks get an empty list instead of `null`. A result that is not a list throws a `StateError`
* **Breaking:** `Http2ResponseContext.stream`, `rawResponse` and `detach()`, and `Http2RequestContext.stream` and `rawRequest`, return a wrapper. Compare streams by `id`, not by identity

### New in 10.5.0

* **Handler annotations:** An annotation that extends `HandlerAnnotation`, such as `@RequireRole('admin')` of `angel3_auth`, adds a middleware to a controller, service, method, route handler or `ioc` function. It also applies to subclasses and overrides
* **Reflection data:** Handler annotations need data regenerated with `angel3_container_generator` 10.1.1. With `MirrorsReflector`, those on mixins need `angel3_container_mirrors` 10.1.1
* **Mounted and mapped:** Annotations also apply in mounted apps and in the apps of a `HostnameRouter`, and to services made with `Service.map`
* **Running annotations yourself:** `Service.annotationHandlers` and `Controller.annotationHandlers` give the handlers of annotations, for code that does not go through routes
* **Security requirements:** `SecurityRequirement` has `roles`, `forbiddenStatus` and `description`, which tools such as `angel3_openapi` can list
* **App lifecycle:** `Angel.runStartupHooks`, `Angel.runShutdownHooks` and `Angel.stop` start and stop an app without a driver
* **Closing services:** `Angel.serviceCloseTimeout`, 10 seconds by default, limits how long closing an app waits for each service
* **Filtering results:** `HookedServiceEvent.mapResult`, called in a `before` hook, changes the result before the `after` hooks run
* **Detached responses:** `ResponseContext.isDetached` tells whether a response is detached. Custom drivers can override `Driver.endFailedDetachedResponse`
* **Dependencies:** Requires `angel3_route` 10.4.0 and `angel3_container` 10.2.0

### Fixes in 10.5.0

* **Security:** In production, an unexpected error is answered with `500 Internal Server Error`. Its text, which could hold secrets, is only logged
* **Security:** Hooks of a `HookedService` inside another, or inside `Service.map`, see the `request` and `response`. Without them, checks such as `restrictToOwner` let clients through
* **Security:** Fields that a middleware removes from `req.bodyAsMap`, as `validate` does, are no longer stored by a service
* **Security:** In production, a crafted `X-HTTP-Method-Override` can no longer give other requests the wrong route
* **Wrapped services:** A service in a `HookedService` or `Service.map` gets its `app`, so hooks can call `getService`
* **Controllers:** Overrides of `configureRoutes` and other `Controller` methods are no longer routes
* **Bodies:** A malformed part header of a multipart body is a `400`, as is a form sent to a service that expects JSON
* **Detached responses:** The framework leaves a detached response alone: it does not write to it, run `responseFinalizers` or later handlers on it, or use the handler's result
* **Detached responses:** If a handler fails after detaching, the client gets a `500` or a closed connection, instead of waiting. Later errors in its background work are logged
* **Detached responses:** Handlers run on an already detached response can continue by returning `true`
* **Closing:** `Angel.close` waits for all services, even if one fails. Closing an app twice at once runs its shutdown hooks once
* **Mounted apps:** An app mounted on several apps runs its startup hooks once, and closes with the last of them. Mount it before the other app starts
* **Mounted apps:** An app mounted through `chain`, `group` or your own router has its `parent`
* **Starting:** Closing a driver during `startServer` stops the start. A failed start closes its server and app, and `AngelHttp2` can be started again after it
* **Startup hooks:** A startup hook may add others
* **Late chains:** Adding a `chain` after routes are optimized for production logs a warning

## 10.4.0

### Changes in 10.4.0

* **SDK:** Requires Dart 3.14 or later

## 10.3.0

### New in 10.3.0

* **Middleware:** `around((req, res, next) async { ... await next(); ... })` makes a handler that runs around those after it, for timing or transactions (issue 174)

### Fixes in 10.3.0

* **Routing:** A request that no handler answers is a `404`, not an empty `200`. Custom drivers opt in with `Driver.notFoundIfUnanswered`
* **Performance:** JSON responses are sent about 24% to 38% faster with the default serializer
* **HTTPS:** `AngelHttp.secure` accepts Windows paths, such as `C:\certs\server.pem`

## 10.2.1

### Fixes in 10.2.1

* **Performance:** Requests take less CPU time: headers are checked once, `contentType` and paths are parsed less, and a full route cache no longer slows them down

## 10.2.0

### New in 10.2.0

* **Security:** `SecurityRequirement` tags a handler with what it requires, such as `SecurityScheme.bearer`, for tools such as `angel3_openapi`
* **Services:** A `DocumentedService`, such as `MapService`, describes its query parameters and errors for tools such as `angel3_openapi`
* **Services:** `Service.dataType` is the type of a service's data
* **Mutual TLS:** `requestClientCertificate` asks clients for a certificate, and `requireClientCertificate` refuses those without one. Read it with `RequestContext.clientCertificate`. `AngelHttp.secure` takes the trusted CAs as `clientAuthoritiesPath`

## 10.1.0

### New in 10.1.0

* **Request bodies:** `RequestContext.bodyFieldsAll` gives every value of each form field, where `bodyAsMap` keeps only the last

## 10.0.1

### Fixes in 10.0.1

* **Docs:** Updated the README

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** `MirrorsReflector` moved to the new `angel3_container_mirrors` package
* **Breaking:** `chain` stops at the first handler that does not return `true`, like a route's handlers
* **Breaking:** Buffered responses use `Content-Length` instead of chunked encoding, unless `res.chunked` is `true`
* **Breaking:** `Service.parseId<bool>` rejects ids other than `true` and `false` with a `400`
* **Breaking:** HTTP/2 sessions and their cookie are created only when `req.session` is first read
* **Breaking:** `AngelHttp.addResponseHeader` and `removeResponseHeader` throw an `ArgumentError` for an invalid header
* **Breaking:** `AngelHttp.removeResponseHeader` removes each value of a list, and ignores case if no value matches exactly

### New in 10.0.0

* **No `dart:mirrors`:** `@Expose`, `@Middleware` and `@Hooks` work with a `StaticReflector` from `angel3_container_generator`
* **Graceful shutdown:** `Driver.close` lets requests in progress finish within `closeTimeout`, then runs the shutdown hooks. `Driver.drain` does so without the hooks
* **Default headers:** `AngelHttp2` also has `addResponseHeader` and `removeResponseHeader`. Removing `null` removes a header whatever its value
* **Failed responses:** A handler that fails after the headers are sent aborts the response. See `ResponseContext.headersSent` and `abort`
* **Injection:** `injectionFor`, `injectionFromParameters` and `InjectableParameter` build injections without a reflector
* **API:** Added `HttpHeadersValues`, `Controller.routesMethod`, `Driver.handleRawRequestSafely`, `Driver.supportsChunkedEncoding`, `Http2RequestContext.hasSession` and `UploadedFile(contentType:)`

### Fixes in 10.0.0

* **Injection:** Named parameters keep their defaults, and `@Header`, `@Query`, `@CookieValue` and `@Session` work for any type
* **Controllers:** Controllers may have getters, setters, static and private members
* **Routing:** `app.group` middleware runs, and typed parameters such as `int:id` do not match text
* **Hostnames:** `|` alternatives and trailing dots work
* **Malformed requests:** Bad headers and bodies are a `400`, instead of a `500`, a crash or a hang
* **Bodies:** Concurrent `parseBody` calls share one parse. After a failed parse, `bodyAsMap` and the others are empty
* **Content negotiation:** `accepts` and `Accept-Encoding` honour `q=0` and wildcards
* **Responses:** `res.done` completes on close, and connection errors are logged
* **Compression:** `Vary: Accept-Encoding` is sent, and `204`, `206` and `304` responses are not compressed
* **Helpers:** Fixed `res.jsonp`, `res.redirectTo`, `writeCharCode` and the charset of error pages
* **Services:** `app.use` services parse their ids, and an invalid one is a `400`
* **`HookedService`:** After-modify listeners fire, and canceled calls return their result
* **`MapService`:** Returns copies of records, keeps ids and creation dates on update, and handles concurrent writes
* **HTTP/2:** Every response has its status and headers, request bodies use flow control, and a late failure resets the stream
* **Server:** Shutdown hooks run once, before services close

## 9.2.0

### Behaviour changes in 9.2.0

* `responseFinalizers` also run on unbuffered responses, before the headers are sent; finalizers that read `res.buffer` should check `res.isBuffered`
* `HEAD` requests are answered by the matching `GET` route, without a body, instead of a 404 or a fallback route
* Controller methods named `put…` and `head…` map to `PUT` and `HEAD`, and the verb must be a whole word (`posts()` is `GET /posts`)

### New in 9.2.0

* Services, hooked services and `@Middleware` work without reflection, so apps can be built with `dart compile exe`
* `Controller(expose: ...)` and `ioc(..., injection: ...)`, to mount controllers and inject without reflection
* Limits: request bodies up to 10 MB (larger ones are a 413), HTTP/2 sessions expire after 20 minutes idle, and the route cache holds 1024 entries
* `ResponseContext.attachmentDisposition()` and `Driver.closeServer()`

### Fixes in 9.2.0

* **Security:** The error page and `res.redirect()` escape their content, and `res.redirect()` refuses `javascript:`, `vbscript:` and `data:` URLs (XSS). The HTTP/2 session cookie is `Secure` and `HttpOnly`, and `res.download()` no longer reveals the file's path
* **Stability:** Malformed HTTP/2 headers, request-context errors and failed response closes are logged instead of crashing the server
* **HTTP/2:** Header values are kept as sent, `req.hostname` comes from `:authority`, sessions are reused across requests, and pushes are not compressed
* **Compression:** Streamed files and multi-write responses compress correctly, and `q=0` encodings are skipped
* **Responses:** Finalizers run once, invalid headers fail with a 500, `res.addStream()` writes into a buffered response, and `res.download()`/`res.streamFile()` return 404 for missing files
* **Requests:** `req.accepts()` parses `Accept` properly, an empty JSON array body works, and a missing `@CookieValue` uses its default or is a 400
* **Routing:** No match is a 404 instead of a 500, and `HostnameRouter` passes route parameters and builds each app once
* **Services:** `DELETE /` means "remove all" (subject to `allowRemoveAll`), `afterAllStream()` emits after-events, and `MapService` issues are fixed
* **Server:** `startServer` rethrows the original error and closes the server if a startup hook fails. `handleRequest` completes after an error response
* **Logging:** Records are printed once, a custom logger keeps the app's listeners, and the "no reflector" message is `info`

## 9.1.1

* Updated README with new links to templates

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.6.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.5.0

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated `mime` to 2.0.0
* Fixed res.json() will cause 'Bad state: Cannot modify a closed response.' error.

## 8.4.0

* Require Dart >= 3.3
* Updated `lints` to 4.0.0

## 8.3.2

* Updated README

## 8.3.1

* Updated repository link

## 8.3.0

* Updated `lints` to 3.0.0
* Fixed linter warnings

## 8.2.0

* Add `addResponseHeader` to `AngelHttp` to add headers to HTTP default response
* Add `removeResponseHeader` to `AngelHttp` to remove headers from HTTP default response

## 8.1.1

* Updated broken image on README

## 8.1.0

* Updated `uuid` to 4.0.0

## 8.0.0

* Require Dart >= 3.0
* Updated `http` to 1.0.0

## 7.0.4

* Updated `Expose` fields to non-nullable
* Updated `Controller` to use non-nullable field

## 7.0.3

* Fixed issue #83. Allow Http request to return null headers instead of throwing an exception.

## 7.0.2

* Added performance benchmark to README

## 7.0.1

* Fixed `BytesBuilder` warnings

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16
* Updated `container` to non nullable
* Updated `angel` to non nullable
* Updated `logger` to non nullable
* Refactored error handler

## 5.0.0

* Skipped release

## 4.2.4

* Fixed issue 48. Log not working in development

## 4.2.3

* Fixed `res.json()` throwing bad state exception

## 4.2.2

* Added `Date` to response header
* Updated `Server: Angel3` response header

## 4.2.1

* Updated `package:angel3_container`

## 4.2.0

* Updated to `package:belatuk_combinator`
* Updated to `package:belatuk_merge_map`
* Updated linter to `package:lints`

## 4.1.3

* Updated README

## 4.1.2

* Updated README
* Fixed NNBD issues
  
## 4.1.1

* Updated link to `Angel3` home page
* Fixed pedantic warnings

## 4.1.0

* Replaced `http_server` with `belatuk_http_server`

## 4.0.4

* Fixed response returning incorrect status code

## 4.0.3

* Fixed "Primitive after parsed param injection" test case
* Fixed "Cannot remove all unless explicitly set" test case
* Fixed "null" test case

## 4.0.2

* Updated README

## 4.0.1

* Updated README

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.1.1

* `AngelHttp.uri` now returns an empty `Uri` if the server is not listening.

## 2.1.0

* This release was originally planned to be `2.0.5`, but it adds several features, and has
therefore been bumped to `2.1.0`.
* Fix a new (did not appear before 2.6/2.7) type error causing compilation to fail.
<https://github.com/angel-dart/framework/issues/249>

## 2.0.5-beta

* Make `@Expose()` in `Controller` optional. <https://github.com/angel-dart/angel/issues/107>
* Add `allowHttp1` to `AngelHttp2` constructors. <https://github.com/angel-dart/angel/issues/108>
* Add `deserializeBody` and `decodeBody` to `RequestContext`. <https://github.com/angel-dart/angel/issues/109>
* Add `HostnameRouter`, which allows for routing based on hostname. <https://github.com/angel-dart/angel/issues/110>
* Default to using `ThrowingReflector`, instead of `EmptyReflector`. This will give a more descriptive
error when trying to use controllers, etc. without reflection enabled.
* `mountController` returns the mounted controller.

## 2.0.4+1

* Run `Controller.configureRoutes` before mounting `@Expose` routes.
* Make `Controller.configureServer` always return a `Future`.

## 2.0.4

* Prepare for Dart SDK change to `Stream<List<int>>` that are now
  `Stream<Uint8List>`.
* Accept any content type if accept header is missing. See
[this PR](https://github.com/angel-dart/framework/pull/239).

## 2.0.3

* Patch up a bug caused by an upstream change to Dart's stream semantics.
See more: <https://github.com/angel-dart/angel/issues/106#issuecomment-499564485>

## 2.0.2+1

* Fix a bug in the implementation of `Controller.applyRoutes`.

## 2.0.2

* Make `ResponseContext` *explicitly* implement `StreamConsumer` (though technically it already did???)
* Split `Controller.configureServer` to create `Controller.applyRoutes`.

## 2.0.1

* Tracked down a bug in `Driver.runPipeline` that allowed fallback
handlers to run, even after the response was closed.
* Add `RequestContext.shutdownHooks`.
* Call `RequestContext.close` in `Driver.sendResponse`.
* AngelConfigurer is now `FutureOr<void>`, instead of just `FutureOr`.
* Use a `Container.has<Stopwatch>` check in `Driver.sendResponse`.
* Remove unnecessary `new` and `const`.

## 2.0.0

* Angel 2! :angel: :rocket:

## 2.0.0-rc.10

* Fix an error that prevented `AngelHttp2.custom` from working properly.
* Add `startSharedHttp2`.

## 2.0.0-rc.9

* Fix some bugs in the `HookedService` implementation that skipped
the outputs of `before` events.

## 2.0.0-rc.8

* Fix `MapService` flaw where clients could remove all records, even if `allowRemoveAll` were `false`.

## 2.0.0-rc.7

* `AnonymousService` can override `readData`.
* `Service.map` now overrides `readData`.
* `HookedService.readData` forwards to `inner`.

## 2.0.0-rc.6

* Make `redirect` and `download` methods asynchronous.

## 2.0.0-rc.5

* Make `serializer` `FutureOr<String> Function(Object)`.
* Make `ResponseContext.serialize` return `Future<bool>`.

## 2.0.0-rc.4

* Support resolution of asynchronous injections in controllers and `ioc`.
* Inject `RequestContext` and `ResponseContext` into requests.

## 2.0.0-rc.3

* `MapService.modify` was not actually modifying items.

## 2.0.0-rc.2

* Fixes Pub analyzer lints (see `angel_route@3.0.6`)

## 2.0.0-rc.1

* Fix logic error that allowed content to be written to streaming responses after `close` was closed.

## 2.0.0-rc.0

* Log a warning when no `reflector` is provided.
* Add `AngelEnvironment` class.
  * Add `Angel.environment`.
  * Deprecated `app.isProduction` in favor of `app.environment.isProduction`.
* Allow setting of `bodyAsObject`, `bodyAsMap`, or `bodyAsList` **exactly once**.
* Resolve named singletons in `resolveInjection`.
* Fix a bug where `Service.parseId<double>` would attempt to parse an `int`.
* Replace as Data cast in Service.dart with a method that throws a 400 on error.

## 2.0.0-alpha.24

* Add `AngelEnv` class to `core`.
* Deprecate `Angel.isProduction`, in favor of `AngelEnv`.

## 2.0.0-alpha.23

* `ResponseContext.render` sets `charset` to `utf8` in `contentType`.

## 2.0.0-alpha.22

* Update pipeline handling mechanism, and inject a `MiddlewarePipelineIterator`.
  * This allows routes to know where in the resolution process they exist, at runtime.

## 2.0.0-alpha.21

* Update for `angel_route@3.0.4` compatibility.
* Add `readAsBytes` and `readAsString` to `UploadedFile`.
* URI-decode path components in HTTP2.

## 2.0.0-alpha.20

* Inject the `MiddlewarePipeline` into requests.

## 2.0.0-alpha.19

* `parseBody` checks for null content type, and throws a `400` if none was given.
* Add `ResponseContext.contentLength`.
* Update `streamFile` to set content length, and also to work on `HEAD` requests.

## 2.0.0-alpha.18

* Upgrade `http2` dependency.
* Upgrade `uuid` dependency.
* Fixed a bug that prevented body parsing from ever completing with `http2`.
* Add `Providers.hashCode`.

## 2.0.0-alpha.17

* Revert the migration to `lumberjack` for now. In the future, when it's more
stable, there'll be a conversion, perhaps.

## 2.0.0-alpha.16

* Use `package:lumberjack` for logging.

## 2.0.0-alpha.15

* Remove dependency on `body_parser`.
* `RequestContext` now exposes a `Stream<List<int>> get body` getter.
  * Calling `RequestContext.parseBody()` parses its contents.
  * Added `bodyAsMap`, `bodyAsList`, `bodyAsObject`, and `uploadedFiles` to `RequestContext`.
  * Removed `Angel.keepRawRequestBuffers` and anything that had to do with buffering request bodies.

## 2.0.0-alpha.14

* Patch `HttpResponseContext._openStream` to send content-length.

## 2.0.0-alpha.13

* Fixed a logic error in `HttpResponseContext` that prevented status codes from being sent.

## 2.0.0-alpha.12

* Remove `ResponseContext.sendFile`.
* Add `Angel.mimeTypeResolver`.
* Fix a bug where an unknown MIME type on `streamFile` would return a 500.

## 2.0.0-alpha.11

* Add `readMany` to `Service`.
* Allow `ResponseContext.redirect` to take a `Uri`.
* Add `Angel.mountController`.
* Add `Angel.findServiceOf`.
* Roll in HTTP/2. See `pkg:angel_framework/http2.dart`.

## 2.0.0-alpha.10

* All calls to `Service.parseId` are now affixed with the `<Id>` argument.
* Added `uri` getter to `AngelHttp`.
* The default for `parseQuery` now wraps query parameters in `Map<String, dynamic>.from`.
  This resolves a bug in `package:angel_validate`.

## 2.0.0-alpha.9

* Add `Service.map`.

## 2.0.0-alpha.8

* No longer export HTTP-specific code from `angel_framework.dart`.
  An import of `import 'package:angel_framework/http.dart';` will be necessary in most cases now.

## 2.0.0-alpha.7

* Force a tigher contract on services. They now must return `Data` on all
  methods except for `index`, which returns a `List<Data>`.

## 2.0.0-alpha.6

* Allow passing a custom `Container` to `handleContained` and co.

## 2.0.0-alpha.5

* `MapService` methods now explicitly return `Map<String, dynamic>`.

## 2.0.0-alpha.4

* Renamed `waterfall` to `chain`.
* Renamed `Routable.service` to `Routable.findService`.
  * Also `Routable.findHookedService`.

## 2.0.0-alpha.3

* Added `<Id, Data>` type parameters to `Service`.
* `HookedService` now follows suit, and takes a third parameter, pointing to the inner service.
* `Routable.use` now uses the generic parameters added to `Service`.
* Added generic usage to `HookedServiceListener`, etc.
* All service methods take `Map<String, dynamic>` as `params` now.

## 2.0.0-alpha.2

* Added `ResponseContext.detach`.

## 2.0.0-alpha.1

* Removed `Angel.injectEncoders`.
* Added `Providers.toJson`.
* Moved `Providers.graphql` to `Providers.graphQL`.
* `Angel.optimizeForProduction` no longer calls `preInject`,
  as it does not need to.
* Rename `ResponseContext.enableBuffer` to `ResponseContext.useBuffer`.

## 2.0.0-alpha

* Removed `random_string` dependency.
* Moved reflection to `package:angel_container`.
* Upgraded `package:file` to `5.0.0`.
* `ResponseContext.sendFile` now uses `package:file`.
* Abandon `ContentType` in favor of `MediaType`.
* Changed view engine to use `Map<String, dynamic>`.
* Remove dependency on `package:json_god` by default.
* Remove dependency on `package:dart2_constant`.
* Moved `lib/hooks.dart` into `package:angel_hooks`.
* Moved `TypedService` into `package:angel_typed_service`.
* Completely removed the `AngelBase` class.
* Removed all `@deprecated` symbols.
* `Service.toId` was renamed to `Service.parseId`; it also now uses its
  single type argument to determine how to parse a value. \* In addition, this method was also made `static`.
* `RequestContext` and `ResponseContext` are now generic, and take a
  single type argument pointing to the underlying request/response type,
  respectively.
* `RequestContext.io` and `ResponseContext.io` are now permanently
  gone.
* `HttpRequestContextImpl` and `HttpResponseContextImpl` were renamed to
  `HttpRequestContext` and `HttpResponseContext`.
* Lazy-parsing request bodies is now the default; `Angel.lazyParseBodies` was replaced
  with `Angel.eagerParseRequestBodies`.
* `Angel.storeOriginalBuffer` -> `Angel.storeRawRequestBuffers`.
* The methods `lazyBody`, `lazyFiles`, and `lazyOriginalBuffer` on `ResponseContext` were all
  replaced with `parseBody`, `parseUploadedFiles`, and `parseRawRequestBuffer`, respectively.
* Removed the synchronous equivalents of the above methods (`body`, `files`, and `originalBuffer`),
  as well as `query`.
* Removed `Angel.injections` and `RequestContext.injections`.
* Removed `Angel.inject` and `RequestContext.inject`.
* Removed a dependency on `package:pool`, which also meant removing `AngelHttp.throttle`.
* Remove the `RequestMiddleware` typedef; from now on, one should use `ResponseContext.end`
  exclusively to close responses.
* `waterfall` will now only accept `RequestHandler`.
* `Routable`, and all of its subclasses, now extend `Router<RequestHandler>`, and therefore only
  take routes in the form of `FutureOr myFunc(RequestContext, ResponseContext res)`.
* `@Middleware` now takes an `Iterable` of `RequestHandler`s.
* `@Expose.path` now *must* be a `String`, not just any `Pattern`.
* `@Expose.middleware` now takes `Iterable<RequestHandler>`, instead of just `List`.
* `createDynamicHandler` was renamed to `ioc`, and is now used to run IoC-aware handlers in a
  type-safe manner.
* `RequestContext.params` is now a `Map<String, dynamic>`, rather than just a `Map`.
* Removed `RequestContext.grab`.
* Removed `RequestContext.properties`.
* Removed the defunct `debug` property where it still existed.
* `Routable.use` now only accepts a `Service`.
* Removed `Angel.createZoneForRequest`.
* Removed `Angel.defaultZoneCreator`.
* Added all flags to the `Angel` constructor, ex. `Angel.eagerParseBodies`.
* Fix a bug where synchronous errors in `handleRequest` would not be caught.
* `AngelHttp.useZone` now defaults to `false`.
* `ResponseContext` now starts in streaming mode by default; the response buffer is opt-in,
  as in many cases it is unnecessary and slows down response time.
* `ResponseContext.streaming` was replaced by `ResponseContext.isBuffered`.
* Made `LockableBytesBuilder` public.
* Removed the now-obsolete `ResponseContext.willCloseItself`.
* Removed `ResponseContext.dispose`.
* Removed the now-obsolete `ResponseContext.end`.
* Removed the now-obsolete `ResponseContext.releaseCorrespondingRequest`.
* `preInject` now takes a `Reflector` as its second argument.
* `Angel.reflector` defaults to `const EmptyReflector()`, disabling
  reflection out-of-the-box.
