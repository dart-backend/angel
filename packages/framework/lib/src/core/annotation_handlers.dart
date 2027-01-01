import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_route/angel3_route.dart' show Router;

import '../util.dart';
import 'hooked_service.dart' show HookedService;
import 'metadata.dart';
import 'request_context.dart' show RequestContext;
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

/// The reflectors of each app, as [reflectorsOf] found them, with the
/// [Router.changeCount] they hold for.
final Expando<(int, List<Reflector>)> _reflectors = Expando('reflectors');

/// The reflectors that may describe a handler of a route that [app] serves:
/// its own, then those of the apps mounted on it, at any depth, whose routes
/// it serves too, each once, without those that cannot reflect.
///
/// They are found again only once a route has been added to a router, as an
/// app may be mounted on one of the user's own, which tells no app of it.
List<Reflector> reflectorsOf(Angel app) {
  var changes = Router.changeCount;
  if (_reflectors[app] case (var at, var reflectors) when at == changes) {
    return reflectors;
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
  _reflectors[app] = (changes, result);
  return result;
}

/// The reflectors of the apps that a `HostnameRouter` has run for each
/// request, whose [RequestContext.app] stays the one that serves the router.
final Expando<List<Reflector>> _hostedReflectors = Expando('hosted');

/// Notes that a `HostnameRouter` runs an app of [reflectors] for [req], for
/// [reflectorsOfRequest]. They stay, for what runs once the handlers have
/// returned, as the actions of a WebSocket.
void hostFor(RequestContext req, List<Reflector> reflectors) {
  _hostedReflectors[req] = [...reflectors, ...?_hostedReflectors[req]];
  reflectWith(req, reflectors);
}

/// Has the container of [req] construct the types that only [reflectors], of
/// the apps that serve it, describe.
void reflectWith(RequestContext req, List<Reflector> reflectors) {
  var container = req.container;
  if (container == null) return;
  for (var reflector in reflectors) {
    if (!identical(reflector, container.reflector)) {
      container.addReflector(reflector);
    }
  }
}

/// How the first of [reflectors] that can describes [function], if any. An
/// [EmptyReflector] cannot: it gives one without parameters for each.
ReflectedFunction? describe(Function function, List<Reflector> reflectors) {
  for (var reflector in reflectors) {
    if (reflector is EmptyReflector) continue;
    if (tryReflect(() => reflector.reflectFunction(function)) case var found?) {
      return found;
    }
  }
  return null;
}

/// The reflectors that may describe a function that runs for [req]: those of
/// the app that serves it (see [reflectorsOf]), and of the apps that a
/// `HostnameRouter` has run for it.
List<Reflector> reflectorsOfRequest(RequestContext req) {
  var reflectors = reflectorsOf(req.app!);
  var hosted = _hostedReflectors[req];
  return hosted == null ? reflectors : [...hosted, ...reflectors];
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

/// What each service made by [Service.map] maps.
final Expando<MappedSource> mappedServices = Expando('map');

/// The [service] that one made by [Service.map] calls.
class MappedSource<Id, Data> {
  /// The service mapped, wrapped in a [HookedService] once [addHooks] has
  /// found [Hooks] on it.
  Service<Id, Data> service;

  /// Marks a service mapped from [service].
  MappedSource(this.service);

  /// Adds the [Hooks] of the service mapped, which see its own data, not that
  /// it is mapped to: see [HookedService.addHooks].
  void addHooks(Angel app) {
    if (service is! HookedService &&
        _hasHooks(service, app.container.reflector)) {
      service = HookedService<Id, Data, Service<Id, Data>>(service);
    }
    addHooksOf(service, app);
  }
}

/// Adds the [Hooks] of the services that [service] wraps (see [layersOf]).
void addHooksOf(Service service, Angel app) {
  if (service is HookedService) {
    service.addHooks(app);
  } else {
    mappedServices[service]?.addHooks(app);
  }
}

/// Whether [service] is, or maps, a [HookedService], whose hooks see the
/// request of a call if it is passed on to them.
bool reachesHooks(Service service) {
  Service? layer = service;
  while (layer != null) {
    if (layer is HookedService) return true;
    layer = mappedServices[layer]?.service;
  }
  return false;
}

/// The [Hooks] on the class of [service], or on its [method], in their order.
List<Hooks> hooksOf(Service service, Reflector reflector, {String? method}) {
  if (!canReflect(reflector)) return const [];
  var clazz = tryReflect(() => reflector.reflectClass(service.runtimeType));
  var annotations = method == null
      ? clazz?.annotations
      : _serviceMethod(service, reflector, method, [
          ?clazz,
          if (clazz != null) ...superclassesOf(reflector, clazz).reversed,
        ])?.annotations;
  return [
    for (var annotation in annotations ?? const <ReflectedInstance>[])
      if (annotation.reflectee case Hooks hooks) hooks,
  ];
}

bool _hasHooks(Service service, Reflector reflector) =>
    hooksOf(service, reflector).isNotEmpty ||
    serviceMethods.any(
      (method) => hooksOf(service, reflector, method: method).isNotEmpty,
    );

/// The methods of a service, which are routed to.
const serviceMethods = [
  'index',
  'read',
  'create',
  'modify',
  'update',
  'remove',
];

/// The method [name] of [service], as [reflector] describes it, whose class
/// and superclasses are [classes], nearest first.
ReflectedFunction? _serviceMethod(
  Service service,
  Reflector reflector,
  String name,
  List<ReflectedClass> classes,
) {
  Function tearOff = switch (name) {
    'index' => service.index,
    'read' => service.read,
    'create' => service.create,
    'modify' => service.modify,
    'update' => service.update,
    'remove' => service.remove,
    _ => throw ArgumentError.value(name, 'method', 'not of a service'),
  };
  // Of the tear-off, or else, as with generated reflection data, which
  // cannot describe one, of the nearest class that declares the method.
  var function = tryReflect(() => reflector.reflectFunction(tearOff));
  if (function != null) return function;
  for (var c in classes) {
    for (var declaration in c.declarations) {
      if (declaration.name == name && !declaration.isStatic) {
        if (declaration.function case var function?) return function;
      }
    }
  }
  return null;
}

/// [service], and the services it wraps, as a [HookedService] or one made by
/// [Service.map] does, outermost first.
Iterable<Service> layersOf(Service service) sync* {
  Service? layer = service;
  while (layer != null) {
    yield layer;
    layer = layer is HookedService
        ? layer.inner
        : mappedServices[layer]?.service;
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
    var function = _serviceMethod(service, reflector, method, [
      ?clazz,
      ...supers.reversed,
    ]);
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
