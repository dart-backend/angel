/// Not exported: the apps whose handlers run for a request of another app, as
/// those of a `HostnameRouter`.
library;

import 'dart:async';
import 'dart:convert';

import 'request_context.dart';
import 'response_context.dart';
import 'server.dart';

/// Has [res] use the views, routes, serializer and encoders of [app], and [req]
/// what is registered in its container, and, where it has none, those that they
/// used.
///
/// The function returned ends that. If the request is answered, the encoders
/// stay, as a buffered response is only encoded later, and so does the container
/// of a detached one, which its handler goes on with, as a WebSocket does.
///
/// Without [withEncoders], those of [res] stay as they are, as for an app that
/// is entered again: its handler may have removed some.
void Function({required bool isAnswered}) enterApp(
  Angel app,
  RequestContext req,
  ResponseContext res, {
  bool withEncoders = true,
}) {
  var hostedApps = res.hostedApps;
  res.hostedApps = [app, ...hostedApps];
  var endOverlay = req.container?.overlay(app.container);

  var previous = res.serializer;
  var serializer = app.serializer;
  // An app that is given none has this one.
  if (serializer == json.encode) serializer = null;
  if (serializer != null) res.serializer = serializer;

  var encoders = {if (withEncoders) ...app.encoders};
  var replaced = {for (var name in encoders.keys) name: res.encoders[name]};
  res.encoders.addAll(encoders);

  return ({required isAnswered}) {
    res.hostedApps = hostedApps;
    if (!isAnswered || !res.isDetached) endOverlay?.call();
    // Unless a handler has set another since.
    if (serializer != null && res.serializer == serializer) {
      res.serializer = previous;
    }
    if (isAnswered) return;
    for (var MapEntry(key: name, value: encoder) in encoders.entries) {
      if (!identical(res.encoders[name], encoder)) continue;
      if (replaced[name] case var other?) {
        res.encoders[name] = other;
      } else {
        res.encoders.remove(name);
      }
    }
  };
}

/// Runs [body], once the handlers of [apps], the innermost first, have answered
/// or failed, with what they used. Of a response that was answered, pass `false`
/// for [withEncoders], as theirs stayed.
Future<T> runInApps<T>(
  List<Angel> apps,
  RequestContext req,
  ResponseContext res,
  FutureOr<T> Function() body, {
  bool withEncoders = true,
}) async {
  var leave = [
    for (var app in apps.reversed)
      enterApp(app, req, res, withEncoders: withEncoders),
  ];
  try {
    return await body();
  } finally {
    for (var leaveApp in leave.reversed) {
      leaveApp(isAnswered: true);
    }
  }
}

/// Runs the [Angel.responseFinalizers] of [ResponseContext.answeringApps], and
/// then those of the app of [res], each with what the handlers of its app use.
///
/// Those of an app run once for a response. If one fails, the others of its app
/// do not run, and those of the apps after it, in a later call, for the error
/// page: what it was for may be what it was to keep from them, or from a cache.
Future<void> finalizeInApps(RequestContext req, ResponseContext res) async {
  var answering = res.answeringApps, main = res.app!;
  // A finalizer added by another runs for the next request.
  var ofMain = List.of(main.responseFinalizers);
  var ofApps = [for (var app in answering) List.of(app.responseFinalizers)];
  for (var (i, finalizers) in ofApps.indexed) {
    // It may be the main one too, whose run last.
    if (identical(answering[i], main)) continue;
    if (!res.finalizedApps.add(answering[i]) || finalizers.isEmpty) continue;
    Future<void> run() async {
      try {
        for (var finalizer in finalizers) {
          await finalizer(req, res);
        }
      } catch (e) {
        res.noteFailure(e, answering.sublist(i));
        rethrow;
      }
    }

    // While its handler still runs, as of an unbuffered response, it is entered.
    if (res.hostedApps.contains(answering[i])) {
      await run();
    } else {
      await runInApps(answering.sublist(i), req, res, run, withEncoders: false);
    }
  }
  if (!res.finalizedApps.add(main)) return;
  for (var finalizer in ofMain) {
    var container = req.container;
    try {
      if (res.hostedApps.isEmpty || container == null) {
        await finalizer(req, res);
      } else {
        // Of the main app, while the handler of another runs.
        await container.runWithoutOverlays(() async => finalizer(req, res));
      }
    } catch (e) {
      res.noteFailure(e, const []);
      rethrow;
    }
  }
}
