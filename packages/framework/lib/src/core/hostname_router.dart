import 'dart:async';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_http_exception/angel3_http_exception.dart';
import 'package:angel3_route/angel3_route.dart';
import 'package:logging/logging.dart';

import '../util.dart';
import 'annotation_handlers.dart';
import 'env.dart';
import 'hostname_parser.dart';
import 'hosting.dart';
import 'request_context.dart';
import 'response_context.dart';
import 'routable.dart';
import 'server.dart';

/// A utility that allows requests to be handled based on their
/// origin's hostname.
///
/// For example, an application could handle example.com and api.example.com
/// separately.
///
/// The provided patterns can be any `Pattern`. If a `String` is provided, a simple
/// grammar (see [HostnameSyntaxParser]) is used to create [RegExp].
///
/// For example:
/// * `example.com` -> `/example\.com/`
/// * `*.example.com` -> `/([^$.]\.)?example\.com/`
/// * `example.*` -> `/example\./[^$]*`
/// * `example.+` -> `/example\./[^$]+`
///
/// Its apps start and stop with the app it routes the requests of: the
/// `startupHooks` of each run on the first request for its hostname, or, with
/// [start], before the server serves, and it is stopped, with its
/// `shutdownHooks` and its services, as that app's shutdown hooks run. An app
/// that is started already, as by a driver of its own, is left to what
/// started it, and once that has closed it, its requests are answered with a
/// `503`.
///
/// A request waits while its app starts, for at most 10 seconds, after which it
/// is answered with a `503`: a startup hook may wait for that answer.
class HostnameRouter {
  final Map<Pattern, Angel> _apps = {};
  final Map<Pattern, FutureOr<Angel> Function()> _creators = {};
  final Map<Pattern, Future<_Outcome<Angel>>> _pending = {};
  final List<Pattern> _patterns = [];

  /// The zone this was made in, where apps are created and started: not in the
  /// zone of the request that is the first to need one, which would get the
  /// errors of what a startup hook leaves running.
  final Zone _zone = Zone.current;

  /// Creates a router of [apps], and of the apps that [creators] make, each on
  /// the first request for its hostname.
  ///
  /// Patterns are tried in order, those of [apps] first.
  HostnameRouter({
    Map<Pattern, Angel> apps = const {},
    Map<Pattern, FutureOr<Angel> Function()> creators = const {},
  }) {
    Map<Pattern, V> parseMap<V>(Map<Pattern, V> map) {
      return map.map((p, c) {
        Pattern pp;

        if (p is String) {
          pp = HostnameSyntaxParser(p).parse();
        } else {
          pp = p;
        }

        return MapEntry(pp, c);
      });
    }

    apps = parseMap(apps);
    creators = parseMap(creators);
    var patterns = apps.keys.followedBy(creators.keys).toSet().toList();
    _apps.addAll(apps);
    _creators.addAll(creators);
    _patterns.addAll(patterns);
    // print(_creators);
  }

  /// Creates a router whose apps are made of [configurers], each on the first
  /// request for its hostname. The other arguments are those of [Angel.new], for
  /// every app.
  factory HostnameRouter.configure(
    Map<Pattern, FutureOr<void> Function(Angel)> configurers, {
    Reflector reflector = const EmptyReflector(),
    AngelEnvironment environment = angelEnv,
    Logger? logger,
    bool allowMethodOverrides = true,
    FutureOr<String> Function(dynamic)? serializer,
    ViewGenerator? viewGenerator,
  }) {
    var creators = configurers.map((p, c) {
      return MapEntry(p, () async {
        var app = Angel(
          reflector: reflector,
          environment: environment,
          logger: logger,
          allowMethodOverrides: allowMethodOverrides,
          serializer: serializer,
          viewGenerator: viewGenerator,
        );
        await app.configure(c);
        return app;
      });
    });
    return HostnameRouter(creators: creators);
  }

  /// Returns [host] without a trailing `:port`, handling IPv6 literals
  /// such as `[::1]:8080`.
  static String _stripPort(String host) {
    if (host.startsWith('[')) {
      var end = host.indexOf(']');
      return end == -1 ? host : host.substring(0, end + 1);
    }
    var colon = host.lastIndexOf(':');
    return colon == -1 ? host : host.substring(0, colon);
  }

  bool _matches(Pattern pattern, String host) {
    // `Host` usually carries a port (e.g. `example.com:8080`). Try the full
    // value first, so patterns that name a port keep working, then the bare
    // hostname.
    if (pattern.allMatches(host).isNotEmpty) return true;
    var bare = _stripPort(host);
    return bare != host && pattern.allMatches(bare).isNotEmpty;
  }

  /// Returns the app for [pattern], creating it at most once even when
  /// several requests arrive before the first creation finishes.
  Future<Angel> _appFor(Pattern pattern) async {
    var app = _apps[pattern];
    if (app != null) return app;
    // Block body: returning the removed future from whenComplete would make
    // the future wait on itself.
    var pending = _pending[pattern] ??= _run(_zone, _creators[pattern]!)
        .whenComplete(() {
          _pending.remove(pattern);
        });
    return _apps[pattern] = (await pending).value;
  }

  /// Runs [action] in [zone]. The future never fails, as an error would not
  /// reach the requests in other error zones that wait for it.
  static Future<_Outcome<T>> _run<T>(
    Zone zone,
    FutureOr<T> Function() action,
  ) => zone.run(
    () => Future.sync(action).then(
      _Outcome.new,
      onError: (Object e, StackTrace st) => _Outcome<T>.failed(e, st),
    ),
  );

  /// The apps that a router has started, of each app whose requests it routes.
  static final Expando<_Hosted> _hosted = Expando('hosted');

  /// How many starts of an app are of routers: those in progress, and those
  /// that are not stopped.
  static final Expando<int> _routerStarts = Expando('router starts');

  static void _countStart(Angel app, int change) =>
      _routerStarts[app] = (_routerStarts[app] ?? 0) + change;

  /// Starts the apps that this was given, not those of `creators`, for the
  /// requests of [app], before it serves:
  ///
  /// ```dart
  /// app.startupHooks.add(router.start);
  /// app.fallback(router.handleRequest);
  /// ```
  ///
  /// Without it, each starts on the first request for its hostname. One that
  /// something else starts, as a driver of its own, is not waited for here, as
  /// its startup hooks may wait for [app] to serve: the requests for it wait.
  Future<void> start(Angel app) => Future.wait([
    for (var hosted in Set<Angel>.identity()..addAll(_apps.values))
      if (!_isStartedByOther(hosted))
        // In this zone, by which a startup hook is known.
        _ensureStarted(hosted, app, Zone.current),
  ]);

  static const Duration _startLimit = Duration(seconds: 10);

  /// Whether [app] is started by something else than a router, which stops it
  /// too.
  static bool _isStartedByOther(Angel app) =>
      app.isStarted && (_routerStarts[app] ?? 0) == 0;

  /// Whether a request of [main] need not wait for a start of [app].
  static bool _isReady(Angel app, Angel main) =>
      identical(app, main) ||
      (_hosted[main]?.started.containsKey(app) ?? false) ||
      (_isStartedByOther(app) && app.startInProgress == null);

  /// Starts [app], once, for the requests of [main], and stops it as the
  /// shutdown hooks of [main] run. If it fails, the next request tries again.
  static Future<void> _ensureStarted(Angel app, Angel main, Zone zone) async {
    if (_isReady(app, main)) return;
    var hosted = _hosted[main] ??= _Hosted();
    var starting = hosted.starting[app];
    if (starting == null) {
      if (_isStartedByOther(app)) {
        await app.startInProgress;
        // If it failed, this starts it.
        return _ensureStarted(app, main, zone);
      }
      if (main.isClosing) throw AngelHttpException.unavailable();
      // As by a driver of its own: it cannot be started again.
      if (app.isClosing) {
        throw AngelHttpException.unavailable(message: 'The app is closed.');
      }
      if (!hosted.isHooked) {
        hosted.isHooked = true;
        main.shutdownHooks.add((_) => hosted.stop());
      }
      _countStart(app, 1);
      starting = hosted.starting[app] = _run(zone, () async {
        try {
          var start = await app.runStartupHooks();
          if (hosted.isStopped) {
            // It took longer than the close of the main app waited.
            await app.stop(start: start);
            throw AngelHttpException.unavailable();
          }
          hosted.started[app] = start;
        } catch (_) {
          _countStart(app, -1);
          rethrow;
        } finally {
          hosted.starting.remove(app)?.ignore();
        }
      });
    }
    (await starting).value;
  }

  /// Attempts to handle a request, according to its hostname.
  ///
  /// The handlers of its app use the views, named routes, controllers,
  /// serializer and encoders of that app, and what is registered in its
  /// container, or, where it has none, those of the app that uses this router.
  /// If one of them answers, the [Angel.responseFinalizers] of its app run
  /// before those of the other app, and if one throws, the
  /// [Angel.errorHandler] of its app, if it has one, answers.
  ///
  /// If none is matched, then `true` is returned.
  /// Also returns `true` if all of the sub-app's handlers returned
  /// `true`.
  Future<bool> handleRequest(RequestContext req, ResponseContext res) async {
    for (var pattern in _patterns) {
      if (_matches(pattern, req.hostname)) {
        // Resolve the entire pipeline within the context of the selected app.
        var app = await _appFor(pattern);
        if (req.app case var main? when !_isReady(app, main)) {
          await _ensureStarted(app, main, _zone).timeout(
            _startLimit,
            onTimeout: () => throw AngelHttpException.unavailable(
              message: 'The app is still starting.',
            ),
          );
        }

        var r = app.optimizedRouter;
        var resolved = resolveRequest(
          r,
          req.path == '/' ? '' : req.path,
          req.method,
          strip: false,
        );
        for (var result in resolved) {
          req.params.addAll(result.allParams);
        }
        var pipeline = MiddlewarePipeline<RequestHandler>(resolved);
        // print('Pipeline: $pipeline');
        var reflectors = reflectorsOf(app);
        var handlers = [
          for (var result in pipeline.routingResults)
            ...withAnnotationHandlers(result.allHandlers, reflectors),
        ];
        // For the functions given to `ioc`, wherever they run: the app of
        // the request stays the one that serves this router, whose reflectors
        // may not describe them.
        hostFor(req, reflectors);
        var answeringApps = res.answeringApps;
        // One closed before is not of this app, whatever its handlers do.
        var wasOpen = res.isOpen;
        var leave = enterApp(app, req, res);
        var hostedApps = res.answeringApps = res.hostedApps;
        var isAnswered = false;
        try {
          for (var handler in handlers) {
            // print(handler);
            // Avoid stack overflow.
            if (handler == handleRequest) {
              continue;
            } else if (!await app.executeHandler(handler, req, res)) {
              // print('$handler TERMINATED');
              isAnswered = true;
              return false;
            } else {
              // print('$handler CONTINUED');
            }
          }
          // Left to the app that uses this router.
          if (res.isOpen) res.answeringApps = answeringApps;
        } catch (e) {
          res.noteFailure(e, hostedApps);
          rethrow;
        } finally {
          // A handler may also have closed the response, and then continued, or
          // failed.
          leave(isAnswered: wasOpen && (isAnswered || !res.isOpen));
          if (!wasOpen) res.answeringApps = answeringApps;
        }
      }
    }

    // Otherwise, return true.
    return true;
  }
}

/// The apps that routers have started for the requests of one app.
class _Hosted {
  final Map<Angel, Future<_Outcome<void>>> starting = Map.identity();
  final Map<Angel, AppStart> started = Map.identity();

  /// Whether the shutdown hook of the app, which calls [stop], is added.
  bool isHooked = false;

  bool isStopped = false;

  /// Stops the apps [started], all at once. Those still [starting] stop once
  /// they are started.
  Future<void> stop() {
    isStopped = true;
    for (var app in started.keys) {
      HostnameRouter._countStart(app, -1);
    }
    return Future.wait([
      for (var MapEntry(key: app, value: start) in started.entries)
        app.stop(start: start),
    ]);
  }
}

/// The value that an action completed with, or the error it failed with.
class _Outcome<T> {
  final T? _value;
  final Object? _error;
  final StackTrace? _stackTrace;

  _Outcome(this._value) : _error = null, _stackTrace = null;

  _Outcome.failed(Object this._error, this._stackTrace) : _value = null;

  T get value {
    var error = _error;
    if (error != null) Error.throwWithStackTrace(error, _stackTrace!);
    return _value as T;
  }
}
