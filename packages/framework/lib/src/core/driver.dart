import 'dart:async';
import 'dart:io' show Cookie, HttpException;

import 'package:angel3_http_exception/angel3_http_exception.dart';
import 'package:angel3_route/angel3_route.dart';
import 'package:belatuk_combinator/belatuk_combinator.dart';
import 'package:meta/meta.dart';
import 'package:stack_trace/stack_trace.dart';
import 'package:tuple/tuple.dart';

import '../util.dart';
import 'annotation_handlers.dart' show reflectWith, reflectorsOf;
import 'abort.dart';
import 'around.dart' show PipelineHandlers, runHandlers;
import 'core.dart';
import 'hosting.dart';

/// Base driver class for Angel implementations.
///
/// Powers both AngelHttp and AngelHttp2.
abstract class Driver<
  Request,
  Response,
  Server extends Stream<Request>,
  RequestContextType extends RequestContext,
  ResponseContextType extends ResponseContext
> {
  /// The application that answers the requests.
  final Angel app;

  /// Whether each request runs in an error zone of its own, which also catches
  /// the errors of futures that its handlers do not await.
  final bool useZone;
  bool _closed = false;

  StreamSubscription<Request>? _sub;

  /// The requests in progress, which [drain] lets finish.
  final Set<Future<void>> _inFlight = {};

  Future<void>? _draining;

  /// How long [drain] waits for the requests in progress to finish, before
  /// it closes their connections, and [close] for the startup hooks of a
  /// [startServer] in progress.
  Duration closeTimeout = const Duration(seconds: 10);
  //final log = Logger('Driver');

  /// The function used to bind this instance to a server..
  final Future<Server> Function(dynamic, int) serverGenerator;

  /// Creates a driver that serves [app] on the server that [serverGenerator]
  /// binds.
  Driver(this.app, this.serverGenerator, {this.useZone = true});

  /// The path at which this server is listening for requests.
  Uri get uri;

  /// The native server running this instance.
  Server? server;

  /// Binds a server to [address] and [port], with [serverGenerator].
  Future<Server> generateServer(Object? address, int port) =>
      serverGenerator(address, port);

  /// The start of the app that [startServer] made, which [close] ends.
  AppStart? _appStart;

  /// The run of [startServer], until it listens or fails, which [close]
  /// waits for.
  Future<void>? _starting;

  /// Whether a [startServer] runs, or has started the server: a driver
  /// serves one server, of one start.
  bool _startedOnce = false;

  /// Whether [_starting] is in progress.
  bool _isStarting = false;

  /// Whether [close] does not wait for [_starting], after [closeTimeout], or
  /// as a startup hook that the start waits for called it: the start then
  /// stops itself, once its startup hooks are done.
  bool _startLeft = false;

  /// Starts, and returns the server.
  ///
  /// If binding fails (e.g. the port is in use), the original error is
  /// rethrown. If a startup hook fails, the bound server is closed again, so
  /// it does not keep holding the port, and the hook's error is rethrown.
  /// Either way the app is not started, and [close] then ends none of its
  /// starts: only the apps in none are closed.
  ///
  /// If serving fails once the startup hooks have run, as
  /// `Angel.optimizeForProduction` does of routes it cannot flatten, or
  /// listening to a server that something else listens to already, the
  /// server is closed, the start is stopped, so that the shutdown hooks run
  /// and the app is closed, and the error is rethrown. The app cannot be
  /// started again then.
  ///
  /// A driver that is closed does not start: this fails with a
  /// [StateError], before it binds, or, if [close] is called while it
  /// starts, once the server is bound, or the startup hooks have run, with
  /// the server closed again. That [close] waits for the start, and then
  /// stops the app as of a driver that started; if the start, of the bind
  /// or the startup hooks, runs longer than [closeTimeout], it closes the
  /// server and returns, and the app is stopped here, once the start is
  /// done, or has failed.
  ///
  /// A driver serves one server: called again while a start runs, or once
  /// it has started, this fails with a [StateError], before it binds; make
  /// another driver to serve the app on another server. A start that
  /// failed may be tried again.
  Future<Server> startServer([Object? address, int port = 0]) {
    if (_closed) {
      return Future.error(
        StateError('This driver is closed; make a new one to start a server.'),
      );
    }
    if (_startedOnce) {
      return Future.error(
        StateError(
          'This driver has started a server; make another driver to serve '
          'the app on another server.',
        ),
      );
    }
    _startedOnce = _isStarting = true;
    var starting = _startServer(address, port);
    // Before the caller sees the failure, so that it may try again.
    _starting = starting.then<void>(
      (_) => _isStarting = false,
      onError: (_) => _startedOnce = _isStarting = false,
    );
    return starting;
  }

  Future<Server> _startServer(Object? address, int port) async {
    var host = address ?? '127.0.0.1';

    Server server;
    try {
      server = await generateServer(host, port);
    } catch (e, st) {
      app.logger.severe('Failed to create server on $host:$port', e, st);
      // As close would have, of no start, had it not left this one.
      if (_startLeft) await _stopLeft(null);
      rethrow;
    }
    if (_closed) {
      await _closeUnserved(server);
      if (_startLeft) await _stopLeft(null);
      throw StateError('This driver was closed while it bound its server.');
    }
    this.server = server;

    try {
      // Of the apps mounted on it too.
      _appStart = await app.runStartupHooks();
    } catch (e, st) {
      app.logger.severe('A startup hook failed; closing the server', e, st);
      // Unless close, which left the start, closed it.
      if (identical(this.server, server)) {
        this.server = null;
        try {
          await closeServer(server);
        } catch (_) {
          // Already failing; the hook's error is the one to report.
        }
      }
      // As close would have, of no start.
      if (_startLeft) await _stopLeft(null);
      rethrow;
    }
    if (_closed) {
      // close waits for this, then stops the start, unless it left it.
      if (identical(this.server, server)) {
        this.server = null;
        await _closeUnserved(server);
      }
      if (_startLeft) await _stopLeft(_appStart);
      throw StateError(
        'This driver was closed while its startup hooks ran; its server is '
        'closed.',
      );
    }

    try {
      app.optimizeForProduction();
      // Served in a zone of its own: an error of a connection that escapes
      // its request (as `dart:io` reports a response's abort) is logged,
      // rather than reaching the root zone, where it would terminate the
      // server. Not with runZonedGuarded, which would log an error that
      // `listen` throws too, as if the server were serving.
      var zone = Zone.current.fork(
        specification: ZoneSpecification(
          handleUncaughtError: (_, _, _, e, st) {
            if (isAbortError(e)) return;
            app.logger.severe('Uncaught error of a connection', e, st);
          },
        ),
      );
      _sub = zone.run(() => Angel.runOutsideStart(() => server.listen(_serve)));
    } catch (e, st) {
      app.logger.severe('Failed to serve once started; closing', e, st);
      this.server = null;
      await _closeUnserved(server);
      // The hooks ran, so the start is stopped, as close would have: its
      // shutdown hooks run, and the app is closed. Nothing has awaited since
      // the driver was found open, so close is not waiting to stop it.
      var start = _appStart;
      _appStart = null;
      await _stopLeft(start);
      rethrow;
    }
    return server;
  }

  void _serve(Request request) {
    var stream = createResponseStreamFromRawRequest(request);
    // A broken connection (e.g. HTTP/2) errors outside the per-request
    // error zone. Left unhandled it would terminate the whole server.
    stream.listen(
      (response) => handleRawRequestSafely(request, response),
      onError: (Object e, StackTrace st) {
        app.logger.warning('Connection error', e, st);
      },
    );
  }

  /// Stops [start], as [close] would have, had it not left the start, or of
  /// a start that failed once its hooks ran: a failure of it is logged, as
  /// the caller waits for the start's own error, or for none.
  Future<void> _stopLeft(AppStart? start) async {
    try {
      await app.stop(start: start);
    } catch (e, st) {
      app.logger.severe('Failed to stop an app once its start was done', e, st);
    }
  }

  /// Closes [server], which did not serve, as [close] closed the driver
  /// while it started.
  Future<void> _closeUnserved(Server server) async {
    try {
      await closeServer(server);
    } catch (e, st) {
      app.logger.warning('Failed to close the server', e, st);
    }
  }

  /// Closes a [server] created by [generateServer], with its connections:
  /// one that never started serving (see [startServer]), or one whose
  /// requests did not finish within [closeTimeout] (see [drain]). Drivers whose server can be closed should
  /// override this; the default does nothing.
  Future<void> closeServer(Server server) async {}

  /// Completes once the connections of the server are closed, after [drain]
  /// stopped accepting requests and those in progress finished: a response
  /// that has been sent may still be being written to its socket, which
  /// ending the process (or isolate) right away would cut off. [drain] waits
  /// for it within [closeTimeout]. The default completes at once.
  Future<void> connectionsClosed() async {}

  /// Shuts down the underlying server: it is [drain]ed, then the shutdown
  /// hooks run, and the app is closed.
  ///
  /// Called while [startServer] runs, it waits for the start, which then
  /// fails, and stops it: the shutdown hooks of the startup hooks that ran
  /// run too. It waits up to [closeTimeout]: of startup hooks that run
  /// longer, it closes the server, so that its port is free, and returns,
  /// and the start is stopped once they are done. Called by a startup hook
  /// that the start waits for, or by work that it started, it does so at
  /// once, as each would wait for the other.
  ///
  /// A handler still running after [closeTimeout] cannot be stopped: its
  /// connection is closed, but it runs on while the hooks run and the app is
  /// closed, so it may find services and resources gone.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;

    // A start in progress fails once it sees the driver closed, at its
    // next step: its start, of the hooks that ran, is the one to stop. Of
    // hooks that run on, as of a database that does not answer, the bound
    // server is closed, so the port is free, and the start stops itself
    // once they are done.
    if (_starting case var starting?) {
      var fromHook = _isStarting && app.mayBeAwaitedByStartupHook;
      var done =
          !fromHook &&
          await starting
              .then((_) => true)
              .timeout(closeTimeout, onTimeout: () => false);
      if (!done) {
        _startLeft = true;
        if (!fromHook) {
          app.logger.warning(
            'The startup hooks still ran after $closeTimeout; the driver is '
            'closed, and the app is stopped once they are done.',
          );
        }
        if (server case var bound?) {
          server = null;
          await _closeUnserved(bound);
        }
        return;
      }
    }

    await drain();

    // Of the apps mounted on it too: their shutdown hooks, while services
    // and configuration are still available, then their close, of those
    // whose last start this ends. Of no start, if it did not start, so that
    // it ends none of another driver's.
    await app.stop(start: _appStart);
  }

  /// Stops accepting requests, and waits up to [closeTimeout] for those in
  /// progress to finish, and their connections to close (see
  /// [connectionsClosed]); any still open then are closed (see
  /// [closeServer]). Unlike [close], it neither runs the
  /// shutdown hooks nor closes the app, so that a driver that shares its app
  /// with another (as `AngelHttp2` does for HTTP/1) can be drained alongside
  /// it. Calling it again returns the same future.
  Future<void> drain() => _draining ??= _drain();

  Future<void> _drain() async {
    // Cancelling stops accepting requests; a dart:io server then closes
    // each connection once its response is sent.
    await _sub?.cancel();
    var elapsed = Stopwatch()..start();
    Duration remaining() {
      var left = closeTimeout - elapsed.elapsed;
      return left.isNegative ? Duration.zero : left;
    }

    var timedOut = false;
    void onTimeout() => timedOut = true;
    if (_inFlight.isNotEmpty) {
      await Future.wait(_inFlight.toList())
          .then<void>((_) {})
          .timeout(remaining(), onTimeout: onTimeout);
    }
    if (!timedOut) {
      await connectionsClosed().timeout(remaining(), onTimeout: onTimeout);
    }
    var server = this.server;
    if (timedOut && server != null) {
      try {
        await closeServer(server);
      } catch (e, st) {
        app.logger.warning('Failed to close the server', e, st);
      }
    }
  }

  /// Creates the [RequestContext] of a raw [request].
  Future<RequestContextType> createRequestContext(
    Request request,
    Response response,
  );

  /// Creates the [ResponseContext] of a raw [response], which answers
  /// [correspondingRequest].
  Future<ResponseContextType> createResponseContext(
    Request request,
    Response response, [
    RequestContextType? correspondingRequest,
  ]);

  /// Sets the header [key] of [response] to [value].
  void setHeader(Response response, String key, String value);

  /// Leaves out a header that [response] has by default, or the
  /// `content-length` of [setContentLength], for a response without it. Does
  /// nothing by default.
  void removeHeader(Response response, String key) {}

  /// Undoes [setHeader] for [key]: [response] has its default again, if any.
  @internal
  void resetHeader(Response response, String key) =>
      removeHeader(response, key);

  /// Sets the content length of [response], in bytes.
  void setContentLength(Response response, int length);

  /// Sets whether [response] is sent with chunked transfer encoding.
  void setChunkedEncoding(Response response, bool value);

  /// Whether the client of [request] can receive a chunked response; HTTP/1.0
  /// clients cannot, so a driver for them overrides this.
  bool supportsChunkedEncoding(Request request) => true;

  /// Whether a request that every handler continued past (returned `true`,
  /// or called the `next` of an `around` handler) without answering it is
  /// answered with a `404`, as one of no route is: past a fallback of
  /// middleware, for a path of no route.
  ///
  /// `false` by default, so that a driver that answers such a request
  /// itself keeps doing so, as `angel3_shelf`'s passes it on to a shelf
  /// handler; `AngelHttp` and `AngelHttp2` are `true`.
  bool get notFoundIfUnanswered => false;

  /// Whether to leave [response] unanswered, for what this driver passes such a
  /// request on to: called if there is no route for it, or if every handler
  /// continued past it. If `false`, as by default, the driver answers it.
  ///
  /// [sendResponse] is called either way, so a driver that returns `true` has to
  /// have [response] not be sent.
  @protected
  bool leaveUnanswered(ResponseContextType response) => false;

  /// Sets the status code of [response].
  void setStatusCode(Response response, int value);

  /// Adds [cookies] to [response].
  void addCookies(Response response, Iterable<Cookie> cookies);

  /// Writes text to the body of [response].
  void writeStringToResponse(Response response, String value);

  /// Writes bytes to the body of [response].
  void writeToResponse(Response response, List<int> data);

  /// Ends [response], so that no more can be written to it.
  Future closeResponse(Response response);

  /// Ends the raw [response] of a handler that [ResponseContext.detach]ed it,
  /// then failed with [error], so that the client is not left waiting for a
  /// response the handler will not finish: one with nothing sent is answered
  /// with a `500`, and one partly sent is aborted. One the handler closed, or
  /// whose connection it took, as a WebSocket upgrade does, is left as it
  /// is. It must not throw.
  ///
  /// The default does nothing; `AngelHttp` and `AngelHttp2` end theirs.
  Future<void> endFailedDetachedResponse(
    Response response,
    Object error,
  ) async {}

  /// The raw responses to give for [request]: one for each request of a
  /// connection that carries several, as an HTTP/2 one does.
  Stream<Response> createResponseStreamFromRawRequest(Request request);

  /// Like [handleRawRequest], but never fails: errors that happen outside the
  /// per-request error zone are logged and answered, since left unhandled
  /// they would terminate the whole server.
  ///
  /// A malformed request that cannot become a [RequestContext] (a
  /// [FormatException], or an [HttpException] from parsing its headers) is
  /// answered with `400 Bad Request`, and an [AngelHttpException] with its
  /// status code. Any other error is a server bug, answered with
  /// `500 Internal Server Error`.
  Future<void> handleRawRequestSafely(Request request, Response response) {
    late Future<void> handled;
    handled = _handleRawRequestSafely(
      request,
      response,
    ).whenComplete(() => _inFlight.remove(handled));
    _inFlight.add(handled);
    return handled;
  }

  Future<void> _handleRawRequestSafely(Request request, Response response) {
    return handleRawRequest(request, response).catchError((
      Object e,
      StackTrace st,
    ) {
      var status = _statusCodeForUnhandledError(e);
      if (status >= 500) {
        app.logger.severe('Failed to handle request', e, st);
      } else {
        app.logger.warning('Failed to handle request', e, st);
      }
      try {
        setStatusCode(response, status);
        closeResponse(response);
      } catch (_) {
        // The response may already be unusable.
      }
    });
  }

  /// The status code [handleRawRequestSafely] answers [error] with.
  static int _statusCodeForUnhandledError(Object error) => switch (error) {
    AngelHttpException(:var statusCode) => statusCode,
    FormatException() || HttpException() => 400,
    _ => 500,
  };

  /// Handles a single request.
  Future handleRawRequest(Request request, Response response) {
    // Future.sync turns a synchronous throw into a failed Future, so callers'
    // error handlers see it.
    return Future.sync(() => createRequestContext(request, response)).then((
      req,
    ) {
      reflectWith(req, reflectorsOf(app));
      return createResponseContext(request, response, req).then((res) {
        Future handle() {
          var path = req.path;
          if (path == '/') path = '';

          Tuple4<
            List,
            Map<String, dynamic>,
            ParseResult<RouteResult>,
            MiddlewarePipeline
          >?
          resolveTuple() {
            var r = app.optimizedRouter;
            // Not through the router's own cache: in production this one is
            // in front of it, with the same keys, so it would only miss.
            var resolved = resolveRequest(
              r,
              path,
              req.method,
              strip: false,
              cached: false,
            );
            if (resolved.isEmpty) return null;
            var pipeline = MiddlewarePipeline<RequestHandler>(resolved);
            return Tuple4(
              pipeline.handlers,
              resolved.fold<Map<String, dynamic>>(
                <String, dynamic>{},
                (out, r) => out..addAll(r.allParams),
              ),
              resolved.first.parseResult,
              pipeline,
            );
          }

          // The method's length first, so that one key is of one method and
          // path only: of `GET` and `users`, not also of `GE` and `Tusers`,
          // which a method override can ask for. Otherwise a request could
          // cache its routes, as a fallback, for another's.
          var cacheKey = '${req.method.length}:${req.method}$path';
          var tuple = isUnroutable(path)
              ? null
              : app.environment.isProduction
              ? _cachedResolve(cacheKey, resolveTuple)
              : resolveTuple();
          if (tuple == null) {
            if (leaveUnanswered(res)) {
              return sendResponse(request, response, req, res);
            }
            throw AngelHttpException.notFound();
          }
          var line = tuple.item4 as MiddlewarePipeline<RequestHandler>;
          var it = MiddlewarePipelineIterator<RequestHandler>(line);

          req.params.addAll(tuple.item2);

          req.container
            ?..registerSingleton<RequestContext>(req)
            ..registerSingleton<ResponseContext>(res)
            ..registerSingleton<MiddlewarePipeline>(tuple.item4)
            ..registerSingleton<MiddlewarePipeline<RequestHandler>>(line)
            ..registerSingleton<MiddlewarePipelineIterator>(it)
            ..registerSingleton<MiddlewarePipelineIterator<RequestHandler>>(it)
            ..registerSingleton<ParseResult<RouteResult>?>(tuple.item3)
            ..registerSingleton<ParseResult?>(tuple.item3);

          if (!app.environment.isProduction) {
            req.container?.registerSingleton<Stopwatch>(Stopwatch()..start());
          }

          return runPipeline(it, req, res, app).then((continued) {
            // Every handler continued, as a fallback that returns `true`
            // (or calls `next`) does, and none answered: there is no route
            // for the request, as when none matched.
            if (continued &&
                !leaveUnanswered(res) &&
                notFoundIfUnanswered &&
                _unanswered(res)) {
              throw AngelHttpException.notFound();
            }
            return sendResponse(request, response, req, res);
          });
        }

        if (useZone == false) {
          Future f;

          try {
            f = handle();
          } catch (e, st) {
            f = Future.error(e, st);
          }

          return f
              // A FormatException too: one of what the client sent is a 400
              // AngelHttpException already, and any other may tell of the
              // server's own data.
              .catchError((e, StackTrace st) {
                throw _unexpected(e, st);
              }, test: (e) => e is! AngelHttpException)
              .catchError((ee, StackTrace st) {
                //print(">>>> Framework error: $ee");
                //var t = (st).runtimeType;
                //print(">>>> StackTrace: $t");
                AngelHttpException e;
                if (ee is AngelHttpException) {
                  e = ee;
                } else {
                  e = _unexpected(ee, st);
                }

                var error = e.error ?? e;
                var trace = Trace.from(StackTrace.current).terse;
                app.logger.severe(e.message, error, trace);

                return handleAngelHttpException(
                  e,
                  st,
                  req,
                  res,
                  request,
                  response,
                );
              })
              .onError<Object>((e, st) async {
                await _closeUnanswered(req);
                Error.throwWithStackTrace(e, st);
              });
        } else {
          // Completed explicitly once the request is done: an error inside
          // the request's error zone never reaches listeners outside it, so
          // a future returned from the zone would never complete whenever a
          // handler throws.
          var done = Completer<void>();
          void finish() {
            if (!done.isCompleted) done.complete();
          }

          void logStray(Object error, StackTrace stackTrace) {
            app.logger.severe(
              'Uncaught error in the zone of a request whose response was '
              'detached, of what its handler left running',
              error,
              Trace.from(stackTrace).terse,
            );
          }

          // Answers the request after a failure: of the handlers, or of what
          // they left running in the zone of a response not detached, if
          // [stray].
          void failed(
            Object error,
            StackTrace stackTrace, {
            bool stray = false,
          }) {
            var trace = Trace.from(stackTrace).terse;
            // Whether the handler, which detached since, finishes the request.
            var left = false;
            // TODO: To be revisited
            Future(() {
                  // The handler runs on, and owns the response now.
                  if (stray && res.isDetached) {
                    left = true;
                    logStray(error, stackTrace);
                    return null;
                  }

                  AngelHttpException e;

                  // As without the zone, of a FormatException too.
                  if (error is AngelHttpException) {
                    e = error;
                  } else {
                    e = _unexpected(error, stackTrace);
                  }

                  app.logger.severe(e.message, error, trace);

                  return handleAngelHttpException(
                    e,
                    trace,
                    req,
                    res,
                    request,
                    response,
                  );
                })
                .catchError((e, StackTrace st) {
                  var trace = Trace.from(st).terse;
                  try {
                    setStatusCode(response, 500);
                  } catch (_) {
                    // The headers are sent already.
                  }
                  closeResponse(response);
                  // Ideally, we won't be in a position where an absolutely fatal error occurs,
                  // but if so, we'll need to log it.
                  app.logger.severe(
                    'Fatal error occurred when processing $uri.',
                    e,
                    trace,
                  );
                  return _closeUnanswered(req);
                })
                .whenComplete(() {
                  if (!left) finish();
                });
          }

          // Outside the request's zone, so that a failure to answer it is
          // not taken for one of its own.
          var outer = Zone.current;

          var zoneSpec = ZoneSpecification(
            print: (self, parent, zone, line) {
              app.logger.info(line);
            },
            handleUncaughtError: (self, parent, zone, error, stackTrace) {
              // Of what a handler that detached the response left running in
              // the zone, as a WebSocket: the handlers' own failures reach
              // `failed` through their future, so this one is not theirs.
              // The handler owns the response and the request still, so they
              // are neither ended nor closed, though it may still be
              // running, or have just returned, its work started.
              if (res.isDetached) {
                logStray(error, stackTrace);
                return;
              }
              failed(error, stackTrace, stray: true);
            },
          );

          var zone = outer.fork(specification: zoneSpec);
          req.container?.registerSingleton<Zone>(zone);
          req.container?.registerSingleton<ZoneSpecification>(zoneSpec);

          // If a synchronous error is thrown, it's not caught by `zone.run`,
          // so use a try/catch, and recover when need be.

          try {
            // On failure, `failed` finishes once the error response has
            // been sent.
            zone.run(
              () => handle().then(
                (_) => finish(),
                onError: (Object e, StackTrace st) =>
                    outer.run(() => failed(e, st)),
              ),
            );
          } catch (e, st) {
            failed(e, st);
          }
          return done.future;
        }
      });
    });
  }

  /// Closes [req], as sending its response failed, which would have: its
  /// shutdown hooks release what the handlers hold for it. One that fails is
  /// logged.
  Future<void> _closeUnanswered(RequestContext req) async {
    try {
      await req.close();
    } catch (e, st) {
      app.logger.severe('Failed to close a request', e, st);
    }
  }

  /// The `500` an unexpected [error] of a request is answered with: of its
  /// text in development, and in production of none, as it may tell what
  /// clients should not know, as a connection string. It is logged either
  /// way, as the exception's [AngelHttpException.error].
  AngelHttpException _unexpected(Object? error, StackTrace stackTrace) {
    var message = app.environment.isProduction ? null : error?.toString();
    return message == null
        ? AngelHttpException(stackTrace: stackTrace, error: error)
        : AngelHttpException(
            stackTrace: stackTrace,
            error: error,
            message: message,
          );
  }

  /// Looks up [key] in [Angel.handlerCache], resolving and caching on a miss.
  ///
  /// The cache is LRU-bounded by [Angel.maxHandlerCacheSize]: keys are request
  /// paths, so without a bound, distinct paths (e.g. `/users/1`, `/users/2`)
  /// would grow it indefinitely.
  Tuple4<
    List,
    Map<String, dynamic>,
    ParseResult<RouteResult>,
    MiddlewarePipeline
  >?
  _cachedResolve(
    String key,
    Tuple4<
      List,
      Map<String, dynamic>,
      ParseResult<RouteResult>,
      MiddlewarePipeline
    >?
    Function()
    resolve,
  ) {
    var cache = app.handlerCache;
    if (cache.maxSize <= 0) return resolve();
    if (cache[key] case var cached?) return cached;
    var resolved = resolve();
    if (resolved != null) cache[key] = resolved;
    return resolved;
  }

  /// Handles an [AngelHttpException].
  Future handleAngelHttpException(
    AngelHttpException e,
    StackTrace st,
    RequestContext? req,
    ResponseContext? res,
    Request request,
    Response response, {
    bool ignoreFinalizers = false,
  }) {
    if (req == null || res == null) {
      try {
        app.logger.severe('500 Internal Server Error', e, st);
        setStatusCode(response, 500);
        writeStringToResponse(response, '500 Internal Server Error');
        closeResponse(response);
      } catch (e) {
        app.logger.severe('500 Internal Server Error', e);
      }
      return Future.value();
    }

    // The status and headers are sent, so an error page would only be
    // appended to the body, under the status already sent.
    if (res.isOpen && res.headersSent) {
      app.logger.severe(
        'Failed after the response headers were sent; the response is '
        'aborted.',
        e.error ?? e,
        st,
      );
      return res.abort(e.error ?? e, st).then((_) => req.close());
    }

    // A handler that detached the response, then failed: it will not finish
    // the response, nor close the request, as it would once done, so the
    // driver ends the one, as far as it can, and the other is closed here,
    // which runs its shutdown hooks.
    if (res.isDetached) {
      return endFailedDetachedResponse(
        response,
        e.error ?? e,
      ).whenComplete(req.close);
    }

    Future handleError;

    if (!res.isOpen) {
      handleError = Future.value();
    } else {
      // Of the body that the failed handler was to send, not of the error's: the
      // client could not read that.
      res.headers
        ..remove('content-length')
        ..remove('content-encoding');
      // Nor is what it wrote of that body, but did not send, part of the
      // error page.
      res.discardUnsent(reopen: true);
      res.statusCode = e.statusCode;
      Future answer(Angel app) =>
          Future.sync(() => app.errorHandler(e, req, res)).then((result) {
            return app
                .executeHandler(result, req, res)
                .then((_) => res.close());
          });

      // Of an app of a HostnameRouter, if its handler failed.
      var failed = res.answeringApps = res.appsOfFailure(e);
      var hosted = failed.indexWhere((app) => app.hasErrorHandler);
      handleError = hosted == -1
          ? answer(app)
          : runInApps(
              failed.sublist(hosted),
              req,
              res,
              () => answer(failed[hosted]),
            );
    }

    return handleError.then(
      (_) => sendResponse(
        request,
        response,
        req,
        res,
        ignoreFinalizers: ignoreFinalizers == true,
      ),
    );
  }

  /// Sends a response.
  Future sendResponse(
    Request request,
    Response response,
    RequestContext req,
    ResponseContext res, {
    bool ignoreFinalizers = false,
  }) {
    // Of a handler that detached the response, which writes and closes it:
    // no finalizers run, and nothing is written to it. The handler closes the
    // request too, as ResponseContext.detach says, unless it fails (see
    // handleAngelHttpException).
    if (res.isDetached) return Future.value();

    //app.logger.fine("Calling SendResponse");
    Future<void> cleanup(_) {
      if (!app.environment.isProduction && req.container!.has<Stopwatch>()) {
        var sw = req.container!.make<Stopwatch>();
        app.logger.fine(
          "${res.statusCode} ${req.method} ${req.uri} (${sw.elapsedMilliseconds} ms)",
        );
      }
      return req.close();
    }

    // TODO: Debugging header
    /*
    for (var key in res.headers.keys) {
      app.logger.fine("Response header key: $key");
    }
    */

    if (!res.isBuffered) {
      //if (res.isOpen) {
      var closed = res.close();
      if (res.answeringApps.isNotEmpty) {
        closed = closed.onError<Object>((e, st) {
          res.noteFailure(e, res.answeringApps);
          Error.throwWithStackTrace(e, st);
        });
      }
      return closed.then(cleanup);
      //}
      //return Future.value();
    }

    //app.logger.fine("Calling finalizers");

    var finalizers = ignoreFinalizers == true
        ? Future.value()
        : res.runFinalizers(req);

    return finalizers.then((_) {
      //if (res.isOpen) res.close();

      late List<int> outputBuffer;
      late bool hasBody, isHead;
      try {
        // Chosen before headers are sent, since choosing can add a header.
        var encoding = res.selectedEncoder;
        res.validateHeaders();
        for (var key in res.headers.keys) {
          app.logger.fine("Response header key: $key");
          try {
            setHeader(response, key, res.headers[key] ?? '');
          } on Exception catch (e) {
            // Else the error page would fail as well.
            res.headers.remove(key);
            throw AngelHttpException(
              message: 'Invalid response header "$key".',
              error: e,
            );
          }
        }
        if (!res.headers.containsKey('content-type')) {
          removeHeader(response, 'content-type');
        }

        // Of a status without a body, nor is a length sent: a cache may take it
        // for that of the file that a 304 is about.
        hasBody = res.statusCode != 204 && res.statusCode != 304;
        // A handler that writes no body for a HEAD request may have set the length
        // that the GET response has, as `streamFile` does.
        isHead = req.method == 'HEAD' || req.originalMethod == 'HEAD';
        // A client that sent another method would wait for a body of that length.
        var isOverride = isHead && req.originalMethod != 'HEAD';
        var isEmpty = res.buffer?.isEmpty ?? true;
        var headLength = isHead && !isOverride && hasBody && isEmpty
            ? int.tryParse(res.headers['content-length'] ?? '')
            : null;
        setContentLength(
          response,
          headLength ?? (hasBody && !isOverride ? res.buffer?.length ?? 0 : 0),
        );
        if (!hasBody) removeHeader(response, 'content-length');
        // The length is known, so Content-Length is used unless chunked
        // encoding is asked for (HTTP/1.0 clients do not support it).
        setChunkedEncoding(
          response,
          hasBody && (res.chunked ?? false) && supportsChunkedEncoding(request),
        );

        outputBuffer = res.buffer?.toBytes() ?? <int>[];

        if (encoding != null) {
          setHeader(response, 'content-encoding', encoding.name);
          if (isOverride) {
            // The length stays 0.
          } else if (headLength == null) {
            outputBuffer = encoding.encoder.convert(outputBuffer);
            setContentLength(response, outputBuffer.length);
          } else {
            // The length is of the body before it is encoded; what it is once
            // encoded is not known.
            setContentLength(response, 0);
            removeHeader(response, 'content-length');
          }
        }
      } catch (e) {
        res.noteFailure(e, res.answeringApps);
        // Nothing is sent yet, so the client gets the error instead, also if the
        // handler has closed the response. That may have none of the headers
        // that were set, and is not encoded as the body was.
        for (var key in res.headers.keys) {
          resetHeader(response, key);
        }
        resetHeader(response, 'content-encoding');
        res.reopenBuffer();
        rethrow;
      }

      setStatusCode(response, res.statusCode);
      addCookies(response, res.cookies);
      // HEAD responses carry headers only.
      if (hasBody && !isHead) {
        writeToResponse(response, outputBuffer);
      }
      return closeResponse(response).then(cleanup);
    });
  }

  /// Runs a [MiddlewarePipeline]. Whether every handler of it continued
  /// (returned `true`, or called the `next` of an `around` handler).
  static Future<bool> runPipeline<
    RequestContextType extends RequestContext,
    ResponseContextType extends ResponseContext
  >(
    MiddlewarePipelineIterator<RequestHandler> it,
    RequestContextType req,
    ResponseContextType res,
    Angel app,
  ) async {
    // Each handler that returns `true` is followed by the next, of its route
    // and then of the routes after it; one made by `around` runs the rest.
    // Awaited, not returned, so the pipeline takes as many microtasks as it
    // did: code relies on them (see the README of performance/issue_2, fix 6).
    var continued = await runHandlers(PipelineHandlers(it, app), req, res, app);
    return continued;
  }

  /// Whether no handler has answered [res]: it is open, has sent nothing,
  /// has its default status, and buffered nothing.
  static bool _unanswered(ResponseContext res) =>
      res.isOpen &&
      !res.headersSent &&
      res.statusCode == 200 &&
      (res.buffer?.isEmpty ?? true);
}
