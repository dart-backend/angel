# Change Log

## 10.2.0

### New in 10.2.0

* **Roles:** The roles that a route requires, as with `requireRole` of `angel3_auth`, are listed in its operation's `security`, such as `[{"bearer": ["admin"]}]`, with a `403` response. For `requireAnyRole`, each role is an alternative. The `description` of a requirement is added to the operation's
* **Dependencies:** Requires `angel3_framework` 10.5.0

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later, where it required 3.13

## 10.0.0

### New in 10.0.0

* **Security:** An operation whose route has a handler tagged with a `SecurityRequirement`, as `requireAuthentication` of `angel3_auth` 10.1.0 is, has its `security`, its schemes, and the response to a request that is not authenticated. The `components` of `extra` are merged with the generated ones
* **Documents:** `OpenApi` builds an OpenAPI 3.1 document of an app, with an operation for each route, its path parameters, and its `name` as the `operationId`. Wildcard routes, and those of any method, are left out
* **Services:** Services mounted with `app.use` have their `index`, `create`, `read`, `modify`, `update` and `remove` documented, with the type of their ids, their responses, and the query parameters and errors of a `DocumentedService`. The schema is named after the data type, as `Todo`, or given by `describeService`
* **Descriptions:** `describe` adds a summary, tags, query parameters, request and response schemas, and more of the Operation Object of `extra`, of a path as the route writes it or as OpenAPI does. `schemas` are the document's `components`, which `OpenApi.ref` refers to
* **Schemas:** `OpenApi.schemasOf` collects the JSON Schemas that `angel3_serialize_generator` 10.1.0 generates of `@serializable` models, with those of the models they hold
* **Controllers:** A method of a `Controller` is described by an `@OpenApiOperation` annotation, read through the app's reflector, `MirrorsReflector` or the reflection data of `angel3_container_generator`
* **Serving:** `configureServer` serves the document at `/openapi.json` and a Swagger UI page at `/docs`, built when asked for, so routes added later are documented, and once in production
