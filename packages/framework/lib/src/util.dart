import 'dart:async';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_route/angel3_route.dart';
import 'package:angel3_route/string_util.dart';
import 'package:logging/logging.dart';

/// Matches the slashes at the start and the end of a path.
final RegExp straySlashes = RegExp(r'(^/+)|(/+$)');

/// A [Future] that is complete already, unlike one of `Future.value()`,
/// which completes in a microtask of its own. A callback of `then` that
/// returns it costs no more microtasks.
Future<void> completed() => (Completer<void>.sync()..complete()).future;

/// Returns `true` if [reflector] can perform reflection.
///
/// [ThrowingReflector] (the default for `Angel()`) means reflection is
/// disabled, e.g. in AOT-compiled apps where `dart:mirrors` is unavailable.
bool canReflect(Reflector? reflector) =>
    reflector != null && reflector is! ThrowingReflector;

/// The zone value, of a call of `Angel.close`, of the function with which a
/// `HookedService` closes the service it wraps, so that the call closes that
/// once, though several wrap it.
final Object closeInnerZoneKey = Object();

/// The classes [warnIfUndescribed] has warned about, by reflector.
final Expando<Set<Type>> _warnedUndescribed = Expando('undescribed');

/// Logs a warning to [logger], once per [reflector] and [type], when
/// [reflector] reflects (see [canReflect]) but has no information about
/// [type], as a [StaticReflector] has none about a class that is not
/// `@injectable`: then the [annotations] of [type] and of its methods (e.g.
/// `@Middleware`, which may guard it) are ignored without it.
///
/// Not for [skip], classes known to carry none, nor for an [EmptyReflector],
/// which describes nothing by design.
void warnIfUndescribed(
  Reflector reflector,
  Type type,
  Logger logger,
  String annotations, {
  Set<Type> skip = const {},
}) {
  if (!canReflect(reflector) ||
      reflector is EmptyReflector ||
      skip.contains(type)) {
    return;
  }
  if (tryReflect(() => reflector.reflectClass(type)) != null) return;
  var warned = _warnedUndescribed[reflector] ??= {};
  if (!warned.add(type)) return;
  logger.warning(
    'The reflector has no information about $type, so its $annotations, and '
    'those of its methods, are ignored. With a StaticReflector, mark $type '
    '@injectable and pass its reflection data to StaticReflector.combine.',
  );
}

/// Runs [reflect], or returns `null` when the reflector has no information
/// about what it reflects upon, as a [StaticReflector] or a generated
/// reflector may not for every type and function.
T? tryReflect<T>(T? Function() reflect) {
  try {
    return reflect();
  } on ArgumentError {
    return null;
  } on UnsupportedError {
    return null;
  }
}

/// The URI of a request whose target was parsed as [uri].
///
/// A target that starts with `//`, as `//a/b`, is a path (RFC 9112), but is
/// parsed as a URI of the host `a`: without this, it would be a request for
/// `/b`, past what a proxy in front of the app allows or denies.
Uri originUri(Uri uri) {
  if (uri.hasScheme || !uri.hasAuthority) return uri;
  var parsed = Uri.tryParse('http://localhost$uri');
  if (parsed == null) return uri;
  return Uri(path: parsed.path, query: parsed.hasQuery ? parsed.query : null);
}

/// Whether a request of [method] may have the target [uri]: a path that starts
/// with `/`, a URL with a host, or the `*` of `OPTIONS` (RFC 9112, section 3.2).
/// An empty path is accepted too, for the root.
///
/// Another, as `admin`, is not to be taken for `/admin`, past what a proxy in
/// front of the app allows or denies.
bool isValidTarget(Uri uri, String method) =>
    !uri.hasScheme && (uri.path.isEmpty || uri.path.startsWith('/')) ||
    uri.hasScheme && uri.host.isNotEmpty ||
    uri.path == '*' && method == 'OPTIONS';

/// The path that a request for [path] is routed by: without its slashes at the
/// start and the end, or `/`. One that starts with several slashes is left as
/// it is, as it is not that of the route it would be without them; see
/// [isUnroutable].
String routedPath(String path) {
  var stripped = stripStraySlashes(path);
  if (stripped.isEmpty) return '/';
  return path.startsWith('//') ? path : stripped;
}

/// Whether no route, nor a fallback, is given [path], a [routedPath].
bool isUnroutable(String path) => path.startsWith('//');

/// Resolves [path] for a request with the given HTTP [method].
///
/// A `HEAD` request with no explicit `HEAD` route is resolved as `GET`
/// when a `GET` route matches, so every `GET` route also answers `HEAD`
/// (RFC 9110). Routes for any method (such as fallbacks) match both, which
/// is why the answering route's method is checked rather than emptiness.
///
/// Unless [cached], the router's cache (see [Router.enableCache]) is not
/// used: for a caller with a cache of its own in front of it.
List<RoutingResult<T>> resolveRequest<T>(
  Router<T> router,
  String path,
  String method, {
  bool strip = true,
  bool cached = true,
}) {
  List<RoutingResult<T>> resolve(String m) {
    if (cached) {
      return router.resolveAbsolute(path, method: m, strip: strip).toList();
    }
    var out = <RoutingResult<T>>[];
    router.resolve(path, path, out, method: m, strip: strip);
    return out;
  }

  bool answeredBy(List<RoutingResult<T>> results, String m) =>
      results.any((r) => r.deepest.shallowRoute.method == m);

  var resolved = resolve(method);
  if (method != 'HEAD' || answeredBy(resolved, 'HEAD')) return resolved;

  var asGet = resolve('GET');
  return answeredBy(asGet, 'GET') ? asGet : resolved;
}
