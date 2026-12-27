import 'dart:async';
import 'dart:collection';

import 'exception.dart';

/// Remembers the assertions that have been used, until they expire, so that
/// each is accepted once.
///
/// The requests that wait for a response are not stored: each is kept in a
/// cookie of the browser that started it, as `Saml2Strategy` does.
///
/// [MemorySaml2Store] keeps them in memory, for one server. Behind a load
/// balancer, implement this on a store that every instance shares, such as
/// Redis.
abstract class Saml2Store {
  /// Remembers the assertion [id] until [expires], and returns whether it is
  /// the first time it is seen.
  ///
  /// It must not forget an assertion before it expires: it may throw a
  /// [Saml2Exception] instead, which refuses the login.
  FutureOr<bool> useAssertion(String id, DateTime expires);
}

/// A [Saml2Store] in memory, holding at most [maxEntries] assertions that
/// have not expired.
///
/// When it is full, it refuses new logins until assertions expire, rather
/// than forget one that could then be used again. Only an assertion that the
/// IdP signed is added.
class MemorySaml2Store implements Saml2Store {
  /// The most assertions to remember. Once there are as many, further ones are
  /// refused until some expire.
  final int maxEntries;
  final DateTime Function() _now;

  final _expiries = <String, DateTime>{};
  // The assertions, by the time they expire, so that the expired ones are
  // dropped first, without looking at the others.
  final _byExpiry = SplayTreeMap<DateTime, Set<String>>();

  /// Creates an empty store. [clock] gives the time, for tests.
  MemorySaml2Store({this.maxEntries = 100000, DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  @override
  bool useAssertion(String id, DateTime expires) {
    _dropExpired(_now());
    if (_expiries.containsKey(id)) return false;
    if (_expiries.length >= maxEntries) {
      throw Saml2Exception(
        'Too many recent assertions are remembered ($maxEntries).',
      );
    }
    _expiries[id] = expires;
    _byExpiry.putIfAbsent(expires, () => {}).add(id);
    return true;
  }

  void _dropExpired(DateTime now) {
    while (_byExpiry.isNotEmpty) {
      final first = _byExpiry.firstKey()!;
      if (first.isAfter(now)) break;
      _byExpiry.remove(first)!.forEach(_expiries.remove);
    }
  }
}
