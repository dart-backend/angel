import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:meta/meta.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf.dart';

import 'shelf_request.dart';
import 'shelf_response.dart';
import 'shelf_session.dart';

/// An empty stream. [AngelShelf] listens to [AngelShelf.incomingRequests]
/// instead.
Future<Stream<Request>> process(dynamic param1, int param2) {
  return Future.value(Stream.empty());
}

/// Serves an Angel app through shelf: give its [handler] to a shelf server, or
/// its [middleware] to a shelf pipeline.
class AngelShelf
    extends
        Driver<
          shelf.Request,
          ShelfResponseContext?,
          Stream<shelf.Request>,
          ShelfRequestContext,
          ShelfResponseContext
        > {
  /// The requests of the server that [startServer] starts. Those given to
  /// [handler] or [middleware] do not pass through it.
  final StreamController<shelf.Request> incomingRequests = StreamController();

  /// Makes the response of [handler] to a request that the app does not answer.
  final FutureOr<shelf.Response> Function()? notFound;

  /// The sessions of the clients.
  final ShelfSessions _sessions;

  /// How long a session may go unused before it is discarded.
  Duration get sessionTimeout => _sessions.timeout;

  /// Creates an adapter for [app].
  ///
  /// [notFound] defaults to a plain `404`, and [sessionTimeout] is how long a
  /// session may go unused.
  AngelShelf(
    Angel app, {
    FutureOr<shelf.Response> Function()? notFound,
    Duration sessionTimeout = const Duration(minutes: 20),
  }) : _sessions = ShelfSessions(
         sessionTimeout,
         onTimeoutFailed: (e, st) =>
             app.logger.severe('The onTimeout of a session failed', e, st),
       ),
       notFound = notFound ?? (() => shelf.Response.notFound('Not Found')),
       super(app, process, useZone: false);

  /// The requests in progress, which [drain] waits for.
  final Set<Future<void>> _handling = {};

  Future<void>? _draining;

  /// Has the response of a request that no handler has answered stay open, for
  /// shelf to answer, if this is used as a middleware.
  @override
  @protected
  bool leaveUnanswered(ShelfResponseContext response) {
    response.closeSilently();
    return true;
  }

  /// Waits for the requests in progress, up to [closeTimeout].
  ///
  /// It cannot stop the shelf server from sending more: close that first.
  @override
  Future<void> drain() => _draining ??= _drain();

  Future<void> _drain() async {
    var elapsed = Stopwatch()..start();
    await super.drain();
    var left = closeTimeout - elapsed.elapsed;
    if (_handling.isEmpty || left.isNegative) return;
    await Future.wait(_handling.toList())
        .then<void>((_) {})
        .timeout(left, onTimeout: () {});
  }

  @override
  Future<void> close() {
    incomingRequests.close();
    return super.close();
  }

  @override
  Future<Stream<shelf.Request>> Function(dynamic, int) get serverGenerator =>
      (_, _) async => incomingRequests.stream;

  static UnsupportedError _unsupported() => UnsupportedError(
    'AngelShelf cannot mount a standalone server, or return a URI.',
  );

  /// Answers a request that failed [checkRequestFraming] through Angel's
  /// error pipeline, so `app.errorHandler`, finalizers and logging apply as
  /// for any other error.
  ///
  /// The request context drops the framing headers (see
  /// [ShelfRequestContext.framingError]); the error response never reads the
  /// body.
  Future<shelf.Response> _rejectFraming(
    AngelHttpException e,
    StackTrace st,
    shelf.Request request,
  ) async {
    app.logger.warning(e.message, e, st);
    var response = ShelfResponseContext(app);
    var req = await createRequestContext(request, response);
    var res = await createResponseContext(req.rawRequest, response, req);
    return handleAngelHttpException(e, st, req, res, req.rawRequest, response);
  }

  /// Runs the handlers, and returns their response: once they are done, or
  /// already when one streams its body, as it then waits for shelf to read it.
  /// `null` if none answered. Fails with a [shelf.HijackException], for the
  /// shelf adapter, if one hijacked the request.
  ///
  /// [onUnanswered] gets the request then, unless it could not be made.
  Future<shelf.Response?> _respond(
    shelf.Request request, {
    void Function(ShelfRequestContext req)? onUnanswered,
  }) {
    var response = ShelfResponseContext(app);
    var answer = Completer<shelf.Response?>();
    response.handedOver.then((handedOver) {
      if (!answer.isCompleted) answer.complete(handedOver);
    });
    late Future<void> handling;
    handling = Future.sync(() => handleRawRequest(request, response))
        .then(
          (result) {
            if (answer.isCompleted) return;
            if (response.isHijacked) {
              answer.completeError(const shelf.HijackException());
              return;
            }
            // Nothing else would tell shelf of an error here, and the client
            // would wait for ever.
            try {
              if (result is! shelf.Response && response.isOpen) {
                if (response.correspondingRequest case var req?) {
                  req.discardNewSession();
                  onUnanswered?.call(req);
                }
              }
              answer.complete(
                result is shelf.Response
                    ? result
                    : response.isOpen
                    ? null
                    : response.shelfResponse,
              );
            } catch (e, st) {
              answer.completeError(e, st);
            }
          },
          onError: (Object e, StackTrace st) {
            if (!answer.isCompleted) {
              answer.completeError(e, st);
            } else {
              app.logger.severe('Failed after the response was sent', e, st);
            }
          },
        )
        .whenComplete(() => _handling.remove(handling));
    _handling.add(handling);
    return answer.future;
  }

  /// Answers [request] with the app, or else with [notFound].
  Future<shelf.Response> handler(shelf.Request request) async {
    shelf.Request checked;
    try {
      checked = checkRequestFraming(request);
    } on AngelHttpException catch (e, st) {
      return _rejectFraming(e, st, request);
    }
    return await _respond(checked) ?? await notFound!();
  }

  /// Answers a request with the app, or else passes it on to [handler]. It is a
  /// shelf `Middleware`.
  shelf.Handler middleware(shelf.Handler handler) {
    return (request) async {
      shelf.Request checked;
      try {
        checked = checkRequestFraming(request);
      } on AngelHttpException catch (e, st) {
        return _rejectFraming(e, st, request);
      }
      // The checked request, so the inner handler can read its length.
      var next = checked;
      var response = await _respond(
        checked,
        onUnanswered: (req) => next = req.forNextHandler(checked),
      );
      return response ?? await handler(next);
    };
  }

  @override
  Future<shelf.Response> handleAngelHttpException(
    AngelHttpException e,
    StackTrace st,
    RequestContext? req,
    ResponseContext? res,
    shelf.Request request,
    ShelfResponseContext? response, {
    bool ignoreFinalizers = false,
  }) async {
    response?.clearFailure();
    await super.handleAngelHttpException(
      e,
      st,
      req,
      res,
      request,
      response,
      ignoreFinalizers: ignoreFinalizers,
    );
    return response!.shelfResponse;
  }

  @override
  void addCookies(ShelfResponseContext? response, Iterable<Cookie> cookies) {
    // Nothing: `shelfResponse` has those of the response itself.
  }

  @override
  Future closeResponse(ShelfResponseContext? response) {
    return response!.close();
  }

  @override
  Future<void> endFailedDetachedResponse(
    ShelfResponseContext? response,
    Object error,
  ) async => response!.failDetached(error);

  @override
  Uri get uri => throw _unsupported();

  static final RegExp _straySlashes = RegExp(r'(^/+)|(/+$)');

  @override
  Future<ShelfRequestContext> createRequestContext(
    shelf.Request request,
    ShelfResponseContext? response,
  ) {
    var path = request.url.path.replaceAll(_straySlashes, '');
    if (path.isEmpty) {
      path = '/';
    } else if (request.url.path.startsWith('/')) {
      // It has the slashes after the first, so this is of `//a`, which is not
      // `/a`: the framework gives it to no route.
      path = '/${request.url.path}';
    }
    var rq = ShelfRequestContext(
      app,
      app.container.createChild(),
      request,
      path,
    )..useSessions(_sessions, () => response?.headersSent ?? false);
    return Future.value(rq);
  }

  @override
  Future<ShelfResponseContext> createResponseContext(
    shelf.Request request,
    ShelfResponseContext? response, [
    ShelfRequestContext? correspondingRequest,
  ]) {
    // Return the original response.
    return Future.value(
      response!
        ..correspondingRequest = correspondingRequest
        ..serializer = app.serializer ?? json.encode
        ..encoders.addAll(app.encoders),
    );
  }

  @override
  Stream<ShelfResponseContext?> createResponseStreamFromRawRequest(
    shelf.Request request,
  ) {
    return Stream.fromIterable([null]);
  }

  @override
  void setChunkedEncoding(ShelfResponseContext? response, bool value) {
    response!.chunked = value;
  }

  @override
  void setContentLength(ShelfResponseContext? response, int length) {
    response!.contentLength = length;
  }

  @override
  void setHeader(ShelfResponseContext? response, String key, String value) {
    response!.headers[key] = value;
  }

  @override
  void setStatusCode(ShelfResponseContext? response, int value) {
    response!.statusCode = value;
  }

  @override
  void writeStringToResponse(ShelfResponseContext? response, String value) {
    response!.write(value);
  }

  @override
  void writeToResponse(ShelfResponseContext? response, List<int> data) {
    response!.add(data);
  }
}
