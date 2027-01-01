library;

import 'package:angel3_http_exception/angel3_http_exception.dart';

import 'controller.dart' show Controller;
import 'hooked_service.dart' show HookedServiceEventListener;
import 'request_context.dart';
import 'routable.dart';
import 'bad_request.dart';

/// Annotation to map middleware onto a handler: a [RequestHandler] given to a
/// route, a function given to `ioc`, a [Controller] or one of its methods, or a
/// service or one of its methods.
///
/// The [handlers] run before it, in their order, and one that throws, or does
/// not return `true`, stops the request. Of a controller, they guard what a
/// [HandlerAnnotation] in its place does, in the order the annotations are
/// written: those of a class also its subclasses, and those of a method also a
/// method that overrides it.
///
/// Of a service, those of its superclasses, and of the methods it overrides,
/// do not apply, unlike [HandlerAnnotation]s.
///
/// Annotations are read through the app's reflector: without one, they are
/// ignored.
class Middleware {
  /// The handlers to run first, in order.
  final Iterable<RequestHandler> handlers;

  /// Runs [handlers] before what it annotates.
  const Middleware(this.handlers);
}

/// An annotation that adds a middleware to the routes of the [Controller],
/// or of the controller method, that it is on, as `angel3_auth`'s
/// `@RequireRole('admin')` does; or that guards, as [Middleware] does, a
/// handler given to a route, a function given to `ioc`, or a service or one of
/// its methods.
///
/// Of a handler, its [handler] runs after the middleware of the route. One
/// given as middleware, as to `chain`, is not guarded by its annotations. Of a
/// service, it guards its routes, and the actions of `angel3_websocket`, but
/// not calls of server code. Those of a service's superclasses, and of the
/// methods it overrides, apply too.
///
/// Unlike `@Expose(middleware: [...])`, whose handlers must be constants and
/// so top-level functions, its [handler] can be built from the annotation's
/// arguments. A controller runs, before a method's handler: the middleware of
/// its class's `@Expose`, the [handler]s of its class's annotations, its
/// `middleware`, the middleware of the method's `@Expose`, then the
/// [handler]s of the method's annotations. A method's annotations add to its
/// class's, and never replace them.
///
/// Those of the class also run first on the routes the controller adds in
/// `configureRoutes`, and those of its superclasses, and of the mixins it
/// uses, on its own routes, before its own.
///
/// It guards routes: of a controller that serves methods otherwise too, only
/// if that runs the handlers itself, with [Controller.annotationHandlers], as
/// the `WebSocketController` of `angel3_websocket` does since 10.2.0, for the
/// methods of `@ExposeWs`.
///
/// Annotations are read through the reflector: without reflection, or with a
/// reflector that has no information about the controller, they are not, and
/// a reflector that reflects but does not describe the controller logs a
/// warning. Without reflection, add the middleware in `configureRoutes`.
abstract class HandlerAnnotation {
  /// Allows subclasses to be `const`, as an annotation must be.
  const HandlerAnnotation();

  /// The middleware this annotation adds.
  ///
  /// Of a method's annotation, it is read once, for the method's route. Of a
  /// class's, or a superclass's, it is read once per controller, as its
  /// `configureServer` runs, and the middleware is shared by every route it
  /// guards, of its methods and of `configureRoutes`, as `@Expose`'s
  /// middleware and [Controller.middleware] are. A middleware that keeps
  /// state of its own, as a counter of requests, keeps it across those
  /// routes: one that should keep it per route keys it by the request, as its
  /// `uri`.
  RequestHandler get handler;
}

/// Adds hooks to a service given to `app.use`, or to one of its methods, if
/// the app's reflector describes it. The [before] hooks run before those
/// added to the `HookedService` that `app.use` returns, and those on the class before those on the method.
///
/// Those on a service do not apply to the services that extend it, nor
/// those on a method to its overrides.
class Hooks {
  /// The hooks to run before the method, or before every method of the service.
  final List<HookedServiceEventListener> before;

  /// The hooks to run after the method, or after every method of the service.
  final List<HookedServiceEventListener> after;

  /// Adds the hooks [before] and [after].
  const Hooks({this.before = const [], this.after = const []});
}

/// Specifies to NOT expose a method to the Internet, nor the methods that
/// override it, unless they have an [Expose] of their own.
class NoExpose {
  /// Use the [noExpose] constant instead, as `@noExpose`.
  const NoExpose();
}

/// Keeps a controller method from being served, as `@noExpose`; see [NoExpose].
const NoExpose noExpose = NoExpose();

/// Exposes a [Controller] or a [Controller] method to the Internet.
/// Example:
///
/// ```dart
/// @Expose('/elements')
/// class ElementController extends Controller {
///
///   @Expose('/')
///   List<Element> getList() => someComputationHere();
///
///   @Expose('/int:elementId')
///   getElement(int elementId) => someOtherComputation();
///
/// }
/// ```
class Expose {
  /// The HTTP method of the route. It is not used on a class.
  final String method;

  /// The path: of a class, where the controller is mounted, and of a method, its
  /// route within the controller.
  ///
  /// If a method's is empty, it is built of the method's name and parameters,
  /// unless it takes only the request and the response, and so is the HTTP
  /// method if the name starts with one, as `postTodo` does.
  final String path;

  /// The handlers to run before the method, or before every method of the class.
  final Iterable<RequestHandler> middleware;

  /// The name of the controller or the route, by which it can be looked up. The
  /// default is that of the class or the method.
  final String? as;

  /// The names of the method's parameters that may be missing: they are `null`
  /// then, instead of an error.
  final List<String> allowNull;

  /// Exposes a method without a [path], for the HTTP method that the constant is
  /// named after.
  static const Expose get = Expose('', method: 'GET'),
      post = Expose('', method: 'POST'),
      patch = Expose('', method: 'PATCH'),
      put = Expose('', method: 'PUT'),
      delete = Expose('', method: 'DELETE'),
      head = Expose('', method: 'HEAD');

  /// Exposes a class or a method at [path].
  const Expose(
    this.path, {
    this.method = 'GET',
    this.middleware = const [],
    this.as,
    this.allowNull = const [],
  });

  /// Exposes a method without a [path], for the HTTP method [method].
  const Expose.method(
    this.method, {
    this.middleware = const [],
    this.as,
    this.allowNull = const [],
  }) : path = '';
}

/// Used to apply special dependency injections or functionality to a function parameter.
class Parameter {
  /// Inject the value of a request cookie.
  final String? cookie;

  /// Inject the value of a request header: of several of the name, their
  /// values joined with `, `.
  final String? header;

  /// Inject the value of a key from the session.
  final String? session;

  /// Inject the value of a key from the query.
  final String? query;

  /// Only execute the handler if the value of this parameter matches the given
  /// value. Of a handler with several such parameters, all must match;
  /// otherwise the request goes on to the next handler.
  final dynamic match;

  /// Specify a default value.
  final dynamic defaultValue;

  /// If `true` (default), then an error will be thrown if this parameter is not present.
  final bool required;

  /// Describes where a parameter's value comes from. Give one of [cookie],
  /// [header], [session] and [query].
  const Parameter({
    this.cookie,
    this.query,
    this.header,
    this.session,
    this.match,
    this.defaultValue,
    this.required = true,
  });

  /// Returns an error that can be thrown when the parameter is not present.
  Object? get error {
    if (cookie?.isNotEmpty == true) {
      return AngelHttpException.badRequest(
        message: 'Missing required cookie "$cookie".',
      );
    }
    if (header?.isNotEmpty == true) {
      return AngelHttpException.badRequest(
        message: 'Missing required header "$header".',
      );
    }
    if (query?.isNotEmpty == true) {
      return AngelHttpException.badRequest(
        message: 'Missing required query parameter "$query".',
      );
    }
    if (session?.isNotEmpty == true) {
      return StateError('Session does not contain required key "$session".');
    }

    return null;
  }

  /// Obtains a value for this parameter from a [RequestContext].
  dynamic getValue(RequestContext req) {
    if (cookie?.isNotEmpty == true) {
      for (var c in req.cookies) {
        if (c.name == cookie) return c.value;
      }
      return defaultValue;
    }
    if (header?.isNotEmpty == true) {
      // There may be several, which are one list.
      return req.headers?[header!]?.join(', ') ?? defaultValue;
    }
    if (session?.isNotEmpty == true) {
      return req.session?[session] ?? defaultValue;
    }
    if (query?.isNotEmpty == true) {
      return readClientInput(
            'query string',
            () => req.uri?.queryParameters[query],
          ) ??
          defaultValue;
    }
    return defaultValue;
  }
}

/// Shortcut for declaring a request header [Parameter].
class Header extends Parameter {
  /// Injects the request header [header].
  const Header(String header, {super.match, super.defaultValue, super.required})
    : super(header: header);
}

/// Shortcut for declaring a request session [Parameter].
class Session extends Parameter {
  /// Injects the value of the key [session] of the session.
  const Session(
    String session, {
    super.match,
    super.defaultValue,
    super.required,
  }) : super(session: session);
}

/// Shortcut for declaring a request query [Parameter].
class Query extends Parameter {
  /// Injects the query parameter [query].
  const Query(String query, {super.match, super.defaultValue, super.required})
    : super(query: query);
}

/// Shortcut for declaring a request cookie [Parameter].
class CookieValue extends Parameter {
  /// Injects the value of the request cookie [cookie].
  const CookieValue(
    String cookie, {
    super.match,
    super.defaultValue,
    super.required,
  }) : super(cookie: cookie);
}
