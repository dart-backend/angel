# Change Log

## 10.2.0

### Breaking changes in 10.2.0

* **Breaking:** Annotations such as `@RequireRole('admin')`, and `@Middleware([...])`, guard the actions of a `WebSocketController`: one on the class all its actions, one on an `@ExposeWs` method that action. They were ignored. A refused action does not run, and its socket is sent the error
* **Breaking:** The same annotations on a service, or on one of its methods, guard its actions, as `api/todos::create`, as they do its routes, also of a service of `Service.map` or a method it inherits. A guard, also one of `chain([...])`, `ioc` or `around`, must return `true` to let an action run
* **Breaking:** Once its JWT expires, a socket is closed with `jwtExpiredCloseCode` (`4001`), and the client reconnects, signed out or with a new `authToken`. It stayed signed in for as long as it was connected. Sign in again before it expires to keep the socket
* **Breaking:** An expired JWT, or one of another IP address, is refused with a `401`, not a `403`, as over HTTP
* **Breaking:** The browser client signs in with an `authenticate` action once it connects, not with `?token=` in the URL, which servers and proxies log. For a server that checks the JWT as the socket is upgraded, as `requireAuthentication` before `handleRequest`, pass `tokenInUrl: true`
* **Breaking:** Annotations run against the socket's upgrade request, not the action. Middleware that reads the body or the query, as `validate(schema)`, refuses the actions of a service it is on: move it to a hook, which is given the action's data. See the README

### New in 10.2.0

* **Signing in on connect:** `jwtOnConnect` gives the JWT that a client sends in an `authenticate` action once it connects, as the browser client does with `authToken`. A token refused with a `401`, `403` or `409` is not sent again
* **Guards of actions:** The guards of each action run in a scope of the socket's container, which has the `WebSocketAction`: what they register in it is of that action only, so they can for each. What the handler registers stays for the socket's later actions
* **Client address:** `WebSocketContext.ip` is the address of the client, which `AngelAuth.enforceIp` checks the JWT against
* **Closing sockets:** `closeClients` closes the sockets of an app, and `closeTimeout`, 5 seconds by default, limits the wait for each client. `WebSocketContext.close` takes a code and a reason
* **Reconnect timeout:** `reconnectTimeout`, 5 seconds by default, is the least time an attempt to reconnect waits for its socket, or `reconnectInterval` if longer. With a short interval, a client gave up on each socket of a server slower to accept it, and kept reconnecting
* **Dependencies:** Requires `angel3_auth` 10.3.0, `angel3_container` 10.2.0 and `angel3_framework` 10.5.0

### Fixes in 10.2.0

* **Signing in:** A socket is signed in with the JWT of its upgrade request, from the `Authorization` header, or from the query with `allowTokenInQuery`. It was never read. The `token` cookie counts only if `allowedOrigins` is set, as a browser sends it to sockets that other sites open too
* **Signing in:** With `allowAuth: false`, a socket is not signed in, but such a cookie is still ignored, so that the checks and hooks of its actions, which read its upgrade request, do not let another site's socket act as the cookie's user
* **Signing in:** Actions sent right after `authenticate` wait for it. They could run first, without a user
* **Signing in:** A signed-in socket can sign in again as the same user, as with a refreshed JWT, which replaces its user and roles. Signing in as another user, or again on a socket that a handler signed in before its upgrade, is a `409`. Both were a `500`
* **Signing in:** Signing in again on a socket whose user a handler registered without an `AuthToken`, as from a session, is a `409`, not a `500`
* **Signing in:** Signing in on an app without `AngelAuth` is a `403`, not a `500`
* **Signing in:** A user that `serializer` cannot encode, as one with a `DateTime`, is sent with `authenticated` as an empty map, and logged. The socket was signed in, but the client was sent a `500`
* **Reconnecting:** A client that reconnects signs in again before it sends the actions queued meanwhile, which used to run without a user. `logout` forgets the JWT and closes the socket, so that the client connects again signed out, as does a connection under way
* **Reconnecting:** Once `authToken` changes, as when the app signs in over HTTP as another user, a client reconnects with it, not with the JWT of its last socket sign-in, which signed the socket in as the earlier user
* **Connecting:** A call to `connect` while another is connecting waits for it, up to its own timeout, after which that connection is given up on, and the next call makes a new one. Each opened a socket, and events came twice
* **IP addresses:** With `AngelAuth.enforceIp`, the JWT is checked against the address of the client. It was checked against `127.0.0.1`, which refused every client but local ones
* **Roles:** The role checks and service hooks of `angel3_auth` find the user of a socket when the user is a `Map` or a subclass of `User`, where they answered `401`
* **Queries:** Connecting with a query string that cannot be decoded is a `400`
* **Requests:** The request of a socket is closed once the socket closes, so that its `shutdownHooks` run, and if the upgrade or `handleConnect` fails. A `handleConnect` that throws is logged, and its socket closed
* **Logging:** A socket that closes while it signs in is no longer logged as a failed authentication
* **Shutdown:** The sockets of an app are closed, with code `1000`, when it shuts down. They were left open, and kept the process running. `synchronizationChannel` is closed after them, and is not given the events of their `onDisconnection` listeners
* **Event filters:** A `ws:filter` set on the service that `app.use` returns, as in the README, now works, and applies along with one on the service inside it. It was ignored, and every socket was sent the events
* **Event filters:** A `ws:filter` in the `params` of a call applies also when the service has one: a socket is sent the event only if both allow it. The call's was ignored, so the event went to every socket the service's filter allowed
* **Event filters:** Events with a filter are not passed to other nodes through `synchronizationChannel`, as those sent them to all of their sockets
* **Event errors:** A filter that throws, or an event that cannot be encoded, is logged, and the event is not sent. It no longer fails the service call, whose change was already made
* **README:** It shows a filter that works, and explains who is sent events by default and what `allowedOrigins` protects against

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later, where it required 3.13

## 10.0.1

### Fixes in 10.0.1

* **Events:** An action whose `data` is not a JSON object, which `socket.on[...]` does not give to its listeners, is logged as a warning when one listens to it, where it was dropped without a word
* **Docs:** The README tells how to handle actions without a controller, with `onConnection`, `socket.onAction` and `socket.send`, and the format of an action

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** No longer uses `dart:mirrors`, so a server can be compiled with `dart compile exe`. `@ExposeWs` methods are found through the app's reflector, such as a `StaticReflector`; without one, register handlers with the new `exposeWs` in `configureWs`
* **Breaking:** The streams of `AngelWebSocket`, `WebSocketContext`, the clients and their services are broadcast streams: events are not kept for later listeners, so memory no longer grows without bound, and several `WebSocketController`s can share sockets
* **Breaking:** WebSockets over HTTP/2 are refused with `501 Not Implemented`

### Fixes in 10.0.0

* **Authentication:** Refuses an expired JWT, one of another IP address (with `enforceIp`), and one whose user does not exist, as over HTTP. With `allowAuth: false` it answers `403 Authentication over WebSockets is disabled.`
* **Handshake:** A disallowed origin is refused with `403` before the upgrade, and `allowedProtocols` applies to HTTP/1.1
* **Controllers:** `@ExposeWs` methods and hooks are not HTTP routes; inherited `@ExposeWs` methods are found; actions that come during `onConnect` are handled once it is done
* **`doNotBroadcast`:** Blocks only the providers it is given, and can be passed to `HookedService.before`
* **Client:** Does not reconnect after `close()`, reconnects one attempt at a time, and `connect` reports the real error, sends queued actions, and returns the socket of a connected client. Event names are kept (`todos::created`)
* **Client services:** The `dart:io` client uses the `deserializer`, services close with the client, and `service<Id, Data>` asks for a nullable `Data`
* **Server:** `batchEvent` survives clients leaving, `onClose` fires, non-map data and missing `id`/`eventName` no longer fail an action, `send` uses the `serializer`, and results of services that do not broadcast are sent back. Subclasses of `AngelWebSocket` can be configured
* **Browser:** `authenticateViaPopup` removes its window listener
* **Synchronization:** Errors of the `synchronizationChannel` are logged, where they were uncaught
* **Docs:** The README tells how to install and use the package, and how to migrate from 9.x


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
