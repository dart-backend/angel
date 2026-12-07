import 'dart:async';

/// Remembers the requests that wait for a response, and the assertions that
/// have been used, so that each response is accepted once.
///
/// [MemorySaml2Store] keeps them in memory, for one server. Behind a load
/// balancer, implement this on a store that every instance shares, such as
/// Redis, or keep each user on one instance.
abstract class Saml2Store {
  /// Remembers the request [id], until [expires].
  FutureOr<void> saveRequest(String id, DateTime expires);

  /// Forgets the request [id], and returns whether it was waiting and had not
  /// expired.
  FutureOr<bool> consumeRequest(String id);

  /// Remembers the assertion [id] until [expires], and returns whether it is
  /// the first time it is seen.
  FutureOr<bool> useAssertion(String id, DateTime expires);
}

/// A [Saml2Store] in memory, holding at most [maxEntries] of each kind: the
/// oldest are dropped first.
class MemorySaml2Store implements Saml2Store {
  final int maxEntries;
  final DateTime Function() _now;

  final _requests = _ExpiringSet();
  final _assertions = _ExpiringSet();

  MemorySaml2Store({this.maxEntries = 10000, DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  @override
  void saveRequest(String id, DateTime expires) =>
      _requests.add(id, expires, _now(), maxEntries);

  @override
  bool consumeRequest(String id) => _requests.remove(id, _now());

  @override
  bool useAssertion(String id, DateTime expires) {
    final now = _now();
    if (_assertions.contains(id, now)) return false;
    _assertions.add(id, expires, now, maxEntries);
    return true;
  }
}

class _ExpiringSet {
  // Oldest first: a map literal keeps insertion order.
  final _entries = <String, DateTime>{};

  void add(String id, DateTime expires, DateTime now, int max) {
    _dropExpired(now);
    while (_entries.length >= max && _entries.isNotEmpty) {
      _entries.remove(_entries.keys.first);
    }
    _entries.remove(id);
    _entries[id] = expires;
  }

  bool contains(String id, DateTime now) {
    _dropExpired(now);
    return _entries.containsKey(id);
  }

  bool remove(String id, DateTime now) {
    _dropExpired(now);
    return _entries.remove(id) != null;
  }

  // Entries are added with increasing expiry times in practice, but not
  // always: check them all.
  void _dropExpired(DateTime now) =>
      _entries.removeWhere((_, expires) => !expires.isAfter(now));
}
