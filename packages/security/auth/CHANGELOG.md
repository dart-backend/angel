# Change Log

## 10.4.0

### Breaking changes in 10.4.0

* **Breaking:** `OPTIONS` requests no longer skip `requireAuthentication` and the role checks. A CORS preflight gets an empty `204`; any other needs an allowed user. Run `cors()`, and your own `OPTIONS` handlers, before the checks
* **Breaking:** On a `HookedService` that wraps another, `restrictToOwner` reads records as the client, not as internal code. Allow users to `read` their records, or put `restrictToOwner` on the inner service, also if its hooks hide the owner field
* **Breaking:** After `logout`, the request has no user: later handlers and checks get a `401`. Read the user before `logout`. Users of another type, such as of an API key, stay. An untyped `AngelAuth` cannot tell them apart: use `AngelAuth<User>`
* **Breaking:** A `User` registered in the app's container is no longer the user of a request, as it passed checks without a JWT. Register the user in the request's container, as in a middleware
* **Breaking:** If a `tokenCallback` logs the user out and returns `null`, the login is a `401`. If it signs another user in, the answer is for that user
* **Breaking:** An empty `jwtKey` throws an `ArgumentError`, as anyone could forge its JWTs. A key under 32 characters logs a warning
* **Breaking:** `POST /auth/token` sets the `token` cookie only for a JWT sent as JSON or in a header or cookie, not in a form or the query, so another site cannot sign a visitor in. The answer still has the new JWT
* **Breaking:** `login` with an expired token, or, with `enforceIp`, one of another IP address, is a `401`
* **Breaking:** A token with a negative `lifeSpan` other than `-1` has expired, where it never did. Such a `jwtLifeSpan` or `maxRenewedLifeSpan` throws an `ArgumentError`

### New in 10.4.0

* **`renewPayload`:** Gives the payload of a renewed JWT. Set it if you keep roles in the JWT, or a role you take away stays in renewed ones
* **`maxRenewedLifeSpan`:** The longest lifespan of a renewed JWT, in milliseconds: `jwtLifeSpan` by default, `-1` for no limit. Raise it for "remember me"
* **Signing a connection in:** `AngelAuth.signIn`, `currentUser`, `findUser`, `currentToken`, `isLoggedOut` and `onSessionChange` manage the user of a request, as `angel3_websocket` 10.2.1 does

### Fixes in 10.4.0

* **Security:** A user no longer gets the roles of another user's JWT, neither during a login nor if a middleware registered the user
* **Security:** A JWT whose `exp` is before its `iat`, or is not a number, is a `401`, where it never expired
* **Security:** With a nullable `User` type, a registered `null` no longer passes `requireAuthentication`
* **Refused logins:** A login that a `tokenCallback`, `callback` or `deserializer` refuses by throwing leaves no user, cookie, JWT or `onLogin` event. A `callback` that has begun to send its answer is too late
* **Refused logins:** What a refused `callback` did to the response is undone, including headers such as `Retry-After`. Set those in an error handler
* **Users found by a middleware:** A `User` or `Future<User>` that a middleware registers for the request is its user everywhere, before that of a JWT
* **Renewed JWTs:** A renewed JWT keeps a lifespan shorter than `jwtLifeSpan`. `authenticate` for a signed-in user also keeps the payload
* **The `token` cookie:** Lasts as long as its JWT, plus the `reviveGracePeriod`, and at most 400 days if the JWT never expires. An invalid cookie gives way to a JWT in the query or body
* **Several `token` cookies:** After a change of `cookieDomain` or `cookiePath`, the newest valid cookie counts, where every request was a `401`
* **Login after `logout`:** Works in the same request, and sets the new user and cookie
* **Logout:** Succeeds, and expires the cookie, even if looking up the user fails
* **Your own token:** If a `tokenCallback` calls `login` with its own token, the answer has that JWT. With `enforceIp`, a token without an IP address gets that of the request
* **JWTs still being read:** A JWT that is read during a login or `logout` no longer replaces the result
* **Deleted users:** If the `deserializer` throws a `404`, a JWT is a `401`, and `login` and `loginById` are a `403`
* **Bad requests:** Malformed login JSON and several `Authorization` headers are a `400`, a body that is too large is a `413`, and an invalid `iat` or `exp` is a `401`
* **Basic authentication:** `forceBasicAuth` answers preflights, and `forceBasic` works without `allowBasic`
* **Untyped `AngelAuth`:** Works with a `tokenCallback`, and its subclasses can be configured
* **Payloads:** May hold nested maps of any key type. A payload that is not JSON leaves the request signed out
* **Lifespans:** Very long ones work. An infinite `jwtLifeSpan` throws an `ArgumentError`
* **Keys:** A `jwtKey` with characters beyond Latin-1 logs a warning, as they weaken it
* **`protectCookie`:** Keeps the `expires` of a cookie
* **`ExternalAuthOptions`:** Equal options have equal hash codes
* **Dependencies:** Requires `angel3_container` 10.3.0 and `angel3_framework` 10.6.0

## 10.3.0

### Breaking changes in 10.3.0

* **Breaking:** A request without a valid user is a `401` with `WWW-Authenticate: Bearer`, not a `403`, which now means a user who is not allowed. Clients that sign in again on a `403` should do so on a `401`. `login` and `loginById` of an unknown user are still a `403`
* **Breaking:** An app has one `AngelAuth`: configuring a second throws a `StateError`. For several kinds of user, give one `User` type roles

### New in 10.3.0

* **Roles and permissions:** `await req.authorities` gives those of the user, from a user that is `HasAuthorities` or from `AngelAuth.authoritiesOf`. `roleHierarchy` lets roles include others, and `Authorities.fromClaims` reads them from a JWT
* **Route checks:** `requireRole`, `requireAnyRole`, `requireAllRoles`, `requirePermission`, `requireAnyPermission` and `requireThat` answer `401` without a user, and `403` to one who is not allowed
* **Controller annotations:** `@RequireRole`, `@RequireAnyRole`, `@RequireAllRoles`, `@RequirePermission` and `@RequireAnyPermission`
* **Service hooks:** `restrictToRoles`, `restrictToPermission`, `restrictToOwner` and `associateCurrentUser` guard services. Server-side calls pass them, unless `allowInternal` is `false`
* **Limits of `restrictToOwner`:** It does not check `create`, nor filter the events of `angel3_websocket`. Records that are not maps need `ownerOf`, and such data needs `assign`
* **Empty lists:** Checks of an empty list of roles or permissions throw an `ArgumentError`
* **Identity providers:** `RoleMapping` maps their groups to your roles
* **Ignored JWTs:** `AngelAuth.ignoreRequestJwt` makes the JWT of a request not count
* **`userType` and `serializeUser`:** For code that signs users in through an `AngelAuth<dynamic>`
* **Dependencies:** Requires `angel3_framework` 10.5.0

### Fixes in 10.3.0

* **Query tokens:** With `allowTokenInQuery`, a malformed query string is a `400`
* **`requireAuthentication`:** With `throwError: false`, errors such as a database that is down are still thrown
* **`logout`:** `onLogout` is always given the user
* **Basic credentials:** An empty password is a `401`, and a password may contain line breaks
* **Logging:** `ExternalAuthOptions` logs under its own name

## 10.2.0

### Changes in 10.2.0

* **SDK:** Requires Dart 3.14 or later

## 10.1.0

### New in 10.1.0

* **OpenAPI:** `angel3_openapi` documents the security of routes that use `requireAuthentication` or `forceBasicAuth`. Requires `angel3_framework` 10.2.0

## 10.0.2

### Fixes in 10.0.2

* **Docs:** Rewrote the README, and fixed its samples

## 10.0.1

### Breaking changes in 10.0.1

* **Breaking:** JWTs are issued with `"iss": "angel3_auth"`, not `"angel_auth"`. Older ones still work; update your own code if it checks `iss`
* **Breaking:** The default realm of `forceBasicAuth` is `angel3_auth`, so browsers ask for the password once more. Pass `realm: 'angel_auth'` to keep the old one

### Fixes in 10.0.1

* **Logout:** No handler runs after `logout` redirects to `successRedirect`
* **Local strategy:** Without valid form credentials, `authenticate` tries the next strategy, then answers a `401` or redirects to `failureRedirect`
* **`authenticate`:** No strategy runs after one that has answered the request
* **`onLogin`:** Fires for every login, also one answered by a redirect or callback
* **Basic authentication:** `forceBasicAuth` asks for a password with a `401`, not a `403`
* **`requireAuthentication`:** With `throwError: false`, returns `false` without a JWT
* **`login` and `loginById`:** An unknown user is a `403`. `login` trusts its token: verify it first, as with `AuthToken.validate`
* **`configureServer`:** May be called again with the same instance
* **`ExternalAuthOptions`:** `==` compares `clientSecret` and `redirectUri`
* **Popup page:** `confirmPopupAuthentication` escapes `<` in its script

## 10.0.0

### Breaking changes in 10.0.0

* **Breaking:** `POST /auth/token` no longer renews expired JWTs, unless within the new `reviveGracePeriod` (none by default), and only if the user still exists
* **Breaking:** `jwtLifeSpan` is one day by default. `-1` never expires, and logs a warning with a fixed `jwtKey`
* **Breaking:** The `token` cookie is `SameSite=Lax` (see `cookieSameSite`), and is set only on a login or renewal
* **Breaking:** `allowTokenInQuery` is `false` by default
* **Breaking:** JWTs have standard `iat` and `exp` claims, in seconds. Older JWTs still work

### Fixes in 10.0.0

* **Logout:** Expires the `token` cookie
* **JWTs:** Signatures are compared in constant time, and a malformed JWT is a `401`
* **Local strategy:** With `allowBasic`, form logins work too. A malformed Basic header is a `400`
* **Streams:** `onLogin` and `onLogout` are broadcast streams, and close on shutdown
* **`authenticate`:** A strategy may answer the request itself
* **Key:** The default `jwtKey` is made of random characters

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

## 8.0.0

* Require Dart >= 3.0
* Upgraded `http` to 1.0.0
* Fixed failed `successRedirect` test case
* Fixed failed `failureRedirect` test case
* Fixed failed `login` test case
* Fixed failed `force basic` test case
* Added `example1` and `example2`

## 7.0.1

* Fixed linter warnings

## 7.0.0

* Require Dart >= 2.17

## 6.0.0

* Require Dart >= 2.16

## 5.0.0

* Skipped release

## 4.1.2

* Fixed `requireAuthentication` to work correctly with null-safety type

## 4.1.1

* Changed `userId` field of `AuthToken` to String type
* Changed `serializer` return value to String type
* Changed `deserializer` input parameter to String type

## 4.1.0

* Updated linter to `package:lints`

## 4.0.5

* Added support for verifier function to return an empty Map instead of null
* Fixed `canRespondWithJson` option to return data in the response body when set to true

## 4.0.4

* Changed `serializer` and `deserializer` parameters to be required
* Fixed HTTP basic authentication
* All 31 unit tests passed

## 4.0.3

* Fixed "failureRedirect" unit test

## 4.0.2

* Added MirrorsReflector to unit test

## 4.0.1

* Updated README

## 4.0.0

* Migrated to support Dart >= 2.12 NNBD

## 3.0.0

* Migrated to work with Dart >= 2.12 Non NNBD

## 2.1.5+1

* Fix error in popup page.

## 2.1.5

* Modify `_apply` to honor an existing `User` over `Future<User>`.

## 2.1.4

* Deprecate `decodeJwt`, in favor of asynchronous injections.

## 2.1.3

* Use `await` on redirects, etc.

## 2.1.2

* Change empty cookie string to have double quotes (thanks @korsvanloon).

## 2.1.1

* Added `scopes` to `ExternalAuthOptions`.

## 2.1.0

* Added `ExternalAuthOptions`.

## 2.0.4

* `successRedirect` was previously explicitly returning a `200`; remove this and allow the default `302`.

## 2.0.3

* Updates for streaming parse of request bodies.

## 2.0.2

* Handle `null` return in `authenticate` + `failureRedirect`.

## 2.0.1

* Add generic parameter to `options` on `AuthStrategy.authenticate`.

## 2.0.0+1

* Meta update to improve Pub score.

## 2.0.0

* Made `AuthStrategy` generic.
* `AngelAuth.strategies` is now a `Map<String, AuthStrategy<User>>`.
* Removed `AuthStrategy.canLogout`.
* Made `AngelAuthTokenCallback` generic.

## 2.0.0-alpha

* Depend on Dart 2 and Angel 2.
* Remove `dart2_constant`.
* Remove `requireAuth`.
* Remove `userKey`, instead favoring generic parameters.

## 1.2.0

* Deprecate `requireAuth`, in favor of `requireAuthentication`.
* Allow configuring of the `userKey`.
* Deprecate `middlewareName`.

## 1.1.1+6

* Fix a small logic bug that prevented `LocalAuthStrategy`
from correctly propagating the authenticated user when
using `Basic` auth.

## 1.1.1+5

* Prevent duplication of cookies.
* Regenerate the JWT if `tokenCallback` is called.

## 1.1.1+4

* Patched `logout` to properly erase cookies
* Fixed checking of expired tokens.

## 1.1.1+3

* `authenticate` returns the current user, if one is present.

## 1.1.1+2

* `_apply` now always sends a `token` cookie.

## 1.1.1+1

* Update `protectCookie` to only send `maxAge` when it is not `-1`.

## 1.1.1

* Added `protectCookie`, to better protect data sent in cookies.

## 1.1.0+2

* `LocalAuthStrategy` returns `true` on `Basic` authentication.

## 1.1.0+1

* Modified `LocalAuthStrategy`'s handling of `Basic` authentication.
