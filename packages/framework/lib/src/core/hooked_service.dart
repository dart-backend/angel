library;

import 'dart:async';

import '../util.dart';
import 'annotation_handlers.dart';
import 'metadata.dart';
import 'request_context.dart';
import 'response_context.dart';
import 'routable.dart';
import 'server.dart';
import 'service.dart';

/// Wraps another service in a service that broadcasts events on actions.
class HookedService<Id, Data, T extends Service<Id, Data>>
    extends Service<Id, Data> {
  final List<StreamController<HookedServiceEvent>> _ctrl = [];

  /// The service that is proxied by this hooked one.
  final T inner;

  /// That of [inner], whose type arguments are known where this one's may be
  /// `dynamic`.
  @override
  Type get dataType => inner.dataType;

  /// Fires before `index` runs.
  final HookedServiceEventDispatcher<Id, Data, T> beforeIndexed =
      HookedServiceEventDispatcher<Id, Data, T>();

  /// Fires before `read` runs.
  final HookedServiceEventDispatcher<Id, Data, T> beforeRead =
      HookedServiceEventDispatcher<Id, Data, T>();

  /// Fires before `create` runs.
  final HookedServiceEventDispatcher<Id, Data, T> beforeCreated =
      HookedServiceEventDispatcher<Id, Data, T>();

  /// Fires before `modify` runs.
  final HookedServiceEventDispatcher<Id, Data, T> beforeModified =
      HookedServiceEventDispatcher<Id, Data, T>();

  /// Fires before `update` runs.
  final HookedServiceEventDispatcher<Id, Data, T> beforeUpdated =
      HookedServiceEventDispatcher<Id, Data, T>();

  /// Fires before `remove` runs.
  final HookedServiceEventDispatcher<Id, Data, T> beforeRemoved =
      HookedServiceEventDispatcher<Id, Data, T>();

  /// Fires after `index` has run.
  final HookedServiceEventDispatcher<Id, Data, T> afterIndexed =
      HookedServiceEventDispatcher<Id, Data, T>();

  /// Fires after `read` has run.
  final HookedServiceEventDispatcher<Id, Data, T> afterRead =
      HookedServiceEventDispatcher<Id, Data, T>();

  /// Fires after `create` has run.
  final HookedServiceEventDispatcher<Id, Data, T> afterCreated =
      HookedServiceEventDispatcher<Id, Data, T>();

  /// Fires after `modify` has run.
  final HookedServiceEventDispatcher<Id, Data, T> afterModified =
      HookedServiceEventDispatcher<Id, Data, T>();

  /// Fires after `update` has run.
  final HookedServiceEventDispatcher<Id, Data, T> afterUpdated =
      HookedServiceEventDispatcher<Id, Data, T>();

  /// Fires after `remove` has run.
  final HookedServiceEventDispatcher<Id, Data, T> afterRemoved =
      HookedServiceEventDispatcher<Id, Data, T>();

  /// Wraps [inner], so that hooks can be added to its methods.
  HookedService(this.inner) {
    // Clone app instance
    if (inner.isAppActive) {
      app = inner.app;
    }
  }

  @override
  FutureOr<Data> Function(RequestContext, ResponseContext)? get readData =>
      inner.readData;

  RequestContext? _getRequest(Map? params) {
    if (params == null) return null;
    return params['__requestctx'] as RequestContext?;
  }

  ResponseContext? _getResponse(Map? params) {
    if (params == null) return null;
    return params['__responsectx'] as ResponseContext?;
  }

  Map<String, dynamic> _stripReq(Map<String, dynamic>? params) {
    if (params == null) {
      return {};
    } else {
      return params.keys
          .where((key) => key != '__requestctx' && key != '__responsectx')
          .fold<Map<String, dynamic>>(
            {},
            (map, key) => map..[key] = params[key],
          );
    }
  }

  /// The params to call [inner] with: [stripped] ones, with the request of
  /// [params] only if [inner] wraps a [HookedService], whose hooks see it, as
  /// one that checks the user, and which strips it in its turn.
  Map<String, dynamic> _innerParams(
    Map<String, dynamic>? params,
    Map<String, dynamic> stripped,
  ) {
    if (params == null || !reachesHooks(inner)) return stripped;
    return {
      ...stripped,
      for (var key in ['__requestctx', '__responsectx'])
        if (params.containsKey(key)) key: params[key],
    };
  }

  /// Closes the streams of the hooks, then [inner], and completes once it
  /// is closed, or fails as it does. In `Angel.close`, [inner] is closed
  /// once, though several `HookedService`s wrap it; a subclass that
  /// overrides this calls `super.close()` for that.
  @override
  Future close() {
    for (var c in _ctrl) {
      c.close();
    }
    beforeIndexed._close();
    beforeRead._close();
    beforeCreated._close();
    beforeModified._close();
    beforeUpdated._close();
    beforeRemoved._close();
    afterIndexed._close();
    afterRead._close();
    afterCreated._close();
    afterModified._close();
    afterUpdated._close();
    afterRemoved._close();
    var closeInner =
        Zone.current[closeInnerZoneKey] as Future<void> Function(Service)?;
    return closeInner != null ? closeInner(inner) : Future.sync(inner.close);
  }

  bool _addedHooks = false;

  /// Adds the [Hooks] on the class of [inner], and on its methods, as the
  /// reflector of [app] describes them, and those of a service that [inner]
  /// wraps, as another [HookedService] or one of `Service.map`.
  ///
  /// `app.use` calls this, before any other hooks are added. They are added
  /// once, so that calling it again does not run them twice.
  void addHooks(Angel app) {
    addHooksOf(inner, app);
    if (_addedHooks) return;
    var reflector = app.container.reflector;
    var ofClass = hooksOf(inner, reflector);
    for (var (name, before, after) in [
      ('index', beforeIndexed, afterIndexed),
      ('read', beforeRead, afterRead),
      ('create', beforeCreated, afterCreated),
      ('modify', beforeModified, afterModified),
      ('update', beforeUpdated, afterUpdated),
      ('remove', beforeRemoved, afterRemoved),
    ]) {
      for (var hooks in [
        ...ofClass,
        ...hooksOf(inner, reflector, method: name),
      ]) {
        _addedHooks = true;
        hooks.before.cast<HookedServiceEventListener<Id, Data, T>>().forEach(
          before.listen,
        );
        hooks.after.cast<HookedServiceEventListener<Id, Data, T>>().forEach(
          after.listen,
        );
      }
    }
  }

  @override
  List<RequestHandler> get bootstrappers =>
      List<RequestHandler>.from(super.bootstrappers)
        ..add((RequestContext req, ResponseContext res) {
          req.serviceParams
            ..['__requestctx'] = req
            ..['__responsectx'] = res;
          return true;
        });

  @override
  void addRoutes([Service? service]) {
    super.addRoutes(service ?? inner);
  }

  /// Runs the [listener] before every service method specified.
  void before(
    Iterable<String> eventNames,
    HookedServiceEventListener<Id, Data, T> listener,
  ) {
    eventNames
        .map((name) {
          switch (name) {
            case HookedServiceEvent.indexed:
              return beforeIndexed;
            case HookedServiceEvent.read:
              return beforeRead;
            case HookedServiceEvent.created:
              return beforeCreated;
            case HookedServiceEvent.modified:
              return beforeModified;
            case HookedServiceEvent.updated:
              return beforeUpdated;
            case HookedServiceEvent.removed:
              return beforeRemoved;
            default:
              throw ArgumentError('Invalid service method: $name');
          }
        })
        .forEach(
          (HookedServiceEventDispatcher<Id, Data, T> dispatcher) =>
              dispatcher.listen(listener),
        );
  }

  /// Runs the [listener] after every service method specified.
  void after(
    Iterable<String> eventNames,
    HookedServiceEventListener<Id, Data, T> listener,
  ) {
    eventNames
        .map((name) {
          switch (name) {
            case HookedServiceEvent.indexed:
              return afterIndexed;
            case HookedServiceEvent.read:
              return afterRead;
            case HookedServiceEvent.created:
              return afterCreated;
            case HookedServiceEvent.modified:
              return afterModified;
            case HookedServiceEvent.updated:
              return afterUpdated;
            case HookedServiceEvent.removed:
              return afterRemoved;
            default:
              throw ArgumentError('Invalid service method: $name');
          }
        })
        .forEach(
          (HookedServiceEventDispatcher<Id, Data, T> dispatcher) =>
              dispatcher.listen(listener),
        );
  }

  /// Runs the [listener] before every service method.
  void beforeAll(HookedServiceEventListener<Id, Data, T> listener) {
    beforeIndexed.listen(listener);
    beforeRead.listen(listener);
    beforeCreated.listen(listener);
    beforeModified.listen(listener);
    beforeUpdated.listen(listener);
    beforeRemoved.listen(listener);
  }

  /// Runs the [listener] after every service method.
  void afterAll(HookedServiceEventListener<Id, Data, T> listener) {
    afterIndexed.listen(listener);
    afterRead.listen(listener);
    afterCreated.listen(listener);
    afterModified.listen(listener);
    afterUpdated.listen(listener);
    afterRemoved.listen(listener);
  }

  /// Returns a [Stream] of all events fired before every service method.
  ///
  /// *NOTE*: Only use this if you do not plan to modify events. There is no guarantee
  /// that events coming out of this [Stream] will see changes you make within the [Stream]
  /// callback.
  Stream<HookedServiceEvent<Id, Data, T>> beforeAllStream() {
    var ctrl = StreamController<HookedServiceEvent<Id, Data, T>>();
    _ctrl.add(ctrl);
    before(HookedServiceEvent.all, ctrl.add);
    return ctrl.stream;
  }

  /// Returns a [Stream] of all events fired after every service method.
  ///
  /// *NOTE*: Only use this if you do not plan to modify events. There is no guarantee
  /// that events coming out of this [Stream] will see changes you make within the [Stream]
  /// callback.
  Stream<HookedServiceEvent<Id, Data, T>> afterAllStream() {
    var ctrl = StreamController<HookedServiceEvent<Id, Data, T>>();
    _ctrl.add(ctrl);
    after(HookedServiceEvent.all, ctrl.add);
    return ctrl.stream;
  }

  /// Returns a [Stream] of all events fired before every service method specified.
  ///
  /// *NOTE*: Only use this if you do not plan to modify events. There is no guarantee
  /// that events coming out of this [Stream] will see changes you make within the [Stream]
  /// callback.
  Stream<HookedServiceEvent<Id, Data, T>> beforeStream(
    Iterable<String> eventNames,
  ) {
    var ctrl = StreamController<HookedServiceEvent<Id, Data, T>>();
    _ctrl.add(ctrl);
    before(eventNames, ctrl.add);
    return ctrl.stream;
  }

  /// Returns a [Stream] of all events fired AFTER every service method specified.
  ///
  /// *NOTE*: Only use this if you do not plan to modify events. There is no guarantee
  /// that events coming out of this [Stream] will see changes you make within the [Stream]
  /// callback.
  Stream<HookedServiceEvent<Id, Data, T>> afterStream(
    Iterable<String> eventNames,
  ) {
    var ctrl = StreamController<HookedServiceEvent<Id, Data, T>>();
    _ctrl.add(ctrl);
    after(eventNames, ctrl.add);
    return ctrl.stream;
  }

  /// Runs the [listener] before [create], [modify] and [update].
  void beforeModify(HookedServiceEventListener<Id, Data, T> listener) {
    beforeCreated.listen(listener);
    beforeModified.listen(listener);
    beforeUpdated.listen(listener);
  }

  @override
  Future<List<Data>> index([Map<String, dynamic>? params]) {
    var localParams = _stripReq(params);
    return beforeIndexed
        ._emit(
          HookedServiceEvent(
            false,
            _getRequest(params),
            _getResponse(params),
            inner,
            HookedServiceEvent.indexed,
            params: localParams,
          ),
        )
        .then((before) async {
          if (before._canceled) {
            // A list, of no items for no result, before the maps and the
            // after hooks see it. Of no result, the maps run on what the
            // after hooks give, so that a map that filters it is not passed
            // by.
            var given = before.result != null;
            var canceled = _resultList(before.result);
            if (given) {
              canceled = _resultList(await before._mapResult(canceled));
            }
            return afterIndexed
                ._emit(
                  HookedServiceEvent(
                    true,
                    _getRequest(params),
                    _getResponse(params),
                    inner,
                    HookedServiceEvent.indexed,
                    params: localParams,
                    result: canceled,
                  ),
                )
                .then((after) async {
                  var result = _resultList(after.result);
                  return given
                      ? result
                      : _resultList(await before._mapResult(result));
                });
          }

          // A list of Data, before the after hooks see it, as of a cancel.
          return inner
              .index(_innerParams(params, localParams))
              .then(before._mapResult)
              .then(_resultList)
              .then((result) {
                return afterIndexed
                    ._emit(
                      HookedServiceEvent(
                        true,
                        _getRequest(params),
                        _getResponse(params),
                        inner,
                        HookedServiceEvent.indexed,
                        params: localParams,
                        result: result,
                      ),
                    )
                    .then((after) => _resultList(after.result));
              });
        });
  }

  @override
  Future<Data> read(Id id, [Map<String, dynamic>? params]) {
    var localParams = _stripReq(params);
    return beforeRead
        ._emit(
          HookedServiceEvent(
            false,
            _getRequest(params),
            _getResponse(params),
            inner,
            HookedServiceEvent.read,
            id: id,
            params: localParams,
          ),
        )
        .then((before) async {
          if (before._canceled) {
            return afterRead
                ._emit(
                  HookedServiceEvent(
                    true,
                    _getRequest(params),
                    _getResponse(params),
                    inner,
                    HookedServiceEvent.read,
                    id: id,
                    params: localParams,
                    result: await before._mapCanceled(before.result),
                  ),
                )
                .then((after) => _canceledResult(before, after));
          }

          return inner
              .read(id, _innerParams(params, localParams))
              .then(before._mapRecord)
              .then((result) {
                return afterRead
                    ._emit(
                      HookedServiceEvent(
                        true,
                        _getRequest(params),
                        _getResponse(params),
                        inner,
                        HookedServiceEvent.read,
                        id: id,
                        params: localParams,
                        result: result,
                      ),
                    )
                    .then((after) => after.result as Data);
              });
        });
  }

  @override
  Future<Data> create(Data data, [Map<String, dynamic>? params]) {
    var localParams = _stripReq(params);
    return beforeCreated
        ._emit(
          HookedServiceEvent(
            false,
            _getRequest(params),
            _getResponse(params),
            inner,
            HookedServiceEvent.created,
            data: data,
            params: localParams,
          ),
        )
        .then((before) async {
          if (before._canceled) {
            return afterCreated
                ._emit(
                  HookedServiceEvent(
                    true,
                    _getRequest(params),
                    _getResponse(params),
                    inner,
                    HookedServiceEvent.created,
                    data: before.data,
                    params: localParams,
                    result: await before._mapCanceled(before.result),
                  ),
                )
                .then((after) => _canceledResult(before, after));
          }

          return inner
              .create(before.data as Data, _innerParams(params, localParams))
              .then(before._mapRecord)
              .then((result) {
                return afterCreated
                    ._emit(
                      HookedServiceEvent(
                        true,
                        _getRequest(params),
                        _getResponse(params),
                        inner,
                        HookedServiceEvent.created,
                        data: before.data,
                        params: localParams,
                        result: result,
                      ),
                    )
                    .then((after) => after.result as Data);
              });
        });
  }

  @override
  Future<Data> modify(Id id, Data data, [Map<String, dynamic>? params]) {
    var localParams = _stripReq(params);
    return beforeModified
        ._emit(
          HookedServiceEvent(
            false,
            _getRequest(params),
            _getResponse(params),
            inner,
            HookedServiceEvent.modified,
            id: id,
            data: data,
            params: localParams,
          ),
        )
        .then((before) async {
          if (before._canceled) {
            return afterModified
                ._emit(
                  HookedServiceEvent(
                    true,
                    _getRequest(params),
                    _getResponse(params),
                    inner,
                    HookedServiceEvent.modified,
                    id: id,
                    data: before.data,
                    params: localParams,
                    result: await before._mapCanceled(before.result),
                  ),
                )
                .then((after) => _canceledResult(before, after));
          }

          return inner
              .modify(
                id,
                before.data as Data,
                _innerParams(params, localParams),
              )
              .then(before._mapRecord)
              .then((result) {
                return afterModified
                    ._emit(
                      HookedServiceEvent(
                        true,
                        _getRequest(params),
                        _getResponse(params),
                        inner,
                        HookedServiceEvent.modified,
                        id: id,
                        data: before.data,
                        params: localParams,
                        result: result,
                      ),
                    )
                    .then((after) => after.result as Data);
              });
        });
  }

  @override
  Future<Data> update(Id id, Data data, [Map<String, dynamic>? params]) {
    var localParams = _stripReq(params);
    return beforeUpdated
        ._emit(
          HookedServiceEvent(
            false,
            _getRequest(params),
            _getResponse(params),
            inner,
            HookedServiceEvent.updated,
            id: id,
            data: data,
            params: localParams,
          ),
        )
        .then((before) async {
          if (before._canceled) {
            return afterUpdated
                ._emit(
                  HookedServiceEvent(
                    true,
                    _getRequest(params),
                    _getResponse(params),
                    inner,
                    HookedServiceEvent.updated,
                    id: id,
                    data: before.data,
                    params: localParams,
                    result: await before._mapCanceled(before.result),
                  ),
                )
                .then((after) => _canceledResult(before, after));
          }

          return inner
              .update(
                id,
                before.data as Data,
                _innerParams(params, localParams),
              )
              .then(before._mapRecord)
              .then((result) {
                return afterUpdated
                    ._emit(
                      HookedServiceEvent(
                        true,
                        _getRequest(params),
                        _getResponse(params),
                        inner,
                        HookedServiceEvent.updated,
                        id: id,
                        data: before.data,
                        params: localParams,
                        result: result,
                      ),
                    )
                    .then((after) => after.result as Data);
              });
        });
  }

  @override
  Future<Data> remove(Id id, [Map<String, dynamic>? params]) {
    var localParams = _stripReq(params);
    return beforeRemoved
        ._emit(
          HookedServiceEvent(
            false,
            _getRequest(params),
            _getResponse(params),
            inner,
            HookedServiceEvent.removed,
            id: id,
            params: localParams,
          ),
        )
        .then((before) async {
          if (before._canceled) {
            return afterRemoved
                ._emit(
                  HookedServiceEvent(
                    true,
                    _getRequest(params),
                    _getResponse(params),
                    inner,
                    HookedServiceEvent.removed,
                    id: id,
                    params: localParams,
                    result: await before._mapCanceled(before.result),
                  ),
                )
                .then((after) => _canceledResult(before, after));
          }

          return inner
              .remove(id, _innerParams(params, localParams))
              .then(before._mapRecord)
              .then((result) {
                return afterRemoved
                    ._emit(
                      HookedServiceEvent(
                        true,
                        _getRequest(params),
                        _getResponse(params),
                        inner,
                        HookedServiceEvent.removed,
                        id: id,
                        params: localParams,
                        result: result,
                      ),
                    )
                    .then((after) => after.result as Data);
              });
        });
  }

  /// The result of a call that a hook canceled in [before], from
  /// `e.cancel(result)`, or as the hooks of [after] set it: if it was canceled
  /// without one, mapped only now, so that a map that checks the record is
  /// not passed by.
  Future<Data> _canceledResult(
    HookedServiceEvent before,
    HookedServiceEvent after,
  ) async {
    var result = before.result == null
        ? await before._mapCanceled(after.result)
        : after.result;
    if (result is Data) return result;
    throw StateError(
      'A hook canceled ${after.eventName} without a result of type $Data, '
      'nor did an after hook set one; pass one to cancel().',
    );
  }

  /// [result] of an `index`, of the service or as a hook or a result map gave
  /// it, as a list of [Data]: of no items for `null`, and of the items of a
  /// list of another element type, which must be [Data]. It is made before
  /// the `after` hooks see the result, and again of what they give; of a
  /// canceled call, also before the result maps see it, and of one canceled
  /// without a result, again of what they give.
  List<Data> _resultList(Object? result) {
    if (result is List<Data>) return result;
    if (result == null) return <Data>[];
    if (result is List) {
      for (var item in result) {
        if (item is! Data) {
          throw StateError(
            'A hook or a result map gave indexed a list with an item of type '
            '${item.runtimeType}, not of $Data.',
          );
        }
      }
      return List<Data>.from(result);
    }
    throw StateError(
      'A hook or a result map gave indexed a result that is not a List.',
    );
  }

  /// Fires an `after` event. This will not be propagated to clients,
  /// but will be broadcasted to WebSockets, etc.
  Future<HookedServiceEvent<Id, Data, T>> fire(
    String eventName,
    result, [
    HookedServiceEventListener<Id, Data, T>? callback,
  ]) {
    HookedServiceEventDispatcher<Id, Data, T> dispatcher;

    switch (eventName) {
      case HookedServiceEvent.indexed:
        dispatcher = afterIndexed;
        break;
      case HookedServiceEvent.read:
        dispatcher = afterRead;
        break;
      case HookedServiceEvent.created:
        dispatcher = afterCreated;
        break;
      case HookedServiceEvent.modified:
        dispatcher = afterModified;
        break;
      case HookedServiceEvent.updated:
        dispatcher = afterUpdated;
        break;
      case HookedServiceEvent.removed:
        dispatcher = afterRemoved;
        break;
      default:
        throw ArgumentError("Invalid service event name: '$eventName'");
    }

    var ev = HookedServiceEvent<Id, Data, T>(
      true,
      null,
      null,
      inner,
      eventName,
      result: result,
    );
    return fireEvent(dispatcher, ev, callback);
  }

  /// Sends an arbitrary event down the hook chain.
  Future<HookedServiceEvent<Id, Data, T>> fireEvent(
    HookedServiceEventDispatcher<Id, Data, T> dispatcher,
    HookedServiceEvent<Id, Data, T> event, [
    HookedServiceEventListener<Id, Data, T>? callback,
  ]) {
    Future? f;
    if (callback != null && event._canceled != true) {
      f = Future.sync(() => callback(event));
    }
    f ??= Future.value();
    return f.then((_) => dispatcher._emit(event));
  }
}

/// Fired when a hooked service is invoked.
class HookedServiceEvent<Id, Data, T extends Service<Id, Data>> {
  /// The [eventName] of a call of `index`.
  static const String indexed = 'indexed';

  /// The [eventName] of a call of `read`.
  static const String read = 'read';

  /// The [eventName] of a call of `create`.
  static const String created = 'created';

  /// The [eventName] of a call of `modify`.
  static const String modified = 'modified';

  /// The [eventName] of a call of `update`.
  static const String updated = 'updated';

  /// The [eventName] of a call of `remove`.
  static const String removed = 'removed';

  /// Every event name.
  static const List<String> all = [
    indexed,
    read,
    created,
    modified,
    updated,
    removed,
  ];

  /// Use this to end processing of an event.
  ///
  /// The hooks after the one that calls it do not run, nor any [mapResult]
  /// they would have called: register a hook that limits access before those
  /// that may cancel, as one that gives a cached result.
  ///
  /// Of `index`, [result] must be a list, or none, of no items: the result
  /// maps and the `after` hooks get it as a list, an empty one for none, and
  /// a result of another type is a [StateError].
  void cancel([Object? result]) {
    _canceled = true;
    this.result = result ?? this.result;
  }

  /// Of a `before` event: maps the result of the method with [map], once
  /// the service gives it, or a hook that canceled the call, and before the
  /// `after` hooks run, without ending the call, which [cancel] does: the
  /// hooks after it still run.
  ///
  /// Maps run in the reverse order of their registration, the last one
  /// first, as middleware unwinds. Those of a hook registered after one that
  /// [cancel]s the call do not, as that hook does not run. Each gets the result of the one before,
  /// and must give one of the method's type: a `Data`, or for `index` a
  /// list of them. Only a map of `index` can so filter what the method
  /// returns, as the records of another user, by leaving them out of the
  /// list. One of another method that hides its record throws, as
  /// `AngelHttpException.notFound()`: a result of another type, as `null`, is
  /// a [StateError].
  ///
  /// Of a call canceled without a result, the maps run after the `after`
  /// hooks instead, on the result those set: of a method other than `index`,
  /// on none if they set none. Of any other call, they do not see a result
  /// that an `after` hook sets in place of theirs: a hook that does so checks
  /// itself what a map would have hidden.
  ///
  /// A map runs once the method has run: of `create`, `modify`, `update` and
  /// `remove`, the record is written by then. To refuse the write, a hook
  /// checks the record before the call, and throws or [cancel]s it.
  ///
  /// One of an `after` event is a [StateError]: set [result] there instead.
  void mapResult(FutureOr<Object?> Function(Object? result) map) {
    if (isAfter) {
      throw StateError(
        'mapResult is of before events: set the result of an after event.',
      );
    }
    (_resultMaps ??= []).add(map);
  }

  List<FutureOr<Object?> Function(Object? result)>? _resultMaps;

  /// [result], mapped by the maps of [mapResult].
  Future<Object?> _mapResult(Object? result) async {
    var maps = _resultMaps;
    if (maps == null) return result;
    for (var map in maps.reversed) {
      result = await map(result);
    }
    return result;
  }

  /// The [result] of a canceled method other than `index`, mapped as
  /// [_mapRecord] does, or `null` if there is none to map.
  Future<Object?> _mapCanceled(Object? result) async {
    if (result == null || _resultMaps == null) return result;
    return _mapRecord(result);
  }

  /// The record [result] of a method other than `index`, mapped by the maps
  /// of [mapResult], which must give a record of type [Data], and not `null`
  /// for a record, though [Data] allows it, as `dynamic` does.
  Future<Data> _mapRecord(Object? result) async {
    var mapped = await _mapResult(result);
    if (mapped is Data && (mapped != null || result == null)) return mapped;
    throw StateError(
      'A result map of $eventName gave no result of type $Data; a map that '
      'hides a record throws, as AngelHttpException.notFound().',
    );
  }

  /// Resolves a service from the application.
  ///
  /// Shorthand for `e.service.app.service(...)`.
  Service? getService(Pattern path) => service.app.findService(path);

  bool _canceled = false;
  final String _eventName;
  Id? _id;
  final bool _isAfter;

  /// The data given to `create`, `modify` or `update`, or `null` of another
  /// method. A `before` hook may change or replace it.
  Data? data;
  Map<String, dynamic>? _params;
  final RequestContext? _request;
  final ResponseContext? _response;

  /// The result of the method, in an `after` event. A hook may replace it.
  dynamic result;

  /// The name of the event, such as [created]: the same before and after the
  /// method runs.
  String get eventName => _eventName;

  /// The id that the method was called with, if it takes one.
  Id? get id => _id;

  /// Whether the method has run.
  bool get isAfter => _isAfter == true;

  /// Whether the method has yet to run.
  bool get isBefore => !isAfter;

  /// The params that the method was called with: empty if there were none.
  Map get params => _params ?? {};

  /// The request that called the method, or `null` if server code did.
  RequestContext? get request => _request;

  /// The response to [request], or `null` if server code called the method.
  ResponseContext? get response => _response;

  /// The inner service whose method was hooked.
  T service;

  /// Creates an event. [HookedService] does this for each call.
  HookedServiceEvent(
    this._isAfter,
    this._request,
    this._response,
    this.service,
    this._eventName, {
    Id? id,
    this.data,
    Map<String, dynamic>? params,
    this.result,
  }) {
    //_data = data;
    _id = id;
    _params = params ?? {};
  }
}

/// Triggered on a hooked service event.
typedef HookedServiceEventListener<Id, Data, T extends Service<Id, Data>> =
    FutureOr<dynamic> Function(HookedServiceEvent<Id, Data, T> event);

/// Can be listened to, but events may be canceled.
class HookedServiceEventDispatcher<Id, Data, T extends Service<Id, Data>> {
  final List<StreamController<HookedServiceEvent<Id, Data, T>>> _ctrl = [];

  /// The hooks, in the order they run.
  final List<HookedServiceEventListener<Id, Data, T>> listeners = [];

  void _close() {
    for (var c in _ctrl) {
      c.close();
    }
    listeners.clear();
  }

  /// Fires an event, and returns it once it is either canceled, or all listeners have run.
  Future<HookedServiceEvent<Id, Data, T>> _emit(
    HookedServiceEvent<Id, Data, T> event,
  ) {
    if (event._canceled == true || listeners.isEmpty) {
      return Future.value(event);
    }

    var f = Future<HookedServiceEvent<Id, Data, T>>.value(event);

    for (var listener in listeners) {
      f = f.then((event) {
        if (event._canceled) return event;
        return Future.sync(() => listener(event)).then((_) => event);
      });
    }

    return f;
  }

  /// Returns a [Stream] containing all events fired by this dispatcher.
  ///
  /// *NOTE*: Callbacks on the returned [Stream] cannot be guaranteed to run before other [listeners].
  /// Use this only if you need a read-only stream of events.
  Stream<HookedServiceEvent<Id, Data, T>> asStream() {
    var ctrl = StreamController<HookedServiceEvent<Id, Data, T>>();
    _ctrl.add(ctrl);
    listen(ctrl.add);
    return ctrl.stream;
  }

  /// Registers the listener to be called whenever an event is triggered.
  void listen(HookedServiceEventListener<Id, Data, T> listener) {
    listeners.add(listener);
  }
}
