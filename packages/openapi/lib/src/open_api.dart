import 'dart:async';
import 'dart:convert';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:http_parser/http_parser.dart';

import 'operation.dart';
import 'path.dart';

/// The HTTP methods of an OpenAPI Path Item.
const _methods = {
  'GET',
  'PUT',
  'POST',
  'DELETE',
  'OPTIONS',
  'HEAD',
  'PATCH',
  'TRACE',
};

/// An OpenAPI 3.1 document of an Angel3 app, built from its routes and the
/// services it mounts, which [configureServer] serves with a Swagger UI
/// page.
///
/// ```dart
/// var openApi = OpenApi(title: 'Todo API', version: '1.0.0');
/// await app.configure(openApi.configureServer);
/// ```
///
/// Each route of a method and a path gives an operation, with its path
/// parameters: `GET /users/:id` is `GET /users/{id}`. [describe] adds what a
/// route cannot tell: a summary, query parameters, request and response
/// schemas. A service mounted with `app.use` gives its operations itself,
/// whose schemas [describeService] gives.
class OpenApi {
  /// The `title` and `version` of the API, in the document's `info`.
  final String title, version;

  /// The `description` of the API, in the document's `info`.
  final String? description;

  /// The URLs that serve the API, as `https://api.example.com`.
  final List<String> servers;

  /// The schemas of `components`, by name, which [ref] refers to.
  final Map<String, Map<String, dynamic>> schemas;

  /// The path that serves the document, `openapi.json` by default.
  final String documentPath;

  /// The path that serves the Swagger UI page, `docs` by default, or
  /// `null` for none.
  final String? uiPath;

  /// Where the Swagger UI page loads Swagger UI from: `swagger-ui.css` and
  /// `swagger-ui-bundle.js` of this URL.
  final String swaggerUiUrl;

  /// Whether a route is documented; by default, every route of a method of
  /// OpenAPI without a wildcard.
  final bool Function(Route<RequestHandler> route)? include;

  /// More of the OpenAPI Object, as `components.securitySchemes` or
  /// `security`, which replaces what the rest of it gives.
  final Map<String, dynamic> extra;

  final Map<String, OpenApiOperation> _described = {};
  final Map<String, (Map<String, dynamic>?, String?)> _services = {};
  Map<String, dynamic>? _cached;

  /// Describes an API named [title].
  OpenApi({
    required this.title,
    this.version = '1.0.0',
    this.description,
    this.servers = const [],
    this.schemas = const {},
    this.documentPath = 'openapi.json',
    this.uiPath = 'docs',
    this.swaggerUiUrl = 'https://cdn.jsdelivr.net/npm/swagger-ui-dist@5.34.1',
    this.include,
    this.extra = const {},
  });

  /// The schemas of `@serializable` models, for [schemas], of the
  /// `addJsonSchemas` of their serializers, which add the schemas of the
  /// models each holds:
  ///
  /// ```dart
  /// OpenApi(
  ///   title: 'Todo API',
  ///   schemas: OpenApi.schemasOf([TodoSerializer.addJsonSchemas]),
  /// );
  /// ```
  static Map<String, Map<String, dynamic>> schemasOf(
    Iterable<void Function(Map<String, Map<String, dynamic>> schemas)> adders,
  ) {
    var schemas = <String, Map<String, dynamic>>{};
    for (var add in adders) {
      add(schemas);
    }
    return schemas;
  }

  /// A JSON Schema that refers to the schema [name] of [schemas].
  static Map<String, dynamic> ref(String name) => {
    r'$ref': '#/components/schemas/$name',
  };

  /// Describes the operation of [method] and [path], written as the route
  /// is, as `users/:id`, or as OpenAPI writes it, as `/users/{id}`.
  void describe(String method, String path, OpenApiOperation operation) {
    for (var p in openApiPathsOf(path)) {
      _described['${method.toUpperCase()} ${p.path}'] = operation;
    }
    _cached = null;
  }

  /// Gives the JSON Schema of the items of the service mounted at [path],
  /// and the tag of its operations, which is its path by default.
  void describeService(
    String path, {
    Map<String, dynamic>? schema,
    String? tag,
  }) {
    _services[_strip(path)] = (schema, tag);
    _cached = null;
  }

  static String _strip(String path) => path.replaceAll(RegExp(r'^/+|/+$'), '');

  /// The OpenAPI document of [app], as JSON. In production it is built
  /// once.
  Map<String, dynamic> documentOf(Angel app) {
    if (app.environment.isProduction) return _cached ??= _build(app);
    return _build(app);
  }

  Map<String, dynamic> _build(Angel app) {
    var paths = <String, Map<String, dynamic>>{};
    void add(String method, String path, Map<String, dynamic> operation) {
      paths.putIfAbsent(path, () => {})[method.toLowerCase()] ??= operation;
    }

    // The services first: their routes are documented as theirs.
    var servicePaths = <String>{};
    for (var (base, service) in _servicesOf(app)) {
      servicePaths
        ..add(base)
        ..add(_strip('$base/:id'));
      for (var (method, path, operation) in _serviceOperations(base, service)) {
        add(method, path, operation);
      }
    }

    var annotated = _controllerOperations(app);
    var own = {_strip(documentPath), if (uiPath != null) _strip(uiPath!)};
    var routes = flatten<RequestHandler>(app).routes;
    for (var route in routes) {
      var method = route.method.toUpperCase();
      var path = _strip(route.path);
      if (!_methods.contains(method)) continue;
      if (own.contains(path) || servicePaths.contains(path)) continue;
      if (include != null && !include!(route)) continue;
      for (var p in openApiPathsOf(path)) {
        var described =
            _described['$method ${p.path}'] ??
            (route.handlers.isEmpty ? null : annotated[route.handlers.last]);
        add(
          method,
          p.path,
          _operation(p.parameters, described, operationId: route.name),
        );
      }
    }

    // The security of each operation, of the handlers of its route, as the
    // middleware of angel3_auth: of a service's routes too.
    var securitySchemes = <String, Map<String, dynamic>>{};
    for (var route in routes) {
      var method = route.method.toUpperCase();
      if (!_methods.contains(method)) continue;
      var requirements = {
        for (var handler in route.handlers) ...SecurityRequirement.of(handler),
      };
      if (requirements.isEmpty) continue;
      for (var p in openApiPathsOf(_strip(route.path))) {
        var operation = paths[p.path]?[method.toLowerCase()];
        if (operation is Map<String, dynamic>) {
          _secure(operation, requirements, securitySchemes);
        }
      }
    }

    // Those of extra join those of the schemas and the handlers.
    var extraComponents = extra['components'];
    var components = <String, dynamic>{
      if (schemas.isNotEmpty) 'schemas': schemas,
      if (securitySchemes.isNotEmpty) 'securitySchemes': securitySchemes,
      if (extraComponents is Map)
        for (var MapEntry(:key, :value) in extraComponents.entries)
          '$key': key == 'securitySchemes' && value is Map
              ? {...securitySchemes, ...value}
              : value,
    };

    return {
      'openapi': '3.1.0',
      'info': {
        'title': title,
        'version': version,
        if (description != null) 'description': description,
      },
      if (servers.isNotEmpty)
        'servers': [
          for (var url in servers) {'url': url},
        ],
      'paths': paths,
      if (components.isNotEmpty) 'components': components,
      for (var MapEntry(:key, :value) in extra.entries)
        if (key != 'components') key: value,
    };
  }

  /// The services of [router], and of the apps and routers mounted or
  /// chained in it,
  /// by their paths joined to those of the mounts, as `api/todos` of a
  /// service at `todos` of an app mounted at `api`. One of a path of a
  /// parameter, as of an app mounted at `orgs/:org`, or of a pattern that is
  /// not a string, is left out: its routes are documented as plain routes.
  static Iterable<(String, Service)> _servicesOf(
    Router router, [
    String prefix = '',
  ]) sync* {
    String join(String path) => _strip('$prefix/${_strip(path)}');
    if (router is Routable) {
      for (var MapEntry(:key, :value) in router.services.entries) {
        if (key is! String) continue;
        var base = join(key);
        if (base.contains(':') || base.contains('*')) continue;
        yield (base, value);
      }
    }
    // Of mount and group, and of chain, which links its router but does not
    // mount it. A service is a router too, of the services of its parent.
    for (var link in router.links) {
      if (link.router is! Service) {
        yield* _servicesOf(link.router, join(link.path));
      }
    }
  }

  /// Adds to [operation] the security of [requirements], each of which a
  /// request must meet, of any one of its schemes and any one of its
  /// alternatives of roles, unless the operation gives its own (as of
  /// `extra`), and the responses of each to a request that is not
  /// authenticated, or whose user has not the roles. The schemes are added
  /// to [schemes].
  ///
  /// The roles are listed by scheme, as OpenAPI 3.1 allows of a scheme that
  /// is not OAuth 2.0: those of requirements of the same scheme are joined.
  /// The [SecurityRequirement.description]s are added to the operation's
  /// description.
  static void _secure(
    Map<String, dynamic> operation,
    Set<SecurityRequirement> requirements,
    Map<String, Map<String, dynamic>> schemes,
  ) {
    for (var requirement in requirements) {
      for (var scheme in requirement.schemes) {
        schemes[scheme.name] ??= scheme.definition;
      }
    }
    operation.putIfAbsent('security', () {
      // Of each requirement one scheme and one alternative of roles: every
      // combination, each once.
      var alternatives = [<String, List<String>>{}];
      for (var requirement in requirements) {
        var roleSets = requirement.roles.isEmpty
            ? const [<String>[]]
            : requirement.roles;
        var next = <String, Map<String, List<String>>>{};
        for (var chosen in alternatives) {
          for (var scheme in requirement.schemes) {
            for (var roles in roleSets) {
              var combined = {
                ...chosen,
                scheme.name: {...?chosen[scheme.name], ...roles}.toList(),
              };
              var key = [
                for (var MapEntry(:key, :value) in combined.entries)
                  '$key:${value.join(',')}',
              ].join(';');
              next.putIfAbsent(key, () => combined);
            }
          }
        }
        alternatives = next.values.toList();
      }
      return alternatives;
    });
    var responses = operation['responses'];
    if (responses is Map) {
      for (var requirement in requirements) {
        responses.putIfAbsent(
          '${requirement.status}',
          () => <String, String>{'description': 'Not authenticated'},
        );
        if (requirement.forbiddenStatus case var status?) {
          responses.putIfAbsent(
            '$status',
            () => <String, String>{'description': 'Forbidden'},
          );
        }
      }
    }
    var descriptions = [
      for (var requirement in requirements) ?requirement.description,
    ];
    if (descriptions.isNotEmpty) {
      var own = operation['description'];
      var requires = 'Requires: ${descriptions.join('; ')}.';
      operation['description'] = own is String && own.isNotEmpty
          ? '$own\n\n$requires'
          : requires;
    }
  }

  /// The `@OpenApiOperation` annotations of the methods of the app's
  /// controllers, by the handler of the route of each, which a flattened
  /// route keeps as its last handler. A controller whose class its
  /// reflector cannot reflect has none.
  Map<Function, OpenApiOperation> _controllerOperations(Angel app) {
    var operations = <Function, OpenApiOperation>{};
    var reflector = app.container.reflector;
    for (var controller in app.controllers.values) {
      ReflectedClass? clazz;
      try {
        clazz = reflector.reflectClass(controller.runtimeType);
      } on ArgumentError {
        continue;
      } on UnsupportedError {
        continue;
      }
      for (var declaration in clazz?.declarations ?? const []) {
        var annotations = [
          for (var a in declaration.function?.annotations ?? const [])
            a.reflectee,
        ];
        var operation = annotations.whereType<OpenApiOperation>().firstOrNull;
        if (operation == null) continue;
        // The name of its route, as `Controller` gives it.
        var expose = annotations.whereType<Expose>().firstOrNull;
        var name = expose?.as?.isNotEmpty == true
            ? expose!.as!
            : declaration.name;
        var route = controller.routeMappings[name];
        if (route == null || route.handlers.isEmpty) continue;
        operations[route.handlers.last] = operation;
      }
    }
    return operations;
  }

  /// The operations of the service mounted at [base]: those of its routes
  /// that serve its methods, as `GET /todos` of `index`, which [describe]
  /// may replace. Of the other routes, `POST /todos/:id` is another way to
  /// `update`, and `DELETE /todos` (`remove` of all) is refused by most
  /// services.
  Iterable<(String, String, Map<String, dynamic>)> _serviceOperations(
    String base,
    Service service,
  ) sync* {
    var (given, tag) = _services[base] ?? (null, null);
    var schema = given ?? _schemaOfData(service);
    var tags = [tag ?? base];
    var name = base.split('/').last;
    var collection = '/$base';
    var item = '/$base/{id}';
    var id = PathParameter('id', {'type': _idType(service)});
    // A body, query or id the service cannot take, as a non-numeric id of a
    // numeric key.
    var badRequest = {400: const OpenApiResponse('Bad request')};
    // Of an item, which may also not be found.
    var itemErrors = {...badRequest, 404: const OpenApiResponse('Not found')};
    // Those the service tells of, as a 409 of an OrmService.
    var declared = _errorResponsesOf(service);
    Map<int, OpenApiResponse> errors(String method) => {
      for (var MapEntry(:key, :value) in (declared[method] ?? const {}).entries)
        key: OpenApiResponse(value),
    };
    var list = schema == null ? null : {'type': 'array', 'items': schema};

    Map<String, dynamic> operation(
      String method,
      String path,
      OpenApiOperation defaults,
      List<PathParameter> parameters,
    ) => _operation(parameters, _described['$method $path'] ?? defaults);

    yield (
      'GET',
      collection,
      operation(
        'GET',
        collection,
        OpenApiOperation(
          summary: 'List the items of $name',
          operationId: '${name}Index',
          tags: tags,
          queryParameters: _queryParametersOf(service),
          responses: {
            200: OpenApiResponse('The items', schema: list),
            ...badRequest,
            ...errors('index'),
          },
        ),
        [],
      ),
    );
    yield (
      'POST',
      collection,
      operation(
        'POST',
        collection,
        OpenApiOperation(
          summary: 'Create an item of $name',
          operationId: '${name}Create',
          tags: tags,
          requestBody: schema,
          // As the service's POST route responds.
          responses: {
            201: OpenApiResponse('The item created', schema: schema),
            ...badRequest,
            ...errors('create'),
          },
        ),
        [],
      ),
    );
    yield (
      'GET',
      item,
      operation(
        'GET',
        item,
        OpenApiOperation(
          summary: 'Read an item of $name',
          operationId: '${name}Read',
          tags: tags,
          responses: {
            200: OpenApiResponse('The item', schema: schema),
            ...itemErrors,
            ...errors('read'),
          },
        ),
        [id],
      ),
    );
    yield (
      'PATCH',
      item,
      operation(
        'PATCH',
        item,
        OpenApiOperation(
          summary: 'Modify an item of $name, of the fields given',
          operationId: '${name}Modify',
          tags: tags,
          requestBody: schema,
          responses: {
            200: OpenApiResponse('The item modified', schema: schema),
            ...itemErrors,
            ...errors('modify'),
          },
        ),
        [id],
      ),
    );
    yield (
      'PUT',
      item,
      operation(
        'PUT',
        item,
        OpenApiOperation(
          summary: 'Replace an item of $name',
          operationId: '${name}Update',
          tags: tags,
          requestBody: schema,
          responses: {
            200: OpenApiResponse('The item replaced', schema: schema),
            ...itemErrors,
            ...errors('update'),
          },
        ),
        [id],
      ),
    );
    yield (
      'DELETE',
      item,
      operation(
        'DELETE',
        item,
        OpenApiOperation(
          summary: 'Remove an item of $name',
          operationId: '${name}Remove',
          tags: tags,
          responses: {
            200: OpenApiResponse('The item removed', schema: schema),
            ...itemErrors,
            ...errors('remove'),
          },
        ),
        [id],
      ),
    );
  }

  /// A reference to the schema of the name of the `dataType` of [service],
  /// as `Todo` of an `OrmService<int?, Todo, TodoQuery>`, if [schemas], or
  /// the `components` of [extra], have one: the name that
  /// `angel3_serialize_generator` gives the schema of a model.
  Map<String, dynamic>? _schemaOfData(Service service) {
    var name = '${service.dataType}';
    if (name.endsWith('?')) name = name.substring(0, name.length - 1);
    var components = extra['components'];
    var own = components is Map ? components['schemas'] : null;
    var known =
        schemas.containsKey(name) || (own is Map && own.containsKey(name));
    return known ? ref(name) : null;
  }

  /// The service that [service] wraps, if it is the [HookedService] that
  /// `app.use` gives, whose type arguments are `dynamic`.
  static Service _inner(Service service) =>
      service is HookedService ? service.inner : service;

  /// The query parameters of the `index` of [service], if it is a
  /// [DocumentedService], as a `MapService` or an `OrmService` is.
  static Map<String, Map<String, dynamic>> _queryParametersOf(
    Service service,
  ) => switch (_inner(service)) {
    DocumentedService documented => documented.indexQueryParameters,
    _ => const {},
  };

  /// The errors the methods of [service] may give, by method, besides those
  /// of every service, if it is a [DocumentedService].
  static Map<String, Map<int, String>> _errorResponsesOf(Service service) =>
      switch (_inner(service)) {
        DocumentedService documented => documented.errorResponses,
        _ => const {},
      };

  /// The JSON Schema type of the ids of [service], of its `Id`: `integer`
  /// of an `int`, as an `OrmService<int?, ...>`, `number` of a `double` or
  /// `num`, else `string`. `app.use` gives a [HookedService] whose `Id` is
  /// `dynamic`, so it is that of the service it wraps.
  static String _idType(Service service) {
    var inner = _inner(service);
    if (inner is Service<int?, Object?>) return 'integer';
    if (inner is Service<num?, Object?>) return 'number';
    return 'string';
  }

  Map<String, dynamic> _operation(
    List<PathParameter> pathParameters,
    OpenApiOperation? described, {
    String? operationId,
  }) {
    var op = described ?? const OpenApiOperation();
    var parameters = [
      for (var p in pathParameters)
        {'name': p.name, 'in': 'path', 'required': true, 'schema': p.schema},
      for (var MapEntry(:key, :value) in op.queryParameters.entries)
        {'name': key, 'in': 'query', 'schema': value},
    ];
    return {
      if (op.summary != null) 'summary': op.summary,
      if (op.description != null) 'description': op.description,
      'operationId': ?(op.operationId ?? operationId),
      if (op.tags.isNotEmpty) 'tags': op.tags,
      if (op.deprecated) 'deprecated': true,
      if (parameters.isNotEmpty) 'parameters': parameters,
      if (op.requestBody case var body?)
        'requestBody': {
          'required': true,
          'content': {
            'application/json': {'schema': body},
          },
        },
      'responses': op.responses.isEmpty
          ? {
              '200': {'description': 'OK'},
            }
          : {
              for (var MapEntry(:key, :value) in op.responses.entries)
                '$key': value.toJson(),
            },
      ...op.extra,
    };
  }

  /// Serves the document at [documentPath], and the Swagger UI page at
  /// [uiPath]. The document is of the app's routes when it is asked for,
  /// so routes added after this are documented too.
  FutureOr<void> configureServer(Angel app) {
    app.get(documentPath, (req, res) {
      res.json(documentOf(app));
      return false;
    });
    if (uiPath case var uiPath?) {
      app.get(uiPath, (req, res) {
        res
          ..contentType = MediaType('text', 'html', {'charset': 'utf-8'})
          ..write(swaggerUiPage('/${_strip(documentPath)}'));
        return false;
      });
    }
  }

  /// The Swagger UI page of the document at [documentUrl].
  String swaggerUiPage(String documentUrl) {
    var escape = const HtmlEscape();
    return '''
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${escape.convert(title)}</title>
  <link rel="stylesheet" href="${escape.convert(swaggerUiUrl)}/swagger-ui.css">
</head>
<body>
  <div id="swagger-ui"></div>
  <script src="${escape.convert(swaggerUiUrl)}/swagger-ui-bundle.js" crossorigin></script>
  <script>
    window.onload = () => {
      window.ui = SwaggerUIBundle({url: ${jsonEncode(documentUrl)}, dom_id: '#swagger-ui'});
    };
  </script>
</body>
</html>
''';
  }
}
