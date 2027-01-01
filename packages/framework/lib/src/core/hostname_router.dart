import 'dart:async';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_http_exception/angel3_http_exception.dart';
import 'package:angel3_route/angel3_route.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';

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
/// Its apps start and stop with the app it routes the requests of, which is
/// known once that has started with [handleRequest] as a handler of a route, or
/// else, as if a function calls it, on the first request or by [start]: the
/// `startupHooks` of each run on the first request for its hostname, or, with
/// [start], before the server serves, and it is stopped, with its
/// `shutdownHooks` and its services, as that app's shutdown hooks run, also if
/// no request was for it; one of several such apps, with the last. An app that is started already, as by a driver of its own, is left to what
/// started it, and once that has closed it, its requests are answered with a
/// `503`.
///
/// A request waits while its app is created and starts, for at most 10 seconds
/// in all, after which it is answered with a `503`: a startup hook may wait for that answer.
class HostnameRouter {
  final Map<Pattern, Angel> _apps = {};
  final Map<Pattern, FutureOr<Angel> Function()> _creators = {};
  final Map<Pattern, Future<_Outcome<Angel>>> _pending = {};
  final List<Pattern> _patterns = [];

  /// The zone this was made in, where apps are created and started: not in the
  /// zone of the request that is the first to need one, which would get the
  /// errors of what a startup hook leaves running.
  final Zone _zone = Zone.current;

  /// The apps whose requests this routes, as far as is known.
  final Set<Angel> _mains = Set.identity();

  /// The routers in use, by which those of an app's routes are found: a handler
  /// does not tell what it is a method of.
  static final List<WeakReference<HostnameRouter>> _routers = [];

  /// Creates a router of [apps], and of the apps that [creators] make, each on
  /// the first request for its hostname, and again on the first one after that
  /// app has closed, as with the app that used this router before another.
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
    _routers
      ..removeWhere((router) => router.target == null)
      ..add(WeakReference(this));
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

  /// The app for [pattern], if there is one for the requests of [main]: not one
  /// that has closed, if a creator can make another, unless [main] closes too.
  Angel? _currentApp(Pattern pattern, Angel? main) {
    var app = _apps[pattern];
    if (app != null &&
        app.isClosing &&
        _creators.containsKey(pattern) &&
        !(main?.isClosing ?? false)) {
      _apps.remove(pattern);
      return null;
    }
    return app;
  }

  /// Returns the app for [pattern], creating it at most once even when
  /// several requests arrive before the first creation finishes.
  Future<Angel> _appFor(Pattern pattern, _Wait wait, Angel? main) async {
    var app = _currentApp(pattern, main);
    if (app != null) return app;
    // Nothing would stop it.
    if (main?.isClosing ?? false) throw AngelHttpException.unavailable();
    // Block body: returning the removed future from whenComplete would make
    // the future wait on itself.
    var pending = _pending[pattern] ??=
        _run(_zone, () async {
          var app = await _creators[pattern]!();
          await _noteCreated(app);
          return app;
        }).whenComplete(() {
          _pending.remove(pattern);
        });
    var created = await pending;
    return _apps[pattern] = created.valueFor(
      wait,
      main?.logger,
      'Failed to create an app of a HostnameRouter',
    );
  }

  /// Has [app], which a creator made, stop with the apps that use this router.
  Future<void> _noteCreated(Angel app) async {
    if (_mains.isEmpty) return;
    for (var main in List.of(_mains)) {
      _claim(app, main);
    }
    // They may all have closed meanwhile.
    await _stopUnused(app);
  }

  /// Notes that this routes the requests of [main], with which its apps stop.
  void _attach(Angel main) {
    if (main.isClosing || !_mains.add(main)) return;
    _mains.removeWhere((other) => other.isClosing);
    // Also if it has no app yet, as one may be created while that app closes.
    _hostedOf(main);
    for (var app in List.of(_apps.values)) {
      _claim(app, main);
    }
  }

  /// Notes the routers that are handlers of the routes of [app], or of the apps
  /// of those in turn, as routing the requests of [main]: [app] itself, or the
  /// app that routes to it.
  @internal
  static void attachRouters(Angel app, Angel main) {
    var routers = [for (var router in _routers) ?router.target];
    if (routers.isEmpty) return;
    var handlers = {for (var route in app.routes) ...route.handlers};
    for (var router in routers) {
      // Equal, though not identical, for the same router.
      if (handlers.contains(router.handleRequest)) router._attach(main);
    }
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

  /// The apps whose routers have an app, which it stops with the last of.
  static final Expando<Set<_Hosted>> _claims = Expando('claims');

  /// Has [app] stop with [main], if no other needs it then.
  static void _claim(Angel app, Angel main) {
    if (identical(app, main) || _isServedByHand(app)) return;
    var hosted = _hostedOf(main);
    // If it closes already, it is not to stop it.
    if (!hosted.isHooked || hosted.isStopped) return;
    if (!hosted.claimed.add(app)) return;
    (_claims[app] ??= Set.identity()).add(hosted);
    attachRouters(app, main);
  }

  /// The [_Hosted] of [main], which stops as the shutdown hooks of it run.
  static _Hosted _hostedOf(Angel main) {
    var hosted = _hosted[main] ??= _Hosted(main);
    if (!hosted.isHooked && !main.isClosing) {
      hosted.isHooked = true;
      // Not as they run for an app that stays open: [release] does it then.
      main.shutdownHooks.add((_) => main.isClosing ? hosted.stop() : null);
    }
    return hosted;
  }

  /// Stops [app], which is in no start, unless a running app may yet need it, or
  /// something else stops it.
  static Future<void> _stopUnused(Angel app) async {
    if (app.isStarted ||
        app.isClosing ||
        _isServedByHand(app) ||
        _usersOf(app).isNotEmpty) {
      return;
    }
    await app.stop(start: null);
  }

  /// Whether [app] uses a router itself, and was neither started nor had by a
  /// router before: what handles its requests closes it.
  static bool _isServedByHand(Angel app) =>
      _hosted[app] != null && _claims[app] == null && !app.isStarted;

  /// Those of the apps whose routers have [app] that stay open, so that they may
  /// yet need it.
  static List<_Hosted> _usersOf(Angel app) => [
    for (var user in _claims[app] ?? const <_Hosted>{})
      if (_staysOpen(user.main, Set.identity()..add(app))) user,
  ];

  /// Whether [app] is open for something else than the apps [seen]: started by
  /// other than routers, as by its driver, or used by an app that stays open.
  /// Apps that route to each other do not keep each other open.
  static bool _staysOpen(Angel app, Set<Angel> seen) {
    if (app.isClosing || !seen.add(app)) return false;
    if (app.startCount > (_routerStarts[app] ?? 0)) return true;
    var users = _claims[app];
    // Of no router, and not started: its requests are handled without a server,
    // or it failed to start, which may be tried again until it is closed.
    if (users == null) return true;
    return users.any((user) => _staysOpen(user.main, seen));
  }

  /// Stops the apps that routers have for the requests of [main], which closes,
  /// unless its shutdown hooks have: a close runs none.
  @internal
  static Future<void> release(Angel main) async {
    var hosted = _hosted[main];
    if (hosted != null && !hosted.isStopped) await hosted.stop();
  }

  /// Ends [start], of [app], which a router made.
  static Future<void> _stopStarted(Angel app, AppStart start) {
    // Together, as each tells of the other what is started by a router.
    _countStart(app, -1);
    return app.stop(start: start);
  }

  /// Gives [start], of [app], to another app that may yet need it, as the one
  /// it was made for closes, so that [app] stays open. Not if no such app stays
  /// open itself, or one has a start of its own, which keeps [app] open.
  static bool _handOver(Angel app, AppStart start) {
    var others = _usersOf(app);
    if (others.isEmpty ||
        others.any(
          (other) =>
              other.started.containsKey(app) || other.starting.containsKey(app),
        )) {
      return false;
    }
    others.first.started[app] = start;
    return true;
  }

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
  Future<void> start(Angel app) {
    // Those that have closed are made again on a request.
    for (var pattern in _creators.keys) {
      _currentApp(pattern, app);
    }
    _attach(app);
    return Future.wait([
      for (var hosted in Set<Angel>.identity()..addAll(_apps.values))
        if (!_isStartedByOther(hosted))
          // In this zone, by which a startup hook is known.
          _ensureStarted(hosted, app, Zone.current, _Wait()),
    ]);
  }

  static const Duration _startLimit = Duration(seconds: 10);

  /// Whether [app] is started by something else than a router, which stops it
  /// too.
  static bool _isStartedByOther(Angel app) =>
      app.isStarted && (_routerStarts[app] ?? 0) == 0;

  /// Whether a request of [main] need not wait for a start of [app]. Not if that
  /// has closed, unless with [main], whose last requests it still handles.
  static bool _isReady(Angel app, Angel main) =>
      identical(app, main) ||
      ((_hosted[main]?.started.containsKey(app) ?? false) &&
          (!app.isClosing || main.isClosing)) ||
      (_isStartedByOther(app) && app.startInProgress == null);

  /// Starts [app], once, for the requests of [main], and stops it as the
  /// shutdown hooks of [main] run. If it fails, the next request tries again.
  static Future<void> _ensureStarted(
    Angel app,
    Angel main,
    Zone zone,
    _Wait wait,
  ) async {
    if (_isReady(app, main)) return;
    var hosted = _hostedOf(main);
    var starting = hosted.starting[app];
    if (starting == null) {
      if (_isStartedByOther(app)) {
        await app.startInProgress;
        // If it failed, this starts it.
        return _ensureStarted(app, main, zone, wait);
      }
      if (main.isClosing) throw AngelHttpException.unavailable();
      // As by a driver of its own: it cannot be started again.
      if (app.isClosing) {
        throw AngelHttpException.unavailable(message: 'The app is closed.');
      }
      _countStart(app, 1);
      starting = hosted.starting[app] = _run(zone, () async {
        try {
          AppStart start;
          try {
            start = await app.runStartupHooks();
          } catch (_) {
            _countStart(app, -1);
            if (hosted.isStopped) await _stopUnused(app);
            rethrow;
          }
          if (hosted.isStopped) {
            // It took longer than the close of the main app waited.
            if (!_handOver(app, start)) await _stopStarted(app, start);
            return false;
          }
          hosted.started[app] = start;
          return true;
        } finally {
          hosted.starting.remove(app)?.ignore();
        }
      });
    }
    var isStarted = (await starting).valueFor(
      wait,
      app.logger,
      'Failed to start an app of a HostnameRouter',
    );
    if (!isStarted) throw AngelHttpException.unavailable();
  }

  /// The app for [pattern], once it is created, and started for the requests of
  /// [main].
  Future<Angel> _startedAppFor(Pattern pattern, Angel? main, _Wait wait) async {
    var app = await _appFor(pattern, wait, main);
    if (main != null) await _ensureStarted(app, main, _zone, wait);
    return app;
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
    var main = req.app;
    if (main != null) _attach(main);
    for (var pattern in _patterns) {
      if (_matches(pattern, req.hostname)) {
        // Resolve the entire pipeline within the context of the selected app.
        var app = _currentApp(pattern, main);
        if (app == null || (main != null && !_isReady(app, main))) {
          var wait = _Wait();
          app = await _startedAppFor(pattern, main, wait).timeout(
            _startLimit,
            onTimeout: () {
              wait.isOver = true;
              throw AngelHttpException.unavailable(
                message: 'The app is still starting.',
              );
            },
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
        } catch (e) {
          res.noteFailure(e, hostedApps);
          rethrow;
        } finally {
          // A handler may also have closed the response, and then continued, or
          // failed.
          isAnswered = wasOpen && (isAnswered || !res.isOpen);
          leave(isAnswered: isAnswered);
          // Left to the app that uses this router, also if a handler failed: a
          // handler of that app may catch the error. If none does, the driver
          // has the apps that failed answer.
          if (!isAnswered) res.answeringApps = answeringApps;
        }
      }
    }

    // Otherwise, return true.
    return true;
  }
}

/// The apps that routers have for the requests of one app.
class _Hosted {
  final Angel main;

  _Hosted(this.main);

  /// Those to stop with that app, started or not.
  final Set<Angel> claimed = Set.identity();

  /// Those being started: whether they are, or were stopped again at once, as
  /// that app had closed.
  final Map<Angel, Future<_Outcome<bool>>> starting = Map.identity();
  final Map<Angel, AppStart> started = Map.identity();

  /// Whether the shutdown hook of the app, which calls [stop], is added.
  bool isHooked = false;

  bool isStopped = false;

  /// Stops the apps [started], and those [claimed] that were never started and
  /// that no app that stays open has, all at once. Those still [starting] stop once they
  /// are started, or have failed to.
  Future<void> stop() {
    isStopped = true;
    for (var app in claimed) {
      HostnameRouter._claims[app]?.remove(this);
    }
    // Before any stops, as one may have a router of its own, which is given a
    // start here.
    started.removeWhere(HostnameRouter._handOver);
    return Future.wait([
      for (var MapEntry(key: app, value: start) in started.entries)
        HostnameRouter._stopStarted(app, start),
      for (var app in claimed)
        if (!started.containsKey(app)) HostnameRouter._stopUnused(app),
    ]);
  }
}

/// What a request waits for, until the limit.
class _Wait {
  /// Whether the request is answered already, so that no one sees an error.
  bool isOver = false;
}

/// The value that an action completed with, or the error it failed with.
class _Outcome<T> {
  final T? _value;
  final Object? _error;
  final StackTrace? _stackTrace;

  _Outcome(this._value) : _error = null, _stackTrace = null;

  _Outcome.failed(Object this._error, this._stackTrace) : _value = null;

  /// Whether the error is logged, or given to one that answers with it.
  bool _isReported = false;

  /// The value, or else the error is thrown, for [wait]: if that is over, it is
  /// logged, once, as [message].
  T valueFor(_Wait wait, Logger? logger, String message) {
    var error = _error;
    if (error != null) {
      if (wait.isOver && !_isReported) {
        logger?.severe(message, error, _stackTrace);
      }
      _isReported = true;
      Error.throwWithStackTrace(error, _stackTrace!);
    }
    return _value as T;
  }
}
