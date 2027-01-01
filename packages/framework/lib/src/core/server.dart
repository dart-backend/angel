library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_http_exception/angel3_http_exception.dart';
import 'package:angel3_route/angel3_route.dart';
import 'package:belatuk_combinator/belatuk_combinator.dart';
import 'package:http_parser/http_parser.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:mime/mime.dart';
import 'package:tuple/tuple.dart';

import '../util.dart';
import 'annotation_handlers.dart';
import 'controller.dart';
import 'env.dart';
import 'hooked_service.dart';
import 'hostname_router.dart';
import 'request_context.dart';
import 'response_context.dart';
import 'routable.dart';
import 'service.dart';

//final RegExp _straySlashes = RegExp(r'(^/+)|(/+$)');

/// A function that configures an [Angel] server.
typedef AngelConfigurer = FutureOr<void> Function(Angel app);

/// A function that asynchronously generates a view from the given path and data.
typedef ViewGenerator = FutureOr<String> Function(
  String path, [
  Map<String, dynamic>? data,
]);

/// A function that handles error
typedef AngelErrorHandler = dynamic Function(
  AngelHttpException e,
  RequestContext req,
  ResponseContext res,
);

/// The default error handler for [Angel] server
Future<bool> _defaultErrorHandler(
  AngelHttpException e,
  RequestContext req,
  ResponseContext res,
) async {
  if (!req.accepts('text/html', strict: true) &&
      (req.accepts('application/json') ||
          req.accepts('application/javascript'))) {
    await res.json(e.toJson());
    return Future.value(false);
  } else {
    res.contentType = MediaType('text', 'html', {'charset': 'utf-8'});
    res.statusCode = e.statusCode;
    // Messages may echo user input (e.g. a FormatException), so escape them.
    var message = htmlEscape.convert(e.message);
    res.write('<!DOCTYPE html><html><head><title>$message</title>');
    res.write('</head><body><h1>$message</h1><ul>');

    for (var error in e.errors) {
      res.write('<li>${htmlEscape.convert(error)}</li>');
    }

    res.write('</ul></body></html>');
    return Future.value(false);
  }
}

/// Name of the logger used by apps that are not given one.
const String _defaultLoggerName = 'ROOT';

/// The single listener that prints the default logger's records.
///
/// Shared by every app in the process: one listener per app printed each
/// line once per app. It is reinstalled if something clears the root
/// logger's listeners.
StreamSubscription<LogRecord>? _defaultPrinter;

/// Default ROOT level logger
Logger _defaultLogger() {
  // Print through the root zone: request zones redirect `print` to
  // `app.logger`, so an app created inside a request (e.g. lazily by a
  // HostnameRouter) would otherwise feed its log output back into the
  // logger while it is still emitting ("Cannot fire new event").
  void print(Object? line) => Zone.root.print('$line');

  // Listen on the root logger, which receives this logger's records whether
  // or not hierarchical logging is enabled, but print only this logger's
  // records: not those of every other library in the process.
  _defaultPrinter ??= Logger.root.onRecord
      .where((rec) => rec.loggerName == _defaultLoggerName)
      .listen((rec) {
        if (rec.error == null) {
          print(rec.message);
        }

        if (rec.error != null) {
          var err = rec.error;
          if (err is AngelHttpException && err.statusCode != 500) return;
          print('${rec.message} \n');
          print(rec.error);
          if (rec.stackTrace != null) {
            print(rec.stackTrace);
          }
        }
      }, onDone: () => _defaultPrinter = null);

  return Logger(_defaultLoggerName);
}

/// A powerful real-time/REST/MVC server class.
class Angel extends Routable {
  static Future<String> _noViewEngineConfigured(String view, [Map? data]) =>
      Future.value('No view engine has been configured yet.');

  /// Resolved routes cached in production, keyed by method and request path.
  ///
  /// Holds at most [maxHandlerCacheSize] entries, evicting the least
  /// recently used, so requests for many distinct paths cannot grow it
  /// without bound.
  final LruMap<
    String,
    Tuple4<
      List,
      Map<String, dynamic>,
      ParseResult<RouteResult>,
      MiddlewarePipeline
    >
  >
  handlerCache = LruMap(1024);

  /// The maximum number of entries in [handlerCache]; `0` disables caching.
  ///
  /// Setting a smaller size evicts the least recently used entries at once.
  int get maxHandlerCacheSize => handlerCache.maxSize;

  set maxHandlerCacheSize(int value) => handlerCache.maxSize = value;

  /// The default for [maxBodySize]: 10 MB.
  static const int defaultMaxBodySize = 10 * 1024 * 1024;

  /// The largest request body, in bytes, that `RequestContext.parseBody`
  /// will read; `null` means unlimited. Larger bodies get a 413 response.
  ///
  /// Raise it for a single route by setting `req.maxBodySize` in middleware.
  int? maxBodySize = defaultMaxBodySize;

  Router<RequestHandler>? _flattened;
  Angel? _parent;

  /// A global Map of converters that can transform responses bodies.
  final Map<String, Converter<List<int>, List<int>>> encoders = {};

  final Map<dynamic, InjectionRequest> _preContained = {};

  /// The entries of [_preContained] that [runReflected] made, the oldest first.
  /// There are at most [_maxReflected]: a function that a handler makes is
  /// another one for each request. The app may have replaced one since.
  final Map<Function, InjectionRequest> _reflected = {};

  static const int _maxReflected = 1024;

  /// A [MimeTypeResolver] that can be used to specify the MIME types of files not known by `package:mime`.
  final MimeTypeResolver mimeTypeResolver = MimeTypeResolver();

  /// A middleware to inject a serialize on every request.
  FutureOr<String> Function(dynamic)? serializer;

  /// A [Map] of dependency data obtained via reflection.
  ///
  /// You may modify this [Map] yourself if you intend to avoid reflection entirely.
  /// What the app adds to it itself is kept of its last 1024 functions.
  Map<dynamic, InjectionRequest> get preContained => _preContained;

  /// Returns the [flatten]ed version of this router in production.
  Router<RequestHandler> get optimizedRouter => _flattened ?? this;

  /// Determines whether to allow HTTP request method overrides.
  bool allowMethodOverrides = true;

  /// How long [close] and [stop] wait for each of this app's services to
  /// close. A service still closing then is logged, with a warning, and left
  /// closing, so that the app closes, as does the driver that serves it.
  /// `null` waits for as long as it takes.
  Duration? serviceCloseTimeout = const Duration(seconds: 10);

  /// The apps mounted on this one, with [mount], or through the routers of
  /// [chain] or `group`, at any depth of the routers between: each once, in
  /// the order they are linked. Not those mounted on them, which are their
  /// [children].
  List<Angel> get children => List<Angel>.unmodifiable(_childApps());

  /// The apps of [children], found by walking the links of the routers
  /// mounted on this one, as they are now.
  ///
  /// An app found without a [parent], as one mounted through a router of the
  /// user's own after that was mounted on this app, gets this one.
  List<Angel> _childApps() {
    var apps = _appsLinkedFrom(this);
    for (var app in apps) {
      app._parent ??= this;
    }
    return apps;
  }

  /// Makes this app the [parent] of [router], an app mounted on it, as by
  /// [mount] or the routers of [chain] and `group`, or of the apps already
  /// mounted on [router], a router of the user's own, at any depth; those
  /// mounted on it later get this app from [children], if they have none.
  void _adopt(Router<RequestHandler> router) {
    if (router is Angel) {
      router._parent = this;
    } else {
      for (var app in _appsLinkedFrom(router)) {
        app._parent = this;
      }
    }
  }

  /// The apps linked from [router], through the routers between that are not
  /// apps, each once, in the order they are linked; not this app.
  List<Angel> _appsLinkedFrom(Router<RequestHandler> router) {
    var apps = <Angel>[];
    var seenApps = Set<Angel>.identity()..add(this);
    var seenRouters = Set<Router<RequestHandler>>.identity()..add(this);
    void walk(Router<RequestHandler> router) {
      for (var link in router.links) {
        var linked = link.router;
        if (linked is Angel) {
          if (seenApps.add(linked)) apps.add(linked);
        } else if (seenRouters.add(linked)) {
          walk(linked);
        }
      }
    }

    walk(router);
    return apps;
  }

  final Map<Pattern, Controller> _controllers = {};

  /// A set of [Controller] objects that have been loaded into the application.
  Map<Pattern, Controller> get controllers => _controllers;

  /// The [AngelEnvironment] in which the application is running.
  ///
  /// By default, it is automatically inferred.
  final AngelEnvironment environment;

  /// The app this one is mounted on, if any, whose configuration
  /// [findProperty] reads: set by [mount], and by the routers of [chain] and
  /// `group`, of an app mounted on it, or on a router of the user's own, at
  /// any depth, as that router is mounted; of an app mounted so on several,
  /// the last. One mounted on such a router after the router is mounted gets
  /// it once that app's [children] are found, as when it starts, if it has
  /// none: one it has is kept.
  Angel? get parent => _parent;

  /// Outputs diagnostics and debug messages.
  Logger _logger = _defaultLogger();

  /// Logs the errors and diagnostics of the app.
  Logger get logger => _logger;

  /// Assign a custom logger.
  /// Passing null will reset to default logger
  ///
  /// Listeners are left alone: the default logger's printer is shared by all
  /// apps, and `clearListeners()` on a non-root logger clears the *root*
  /// logger's listeners (unless hierarchical logging is enabled), which
  /// would silently remove the application's own log handlers.
  set logger(Logger? log) {
    _logger = log ?? _defaultLogger();
  }

  /// Plug-ins to be called right before server startup.
  ///
  /// If the server is never started, they will never be called. Those of an
  /// app [mount]ed on another run with the other's; see [runStartupHooks].
  ///
  /// A hook may add others, which run once those before them are done, before
  /// the server serves. One added once the app has started runs when it is
  /// started again, as by another driver, and never if it is not.
  late final List<AngelConfigurer> startupHooks = _StartupHooks(this);

  /// Plug-ins to be called right before server shutdown.
  ///
  /// If the server is never [close]d, they will never be called. Those of an
  /// app [mount]ed on another run with the other's; see [runShutdownHooks].
  ///
  /// Those of an app that several drivers serve, or that is mounted on apps
  /// that others serve, run once the last of them closes: a hook cannot close
  /// another driver of the app, as it would wait for that one.
  final List<AngelConfigurer> shutdownHooks = [];

  /// This app, and the apps mounted on it (see [children]), at any depth,
  /// each once, though it is mounted at several paths or on several apps.
  Iterable<Angel> get _withMounted {
    var seen = Set<Angel>.identity();
    Iterable<Angel> walk(Angel app) sync* {
      if (!seen.add(app)) return;
      yield app;
      for (var child in app._childApps()) {
        yield* walk(child);
      }
    }

    return walk(this);
  }

  /// Runs the [startupHooks] of this app and of the apps mounted on it (see
  /// [children]), at any depth, all at once, each with its own app, as a
  /// driver does before it serves. Fails with the first error, once all are
  /// done.
  ///
  /// Completes with the [AppStart] it makes, which [stop] ends, as a driver
  /// passes it. Each app keeps the starts it is in, as of a driver of its own
  /// and of the apps it is mounted on: its hooks run on the first, and a
  /// later one waits for them, and runs those added since, so that each runs
  /// once though an app is served several ways. A stop then ends the start it is given, in each app it is in, and
  /// closes those left in none, but those mounted on an app that another
  /// start still uses, which still serves them.
  ///
  /// An app that a hook mounts, before or after it awaits, is started once
  /// the hooks are done, and a hook that one adds, to any of the apps, runs
  /// then, and so on, until no app is left unstarted, and no hook unrun.
  ///
  /// If a hook fails, the start is undone, so that another runs the hooks
  /// again, as a retry once what a hook needs is ready: it is ended in each
  /// app it started, and one that it ran the hooks of, left in no start,
  /// forgets their run, as does one whose hooks failed. What the hooks that
  /// did not fail opened is not closed, nor what they registered in the
  /// [container] removed: a hook that may be run again checks for it first,
  /// as `registerSingleton` fails for a type that has one. Of an app that another start had
  /// started, only the hooks added since run again. The hooks that a hook
  /// added are removed as its run is forgotten, as it adds them again.
  ///
  /// An app that a stop or a [close] is closing, or has closed, is not
  /// started again: the start fails with a [StateError], as its services and
  /// hooks are, or are about to be, gone. Make a new app to serve it again.
  /// So does the start of an app closed while its startup hooks run, once
  /// they are done: what they opened since is not closed.
  ///
  /// A hook may start its own app again, as with another driver: that start
  /// does not wait for the hooks of the start it is made in, which wait for
  /// it, so that it may complete, and its driver serve, before they are done.
  Future<AppStart> runStartupHooks() async {
    var start = _AppStart(this);
    var started = Set<Angel>.identity();
    try {
      // Before the hooks run too, so that an app that closes meanwhile leaves
      // open what this one is to use.
      HostnameRouter.attachRouters(this, this);
      while (true) {
        var fresh = [
          for (var app in _withMounted)
            if (started.add(app) ||
                (app._startingBy == null
                    ? app._newHooks.isNotEmpty
                    : !app._isStartingAround))
              app,
        ];
        if (fresh.isEmpty) {
          // Closed while the hooks ran, as by a stop of it.
          if (started.any((app) => app._closing)) throw _closedError();
          for (var app in started) {
            if (app._startingBy != null) continue;
            app._hasStarted = true;
            app._runs.clear();
          }
          // Those of routes that the hooks added.
          HostnameRouter.attachRouters(this, this);
          start.ended.complete();
          return start;
        }
        await Future.wait([for (var app in fresh) app._start(start)]);
      }
    } catch (_) {
      for (var app in started) {
        app._undoStart(start);
      }
      start._apps.clear();
      start.ended.complete();
      rethrow;
    }
  }

  /// The starts this app is in, that no stop has ended, in the order they
  /// began.
  final Set<_AppStart> _startsIn = Set.identity();

  /// The latest run of startup hooks, while this app is started, or served
  /// by an app it is mounted on: of the start that began it, or of a later
  /// one, of the hooks added since.
  Future<void>? _started;

  /// The start whose [_start] began the run of [_started], while it is in
  /// progress.
  _AppStart? _startingBy;

  /// Whether the caller is part of startup hooks that run now, of this app
  /// or of one mounted on it, as [_isStartingAround]: then it cannot wait for
  /// a start of this app, as a driver's `close` does.
  @internal
  bool get isInStartupHook => _withMounted.any((app) => app._isStartingAround);

  /// Whether the caller [isInStartupHook], or handles a request to a server that
  /// such a hook started (see [runOutsideStart]), which the hook may wait for.
  @internal
  bool get mayBeAwaitedByStartupHook {
    var run = _HookRun.current ?? Zone.current[_servedFromZoneKey] as _HookRun?;
    return _withMounted.any((app) => app._isStartingIn(run));
  }

  /// Whether this app is in a start, as of a driver, that no stop has ended.
  @internal
  bool get isStarted => _startsIn.isNotEmpty;

  /// How many starts this app is in, as [isStarted].
  @internal
  int get startCount => _startsIn.length;

  /// What completes, without an error, once the first start of this app is done
  /// or has failed, if none is done yet. Not for the caller to wait for if that
  /// is part of a start this app is in, as a startup hook is, also one of an
  /// app that this is mounted on: then there is none.
  @internal
  Future<void>? get startInProgress {
    if (_startsIn.isEmpty ||
        _startsIn.any((start) => start.ended.isCompleted) ||
        isInStartupHook ||
        _isInStartAround) {
      return null;
    }
    return _startsIn.first.ended.future;
  }

  /// Whether a stop or a [close] closes this app, or has closed it.
  @internal
  bool get isClosing => _closing;

  /// The zone value of the [_HookRun] whose startup hooks run in the zone.
  static final Object _startingZoneKey = Object();

  /// Runs [body], which serves requests, as no part of the startup hook that may
  /// have called it: they wait for the start of an app, as others do.
  @internal
  static T runOutsideStart<T>(T Function() body) => runZoned(
    body,
    zoneValues: {
      _startingZoneKey: null,
      _servedFromZoneKey: _HookRun.current ?? Zone.current[_servedFromZoneKey],
    },
  );

  /// The zone value of the [_HookRun] that [runOutsideStart] was called in.
  static final Object _servedFromZoneKey = Object();

  /// Whether the caller is part of the start that runs the hooks of this app
  /// now, as a hook of it is: then it cannot wait for them, as they, or
  /// those run with them, wait for it.
  bool get _isStartingAround => _isStartingIn(_HookRun.current);

  /// Whether [run] is part of the start that runs the hooks of this app now.
  bool _isStartingIn(_HookRun? run) {
    var start = run?.start;
    while (start != null) {
      if (identical(start, _startingBy)) return true;
      start = start.outer;
    }
    return false;
  }

  /// Whether the caller is part of a start that this app is in, though the
  /// hooks of this app may be done: that start waits for the caller.
  bool get _isInStartAround {
    var start = _HookRun.current?.start;
    while (start != null) {
      if (_startsIn.contains(start)) return true;
      start = start.outer;
    }
    return false;
  }

  /// The [startupHooks] that the runs have begun since this app was first
  /// started.
  List<AngelConfigurer> _begunHooks = const [];

  /// The [startupHooks] that no run has begun; one added twice runs twice.
  List<AngelConfigurer> get _newHooks {
    var begun = List.of(_begunHooks);
    return [
      for (var hook in startupHooks)
        if (!begun.remove(hook)) hook,
    ];
  }

  /// Whether a start of this app has completed, so that what its hooks
  /// opened is in use, or was.
  bool _hasStarted = false;

  /// The runs of startup hooks that completed, until a start does: they may
  /// yet be forgotten.
  final List<_HookRun> _runs = [];

  /// Whether a stop or a [close] closes this app, or has closed it: then it
  /// does not start again.
  bool _closing = false;

  static StateError _closedError() => StateError(
    'The app is being closed, or was closed, and cannot be started again: '
    'make a new app to serve it again',
  );

  /// The [stop] or the [close] that runs the shutdown hooks of this app, or
  /// closes it, while it does.
  _Stop? _stopping;

  /// Whether this app has closed, so that its [close], which a subclass may
  /// override, is not called again by a [stop], or the close of another app.
  bool _isClosed = false;

  /// The zone value of the [_Stop] whose shutdown hooks, or closes of
  /// services, run in the zone: a stop made by one of those cannot wait for
  /// it, as it waits for that one.
  static final Object _stoppingZoneKey = Object();

  /// Ends [start] in this app, as [runStartupHooks] does of one that failed;
  /// of the last of them, if none has completed, the run of its hooks is
  /// forgotten.
  void _undoStart(_AppStart start) {
    _startsIn.remove(start);
    if (_startsIn.isEmpty && !_hasStarted) {
      _started = null;
      for (var run in _runs) {
        run.forget();
      }
      _runs.clear();
    }
  }

  /// Ends this app's starts, as its last stop does, and marks it closing.
  void _endStarts() {
    _startsIn.clear();
    _started = null;
    _startingBy = null;
    _runs.clear();
    _closing = true;
  }

  Future<void> _start(_AppStart start) {
    // A future, not a throw, so that the other apps of the start are started,
    // and undone, as for a hook that fails.
    if (_closing) {
      return Future.error(_closedError());
    }
    _startsIn.add(start);
    start._apps.add(this);
    var previous = _started;
    if (previous == null) {
      _begunHooks = const [];
    } else if (_startingBy != null) {
      // It runs the hooks added meanwhile too.
      return _isStartingAround ? Future.value() : previous;
    } else if (_newHooks.isEmpty) {
      return previous;
    }
    var begunBefore = _begunHooks;
    // Set before the hooks run, as one may start this app again at once.
    var done = Completer<void>();
    var run = _started = done.future;
    _startingBy = start;
    var hookRun = _HookRun(start);
    var hooks = runZoned(_runNewHooks, zoneValues: {_startingZoneKey: hookRun});
    hooks.then<void>(
      (_) {
        if (identical(_started, run)) {
          _startingBy = null;
          if (!_hasStarted) _runs.add(hookRun);
        }
        done.complete();
      },
      onError: (Object e, StackTrace st) {
        // Forgotten, so that a retry runs its hooks again, though another
        // start, that waited for this run, is still undoing.
        if (identical(_started, run)) {
          _startingBy = null;
          _started = previous;
          _begunHooks = begunBefore;
          hookRun.forget();
        }
        done.completeError(e, st);
      },
    );
    return run;
  }

  /// Runs the [_newHooks], all at once, then those they added, until none
  /// is left, or this app is closed.
  Future<void> _runNewHooks() async {
    while (!_closing) {
      var hooks = _newHooks;
      if (hooks.isEmpty) return;
      _begunHooks = [..._begunHooks, ...hooks];
      await Future.wait([for (var hook in hooks) configure(hook)]);
    }
  }

  /// The start that a stop given [start] ends: [start] itself, if it is one
  /// of this app's, none for `null`, and for [_latestStart] the latest start
  /// of this app that is not ended.
  _AppStart? _startToEnd(AppStart? start) {
    if (start is _LatestStart) {
      _AppStart? latest;
      for (var s in _startsIn) {
        if (identical(s.app, this)) latest = s;
      }
      return latest;
    }
    if (start is _AppStart && !identical(start.app, this)) {
      throw ArgumentError.value(
        start,
        'start',
        'is a start of another app, which that app stops',
      );
    }
    return start as _AppStart?;
  }

  /// The apps that a stop, or a [close], of this app that ends [start] (see
  /// [_startToEnd]) closes: of this app and the apps mounted on it, at any
  /// depth, each once, those left in no start, as those it was the last of,
  /// and those never started. Those that a stop in progress closes are left
  /// to it.
  ///
  /// An app mounted on one left in a start, at any depth, is left open, as
  /// that app still serves it, though it is in no start, as one mounted after
  /// the starts of that app began.
  ///
  /// With [end], [start] is ended in each app it is in, and those returned
  /// are marked closing.
  List<Angel> _lastStops(AppStart? start, {bool end = false}) {
    var ending = _startToEnd(start);
    bool startedOn(Angel app) =>
        app._startsIn.any((s) => !identical(s, ending));

    var reached = <Angel>[];
    var seen = Set<Angel>.identity();
    // The apps mounted, at any depth, on an app left open.
    var served = Set<Angel>.identity();
    void walk(Angel app, bool underOpen) {
      var first = seen.add(app);
      var nowServed = underOpen && served.add(app);
      // Again once found under an app left open, as one mounted on several.
      if (!first && !nowServed) return;
      if (first) reached.add(app);
      var open = served.contains(app) || startedOn(app);
      for (var child in app._childApps()) {
        walk(child, open);
      }
    }

    walk(this, false);
    var last = [
      for (var app in reached)
        if (!served.contains(app) && !startedOn(app) && app._stopping == null)
          app,
    ];
    if (end) {
      if (ending != null) {
        for (var app in ending._apps) {
          app._startsIn.remove(ending);
        }
        ending._apps.clear();
      }
      for (var app in last) {
        app._endStarts();
      }
    }
    return last;
  }

  /// The zone value of the [_OwnClose] of the app whose [close] a stop, or
  /// the close of another app, calls in the zone.
  static final Object _ownCloseZoneKey = Object();

  /// Closes [apps], all at once, each with its own [close], which a subclass
  /// may override; fails with the first error, once all are closed. The
  /// others are logged, as those of services are.
  ///
  /// [closing] is the one whose [close] calls this, if any, which is not
  /// called again.
  static Future<void> _closeAll(List<Angel> apps, {Angel? closing}) async {
    var run = _CloseRun();
    Object? error;
    StackTrace? errorTrace;
    await Future.wait([
      for (var app in apps)
        Future.sync(
          // One that has closed only closes the services added since.
          () => identical(app, closing) || app._isClosed
              ? app._closeOwn(run)
              : runZoned(
                  app.close,
                  zoneValues: {_ownCloseZoneKey: _OwnClose(app, run)},
                ),
        ).catchError((Object e, StackTrace st) {
          if (error != null && !run.isLogged(e)) {
            app.logger.severe('Failed to close an app', e, st);
          }
          error ??= e;
          errorTrace ??= st;
        }),
    ]);
    if (error case var e?) Error.throwWithStackTrace(e, errorTrace!);
  }

  /// Runs the [shutdownHooks] of this app and of the apps mounted on it (see
  /// [children]), at any depth, all at once, each with its own app, as a
  /// driver does before it [close]s it: of those that a [stop] ending
  /// [start] would close (see there). It ends no start: [stop] does. Fails
  /// with the first error, once all are done; with [onError], each error is
  /// given to it instead.
  Future<void> runShutdownHooks({
    void Function(Object error, StackTrace stackTrace)? onError,
    AppStart? start = _latestStart,
  }) => Future.wait([
    for (var app in _lastStops(start))
      for (var hook in List.of(app.shutdownHooks))
        onError == null
            ? app.configure(hook)
            : app.configure(hook).then<void>((_) {}, onError: onError),
  ]).then((_) {});

  /// Run once per response, before it is sent.
  ///
  /// On buffered responses (see `ResponseContext.useBuffer`) they run after
  /// the handler, and can read or rewrite `res.buffer`. On unbuffered
  /// responses (the default) they run just before headers are sent: they can
  /// change headers, status and cookies, but see no body, so a finalizer that
  /// needs the body should check `res.isBuffered`. They do not run on
  /// detached responses. See `ResponseContext.runFinalizers`.
  final List<RequestHandler> responseFinalizers = [];

  /// A function that renders views.
  ///
  /// Called by [ResponseContext]@`render`.
  ViewGenerator? viewGenerator = _noViewEngineConfigured;

  /// Whether a [viewGenerator] is set.
  @internal
  bool get hasViewGenerator =>
      viewGenerator != null && viewGenerator != _noViewEngineConfigured;

  /// The handler currently configured to run on [AngelHttpException]s.
  AngelErrorHandler errorHandler = _defaultErrorHandler;

  /// Whether an [errorHandler] is set.
  @internal
  bool get hasErrorHandler => errorHandler != _defaultErrorHandler;

  @override
  Route<RequestHandler> addRoute(
    String method,
    String path,
    RequestHandler handler, {
    Iterable<RequestHandler> middleware = const [],
  }) {
    if (_flattened != null) {
      logger.warning(
        'WARNING: You added a route ($method $path) to the router, after it had been optimized.',
      );
      logger.warning(
        'This route will be ignored, and no requests will ever reach it.',
      );
    }

    return super.addRoute(method, path, handler, middleware: middleware);
  }

  @override
  SymlinkRoute<RequestHandler> mount(
    String path,
    Router<RequestHandler> router,
  ) {
    if (_flattened != null) {
      logger.warning(
        'WARNING: You added mounted a child router ($path) on the router, after it had been optimized.',
      );
      logger.warning(
        'This route will be ignored, and no requests will ever reach it.',
      );
    }

    _adopt(router);
    return super.mount(path.toString(), router);
  }

  @override
  ChainedRouter<RequestHandler> chain(Iterable<RequestHandler> middleware) {
    if (_flattened != null) {
      logger.warning(
        'WARNING: You added a chain of middleware to the router, after it had been optimized.',
      );
      logger.warning(
        'Its routes will be ignored, and no requests will ever reach them.',
      );
    }

    return super.chain(middleware);
  }

  /// A chain whose `mount` makes this app the [parent] of an app mounted on
  /// it, as [mount] does.
  @override
  ChainedRouter<RequestHandler> createChain(
    Iterable<RequestHandler> middleware,
  ) => _AppChain(this, this, middleware);

  /// A router for `group` whose `mount` makes this app the [parent] of an
  /// app mounted on it, as [mount] does.
  @override
  Router<RequestHandler> createGroup() => _AppGroup(this);

  /// Loads some base dependencies into the service container.
  void bootstrapContainer() {
    if (runtimeType != Angel) {
      // Without `as`, this would register under Angel (the static type).
      container.registerSingleton(this, as: runtimeType);
    }

    container.registerSingleton<Angel>(this);
    container.registerSingleton<Routable>(this);
    container.registerSingleton<Router>(this);
  }

  /// Shuts down the server, and closes any open [StreamController]s.
  ///
  /// The server will be **COMPLETELY DEFUNCT** after this operation!
  ///
  /// Closes the apps [mount]ed on it, and its services, all at once, and
  /// completes once they are closed, as a service's close may release a
  /// resource, as a database pool. One that fails is logged, and the first
  /// error fails the returned future, once all are closed and this app's
  /// state is cleared. It does not run the [shutdownHooks]: a driver runs
  /// them first, with [runShutdownHooks]. Those of an app that only a
  /// `HostnameRouter` of this one has do run, as that app is stopped.
  ///
  /// An app, and a service, closes once in a call, though it is mounted, or
  /// used, at several paths or by several apps, and its failure is logged
  /// once. A service is waited for for at most [serviceCloseTimeout].
  ///
  /// It ends the latest start of this app (see [runStartupHooks]), as [stop]
  /// does without its `start`. An app that another start still uses, as one
  /// mounted on another app that serves, or served by a driver of its own, is
  /// not closed, and it is closed once it is in none. Nor are the apps
  /// mounted on it, at any depth, as it still serves them, though they were
  /// mounted after its starts began. But this app is closed under one it was
  /// mounted on after that started, as [stop] says.
  ///
  /// An app that a [stop], or another call of this, is closing is left to it,
  /// and waited for, as there.
  ///
  /// A subclass may override this to release what it holds, and must call
  /// `super.close()`. A [stop], as of a driver, and the close of an app this
  /// one is mounted on, call the override too, once, if they close this app,
  /// but not if it has closed already.
  @override
  Future<void> close() async {
    // Called by a stop, or the close of another app, which has settled that
    // this app is closed, and how.
    if (Zone.current[_ownCloseZoneKey] case _OwnClose own
        when identical(own.app, this) && !own.taken) {
      own.taken = true;
      return _closeOwn(own.run);
    }
    await _ending(_latestStart, (closing, others) async {
      try {
        await _closeAll(closing, closing: this);
      } finally {
        await others;
      }
    });
  }

  /// Runs [end] with the apps that a stop, or a [close], of this app that
  /// ends [start] closes (see [_lastStops]), and what completes once the
  /// stops and closes in progress of the others are done. Until [end] is
  /// done, the apps are [_stopping], so that others leave them to it.
  Future<void> _ending(
    AppStart? start,
    Future<void> Function(List<Angel> apps, Future<void> others) end,
  ) async {
    // Settled at once, before any await.
    var ended = _startsIn.contains(_startToEnd(start));
    var apps = _lastStops(start, end: true);
    if (ended && _startsIn.isNotEmpty) {
      logger.info(
        'The app stays open, as it is still served, as by another driver: its '
        'shutdown hooks run, and its services close, once that stops too.',
      );
    }
    var stop = _Stop(Zone.current[_stoppingZoneKey] as _Stop?);
    var others = stop.waitFor([for (var app in _withMounted) ?app._stopping]);
    for (var app in apps) {
      app._stopping = stop;
    }
    try {
      await runZoned(
        () => end(apps, others),
        zoneValues: {_stoppingZoneKey: stop},
      );
    } finally {
      for (var app in apps) {
        app._stopping = null;
      }
      stop.done.complete();
    }
  }

  /// Stops this app as a driver does once it has drained: ends [start] (see
  /// [runStartupHooks]) in each app it is in, runs the [shutdownHooks] of
  /// those of this app and the apps mounted on it, at any depth, left in no
  /// start, or never started, all at once, each with its own app, then
  /// closes them, as [close] does. The others are left open, for the starts
  /// that still use them, with the apps mounted on them, at any depth,
  /// though those were mounted after the starts began, or are in none.
  ///
  /// It looks at the apps mounted on this one, not at those this one is
  /// mounted on, which keep it open only by the starts it is in: one that
  /// started before this app was mounted on it does not, so that a stop of
  /// this app, as by a driver of its own, closes it under that one. Mount an
  /// app that has a driver of its own too before the other starts, or in a
  /// startup hook.
  ///
  /// [start] is the start that [runStartupHooks] completed with, which a
  /// driver passes; of another app, it fails with an [ArgumentError]. Without
  /// it, the latest start of this app that is not ended is. With `null`, as
  /// of a driver whose start failed, or that never started, none is: only
  /// the apps in no start are closed, so that the starts of another, as a
  /// driver of its own, are not ended.
  ///
  /// Which apps it stops is settled as it is called, so that stops at once,
  /// as of two drivers of an app closed together, stop it once, with its
  /// hooks. An app that another stop is stopping already is left to it: this
  /// one waits until that one is done, as part of the hooks, whose failure
  /// that one alone reports. A stop, or a [close], made by a shutdown hook, or
  /// by the close of a service, does not wait for the stop it is part of, nor
  /// for one that waits for that stop, as each would wait for the other. With
  /// [onError], each failed hook is given to it; without, the first error is
  /// rethrown once the apps are closed, and an error of
  /// closing them then is logged. The hooks are waited for for at most
  /// [hooksTimeout], if given, after which [onHooksTimeout] is called and the
  /// apps are closed anyway: a hook that fails then is given to [onError], or
  /// without it logged, with its app's logger, and not rethrown.
  ///
  /// An error that [onError] or [onHooksTimeout] throws is taken as a hook's
  /// failure without [onError]: the apps are still closed, and the first is
  /// rethrown once they are, or logged, if [onError] throws it after the
  /// time limit.
  Future<void> stop({
    void Function(Object error, StackTrace stackTrace)? onError,
    Duration? hooksTimeout,
    void Function()? onHooksTimeout,
    AppStart? start = _latestStart,
  }) => _ending(
    start,
    (stopping, others) =>
        _stop(stopping, others, onError, hooksTimeout, onHooksTimeout),
  );

  /// Runs the [shutdownHooks] of [stopping], and waits for [others], then
  /// closes [stopping], as [stop] does.
  Future<void> _stop(
    List<Angel> stopping,
    Future<void> others,
    void Function(Object error, StackTrace stackTrace)? onError,
    Duration? hooksTimeout,
    void Function()? onHooksTimeout,
  ) async {
    Object? hookError;
    StackTrace? hookTrace;
    // Once the hooks are no longer waited for, a failure is logged, not
    // rethrown, however long the apps then take to close.
    var timedOut = false;
    void failed(Angel app, String what, Object e, StackTrace st) {
      if (timedOut) {
        return app.logger.severe('$what, after the time limit', e, st);
      }
      hookError ??= e;
      hookTrace ??= st;
    }

    Future<void> hooks = Future.wait([
      others,
      for (var app in stopping)
        for (var hook in List.of(app.shutdownHooks))
          app
              .configure(hook)
              .then<void>(
                (_) {},
                onError: (Object e, StackTrace st) {
                  if (onError == null) {
                    return failed(app, 'A shutdown hook failed', e, st);
                  }
                  // A callback that fails fails as a hook would without it,
                  // so that the apps are still closed.
                  try {
                    onError(e, st);
                  } catch (e, st) {
                    failed(app, 'The onError of a stop failed', e, st);
                  }
                },
              ),
    ]).then((_) {});
    if (hooksTimeout != null) {
      hooks = hooks.timeout(
        hooksTimeout,
        onTimeout: () {
          timedOut = true;
          try {
            onHooksTimeout?.call();
          } catch (e, st) {
            hookError ??= e;
            hookTrace ??= st;
          }
        },
      );
    }
    await hooks;

    Object? closeError;
    StackTrace? closeTrace;
    await _closeAll(stopping).catchError((Object e, StackTrace st) {
      closeError = e;
      closeTrace = st;
    });

    if (hookError case var e?) {
      if (closeError case var c?) {
        logger.severe(
          'Failed to close the app, after a shutdown hook failed',
          c,
          closeTrace,
        );
      }
      Error.throwWithStackTrace(e, hookTrace!);
    }
    if (closeError case var e?) Error.throwWithStackTrace(e, closeTrace!);
  }

  /// Closes this app's services and clears its state, but not the apps
  /// mounted on it; fails with the first error, once all are closed.
  Future<void> _closeOwn(_CloseRun run) async {
    Object? error;
    StackTrace? errorTrace;
    await Future.wait([
      // Of a close that no shutdown hooks ran before.
      HostnameRouter.release(this).catchError((Object e, StackTrace st) {
        error ??= e;
        errorTrace ??= st;
      }),
      for (var service in List.of(services.values))
        run.closeService(service, logger, serviceCloseTimeout).catchError((
          Object e,
          StackTrace st,
        ) {
          error ??= e;
          errorTrace ??= st;
        }),
    ]);

    super.close();
    viewGenerator = _noViewEngineConfigured;
    _preContained.clear();
    _reflected.clear();
    handlerCache.clear();
    encoders.clear();
    //_parent = null;
    //logger = null;
    //_flattened = null;
    startupHooks.clear();
    shutdownHooks.clear();
    responseFinalizers.clear();
    _isClosed = true;
    if (error case var e?) Error.throwWithStackTrace(e, errorTrace!);
  }

  @override
  void dumpTree({
    Function(String tree)? callback,
    String header = 'Dumping route tree:',
    String tab = '  ',
    bool showMatchers = false,
  }) {
    if (environment.isProduction) {
      _flattened ??= flatten(this);

      _flattened!.dumpTree(
        callback: callback,
        header: header.isNotEmpty == true
            ? header
            : (environment.isProduction
                  ? 'Dumping flattened route tree:'
                  : 'Dumping route tree:'),
        tab: tab,
      );
    } else {
      super.dumpTree(
        callback: callback,
        header: header.isNotEmpty == true
            ? header
            : (environment.isProduction
                  ? 'Dumping flattened route tree:'
                  : 'Dumping route tree:'),
        tab: tab,
      );
    }
  }

  /// The result of [handler]: if it is a function, of calling it, and if that
  /// is a [Future], a [Stream] or a function in its turn, of that one.
  ///
  /// `null` if [handler] detaches [res], whatever it returns: it may be a
  /// stream still in use, as a `WebSocket`, which is not to be listened to.
  Future getHandlerResult(
    dynamic handler,
    RequestContext req,
    ResponseContext res,
  ) => _handlerResult(handler, req, res, res.isDetached);

  /// That of [getHandlerResult], of a [handler] that ran, if it did, once [res]
  /// was detached already if [wasDetached], as the guards of a WebSocket's
  /// actions do, whose results count.
  Future _handlerResult(
    dynamic handler,
    RequestContext req,
    ResponseContext res,
    bool wasDetached,
  ) {
    if (handler is Future) {
      return handler.then(
        (result) => _handlerResult(result, req, res, wasDetached),
      );
    }

    if (res.isDetached && !wasDetached) return Future.value();

    if (handler is RequestHandler) {
      return _handlerResult(handler(req, res), req, res, wasDetached);
    }

    if (handler is Function) {
      var result = runContained(handler, req, res);
      return _handlerResult(result, req, res, wasDetached);
    }

    if (handler is Stream) {
      return _handlerResult(handler.toList(), req, res, wasDetached);
    }

    return Future.value(handler);
  }

  /// Runs some [handler]. Returns `true` if request execution should continue.
  ///
  /// It does not after a [handler] that detaches [res]. If [res] was detached
  /// already, as that of a WebSocket whose action [handler] guards, it
  /// continues only if [handler] returns `true`, and nothing is written.
  Future<bool> executeHandler(
    dynamic handler,
    RequestContext req,
    ResponseContext res,
  ) {
    var wasDetached = res.isDetached;
    return getHandlerResult(handler, req, res).then((result) {
      if (result == null) {
        return false;
      } else if (res.isDetached) {
        // The handler writes the response itself, though it returned `true`:
        // one after it, as a fallback that throws a 404, would end it.
        return wasDetached && result == true;
      } else if (result is bool) {
        return result;
      } else if (result != null) {
        return res.serialize(result);
      } else {
        return res.isOpen;
      }
    });
  }

  /// Attempts to find a property by the given name within this application.
  dynamic findProperty(dynamic key) {
    if (configuration.containsKey(key)) return configuration[key];

    //return parent != null ? parent?.findProperty(key) : null;
    if (parent != null) {
      return parent?.findProperty(key);
    }

    return null;
  }

  /// Runs several optimizations, *if* `angelEnv.isProduction` is `true`.
  ///
  /// * Preprocesses all dependency injection, and eliminates the burden of reflecting handlers
  /// at run-time.
  /// * [flatten]s the route tree into a linear one.
  ///
  /// You may [force] the optimization to run, if you are not running in production.
  void optimizeForProduction({bool force = false}) {
    if (environment.isProduction || force == true) {
      _flattened ??= flatten(this);
      logger.info('Angel is running in production mode.');
    }
  }

  /// Run a function after injecting from service container.
  /// If this function has been reflected before, then
  /// the execution will be faster, as the injection requirements were stored beforehand.
  Future runContained(
    Function handler,
    RequestContext req,
    ResponseContext res, [
    Container? container,
  ]) {
    // A null container falls back to `req.container` (see [resolveInjection]
    // and [runReflected]), which carries the app's reflector and singletons.
    return Future.sync(() {
      if (_preContained.containsKey(handler)) {
        return handleContained(handler, _preContained[handler]!, container)(
          req,
          res,
        );
      }

      return runReflected(handler, req, res, container);
    });
  }

  /// Runs with DI, and *always* reflects. Prefer [runContained].
  Future runReflected(
    Function handler,
    RequestContext req,
    ResponseContext res, [
    Container? container,
  ]) {
    // Of an app mounted on that of the request, or of a `HostnameRouter`, only
    // its own reflector may describe the handler.
    var function = container == null && req.app != null
        ? describe(handler, reflectorsOfRequest(req))
        : null;
    container ??=
        req.container ?? res.app?.container ?? Container(EmptyReflector());

    if (function == null && container.reflector is EmptyReflector) {
      throw ArgumentError("No `reflector` passed");
    }
    var injection = function == null
        ? preInject(handler, container.reflector)
        : injectionFor(function);
    var known = _preContained[handler];
    if (known == null || identical(known, _reflected[handler])) {
      _reflected[handler] = injection;
    }
    _preContained[handler] = injection;
    if (_reflected.length > _maxReflected) {
      var oldest = _reflected.keys.first;
      if (identical(_reflected.remove(oldest), _preContained[oldest])) {
        _preContained.remove(oldest);
      }
    }
    var h = handleContained(handler, injection, container);
    return Future.sync(() => h(req, res));
    // return   closureMirror.apply(args).reflectee;
  }

  /// Applies an [AngelConfigurer] to this instance.
  Future configure(AngelConfigurer configurer) {
    return Future.sync(() => configurer(this));
  }

  /// Shorthand for using the [container] to instantiate, and then mount a [Controller].
  /// Returns the created controller.
  ///
  /// Just like [Container].make, in contexts without properly-reified generics (dev releases of Dart 2),
  /// provide a [type] argument as well.
  ///
  /// If you are on `Dart >=2.0.0`, simply call `mountController<T>()`.
  Future<T> mountController<T extends Controller>([Type? type]) {
    var controller = container.make<T>(type);
    return configure(controller.configureServer).then((_) => controller);
  }

  /// Shorthand for calling `all('*', handler)`.
  Route<RequestHandler?> fallback(RequestHandler handler) {
    return all('*', handler);
  }

  @override
  HookedService<Id, Data, T> use<Id, Data, T extends Service<Id, Data>>(
    String path,
    T service,
  ) {
    service.app = this;
    return super.use(path, service)..app = this;
  }

  static const String _reflectionErrorMessage =
      '${ContainerConst.defaultErrorMessage} $_reflectionInfo';

  static const String _reflectionInfo =
      'Without reflection, `@Expose` controller methods, `@Middleware`/`@Hooks` annotations, '
      'automatic constructor injection, and `ioc` without an explicit `injection:` are unavailable. '
      'Routes, services, `Controller.configureRoutes` and container-registered types still work.\n\n'
      'For more, see the documentation:\n'
      'https://angel3-docs.dukefirehawk.com/guides/dependency-injection#enabling-dart-mirrors-or-other-reflection';

  /// Creates an application.
  ///
  /// Pass a [reflector] to use `@Expose` methods, annotations and automatic
  /// injection: without one, the app works, but not those. [serializer] turns
  /// the values that handlers return into text, as JSON by default, and
  /// [viewGenerator] renders the views of `res.render`.
  ///
  /// With [allowMethodOverrides], a request can name another method than its own
  /// in an `X-HTTP-Method-Override` header.
  Angel({
    Reflector reflector = const ThrowingReflector(
      errorMessage: _reflectionErrorMessage,
    ),
    this.environment = angelEnv,
    Logger? logger,
    this.allowMethodOverrides = true,
    this.serializer,
    this.viewGenerator,
  }) : super(reflector) {
    // Override default logger
    if (logger != null) {
      this.logger = logger;
    }

    if (reflector is EmptyReflector || reflector is ThrowingReflector) {
      var msg =
          'No `reflector` was passed to the Angel constructor, so reflection will not be available.\n$_reflectionInfo';
      // Running without reflection is supported (and required for AOT), so
      // this is informational rather than a warning.
      this.logger.info(msg);
    }

    bootstrapContainer();
    viewGenerator ??= _noViewEngineConfigured;
    serializer ??= json.encode;
  }
}

/// One start of an app and of the apps mounted on it, as
/// [Angel.runStartupHooks] makes and completes with: [Angel.stop] ends it, as
/// a driver passes the start of its own.
abstract final class AppStart {
  const AppStart._();
}

/// The start that [Angel.stop] ends by default: the latest of the app.
const AppStart _latestStart = _LatestStart();

final class _LatestStart extends AppStart {
  const _LatestStart() : super._();
}

final class _AppStart extends AppStart {
  /// The app [Angel.runStartupHooks] was called on.
  final Angel app;

  /// The apps it is in, until a stop ends it.
  final Set<Angel> _apps = Set.identity();

  /// Completed once its startup hooks are done, or it has failed and is undone.
  final Completer<void> ended = Completer();

  /// The start whose startup hooks this one was made in, if any.
  final _AppStart? outer = _HookRun.current?.start;

  _AppStart(this.app) : super._();
}

/// One run of startup hooks of an app, by [start].
class _HookRun {
  final _AppStart start;

  /// The startup hooks that those of the run added, to any app.
  final List<(Angel, AngelConfigurer)> _added = [];

  _HookRun(this.start);

  /// The run whose hooks the caller is part of, if any.
  static _HookRun? get current =>
      Zone.current[Angel._startingZoneKey] as _HookRun?;

  /// Removes the hooks that those of the run added, as they add them again
  /// once they run again.
  void forget() {
    for (var (app, hook) in _added.reversed) {
      var at = app.startupHooks.lastIndexOf(hook);
      if (at != -1) app.startupHooks.removeAt(at);
      int count(Iterable<AngelConfigurer> hooks) =>
          hooks.where((other) => other == hook).length;
      // One equal to it that was there before the run stays begun.
      if (count(app._begunHooks) > count(app.startupHooks)) {
        app._begunHooks = List.of(app._begunHooks)..remove(hook);
      }
    }
    _added.clear();
  }
}

/// The [Angel.startupHooks] of [_app], which note those that a startup hook
/// adds, in its [_HookRun].
class _StartupHooks extends ListBase<AngelConfigurer> {
  final Angel _app;
  final List<AngelConfigurer> _hooks = [];

  _StartupHooks(this._app);

  void _note(AngelConfigurer hook) =>
      _HookRun.current?._added.add((_app, hook));

  @override
  int get length => _hooks.length;

  @override
  set length(int value) => _hooks.length = value;

  @override
  AngelConfigurer operator [](int index) => _hooks[index];

  @override
  void operator []=(int index, AngelConfigurer value) => _hooks[index] = value;

  @override
  void add(AngelConfigurer element) {
    _hooks.add(element);
    _note(element);
  }

  @override
  void addAll(Iterable<AngelConfigurer> iterable) =>
      List.of(iterable).forEach(add);

  @override
  void insert(int index, AngelConfigurer element) {
    _hooks.insert(index, element);
    _note(element);
  }

  @override
  void insertAll(int index, Iterable<AngelConfigurer> iterable) {
    var hooks = List.of(iterable);
    _hooks.insertAll(index, hooks);
    hooks.forEach(_note);
  }
}

/// A [Angel.stop], or an [Angel.close], in progress, and the others it waits
/// for, so that none waits for one that waits for it.
class _Stop {
  /// Completes once this is done, and never fails.
  final done = Completer<void>();

  /// The stop whose shutdown hook, or close of a service, made this one.
  final _Stop? _parent;

  /// The stops this one waits for: those of others, and those its hooks
  /// made, which they may await.
  final _waitsFor = Set<_Stop>.identity();

  _Stop(this._parent) {
    _parent?._waitsFor.add(this);
  }

  /// Completes once [stops] are done, but those that this one is part of, or
  /// that wait, through any others, for one it is part of.
  Future<void> waitFor(Iterable<_Stop> stops) {
    var own = Set<_Stop>.identity();
    for (var stop = _parent; stop != null; stop = stop._parent) {
      own.add(stop);
    }
    var others = Set<_Stop>.identity()
      ..addAll(stops.where((stop) => !stop._leadsTo(own)));
    _waitsFor.addAll(others);
    return Future.wait([for (var stop in others) stop.done.future]);
  }

  /// Whether this is one of [targets], or waits for one, through any others
  /// in progress.
  bool _leadsTo(Set<_Stop> targets) {
    var seen = Set<_Stop>.identity();
    bool search(_Stop stop) =>
        targets.contains(stop) ||
        (!stop.done.isCompleted &&
            seen.add(stop) &&
            stop._waitsFor.any(search));
    return search(this);
  }
}

/// The part of a [run] that closes [app], which the [Angel.close] of [app]
/// takes once, as the `super.close()` of an override.
class _OwnClose {
  final Angel app;
  final _CloseRun run;
  bool taken = false;

  _OwnClose(this.app, this.run);
}

/// One close of apps, by [Angel.close] or [Angel.stop]: what of their
/// services it has closed, so that each service closes once in it.
class _CloseRun {
  final Map<Service, Future<void>> _services = Map.identity();
  final Map<Service, Object> _failures = Map.identity();

  /// The services warned about, as still closing, with those they wrap.
  final Set<Service> _warned = Set.identity();

  /// Whether [error] is of a service that failed to close, and was logged.
  bool isLogged(Object error) =>
      _failures.values.any((failure) => identical(failure, error));

  /// Closes [service] once in the run, with its own `close`, in which a
  /// [HookedService] closes the service it wraps through the run too; a
  /// failure is logged to [logger] once, by the service that fails, and not
  /// again by a [HookedService] that fails as the service it wraps.
  ///
  /// With [timeout], the returned future completes once it has passed, with a
  /// warning, if the service is still closing; a failure of it later is still
  /// logged. The services a [HookedService] wraps are waited for as part of
  /// it. Each app waits for its own [timeout], but a service is warned about
  /// once in the run, as is one that a service warned about wraps, or that
  /// wraps it: it is the same close that is left.
  Future<void> closeService(
    Service service,
    Logger logger, [
    Duration? timeout,
  ]) {
    var closing = _close(service, logger);
    if (timeout == null) return closing;
    return closing.timeout(
      timeout,
      onTimeout: () {
        if (!_warnOnce(service)) return;
        logger.warning(
          'A service, ${service.runtimeType}, did not close within $timeout; '
          'it is left closing',
        );
      },
    );
  }

  /// Whether [service] is the first of the services it wraps, and that wrap
  /// it, to be warned about; it and those it wraps are then marked warned.
  bool _warnOnce(Service service) {
    var wrapped = [service];
    for (Service s = service; s is HookedService;) {
      s = s.inner;
      wrapped.add(s);
    }
    if (wrapped.any(_warned.contains)) return false;
    _warned.addAll(wrapped);
    return true;
  }

  Future<void> _close(Service service, Logger logger) => _services[service] ??=
      runZoned(
        () => Future.sync(service.close),
        zoneValues: {
          closeInnerZoneKey: (Service inner) => _close(inner, logger),
        },
      ).then<void>(
        (_) {},
        onError: (Object e, StackTrace st) {
          _failures[service] = e;
          if (service is! HookedService ||
              !identical(_failures[service.inner], e)) {
            logger.severe('Failed to close a service', e, st);
          }
          Error.throwWithStackTrace(e, st);
        },
      );
}

/// A router of [Angel.chain], whose `mount` makes [app] the parent of an app
/// mounted on it, or on a router mounted on it, as [Angel.mount] does.
class _AppChain extends ChainedRouter<RequestHandler> {
  final Angel app;

  _AppChain(this.app, super.root, super.middleware);

  /// With the handlers of the annotations of [handler], as of a route of
  /// [app].
  @override
  Route<RequestHandler> addRoute(
    String method,
    String path,
    dynamic handler, {
    Iterable<RequestHandler> middleware = const [],
  }) => super.addRoute(
    method,
    path,
    handler,
    middleware: [
      ...middleware,
      ...handlersOfRoute(handler as RequestHandler, app.container.reflector),
    ],
  );

  @override
  SymlinkRoute<RequestHandler> mount(
    String path,
    Router<RequestHandler> router,
  ) {
    app._adopt(router);
    return super.mount(path, router);
  }
}

/// A router of `Angel.group`, whose `mount` makes [app] the parent of an app
/// mounted on it, or on a router mounted on it, as [Angel.mount] does, as do the routers of its own groups
/// and chains.
class _AppGroup extends Router<RequestHandler> {
  final Angel app;

  _AppGroup(this.app);

  /// With the handlers of the annotations of [handler], as of a route of
  /// [app].
  @override
  Route<RequestHandler> addRoute(
    String method,
    String path,
    RequestHandler handler, {
    Iterable<RequestHandler> middleware = const [],
  }) => super.addRoute(
    method,
    path,
    handler,
    middleware: [
      ...middleware,
      ...handlersOfRoute(handler, app.container.reflector),
    ],
  );

  @override
  SymlinkRoute<RequestHandler> mount(
    String path,
    Router<RequestHandler> router,
  ) {
    app._adopt(router);
    return super.mount(path, router);
  }

  @override
  ChainedRouter<RequestHandler> createChain(
    Iterable<RequestHandler> middleware,
  ) => _AppChain(app, this, middleware);

  @override
  Router<RequestHandler> createGroup() => _AppGroup(app);
}
