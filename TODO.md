# TODO

* [ORM] Document caching an ORM-backed service with `angel3_cache`'s `CacheService` and Redis: TTLs, and clearing the cache on writes
* [ORM] If users ask for it, after measuring performance: an optional `angel3_orm_cache` package, a `QueryExecutor` wrapper that caches reads per query or table that opts in, keyed by a version of each table that writes increment once committed, in memory or in Redis
* [Framework] A handler that throws after writing to the response leaves the request unfinished: `res.write('a'); throw AngelHttpException.forbidden();` never completes, as with `AngelHttp.handleRequest` of a `MockHttpRequest` (found while testing `HandlerAnnotation`)
* [Shelf] Before publishing 10.1.2: an embedded shelf handler that sets an invalid `Set-Cookie`, such as `a=café` or one with a line break, leaves the client without an answer, over `AngelHttp` and `AngelShelf`; 10.1.1 answers with a `500`. Check each cookie in `mergeShelfResponse` (`convert.dart`) with `ResponseContext.isValidHeaderValue`, as other headers are
* [Shelf] A session's `onTimeout` callback that throws gives another client's request a `500`, and the other expired sessions are only cleared by a later request. Catch and log its error in `ShelfSessions._expire` (`shelf_session.dart`)
* [Auth SAML2] Test with Okta, Microsoft Entra ID and ADFS, as with Keycloak and SimpleSAMLphp
* [Auth SAML2] Remove the `_standalone` copy in `signature.dart` once `xml_crypto` takes a signature's ancestor namespaces from its own `<SignedInfo>`, not the document's first (to report to rikulo/xml-crypto)
