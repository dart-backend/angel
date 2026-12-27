# Change Log

## 10.2.0

### New in 10.2.0

* **Roles:** The roles that a route requires, as with `requireRole` of `angel3_auth`, are in its `security`, with a `403` response
* **Dependencies:** Requires `angel3_framework` 10.5.0

## 10.1.0

### Changes in 10.1.0

* **SDK:** Requires Dart 3.14 or later

## 10.0.0

### New in 10.0.0

* **Documents:** `OpenApi` builds an OpenAPI 3.1 document of an app's routes. Wildcard routes, and those of any method, are left out
* **Services:** Services mounted with `app.use` are documented, with their ids, responses, query parameters and errors. `describeService` sets their schema
* **Descriptions:** `describe` adds a summary, tags, parameters and schemas to a route. `OpenApi.ref` refers to one of the `schemas`
* **Schemas:** `OpenApi.schemasOf` collects the JSON Schemas that `angel3_serialize_generator` 10.1.0 generates
* **Controllers:** `@OpenApiOperation` describes a controller's method, and needs a reflector
* **Security:** Routes with a `SecurityRequirement`, such as `requireAuthentication` of `angel3_auth` 10.1.0, have their `security`
* **Serving:** `configureServer` serves the document at `/openapi.json`, and Swagger UI at `/docs`
