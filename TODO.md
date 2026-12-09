# TODO

* [ORM] Improve HTTP and ORM performance
* [ORM] Document caching an ORM-backed service with `angel3_cache`'s `CacheService` and Redis: TTLs, and clearing the cache on writes
* [ORM] If users ask for it, after measuring performance: an optional `angel3_orm_cache` package, a `QueryExecutor` wrapper that caches reads per query or table that opts in, keyed by a version of each table that writes increment once committed, in memory or in Redis
* [Framework] A handler that throws after writing to the response leaves the request unfinished: `res.write('a'); throw AngelHttpException.forbidden();` never completes, as with `AngelHttp.handleRequest` of a `MockHttpRequest` (found while testing `HandlerAnnotation`)
* [Auth SAML2] Test with Okta, Microsoft Entra ID and ADFS, as with Keycloak and SimpleSAMLphp
* [Auth SAML2] Remove the `_standalone` copy in `signature.dart` once `xml_crypto` takes a signature's ancestor namespaces from its own `<SignedInfo>`, not the document's first (to report to rikulo/xml-crypto)
