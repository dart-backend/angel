import 'package:angel3_container/angel3_container.dart';

import '../util.dart';
import 'hooked_service.dart' show HookedService;
import 'metadata.dart';
import 'routable.dart' show RequestHandler;
import 'security.dart';
import 'server.dart' show Angel;
import 'service.dart' show Service;

/// The handlers of the [HandlerAnnotation]s and the [Middleware]s among
/// [annotations], in their order.
List<RequestHandler> handlersOfAnnotations(
  Iterable<ReflectedInstance> annotations,
) => [
  for (var annotation in annotations)
    ...switch (annotation.reflectee) {
      HandlerAnnotation a => [a.handler],
      Middleware m => m.handlers,
      _ => const <RequestHandler>[],
    },
];

/// The annotations of the class of [classMirror], after those of its
/// superclasses, farthest first: an annotation of a superclass applies to
/// its subclasses, once. Those of the superclasses that [reflector] does
/// not describe, as a generic or a private base controller under a
/// `StaticReflector`, are the [ReflectedClass.inheritedAnnotations], first.
List<ReflectedInstance> classAnnotations(
  Reflector reflector,
  ReflectedClass classMirror,
) {
  var seen = <Object?>{};
  return [
    ...classMirror.inheritedAnnotations,
    for (var base in superclassesOf(reflector, classMirror))
      ...base.annotations,
    ...classMirror.annotations,
  ].where((a) => seen.add(a.reflectee)).toList();
}

/// The superclasses, and mixins, of [classMirror] that [reflector] describes,
/// farthest first.
List<ReflectedClass> superclassesOf(
  Reflector reflector,
  ReflectedClass classMirror,
) => [
  for (var type in classMirror.supertypes.reversed)
    ?tryReflect(() => reflector.reflectClass(type)),
];

/// The annotations of the method [name], of [function], after those of the
/// methods of the superclasses [supers] (farthest first) it overrides: an
/// annotation of an overridden method applies to its override, once. Those of
/// the superclasses that the reflector does not describe, as a generic or a
/// private base controller under a `StaticReflector`, are the
/// [ReflectedFunction.inheritedAnnotations], first.
List<ReflectedInstance> methodAnnotations(
  String name,
  ReflectedFunction function,
  List<ReflectedClass> supers,
) {
  var seen = <Object?>{};
  return [
    ...function.inheritedAnnotations,
    for (var base in supers)
      for (var overridden in base.declarations)
        if (overridden.name == name && !overridden.isStatic)
          ...?overridden.function?.annotations,
    ...function.annotations,
  ].where((a) => seen.add(a.reflectee)).toList();
}

/// What [handlersOfFunction] has read of a function.
class _Read {
  /// The handlers of its annotations, once a reflector has found any.
  List<RequestHandler> handlers = const [];

  /// The last reflector that found none, checked first, as most apps have one.
  Reflector? lastNone;

  /// All the reflectors that found none.
  final Set<Reflector> noneBy = Set.identity();
}

/// What [handlersOfFunction] has read, of each function: in one lookup, as it
/// is made of each route that a request matches.
final Expando<_Read> _read = Expando('annotationHandlers');

/// The handlers of the annotations of [function], a handler of a route or a
/// function given to `ioc`, as far as [reflector] describes it.
///
/// They are read once, and are the same ones each time, so that
/// [withAnnotationHandlers] knows those that a route has already.
List<RequestHandler> handlersOfFunction(
  Function function,
  Reflector reflector,
) {
  if (!canReflect(reflector)) return const [];
  var read = _read[function] ??= _Read();
  if (identical(read.lastNone, reflector) || read.handlers.isNotEmpty) {
    return read.handlers;
  }
  if (!read.noneBy.contains(reflector)) {
    var mirror = tryReflect(() => reflector.reflectFunction(function));
    read.handlers = handlersOfAnnotations(mirror?.annotations ?? const []);
    if (read.handlers.isNotEmpty) return read.handlers;
    read.noneBy.add(reflector);
  }
  read.lastNone = reflector;
  return const [];
}

/// The reflectors of each app whose routes are optimized, and so fixed: see
/// [reflectorsOf].
final Expando<List<Reflector>> _reflectors = Expando('reflectors');

/// The reflectors that may describe a handler of a route that [app] serves:
/// its own, then those of the apps mounted on it, at any depth, whose routes
/// it serves too, each once, without those that cannot reflect.
List<Reflector> reflectorsOf(Angel app) {
  // Until then, an app may still be mounted, also on a router of the user's
  // own, which tells no app of it.
  var fixed = !identical(app.optimizedRouter, app);
  if (fixed) {
    if (_reflectors[app] case var reflectors?) return reflectors;
  }
  var reflectors = Set<Reflector>.identity();
  var seen = Set<Angel>.identity();
  void visit(Angel app) {
    if (!seen.add(app)) return;
    if (canReflect(app.container.reflector)) {
      reflectors.add(app.container.reflector);
    }
    app.children.forEach(visit);
  }

  visit(app);
  var result = List<Reflector>.unmodifiable(reflectors);
  if (fixed) _reflectors[app] = result;
  return result;
}

/// The handlers of the annotations of [function], as [handlersOfFunction]
/// gives them, as far as any of [reflectors] describes it, or one has before.
List<RequestHandler> handlersOfServed(
  Function function,
  List<Reflector> reflectors,
) {
  var read = _read[function];
  if (read != null && read.handlers.isNotEmpty) return read.handlers;
  for (var reflector in reflectors) {
    var handlers = handlersOfFunction(function, reflector);
    if (handlers.isNotEmpty) return handlers;
  }
  return const [];
}

/// The function that each handler of `ioc` runs.
final Expando<Function> iocFunctions = Expando('ioc');

/// The handlers that a route of [handler] runs just before it, those of its
/// annotations.
///
/// One of `ioc` runs those of its function itself, and is tagged with their
/// [SecurityRequirement]s, so that documents of the API list them.
List<RequestHandler> handlersOfRoute(
  RequestHandler handler,
  Reflector reflector,
) {
  if (iocFunctions[handler] case var function?) {
    for (var guard in handlersOfFunction(function, reflector)) {
      for (var requirement in SecurityRequirement.of(guard)) {
        requirement.tag(handler);
      }
    }
  }
  return handlersOfFunction(handler, reflector);
}

/// [handlers], of a route, with those of the annotations of the last, which
/// answers it, just before it, unless they are there: a route added to a
/// router that has no reflector, as a `Routable()` mounted on an app, is added
/// without them. [reflectors] are those of the app that serves it (see
/// [reflectorsOf]), as the router may be mounted on an app mounted on that.
List<RequestHandler> withAnnotationHandlers(
  List<RequestHandler> handlers,
  List<Reflector> reflectors,
) {
  if (handlers.isEmpty) return handlers;
  var guards = handlersOfServed(handlers.last, reflectors);
  if (guards.isEmpty) return handlers;
  var start = handlers.length - 1 - guards.length;
  var there = start >= 0;
  for (var i = 0; there && i < guards.length; i++) {
    there = identical(handlers[start + i], guards[i]);
  }
  if (there) return handlers;
  return [...handlers.take(handlers.length - 1), ...guards, handlers.last];
}

/// The service that each one made by [Service.map] maps.
final Expando<Service> mappedServices = Expando('map');

/// [service], and the services it wraps, as a [HookedService] or one made by
/// [Service.map] does, outermost first.
Iterable<Service> layersOf(Service service) sync* {
  Service? layer = service;
  while (layer != null) {
    yield layer;
    layer = layer is HookedService ? layer.inner : mappedServices[layer];
  }
}

/// The handlers of the annotations of [service], or of its [method], and of
/// the services it wraps (see [layersOf]): see [Service.annotationHandlers].
List<RequestHandler> handlersOfService(
  Service service,
  Reflector reflector, {
  String? method,
}) {
  if (!canReflect(reflector)) return const [];
  return [
    for (var layer in layersOf(service))
      ...handlersOfAnnotations(_serviceAnnotations(layer, reflector, method)),
  ];
}

/// Those of the [HandlerAnnotation]s of [service], or of its [method], and of
/// what it inherits or overrides, and of its own [Middleware]s.
Iterable<ReflectedInstance> _serviceAnnotations(
  Service service,
  Reflector reflector,
  String? method,
) {
  var clazz = tryReflect(() => reflector.reflectClass(service.runtimeType));
  List<ReflectedInstance> all, own;
  if (method == null) {
    if (clazz == null) return const [];
    own = clazz.annotations;
    all = classAnnotations(reflector, clazz);
  } else {
    var supers = clazz == null
        ? const <ReflectedClass>[]
        : superclassesOf(reflector, clazz);
    Function tearOff = switch (method) {
      'index' => service.index,
      'read' => service.read,
      'create' => service.create,
      'modify' => service.modify,
      'update' => service.update,
      'remove' => service.remove,
      _ => throw ArgumentError.value(method, 'method', 'not of a service'),
    };
    // Of the tear-off, or else, as with generated reflection data, which
    // cannot describe one, of the nearest class that declares the method.
    var function = tryReflect(() => reflector.reflectFunction(tearOff));
    for (var c in [?clazz, ...supers.reversed]) {
      if (function != null) break;
      for (var declaration in c.declarations) {
        if (declaration.name == method && !declaration.isStatic) {
          function ??= declaration.function;
        }
      }
    }
    if (function == null) return const [];
    own = function.annotations;
    all = methodAnnotations(method, function, supers);
  }
  var middleware = {
    for (var a in own)
      if (a.reflectee is Middleware) a.reflectee,
  };
  return all.where(
    (a) => a.reflectee is HandlerAnnotation || middleware.contains(a.reflectee),
  );
}
