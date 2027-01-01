# Change Log

## 10.1.2

### Fixes in 10.1.2

* **Security:** `req.ip` of an `AngelShelf` is the client's address, not `127.0.0.1`, which let `enforceIp` of `angel3_auth` accept stolen JWTs. Users must sign in again. If the shelf adapter does not give the address, it is `0.0.0.0`, with a warning
* **Security:** Without an address from the shelf adapter, a check that trusts local clients, such as of `req.ip == '127.0.0.1'`, lets no one in. It let everyone in
* **Security:** With `angel3_auth` 10.4.0, a login that is refused after its `callback` wrote the JWT no longer sends that JWT
* **Security:** With `AngelShelf`, a path that starts with `//` is a `404`, or is passed on by `AngelShelf.middleware`. `//admin/x` was routed to `/admin/x`, past a proxy that blocks paths under `/admin`
* **Security:** With `AngelShelf`, `req.hostname` is of the full URL that a client may send as its target, also if the request has another `Host`. With both, a client could reach another app of a `HostnameRouter` than the one a proxy had checked
* **Cookies:** `AngelShelf` sends the cookies of a response, so logins and logouts work. `embedShelf` sends each cookie in its own header, and keeps those Angel set
* **Cookies:** With `embedShelf`, a handler gets all the cookies of a request, also over HTTP/2
* **Streams:** `await res.addStream(...)` and `res.streamFile` work with `AngelShelf`. The status, headers and cookies cannot change after that. If the handler or stream fails, the connection fails
* **Live streams:** `embedShelf` follows `shelf.io.buffer_output`, for server-sent events. With `AngelShelf`, set it in `res.properties['shelf_context']`
* **Response finalizers:** `AngelShelf` runs the app's `responseFinalizers`. They do not see the body: `res.buffer` is `null`
* **App settings:** `AngelShelf` uses the `serializer` and `encoders` of the app. They were ignored
* **Compression:** Responses that `res.encoders` compress can be read by clients of an `AngelShelf`
* **`embedShelf`:** Requests with a query string, over HTTP/2 or for an absolute URL work, as do `Stream<Uint8List>` and chunked responses. A malformed query is a `400`
* **URLs:** `handlerPath` works, and `requestedUri` has the right scheme (it follows `X-Forwarded-Proto` over HTTP/1) and the path that an `AngelShelf` is mounted under
* **Parsed bodies:** A shelf handler can read a JSON or form body that an Angel handler has parsed. A parsed upload, or a body the handler read itself, still fails
* **Hijacking:** A handler embedded in an `AngelShelf` can hijack the request, if the shelf adapter supports it. If the hijack fails, the connection is closed
* **Routes:** Routes added after `AngelShelf(app)` are answered, and `AngelShelf.middleware` passes on requests also after the app is optimized for production
* **Shutdown:** `AngelShelf.close` waits for requests in progress, up to `closeTimeout`. Close the shelf server first
* **Sessions:** `req.session` works with `AngelShelf`. Sessions are kept in memory, until unused for `sessionTimeout` (20 minutes by default). If a browser also sends an old session cookie, the one of a session that exists counts
* **Requests:** With `AngelShelf`, `req.uri` starts with a slash, and `req.hostname` works without a `Host` header
* **HTTP/1.0:** HTTP/1.0 clients, such as some reverse proxies, get the responses of an `AngelShelf` that are not streamed
* **Method overrides:** With `AngelShelf`, a `POST` with `X-HTTP-Method-Override: HEAD` to a route that sends a file is answered, without a body or its length. The connection was dropped
* **Redirects:** `redirectTo` and `redirectToAction` lead to the route from any page, also if the `AngelShelf` is mounted under a path
* **Dependencies:** Requires `angel3_framework` 10.7.0

## 10.1.1

### Fixes in 10.1.1

* **Invalid hosts:** A malformed `Host` header is a `400` with `embedShelf`
* **Detached responses:** The request of a detached response stays open until the handler closes it. If the handler fails, the client gets a `500`
* **Hijacking:** A hijacked request is closed with its connection, so its `shutdownHooks` run

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### Fixes in 10.0.0

* **Security:** Malformed or conflicting `Content-Length` or `Transfer-Encoding` headers are a `400`, against request smuggling (RFC 9112)
* **Hijacking:** An embedded shelf handler can hijack the request, as with `shelf_io`
* **`app`:** `ShelfRequestContext` and `ShelfResponseContext` have the `app`, so `ioc` works and `app.maxBodySize` applies
* **Deprecated:** `throwOnNullResponse` of `embedShelf` has no effect

## 9.1.0-beta-4

* Require Dart >= 3.13

## 9.0.0-beta-4

* Require Dart >= 3.12

## 8.0.0-beta-3

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.0.0-beta.2

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated dependencies to the latest release

## 8.0.0-beta.1

* Require Dart >= 3.3
* Updated `lints` to 4.0.0
* Fixed linter warnings
* Updated repository link

## 7.0.0-beta.2

* Fixed `BytesBuilder` warnings

## 7.0.0-beta.1

* Require Dart >= 2.17

## 6.0.0-beta.2

* Fixed AngelHttpException error

## 6.0.0-beta.1

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.0.0

* Skipped release

## 3.0.0-dev.3

* Fixed null safety warnings

## 3.0.0-dev.2

* Updated to use `package:belatuk_pretty_logging`

## 3.0.0-dev.1

* Migrated to support Dart >= 2.12 NNBD
* Updated linter to `package:lints`

## 2.1.0

* `pedantic` lints.
* Add the `AngelShelf` driver class, which allows you to embed Angel within shelf.

## 2.0.0

* Removed `supportShelf`.

## 1.2.0

* Upgraded for `>=1.1.0` compatibility.
