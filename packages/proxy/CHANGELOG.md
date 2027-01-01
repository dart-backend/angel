# Change Log

## 10.2.0

### Breaking changes in 10.2.0

* **Breaking:** A redirect of the other server is sent to the client, and no longer followed. Its `Location` is changed to the path that the proxy serves it at, if it is under `baseUrl`
* **Breaking:** An empty response of the other server is sent to the client as it is, where the next handlers ran with `recoverFromDead`
* **Breaking:** `X-Forwarded-Host`, `X-Forwarded-Port` and `X-Forwarded-Proto` of a client are replaced, and `Forwarded`, `X-Real-IP` and other `X-Forwarded-*` headers but `X-Forwarded-For` left out, as anyone can send them. Behind another proxy that sets them, as to end TLS, pass `trustForwardedHeaders: true`
* **Breaking:** A request body over `maxBodySize`, 10 MB by default, is a `413`. Raise `req.maxBodySize` before the proxy runs to forward larger ones, such as uploads
* **Breaking:** A server that refuses a WebSocket, as with a `401`, is answered with its status, where the next handlers ran or it was a `502`. They still run for a `404`, with `recoverFrom404`
* **Breaking:** Requires `angel3_framework` 10.7.0 and `http` 1.5.0, or later

### New in 10.2.0

* `Proxy.trustForwardedHeaders` sends the `X-Forwarded-*`, `Forwarded` and `X-Real-IP` headers of a request on. The default is `false`
* A request body is sent as it is read, not once it is complete. A body that a handler has already parsed is forwarded too, if it is JSON or a URL-encoded form
* `Proxy.webSocketClient` connects the WebSockets, as to trust a private certificate. `httpClient` is only used for HTTP requests

### Fixes in 10.2.0

* **Security:** The message of a `502` or `504` no longer tells clients the address of the other server. It is logged as a warning instead
* **URLs:** A `publicPath` with a space or another character that must be encoded works
* **URLs:** The user and password of `baseUrl` are decoded, so that a password may have a character such as `@`, written `%40`
* **URLs:** The query and a trailing slash are kept, and the query also for WebSockets
* **URLs:** A path such as `/http://example.com/x` or `/../x` stays under the path of `baseUrl`. One that may leave it by an encoded slash, as `/..%2Fx`, is a `400`
* **Request headers:** The proxy adds the client's address to `X-Forwarded-For`, and sends the port and scheme that the client used, not `0` and the scheme of `baseUrl`. The scheme is left out if it is not known for sure, as with `angel3_shelf`
* **HTTP/2:** A request with an invalid header name is a `400`, where the next handlers ran or it was a `500`
* **Request headers:** `Host` has the port of the other server, and `Cookie` is sent as it came: values with a space were cut off
* **Headers:** Those of one connection, such as `Connection` and `Proxy-Authorization`, are not sent on, in either direction
* **Request bodies:** The next handlers can parse the body if the other server cannot be reached or answers with a `404`, and another proxy among them sends it as it came. If only part of it was read, the client gets a `502` or `504`
* **Request bodies:** A request with a `Transfer-Encoding` other than `chunked` is a `501`, as the proxy cannot decode it, and the other server would not be told of it
* **Request bodies:** `timeout` is for the other server, and no longer ends an upload that takes longer
* **Responses:** A `Content-Type` that is malformed, as `text/html;`, no longer runs the next handlers, or is a `504`: what is valid of it is sent. Without one, none is sent, where it was `application/octet-stream`
* **Headers:** One that is not ASCII no longer fails the request or the response. The name of a download is sent encoded, as `filename*`; other headers and cookies are left out, with a warning, as `dart:io` cannot send them
* **Responses:** Range requests work for a file that the other server stores compressed
* **Responses:** The other server need not send the rest of a response once the client has left. Over HTTP/1, this is noticed when it next sends something
* **Responses:** Each cookie has a `Set-Cookie` header of its own, where several were joined in one
* **Responses:** `Content-Encoding` is kept for any encoding but gzip, which is decoded. Brotli responses were unreadable
* **Responses:** A `204` or `304` is sent without a body or a `Content-Length`. The body was an empty chunk if the server gave no length, which broke the next request on the connection
* **Responses:** A response without a length, such as server-sent events, is sent as it comes, not once it is complete
* **Responses:** One that is not used, such as an ignored `404`, no longer holds its connection. A request that times out is cancelled
* **`recoverFromDead`:** With `false`, a server that cannot be reached is a `502`, not a `500`
* **`pushState`:** Serves the right file if `publicPath` is set
* **WebSockets:** The headers of the client, such as `Cookie`, `Authorization` and `Origin`, and its subprotocols are sent on, and the client gets the subprotocol that the other server chooses
* **WebSockets:** A `wss` `baseUrl` connects with TLS, which it did not, and works for HTTP requests too, as does a `ws` one
* **WebSockets:** Close codes and reasons are passed on, both ways
* **WebSockets:** A connection to the other server that is made after `timeout` is closed

## 10.1.1

### Fixes in 10.1.1

* **WebSockets:** The request of a proxied WebSocket is closed with its sockets, so its `shutdownHooks` run
* **WebSockets:** If the remote cannot be reached, the client gets a `502` or `504`, or the next handlers run with `recoverFromDead`

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### Fixes in 10.0.0

* **`Content-Length`:** Left out if the upstream length is unknown, where the response was empty

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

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
* Fixed linter warnings

## 8.0.0

* Require Dart >= 3.0

## 7.0.1

* Fixed `BytesBuilder` warnings

## 7.0.0

* Require Dart >= 2.17

## 6.0.1

* Fixed exception errors

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.1.0

* Updated linter to `package:lints`

## 4.0.1

* Updated README

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.2.0

* Use `http.Client` instead of `http.BaseClient`, and make it an
optional parameter.
* Allow `baseUrl` to accept `Uri` or `String`.
* Add `Proxy.pushState`.

## 2.1.2

* Apply lints.

## 2.1.1

* Update for framework@2.0.0-alpha.15

## 2.1.0

* Use `Uri` instead of archaic `host`, `port`, and `mapTo`. Also cleaner + safer + easier.

* Enable WebSocket proxying.

## 2.0.0

* Updates for Angel 2. Big thanks to @denkuy!
* Use `package:path` for better path resolution.

## 1.1.1

* Removed reference to `io`; now works with HTTP/2. Thanks to @daniel-v!
