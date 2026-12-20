library;

import 'dart:async';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_route/angel3_route.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:recase/recase.dart';

import '../core/core.dart';
import '../util.dart';
import 'around.dart' show oncePerRequest;

/// Supports grouping routes with shared functionality.
class Controller {
  Angel? _app;

  /// The [Angel] application powering this controller.
  Angel get app {
    if (_app == null) {
      throw ArgumentError("Angel is not instantiated.");
    }

    return _app!;
  }

  /// If `true` (default), this class will inject itself as a singleton into the [app]'s container when bootstrapped.
  final bool injectSingleton;

  /// Middleware to run before all handlers in this class.
  List<RequestHandler> middleware = [];

  /// A mapping of route paths to routes, produced from the [Expose] annotations on this class.
  Map<String, Route> routeMappings = {};

  SymlinkRoute<RequestHandler>? _mountPoint;

  /// The route at which this controller is mounted on the server.
  SymlinkRoute<RequestHandler>? get mountPoint => _mountPoint;

  /// Mount path, name and middleware for this controller, used in place of a
  /// class-level `@Expose` annotation.
  ///
  /// Set this when reflection is disabled (e.g. AOT-compiled apps), since
  /// annotations cannot be read then. Without it, the path is derived from
  /// the class name, which is unreliable once code is obfuscated.
  final Expose? expose;

  Controller({this.injectSingleton = true, this.expose});

  /// Applies routes, DI, and other configuration to an [app].
  @mustCallSuper
  Future<void> configureServer(Angel app) async {
    _app = app;

    if (injectSingleton != false) {
      if (!app.container.has(runtimeType)) {
        _app!.container.registerSingleton(this, as: runtimeType);
      }
    }

    var name = await applyRoutes(app, app.container.reflector);
    app.controllers[name] = this;
    //return null;
  }

  /// Applies the routes from this [Controller] to some [router].
  ///
  /// When reflection is disabled (see [canReflect]), or the reflector has no
  /// information about this class, only the routes added in
  /// [configureRoutes] are applied; `@Expose` methods are not discovered.
  Future<String> applyRoutes(
    Router<RequestHandler> router,
    Reflector reflector,
  ) async {
    // Load global expose decl
    var exposeDecl = findExpose(reflector);

    if (exposeDecl == null) {
      throw Exception('All controllers must carry an @Expose() declaration.');
    }

    String name;
    // A reflector without information about this class (e.g. a
    // StaticReflector) is treated like disabled reflection: only the routes
    // added in configureRoutes are applied.
    var classMirror = canReflect(reflector)
        ? tryReflect(() => reflector.reflectClass(runtimeType))
        : null;
    var classHandlers = classMirror == null
        ? const <RequestHandler>[]
        : _annotationHandlers(_classAnnotations(reflector, classMirror));

    var routable = Routable();
    _mountPoint = router.mount(exposeDecl.path, routable);
    var configured = Routable();
    await configureRoutes(configured);

    // Of every route of the controller, of its methods and of
    // configureRoutes alike, in this order, each once per request, though
    // a request matches several, as a wildcard middleware and a route. Of
    // the middleware as configureRoutes left it, which may add to it.
    var shared = [
      for (var handler in [
        ...exposeDecl.middleware,
        ...classHandlers,
        ...middleware,
      ])
        oncePerRequest(handler),
    ];

    // The routes of configureRoutes come before those of its methods.
    // Mounted though it has none, so that those added later, as of an app
    // mounted on it, are served too.
    routable.chain(shared).mount('/', configured);
    var logger = _app?.logger ?? (router is Angel ? router.logger : null);
    if (logger != null && shared.isNotEmpty) {
      _warnOfWildcards(configured, exposeDecl.path, logger);
    }
    if (logger != null) {
      warnIfUndescribed(
        reflector,
        runtimeType,
        logger,
        '@Expose routes and @Middleware annotations',
      );
    }
    var instanceMirror = classMirror == null
        ? null
        : tryReflect(() => reflector.reflectInstance(this));
    if (classMirror != null && instanceMirror != null) {
      // Farthest first, whose overridden methods' annotations apply.
      var supers = [
        for (var type in classMirror.supertypes.reversed)
          ?tryReflect(() => reflector.reflectClass(type)),
      ];
      classMirror.declarations.forEach(
        _routeBuilder(reflector, instanceMirror, routable, shared, supers),
      );
      name = classMirror.name;
    } else {
      name = runtimeType.toString();
    }

    // Return the name.
    return exposeDecl.as?.isNotEmpty == true ? exposeDecl.as! : name;
  }

  /// Warns that the middleware of this controller runs for every request
  /// that a wildcard route of [configured] matches, under [path], though
  /// another route of the app, as one added after the controller, serves
  /// it: a controller at `/` guards so every request of the app.
  void _warnOfWildcards(Routable configured, String path, Logger logger) {
    var wildcards = {
      for (var route in flatten<RequestHandler>(configured).routes)
        if (route.path.contains('*')) '"${route.path}"',
    };
    if (wildcards.isEmpty) return;
    logger.warning(
      'The middleware of $runtimeType runs for every request under "$path" '
      'that its configureRoutes routes ${wildcards.join(', ')} match, though '
      'another route of the app serves it. Add a middleware meant for other '
      'routes too to the app, as with app.all or app.fallback, or this '
      "controller's own to Controller.middleware.",
    );
  }

  /// The annotations of the class of [classMirror], after those of its
  /// superclasses, farthest first: an annotation of a superclass applies to
  /// its subclasses, once. Those of the superclasses that [reflector] does
  /// not describe, as a generic or a private base controller under a
  /// `StaticReflector`, are the [ReflectedClass.inheritedAnnotations], first.
  static List<ReflectedInstance> _classAnnotations(
    Reflector reflector,
    ReflectedClass classMirror,
  ) {
    var seen = <Object?>{};
    return [
      ...classMirror.inheritedAnnotations,
      for (var type in classMirror.supertypes.reversed)
        ...?tryReflect(() => reflector.reflectClass(type))?.annotations,
      ...classMirror.annotations,
    ].where((a) => seen.add(a.reflectee)).toList();
  }

  /// The handlers of the [HandlerAnnotation]s among [annotations], in their
  /// order.
  static List<RequestHandler> _annotationHandlers(
    Iterable<ReflectedInstance> annotations,
  ) => [
    for (var annotation in annotations)
      if (annotation.reflectee case HandlerAnnotation a) a.handler,
  ];

  /// The methods of [Controller] that a subclass may override, which are
  /// never routes: a request could otherwise call [configureRoutes] with the
  /// app, and so add its routes to it.
  static const _ownMethods = {
    'configureServer',
    'applyRoutes',
    'routesMethod',
    'configureRoutes',
    'findExpose',
  };

  /// Whether the public method [declaration], found through the reflector,
  /// is a route of this controller. All are, but those annotated
  /// `@noExpose`, or that override one that is, without an `@Expose` of
  /// their own, and the overrides of the methods of [Controller] itself, as
  /// [configureRoutes]; a subclass may keep others off its routes, such as
  /// those of another protocol.
  @protected
  bool routesMethod(ReflectedDeclaration declaration) => true;

  /// The annotations of the method [decl], after those of the methods of
  /// the superclasses [supers] (farthest first) it overrides: an annotation
  /// of an overridden method applies to its override, once. Those of the
  /// superclasses that the reflector does not describe, as a generic or a
  /// private base controller under a `StaticReflector`, are the
  /// [ReflectedFunction.inheritedAnnotations], first.
  static List<ReflectedInstance> _methodAnnotations(
    ReflectedDeclaration decl,
    List<ReflectedClass> supers,
  ) {
    var seen = <Object?>{};
    var function = decl.function!;
    return [
      ...function.inheritedAnnotations,
      for (var base in supers)
        for (var overridden in base.declarations)
          if (overridden.name == decl.name && !overridden.isStatic)
            ...?overridden.function?.annotations,
      ...function.annotations,
    ].where((a) => seen.add(a.reflectee)).toList();
  }

  void Function(ReflectedDeclaration) _routeBuilder(
    Reflector reflector,
    ReflectedInstance? instanceMirror,
    Routable routable,
    Iterable<RequestHandler> handlers,
    List<ReflectedClass> supers,
  ) {
    return (ReflectedDeclaration decl) {
      var methodName = decl.name;

      // Only public instance methods can be routes. (Some reflectors also
      // list declarations without a function, such as fields.)
      if (decl.function == null ||
          decl.isStatic ||
          methodName.startsWith('_') ||
          decl.function!.isGetter ||
          decl.function!.isSetter) {
        return;
      }

      // Those the controller keeps off its routes.
      if (_ownMethods.contains(methodName) || !routesMethod(decl)) return;

      // Ignore built-in methods.
      if (methodName != 'toString' &&
          methodName != 'noSuchMethod' &&
          methodName != 'call' &&
          methodName != 'equals' &&
          methodName != '==') {
        var annotations = _methodAnnotations(decl, supers);
        var exposeDecl =
            decl.function!.annotations
                    .map((m) => m.reflectee)
                    .firstWhere((r) => r is Expose, orElse: () => null)
                as Expose?;

        if (exposeDecl == null) {
          // Not a route, if it, or a method it overrides, has a @noExpose.
          if (annotations.any((m) => m.reflectee is NoExpose)) {
            return;
          } else {
            // Otherwise, create an @Expose.
            exposeDecl = Expose('');
          }
        }

        var reflectedMethod =
            instanceMirror!.getField(methodName).reflectee as Function?;
        var middleware = <RequestHandler>[
          ...handlers,
          ...exposeDecl.middleware,
          ..._annotationHandlers(annotations),
        ];
        var name = exposeDecl.as?.isNotEmpty == true
            ? exposeDecl.as
            : methodName;

        // Check if normal
        var method = decl.function!;
        if (method.parameters.length == 2 &&
            method.parameters[0].type.reflectedType == RequestContext &&
            method.parameters[1].type.reflectedType == ResponseContext) {
          // Create a regular route
          routeMappings[name ?? ''] = routable.addRoute(
            exposeDecl.method,
            exposeDecl.path,
            (RequestContext req, ResponseContext res) {
              var result = reflectedMethod!(req, res);
              return result is RequestHandler ? result(req, res) : result;
            },
            middleware: middleware,
          );
          return;
        }

        // From the reflected method rather than its tear-off, which a
        // reflector without dart:mirrors cannot reflect upon.
        var injection = injectionFor(method);

        if (exposeDecl.allowNull.isNotEmpty == true) {
          injection.optional.addAll(exposeDecl.allowNull);
        }

        // If there is no path, reverse-engineer one.
        var path = exposeDecl.path;
        var httpMethod = exposeDecl.method;
        if (path == '') {
          // Try to build a route path by finding all potential
          // path segments, and then joining them.
          var parts = <String>[];

          // If the name starts with get/post/put/patch/delete/head, then
          // that is the HTTP method and the rest is the path.
          var methodMatch = _methods.firstMatch(method.name);
          if (methodMatch != null) {
            var rest = method.name.replaceAll(_methods, '');
            var restPath = ReCase(rest.isEmpty ? 'index' : rest).snakeCase
                .replaceAll(_rgxMultipleUnderscores, '_');
            httpMethod = methodMatch[1]!.toUpperCase();

            if (['index', 'by_id'].contains(restPath)) {
              parts.add('/');
            } else {
              parts.add(restPath);
            }
          }
          // If the name does NOT start with get/post/patch, etc. then
          // snake_case-ify the name, and add it to the list of segments.
          // If the name is index, though, add "/".
          else {
            if (method.name == 'index') {
              parts.add('/');
            } else {
              parts.add(
                ReCase(method.name).snakeCase
                    .replaceAll(_rgxMultipleUnderscores, '_'),
              );
            }
          }

          // Try to infer String, int, or double. We called
          // preInject() earlier, so we can figure out the types
          // of required parameters, and add those to the path.
          for (var p in injection.required) {
            if (p is List && p.length == 2 && p[0] is String && p[1] is Type) {
              var name = p[0] as String;
              var type = p[1] as Type;
              if (type == String) {
                parts.add(':$name');
              } else if (type == int) {
                parts.add('int:$name');
              } else if (type == double) {
                parts.add('double:$name');
              }
            }
          }

          path = parts.join('/');
          if (!path.startsWith('/')) path = '/$path';
        }

        routeMappings[name ?? ''] = routable.addRoute(
          httpMethod,
          path,
          handleContained(reflectedMethod!, injection),
          middleware: middleware,
        );
      }
    };
  }

  /// Used to add additional routes or middlewares to the router from within
  /// a [Controller].
  ///
  /// Its routes, and those added to [routable] later, run what the
  /// controller's methods do first: the middleware of the class's `@Expose`,
  /// the handlers of the class's [HandlerAnnotation]s, then [middleware],
  /// each once per request, though the request matches several routes, as
  /// of a wildcard middleware that this adds and a method's route.
  /// Middleware it adds to [middleware] is among them, of every route of
  /// the controller; later changes to [middleware] are not.
  ///
  /// They run before a middleware that this adds to [routable] too: one that
  /// they need, as one that loads the user a guard checks, goes first in
  /// [middleware], or in that of the class's `@Expose`.
  ///
  /// A wildcard route that this adds, as `routable.all('*', ...)`, runs them
  /// for every request under the controller's path that it matches, though
  /// another route of the app serves it: of a controller at `/`, every
  /// request, as the app's routes run in the order they were added. A
  /// warning is logged of one. Add a middleware meant for other routes too
  /// to the app, as with `app.all` or `app.fallback`.
  ///
  /// ```dart
  /// @override
  /// FutureOr<void> configureRoutes(Routable routable) {
  ///   routable.all('*', myMiddleware);
  /// }
  /// ```
  FutureOr<void> configureRoutes(Routable routable) {}

  /// An HTTP verb at the start of a method name, as a whole word: `putUser`
  /// and `put` match, but `posts`, `getter` and `headers` do not.
  static final RegExp _methods = RegExp(
    r'^(get|post|put|patch|delete|head)(?=[A-Z0-9_]|$)',
  );
  static final RegExp _rgxMultipleUnderscores = RegExp(r'__+');

  /// Finds the [Expose] declaration for this class.
  ///
  /// The [expose] field takes precedence over a class-level `@Expose`
  /// annotation, which is only read when reflection is enabled.
  ///
  /// If [concreteOnly] is `false`, then if there is no actual
  /// [Expose], one will be automatically created.
  Expose? findExpose(Reflector reflector, {bool concreteOnly = false}) {
    var existing =
        expose ??
        (canReflect(reflector)
            ? tryReflect(() => reflector.reflectClass(runtimeType))?.annotations
                      .map((m) => m.reflectee)
                      .firstWhere((r) => r is Expose, orElse: () => null)
                  as Expose?
            : null);
    return existing ??
        (concreteOnly
            ? null
            : Expose(
                ReCase(runtimeType.toString()).snakeCase
                    .replaceAll('_controller', '')
                    .replaceAll('_ctrl', '')
                    .replaceAll(_rgxMultipleUnderscores, '_'),
              ));
  }
}
