import 'dart:async';

import 'package:angel3_http_exception/angel3_http_exception.dart';

import 'service.dart';

/// A basic service that manages an in-memory list of maps.
class MapService extends Service<String?, Map<String, dynamic>>
    implements DocumentedService {
  /// If set to `true`, clients can remove all items by passing a `null` `id` to `remove`.
  ///
  /// `false` by default.
  final bool allowRemoveAll;

  /// If set to `true`, parameters in `req.query` are applied to the database query.
  final bool allowQuery;

  /// If set to `true` (default), then the service will manage an `id` string and `createdAt` and `updatedAt` fields.
  ///
  /// The dates are stored as ISO 8601 strings, as `DateTime.toIso8601String`
  /// gives them, not as `DateTime`s, so that an item can be sent as JSON as
  /// it is. A model's generated `fromMap` parses them back, and a GraphQL
  /// `Date` field accepts them (as of `graphql_server2` 9.0.0).
  final bool autoIdAndDateFields;

  /// If set to `true` (default), then the keys `created_at` and `updated_at` will automatically be snake_cased.
  final bool autoSnakeCaseNames;

  /// The records, in the order they were created.
  final List<Map<String, dynamic>> items = [];

  int _idCounter = 0;

  /// Creates a service without records.
  MapService({
    this.allowRemoveAll = false,
    this.allowQuery = true,
    this.autoIdAndDateFields = true,
    this.autoSnakeCaseNames = true,
  }) : super();

  /// The key of a record's creation date, which depends on [autoSnakeCaseNames].
  String get createdAtKey =>
      autoSnakeCaseNames == false ? 'createdAt' : 'created_at';

  /// The key of a record's last update, which depends on [autoSnakeCaseNames].
  String get updatedAtKey =>
      autoSnakeCaseNames == false ? 'updatedAt' : 'updated_at';

  /// Returns an id not used by any item, even after removals or when
  /// [items] has been populated directly.
  String _nextId() {
    String id;
    do {
      id = (_idCounter++).toString();
    } while (items.any(_matchesId(id)));
    return id;
  }

  /// The index in [items] of the record with [id]; throws a 404 if none.
  int _indexOf(String? id) {
    var idx = items.indexWhere(_matchesId(id));
    if (idx < 0) {
      throw AngelHttpException.notFound(message: 'No record found for ID $id');
    }
    return idx;
  }

  bool Function(Map<String, dynamic>) _matchesId(Object? id) {
    return (Map<String, dynamic> item) {
      if (item['id'] == null) {
        return false;
      } else if (autoIdAndDateFields != false) {
        return item['id'] == id.toString();
      } else {
        // Ids arrive as strings over REST, so `'1'` also matches `1`.
        return item['id'] == id ||
            (id != null && item['id'].toString() == id.toString());
      }
    };
  }

  /// Returns the items matching `params['query']`, sorted by `$sort` and
  /// truncated to `$limit`.
  ///
  /// `$sort` is a field name (ascending) or a map of field names to `1`
  /// (ascending) or `-1` (descending); `$limit` is a non-negative count.
  /// Both may be given in `params` (server-side calls) or in the query (REST,
  /// e.g. `?$sort=text&$limit=10`). Keys in [Service.specialQueryKeys] are
  /// never used as filters. Query values that are strings, as they always
  /// are over REST, also match non-string fields with the same string form,
  /// so `?done=false` matches `false`.
  ///
  /// When [allowQuery] is `false`, the query (including its `$sort` and
  /// `$limit`) is ignored.
  ///
  /// Like every method here, this returns copies of the stored records, so
  /// changing a field of a result (e.g. in a hook) does not change [items].
  /// The copies are one level deep: nested maps and lists are shared.
  @override
  Future<List<Map<String, dynamic>>> index([Map<String, dynamic>? params]) {
    var query = allowQuery != false && params?['query'] is Map
        ? params!['query'] as Map
        : const {};

    var result = items.where((item) {
      for (var key in query.keys) {
        if (Service.specialQueryKeys.contains(key)) continue;
        if (!item.containsKey(key) || !_valueMatches(item[key], query[key])) {
          return false;
        }
      }
      return true;
    }).toList();

    var sort = params?[r'$sort'] ?? query[r'$sort'];
    if (sort != null) _sort(result, sort);

    var limit = _parseLimit(params?[r'$limit'] ?? query[r'$limit']);
    if (limit != null && limit < result.length) {
      result = result.sublist(0, limit);
    }

    return Future.value([for (var item in result) _copy(item)]);
  }

  /// `$sort`, the field to sort by, and `$limit`, the most items to give,
  /// unless [allowQuery] is `false`. Any other parameter matches the items
  /// of a field of that name, which are not known in advance.
  @override
  Map<String, Map<String, dynamic>> get indexQueryParameters => allowQuery
      ? const {
          r'$sort': {'type': 'string', 'description': 'The field to sort by'},
          r'$limit': {
            'type': 'integer',
            'minimum': 0,
            'description': 'The most items to give',
          },
        }
      : const {};

  /// None besides those of every service.
  @override
  Map<String, Map<int, String>> get errorResponses => const {};

  /// Copies [record] one level deep: changing a field of a record handed
  /// out (or of the data passed in) does not change what is stored, but
  /// nested maps and lists are shared. A deeper copy cannot keep the types of
  /// nested values (e.g. a `Map<String, String>`), which casts rely on.
  static Map<String, dynamic> _copy(Map record) =>
      Map<String, dynamic>.from(record);

  static bool _valueMatches(Object? value, Object? expected) {
    if (value == expected) return true;
    return expected is String &&
        value != null &&
        value is! String &&
        value.toString() == expected;
  }

  static int? _parseLimit(Object? limit) {
    var n = limit is int ? limit : int.tryParse(limit?.toString() ?? '');
    if (limit != null && (n == null || n < 0)) {
      throw AngelHttpException.badRequest(
        message: r'$limit must be a non-negative integer.',
      );
    }
    return n;
  }

  static void _sort(List<Map<String, dynamic>> items, Object sort) {
    // (field, descending) pairs, applied in order.
    var fields = <(String, bool)>[];
    if (sort is Map) {
      sort.forEach((field, direction) {
        fields.add((field.toString(), direction == -1 || direction == '-1'));
      });
    } else {
      fields.add((sort.toString(), false));
    }

    int compare(Object a, Object b) {
      if (a is Comparable && a.runtimeType == b.runtimeType) {
        return a.compareTo(b);
      }
      if (a is num && b is num) return a.compareTo(b);
      return a.toString().compareTo(b.toString());
    }

    // List.sort is not stable, so break ties by original position.
    var indexed = items.indexed.toList();
    indexed.sort((x, y) {
      for (var (field, descending) in fields) {
        var a = x.$2[field], b = y.$2[field];
        if (a == null || b == null) {
          // Missing values sort last, in either direction.
          if (a == null && b == null) continue;
          return a == null ? 1 : -1;
        }
        var c = compare(a, b);
        if (c != 0) return descending ? -c : c;
      }
      return x.$1.compareTo(y.$1);
    });
    items
      ..clear()
      ..addAll(indexed.map((e) => e.$2));
  }

  @override
  Future<Map<String, dynamic>> read(
    String? id, [
    Map<String, dynamic>? params,
  ]) {
    // Future.sync, so a missing id fails the returned future rather than
    // throwing synchronously.
    return Future.sync(() => _copy(items[_indexOf(id)]));
  }

  @override
  Future<Map<String, dynamic>> create(
    Map<String, dynamic> data, [
    Map<String, dynamic>? params,
  ]) {
    var now = DateTime.now().toIso8601String();
    var result = _copy(data);

    if (autoIdAndDateFields == true) {
      result
        ..['id'] = _nextId()
        ..[createdAtKey] = now
        ..[updatedAtKey] = now;
    }
    items.add(result);
    return Future.value(_copy(result));
  }

  // modify, update and remove find and change a record in one synchronous
  // step, so concurrent writes to the same record cannot interleave.

  @override
  Future<Map<String, dynamic>> modify(
    String? id,
    Map<String, dynamic> data, [
    Map<String, dynamic>? params,
  ]) {
    //if (data is! Map) {
    //  throw AngelHttpException.badRequest(
    //      message:
    //          'MapService does not support `modify` with ${data.runtimeType}.');
    //}
    // A missing id is a 404: patching cannot create a record.
    return Future.sync(() {
      var idx = _indexOf(id);
      var item = items[idx];
      var result = _copy(item)..addAll(_copy(data));

      if (autoIdAndDateFields == true) {
        // The service manages these, so a patch cannot change them.
        result['id'] = item['id'];
        if (item.containsKey(createdAtKey)) {
          result[createdAtKey] = item[createdAtKey];
        }
        result[updatedAtKey] = DateTime.now().toIso8601String();
      } else {
        // Nor its id, which could be that of another record.
        result['id'] = item['id'];
      }
      items[idx] = result;
      return _copy(result);
    });
  }

  @override
  Future<Map<String, dynamic>> update(
    String? id,
    Map<String, dynamic> data, [
    Map<String, dynamic>? params,
  ]) {
    //if (data is! Map) {
    //  throw AngelHttpException.badRequest(
    //      message:
    //          'MapService does not support `update` with ${data.runtimeType}.');
    //}
    return Future.sync(() {
      var idx = items.indexWhere(_matchesId(id));
      if (idx < 0) return _copy(_insertAt(id, data));

      var old = items[idx];
      var result = _copy(data);
      if (autoIdAndDateFields == true) {
        result['id'] = id?.toString();
        // As in modify: only a created-at the record has.
        if (old.containsKey(createdAtKey)) {
          result[createdAtKey] = old[createdAtKey];
        }
        result[updatedAtKey] = DateTime.now().toIso8601String();
      } else {
        // The id it was replaced at, not one of the data, which could be that
        // of another record.
        result['id'] = old['id'];
      }
      // In place, as modify does, so the order of records is kept.
      items[idx] = result;
      return _copy(result);
    });
  }

  /// Creates a record with the given [id], as `PUT` to a missing id does.
  Map<String, dynamic> _insertAt(String? id, Map<String, dynamic> data) {
    if (id == null || id == 'null' || id.isEmpty) {
      throw AngelHttpException.badRequest(message: 'Invalid ID "$id".');
    }

    var result = _copy(data);
    if (autoIdAndDateFields == true) {
      var now = DateTime.now().toIso8601String();
      result
        ..['id'] = id
        ..[createdAtKey] = now
        ..[updatedAtKey] = now;
    } else {
      // Like create(), leave the client's fields alone, but for an id that is
      // not the one asked for: the data may have it as a number.
      if (!_matchesId(id)(result)) result['id'] = id;
    }
    items.add(result);
    return result;
  }

  @override
  Future<Map<String, dynamic>> remove(
    String? id, [
    Map<String, dynamic>? params,
  ]) {
    if (id == null || id == 'null') {
      // Remove everything...
      if (!(allowRemoveAll == true ||
          params?.containsKey('provider') != true)) {
        throw AngelHttpException.forbidden(
          message: 'Clients are not allowed to delete all items.',
        );
      } else {
        items.clear();
        return Future.value({});
      }
    }

    return Future.sync(() => items.removeAt(_indexOf(id)));
  }
}
