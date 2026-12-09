/// Hooks of a [HookedService] that restrict its methods by the roles of the
/// request's user, and its records to their owners, as with:
///
/// ```dart
/// final posts = app.use('/api/posts', PostService()) as HookedService;
/// posts
///   ..beforeAll(restrictToRoles(['user']))
///   ..beforeAll(restrictToOwner(field: 'authorId', idOf: (User u) => u.id))
///   ..beforeCreated.listen(
///     associateCurrentUser(field: 'authorId', idOf: (User u) => u.id),
///   );
/// ```
///
/// A call without a request, as from server code, passes them unless
/// `allowInternal` is `false`, which refuses it with a `403`. Without a user
/// they are a `401`, and a user without the roles a `403`.
///
/// They read the user and its [Authorities] that `AngelAuth` gives, so the
/// user type is that of `idOf`'s parameter.
library;

import 'package:angel3_framework/angel3_framework.dart';

import 'authorities.dart';

/// Requires the request's user to have one of [roles].
HookedServiceEventListener<Id, Data, T> restrictToRoles<
  Id,
  Data,
  T extends Service<Id, Data>
>(Iterable<String> roles, {bool allowInternal = true}) {
  var any = roles.toList();
  return (event) async {
    var req = _requestOf(event, allowInternal);
    if (req == null) return;
    if (!(await req.authorities).hasAnyRole(any)) {
      throw AngelHttpException.forbidden();
    }
  };
}

/// Requires the request's user to have [permission].
HookedServiceEventListener<Id, Data, T> restrictToPermission<
  Id,
  Data,
  T extends Service<Id, Data>
>(String permission, {bool allowInternal = true}) {
  return (event) async {
    var req = _requestOf(event, allowInternal);
    if (req == null) return;
    if (!(await req.authorities).hasPermission(permission)) {
      throw AngelHttpException.forbidden();
    }
  };
}

/// Limits each user to the records whose [field] is the ID of the user,
/// [idOf] it:
///
/// * `index` lists only those, as of a `query` of `params` that sets
///   [field], which `MapService` and `angel3_orm_service` read;
/// * `read`, `modify`, `update` and `remove` of another's record, read of
///   the service first, are a `404`, as of no record, so that the IDs of
///   others' records cannot be probed;
/// * `modify` and `update` keep the owner: an `update`'s data, and a
///   `modify`'s that has [field], get [field] set to the user's ID.
///
/// A user with one of [bypassRoles], such as `admin`, is not limited.
/// Records and data are read as maps, of [field]; [ownerOf] reads the owner
/// of a record of another type, and data of another type keeps its owner as
/// it is. It does not set the owner of a new record: use
/// [associateCurrentUser] for `create`.
HookedServiceEventListener<Id, Data, T>
restrictToOwner<User, Id, Data, T extends Service<Id, Data>>({
  required String field,
  required Object? Function(User user) idOf,
  Iterable<String> bypassRoles = const [],
  Object? Function(Data record)? ownerOf,
  bool allowInternal = true,
}) {
  var bypass = bypassRoles.toList();
  Object? owner(Data record) {
    if (ownerOf != null) return ownerOf(record);
    if (record is Map) return record[field];
    throw StateError(
      'restrictToOwner reads the owner of a record of ${record.runtimeType} '
      'with ownerOf: give one.',
    );
  }

  return (event) async {
    var req = _requestOf(event, allowInternal);
    if (req == null) return;
    if (bypass.isNotEmpty && (await req.authorities).hasAnyRole(bypass)) {
      return;
    }
    var id = idOf(await req.container!.makeAsync<User>());

    switch (event.eventName) {
      case HookedServiceEvent.indexed:
        var query = event.params['query'];
        if (query == null) {
          event.params['query'] = <String, dynamic>{field: id};
        } else if (query is Map) {
          // A copy, as the query of a request's URL may not be changed.
          event.params['query'] = <String, dynamic>{
            for (var MapEntry(:key, :value) in query.entries) '$key': value,
            field: id,
          };
        } else {
          throw StateError(
            'restrictToOwner sets "$field" in a query map, not in a query of '
            '${query.runtimeType}.',
          );
        }
      case HookedServiceEvent.read ||
          HookedServiceEvent.modified ||
          HookedServiceEvent.updated ||
          HookedServiceEvent.removed:
        var record = await event.service.read(event.id as Id);
        if ('${owner(record)}' != '$id') {
          throw AngelHttpException.notFound();
        }
        if (event.data case Map data
            when event.eventName == HookedServiceEvent.updated ||
                data.containsKey(field)) {
          data[field] = id;
        }
    }
  };
}

/// On `create`, sets [field] of the new record's data to the ID of the
/// request's user, [idOf] it, overwriting any value the client sent. Data
/// is read as a map; [assign] sets the owner of data of another type.
HookedServiceEventListener<Id, Data, T>
associateCurrentUser<User, Id, Data, T extends Service<Id, Data>>({
  required String field,
  required Object? Function(User user) idOf,
  Data Function(Data data, Object? id)? assign,
  bool allowInternal = true,
}) {
  return (event) async {
    if (event.eventName != HookedServiceEvent.created) return;
    var req = _requestOf(event, allowInternal);
    if (req == null) return;
    var id = idOf(await req.container!.makeAsync<User>());
    var data = event.data;
    if (data == null) return;
    if (assign != null) {
      event.data = assign(data, id);
    } else if (data is Map) {
      data[field] = id;
    } else {
      throw StateError(
        'associateCurrentUser sets the owner of data of ${data.runtimeType} '
        'with assign: give one.',
      );
    }
  };
}

/// The request of [event], or `null` for a call without one that is
/// allowed: one that is not is a `403`.
RequestContext? _requestOf(HookedServiceEvent event, bool allowInternal) {
  var req = event.request;
  if (req != null) return req;
  if (allowInternal) return null;
  throw AngelHttpException.forbidden();
}
