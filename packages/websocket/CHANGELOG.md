# Change Log

## 10.2.1

### Fixes in 10.2.1

* **Security:** Without `allowedOrigins`, the `token` cookie no longer signs a socket in, or gives its user roles, also on an app with a `User` in its container. Another site could open a socket as your user
* **Security:** With `sendErrors: true`, clients no longer get stack traces
* **Users found by a middleware:** A `User` or `Future<User>` that a middleware registers for the upgrade request, as by an API key, is the socket's user. `authenticate` as another user is a `409`
* **Signing in:** A socket that was signed out with `AngelAuth.logout` can sign in again, as any user. `authenticate` works with an untyped `AngelAuth`
* **Expiry:** A socket closes when the JWT it uses now expires, also after a handler signs it in or out
* **Reconnecting:** A client reconnects with the JWT of its last sign-in. Once that is refused, it uses `authToken` only if it is of the same user
* **Deleted users:** `authenticate` is a `401` if the `deserializer` throws a `404`
* **Bad requests:** A message that is not JSON is a `400`. So are several `Authorization` headers; several `Origin` headers are a `403` with `allowedOrigins`
* **Client services:** An event that the `deserializer` cannot read is an error of the stream, such as `onCreated`. Listen with `onError`
* **Relative URLs:** In a browser, `WebSockets('/ws')` connects to the host of the page
* **Blocked popups:** `authenticateViaPopup` gives a `401` if the browser blocks the popup
* **Closing a client:** `close` also closes its HTTP client
* **Dependencies:** Requires `angel3_auth` 10.4.0

## 10.2.0

### Breaking changes in 10.2.0

* **Breaking:** Annotations such as `@RequireRole('admin')` and `@Middleware([...])` guard WebSocket actions, where they were ignored. A guard must return `true` for the action to run
* **Breaking:** Annotations see the socket's upgrade request, not the action. Move middleware that reads the body or query, such as `validate(schema)`, to a service hook. See the README
* **Breaking:** The server closes a socket when its JWT expires, with `jwtExpiredCloseCode` (`4001`), and the client reconnects. To keep it open, sign in again before that
* **Breaking:** Events with a filter are not passed to other nodes through `synchronizationChannel`, which ignored the filter. For other nodes, send an event that every socket may receive
* **Breaking:** An expired JWT, or one of another IP address, is a `401` instead of a `403`
* **Breaking:** The browser client sends its token in an `authenticate` action, not in the URL, where it could be logged. Pass `tokenInUrl: true` if the server checks the JWT during the upgrade
* **Breaking:** A server that does not sign sockets in, such as with `allowAuth: false`, answers that action with a `403`, which fires `onError`. To stop it, override `jwtOnConnect` to return `null`

### New in 10.2.0

* **Signing in on connect:** `jwtOnConnect` sets the JWT that a client signs in with when it connects
* **Guards:** What a guard registers in the container applies to its action only. Guards can read the `WebSocketAction`
* **Client address:** `WebSocketContext.ip`, which `AngelAuth.enforceIp` checks
* **Closing sockets:** `closeClients` closes all sockets, within `closeTimeout` (5 seconds by default). `WebSocketContext.close` takes a code and a reason
* **Reconnect timeout:** `reconnectTimeout` (5 seconds by default) is the least time a reconnect attempt waits
* **Dependencies:** Requires `angel3_auth` 10.3.0, `angel3_container` 10.2.0 and `angel3_framework` 10.5.0

### Fixes in 10.2.0

* **Signing in:** A socket is signed in with the JWT of its upgrade request. The `token` cookie counts only with `allowedOrigins`, as other sites can send it too
* **Signing in:** Actions sent right after `authenticate` wait for it. A socket can renew its JWT as the same user; another user is a `409`
* **Signing in:** Without `AngelAuth`, signing in is a `403`. A user that cannot be encoded is sent as an empty map, and logged
* **Reconnecting:** A client signs in again before it sends queued actions. After `logout`, it reconnects signed out
* **Connecting:** Calls of `connect` at the same time share one connection, so events no longer arrive twice
* **Connection errors:** They fire `onWebSocketChannelException`, and the client reconnects
* **Results:** A socket always gets the result of its own `create`, `modify`, `update` or `remove`, also if the event is not broadcast to it
* **Controllers:** Errors in `onData` and `onDisconnect` are handled, instead of stopping the server
* **IP addresses:** With `enforceIp`, the JWT is checked against the client's address, not `127.0.0.1`
* **Roles:** Role checks work if the user is a `Map` or a subclass of `User`
* **Requests:** A socket's request is closed with the socket, so its `shutdownHooks` run. A malformed query is a `400`
* **Shutdown:** An app closes its sockets when it shuts down
* **Event filters:** The filters of the service, of the service it wraps and of the call all apply
* **Event errors:** A filter that throws, or an event that cannot be encoded, is logged, and no longer fails the service call

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.1

### Fixes in 10.0.1

* **Events:** An action whose `data` is not a JSON object logs a warning, instead of being dropped silently

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** No longer uses `dart:mirrors`. `@ExposeWs` needs a reflector, such as a `StaticReflector`; without one, call `exposeWs` in `configureWs`
* **Breaking:** All streams are broadcast streams: events are not kept for later listeners
* **Breaking:** WebSockets over HTTP/2 are refused with `501 Not Implemented`

### Fixes in 10.0.0

* **Authentication:** An expired JWT, one of another IP address and one of an unknown user are refused. `allowAuth: false` answers `403`
* **Handshake:** A disallowed origin is a `403` before the upgrade, and `allowedProtocols` applies to HTTP/1.1
* **Controllers:** `@ExposeWs` methods are not HTTP routes, and are inherited. Actions wait for `onConnect`
* **`doNotBroadcast`:** Blocks only the providers it is given, and works with `HookedService.before`
* **Client:** Does not reconnect after `close()`, and `connect` reports the real error. Event names are kept (`todos::created`)
* **Client services:** The `dart:io` client uses the `deserializer`, and services close with the client
* **Server:** Broadcasts survive clients leaving, `onClose` fires, and `send` uses the `serializer`
* **Synchronization:** Errors of the `synchronizationChannel` are logged

## 9.1.0

* Require Dart >= 3.13

## 9.0.0

* Require Dart >= 3.12

## 8.5.0

* Require Dart >= 3.8
* Updated `lints` to 6.0.0
* Updated dependencies to the latest release

## 8.4.0

* Removed deprecated `dart:html`
* Refactored the code to use `package:web`

## 8.3.0

* Require Dart >= 3.6
* Updated `lints` to 5.0.0
* Updated dependencies to the latest release

## 8.2.0

* Require Dart >= 3.3
* Updated `lints` to 4.0.0
* Updated `web_socket_channel` to 3.0.0

## 8.1.1

* Updated repository link

## 8.1.0

* Updated `lints` to 3.0.0
* Fixed linter warnings
* Updated `web_socket_channel` to versions below 2.4.1 temporarily. Starting with 2.4.1, its dependency on `dart:html` has been changed to `package:web` which requires a code refactoring to resolve.

## 8.0.0

* Require Dart >= 3.0

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.1.2

* Updated `package:angel3_container`

## 4.1.1

* Fixed issue with type casting
* Changed `app` parameter of `AngelWebSocket` to non-nullable

## 4.1.0

* Updated `package:belatuk_merge_map`
* Updated linter to `package:lints`

## 4.0.1

* Updated README
* Fixed authentication unit test
* Fixed NNBD issues
* All 3 unit tests passed

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.0.3

* Remove `WebSocketController.plugin`.
* Remove any unawaited futures.

## 2.0.2

* Update `stream_channel` to `2.0.0`.
* Use `angel_framework^@2.0.0-rc.0`.

## 2.0.1

* Add `reconnectOnClose` and `reconnectinterval` parameters in top-level `WebSockets` constructors.
* Close `WebSocketExtraneousEventHandler`.
* Add onAuthenticated to server-side.

## 2.0.0

* Update to work with `client@2.0.0`.

## 2.0.0-alpha.8

* Support for WebSockets over HTTP/2 (though in practice this doesn't often happen, if ever).

## 2.0.0-alpha.7

* Replace `WebSocketSynchronizer` with `StreamChannel<WebSocketEvent>`.

## 2.0.0-alpha.6

* Explicit import of `import 'package:http/io_client.dart' as http;`

## 2.0.0-alpha.5

* Update `http` dependency.

## 2.0.0-alpha.4

* Remove `package:json_god`.
* Make `WebSocketContext` take any `StreamChannel`.
* Strong typing updates.

## 2.0.0-alpha.3

* Directly import Angel HTTP.

## 2.0.0-alpha.2

* Updated for the next version of `angel_client`.

## 2.0.0-alpha.1

* Refactorings for updated Angel 2 versions.
* Remove `package:dart2_constant`.

## 2.0.0-alpha

* Depend on Dart 2 and Angel 2.

## 1.1.2

* Dart 2 updates.
* Added `handleClient`, which is nice for external implementations
that plug into `AngelWebSocket`.

## 1.1.1

* Deprecated `unwrap`.
* Service streams now pump out `e.data`, rather than the actual event.

## 1.1.0+1

* Added `unwrap`.
