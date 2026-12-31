import 'dart:async';

import 'exception.dart';
import 'reflector.dart';

/// Makes objects, and the objects that their constructors need.
///
/// A singleton or a factory that is registered for a type is used for it;
/// otherwise, the [reflector] finds its constructor. A child container also uses
/// what is registered in its parents.
class Container {
  /// Finds the constructors of types.
  final Reflector reflector;
  final Map<Type, dynamic> _singletons;
  final Map<Type, dynamic Function(Container)> _factories;
  // Types of the singletons here that a factory of registerLazySingleton made.
  final Set<Type> _madeTypes;
  // Types of the singletons here that registerSingleton may replace.
  final Set<Type> _overridableTypes;
  final Map<String, dynamic> _namedSingletons;
  // Those of [addReflector].
  final List<Reflector> _addedReflectors;
  // Changed by [overlay] only.
  Container? _parent;

  /// The container that this is a view of, for [overlay], or this itself.
  late final Container _origin;

  /// Whether this is a view that [overlay] added.
  final bool _isOverlay;

  /// Those of [overlay] that are not over, the first added first.
  final List<_Overlay> _overlays = [];

  /// Creates a container without a parent.
  Container(Reflector reflector) : this._(reflector, null);

  Container._child(Container parent) : this._(parent.reflector, parent);

  Container._(this.reflector, this._parent)
    : _singletons = {},
      _factories = {},
      _madeTypes = {},
      _overridableTypes = {},
      _namedSingletons = {},
      _addedReflectors = [],
      _isOverlay = false {
    _origin = this;
  }

  /// [source], with what is registered in it, now and later, but another
  /// parent.
  Container._view(Container source)
    : reflector = source.reflector,
      _singletons = source._singletons,
      _factories = source._factories,
      _madeTypes = source._madeTypes,
      _overridableTypes = source._overridableTypes,
      _namedSingletons = source._namedSingletons,
      _addedReflectors = source._addedReflectors,
      _isOverlay = true {
    _origin = source._origin;
  }

  /// [source], with other singletons and another parent.
  Container._copy(
    Container source,
    this._parent,
    this._singletons,
    this._madeTypes,
  ) : reflector = source.reflector,
      _factories = source._factories,
      _overridableTypes = source._overridableTypes,
      _namedSingletons = source._namedSingletons,
      _addedReflectors = source._addedReflectors,
      _isOverlay = false {
    _origin = source._origin;
  }

  /// What finds the constructors of types for this container: its [reflector],
  /// and then those that [addReflector] added to it and to its parents. Each is
  /// asked for the types that the ones before it do not describe.
  Iterable<Reflector> get reflectors {
    var found = {reflector};
    for (Container? c = _current; c != null; c = c._parent) {
      found.addAll(c._addedReflectors);
    }
    return found;
  }

  /// Has this container, and its children, also construct the types that only
  /// [other] describes.
  ///
  /// For a unit of work that a part of an app with a reflector of its own does,
  /// as a request that an app mounted on another handles.
  void addReflector(Reflector other) {
    var added = _current._addedReflectors;
    if (other != reflector && !added.contains(other)) added.add(other);
  }

  /// Whether this container has no parent.
  bool get isRoot => _parent == null;

  /// The zone value of the scopes of [runScoped]: the child that stands for
  /// each container scoped.
  static final Object _scopesKey = Object();

  /// Whether [runScoped] has run, so that, until then, no container looks
  /// for a scope.
  static bool _anyScope = false;

  /// This container, or the child that stands for it in the scope of
  /// [runScoped] that the code runs in.
  Container get _current {
    if (!_anyScope) return this;
    var scopes = Zone.current[_scopesKey] as Map<Container, Container>?;
    return scopes?[this] ?? this;
  }

  /// Runs [body] in a scope of this container: in it, and in what it starts,
  /// as callbacks and futures, what is registered in this container goes to
  /// a new child of it, and what is made of it, or looked for, is of that
  /// child first. Once [body] is done, it is gone, and the scope of another
  /// call, as one that runs at the same time, never sees it.
  ///
  /// For what lasts longer than a unit of work, as the container of a
  /// WebSocket's request, of which each action is one: a handler can register
  /// a singleton for its action, as it does for an HTTP request, and again
  /// for the next action.
  R runScoped<R>(R Function() body) => _runIn(Container._child(_current), body);

  /// Runs [body] with [scope] in place of this container.
  R _runIn<R>(Container scope, R Function() body) {
    _anyScope = true;
    var outer = Zone.current[_scopesKey] as Map<Container, Container>?;
    var scopes = Map<Container, Container>.identity();
    if (outer != null) scopes.addAll(outer);
    scopes[this] = scope;
    return runZoned(body, zoneValues: {_scopesKey: scopes});
  }

  /// Creates a child [Container] that can define its own singletons and factories.
  ///
  /// Use this to create children of a global "scope."
  Container createChild() {
    return Container._child(_current);
  }

  /// Has this container find what is not registered in it in [other], and the
  /// parents of that, before its own parents, until the function returned is
  /// called. What is made of it, and of its children, gets its dependencies the
  /// same way. Nothing is registered in [other].
  ///
  /// For a unit of work that a part of an app with a container of its own does,
  /// as a request that another app handles.
  ///
  /// What factories of [registerLazySingleton] made in this container is set
  /// aside until then, and what they make meanwhile is dropped then, whatever
  /// its type: each may have been made of what the other does not have. A
  /// singleton of [registerSingleton] stays in either case.
  void Function() overlay(Container other) {
    var current = _current;
    if (!identical(current, this)) return current.overlay(other);

    var views = <Container>[];
    for (Container? c = other._current; c != null; c = c._parent) {
      views.add(Container._view(c));
    }
    for (var i = 0; i < views.length - 1; i++) {
      views[i]._parent = views[i + 1];
    }

    var added = _Overlay(_takeMade());
    _overlays.add(added);
    views.last._parent = _parent;
    _parent = views.first;

    var isOver = false;
    return () {
      if (isOver) return;
      isOver = true;
      // One added since may be in front of it.
      var before = this;
      while (!identical(before._parent, views.first)) {
        before = before._parent!;
      }
      before._parent = views.last._parent;
      views.last._parent = null;

      _takeMade();
      var i = _overlays.indexOf(added);
      _overlays.removeAt(i);
      if (i < _overlays.length) {
        // For the end of the one after it: what that set aside was made here.
        _overlays[i].aside = added.aside;
        return;
      }
      added.aside.forEach((type, object) {
        if (_singletons.containsKey(type)) return;
        _singletons[type] = object;
        _madeTypes.add(type);
      });
    };
  }

  /// Removes what factories of [registerLazySingleton] made in this container,
  /// and returns it.
  Map<Type, dynamic> _takeMade() {
    var made = {for (var type in _madeTypes) type: _singletons.remove(type)};
    _madeTypes.clear();
    return made;
  }

  /// Runs [body] as [runScoped] does, but without what [overlay] has added to
  /// this container and its parents: with what is registered in them, and what
  /// was made before.
  ///
  /// For work of the app itself while a part of it still does its own.
  R runWithoutOverlays<R>(R Function() body) =>
      _runIn(Container._child(_current._withoutOverlays()), body);

  Container _withoutOverlays() {
    var parent = _parent;
    while (parent != null && parent._isOverlay) {
      parent = parent._parent;
    }
    var bare = parent?._withoutOverlays();
    if (identical(bare, _parent)) return this;
    var made = _overlays.isEmpty ? const <Type, dynamic>{} : _overlays[0].aside;
    return Container._copy(
      this,
      bare,
      {
        ...made,
        for (var MapEntry(:key, :value) in _singletons.entries)
          if (!_madeTypes.contains(key)) key: value,
      },
      {
        for (var type in made.keys)
          if (!_singletons.containsKey(type) || _madeTypes.contains(type)) type,
      },
    );
  }

  /// Determines if the container has an injection of the given type.
  bool has<T>([Type? t]) {
    var current = _current;
    if (!identical(current, this)) return current.has<T>(t);
    var t2 = T;
    if (t != null) {
      t2 = t;
    } else if (T == dynamic && t == null) {
      return false;
    }

    Container? search = this;
    while (search != null) {
      if (search._singletons.containsKey(t2)) {
        return true;
      } else if (search._factories.containsKey(t2)) {
        return true;
      } else {
        search = search._parent;
      }
    }

    return false;
  }

  /// Whether an injection of the given type is registered in this container,
  /// or in a parent of it that is below [ancestor]: one of [ancestor], or of
  /// its own parents, does not count. It runs no factory.
  ///
  /// Nor does a singleton that a factory of [registerLazySingleton] made: it
  /// counts where that factory is registered. If [ancestor] is no parent of
  /// this container, all of its parents count.
  ///
  /// What an [overlay] added does not count either, as it is of another app. If
  /// [ancestor] is only a parent because of one, it ends there.
  ///
  /// It tells what is registered for a request, whose container is a child of
  /// that of the app, from what the app gives every request.
  bool hasBelow<T>(Container ancestor, [Type? type]) {
    var t2 = type ?? T, end = ancestor._current._origin;
    // Whether the ancestor was found in an overlay, and the type after it: that
    // only counts if the ancestor is a parent itself too, further on.
    var isPastView = false, isAfterView = false;
    for (
      Container? search = _current;
      search != null;
      search = search._parent
    ) {
      var isEnd =
          identical(search._origin, ancestor._origin) ||
          identical(search._origin, end);
      if (search._isOverlay) {
        isPastView |= isEnd;
      } else if (isEnd) {
        return isAfterView;
      } else if (search._factories.containsKey(t2) ||
          (search._singletons.containsKey(t2) &&
              !search._madeTypes.contains(t2))) {
        if (!isPastView) return true;
        isAfterView = true;
      }
    }
    return false;
  }

  /// Determines if the container has a named singleton with the given [name].
  bool hasNamed(String name) {
    var current = _current;
    if (!identical(current, this)) return current.hasNamed(name);
    Container? search = this;

    while (search != null) {
      if (search._namedSingletons.containsKey(name)) {
        return true;
      } else {
        search = search._parent;
      }
    }

    return false;
  }

  /// Instantiates an instance of [T], asynchronously.
  ///
  /// It is similar to [make], but resolves an injection of either
  /// `Future<T>` or `T`.
  Future<T> makeAsync<T>([Type? type]) {
    var t2 = T;
    if (type != null) {
      t2 = type;
    }

    // The one that is registered, or else the first that is described.
    Type? futureType;

    if (T == dynamic) {
      for (var reflector in reflectors) {
        try {
          var described = reflector.reflectFutureOf(t2).reflectedType;
          futureType ??= described;
          if (has(described)) {
            futureType = described;
            break;
          }
        } on UnsupportedError {
          // Another may describe it.
        }
      }
    }

    if (has<T>(t2)) {
      return Future<T>.value(make(t2));
    } else if (has<Future<T>>()) {
      return make<Future<T>>();
    } else if (futureType != null) {
      return make(futureType);
    } else {
      throw ReflectionException(
        'No injection for Future<$t2> or $t2 was found.',
      );
    }
  }

  /// Instantiates an instance of [T].
  ///
  /// In contexts where a static generic type cannot be used, use
  /// the [type] argument, instead of [T].
  T make<T>([Type? type]) => _current._make(type ?? T, {}) as T;

  /// [resolving] holds the types whose constructors are being resolved in
  /// this call, to detect circular dependencies.
  dynamic _make(Type t2, Set<Type> resolving) {
    Container? search = this;

    while (search != null) {
      // A lazy singleton that the container of its factory made belongs to
      // that one: a child calls the factory again, to get its own.
      if (search._singletons.containsKey(t2) &&
          (identical(search, this) ||
              !search._madeTypes.contains(t2) ||
              !search._factories.containsKey(t2))) {
        // Find a singleton, if any.
        return search._singletons[t2];
      } else if (search._factories.containsKey(t2)) {
        // Find a factory, if any.
        var factory = search._factories[t2]!;
        return _running(() => factory(this));
      } else {
        search = search._parent;
      }
    }

    if (!resolving.add(t2)) {
      throw ReflectionException(
        'Circular dependency: $t2 depends on itself, and therefore cannot be instantiated.',
      );
    }
    try {
      return _construct(t2, resolving);
    } finally {
      resolving.remove(t2);
    }
  }

  /// Describes [type] by the first of [reflectors] that knows a class of it, or
  /// else as the [reflector] does.
  ReflectedType? _reflect(Type type) {
    ReflectedType? own() => _reflecting(() => reflector.reflectType(type));
    var others = reflectors.skip(1);
    if (others.isEmpty) return own();
    for (var one in [reflector, ...others]) {
      try {
        if (one.reflectType(type) case ReflectedClass found) return found;
      } on ReflectionException {
        // As below.
      } on UnsupportedError {
        // As below.
      } on ArgumentError {
        // It does not describe the type.
      }
    }
    return own();
  }

  dynamic _construct(Type t2, Set<Type> resolving) {
    var reflectedType = _reflect(t2);
    var positional = [];
    var named = <String, dynamic>{};

    if (reflectedType is ReflectedClass) {
      bool isDefault(String name) {
        return name.isEmpty || name == reflectedType.name;
      }

      var constructor = reflectedType.constructors.firstWhere(
        (c) => isDefault(c.name),
        orElse: (() => throw ReflectionException(
          '${reflectedType.name} has no default constructor, and therefore cannot be instantiated.',
        )),
      );

      // Once an optional positional parameter is left out, the ones after it
      // cannot be passed either.
      var positionalOmitted = false;
      for (var param in constructor.parameters) {
        var type = param.type.reflectedType;
        // A parameter with a default (an optional positional one defaults to
        // null) keeps it unless something is registered for its type.
        var canOmit =
            param.hasDefaultValue || (!param.isNamed && !param.isRequired);
        if (!param.isNamed && positionalOmitted) continue;
        var registered = has(type);
        if (canOmit && !registered) {
          if (!param.isNamed) positionalOmitted = true;
          continue;
        }

        if (param.isNamed && !param.isRequired && !registered) {
          // Reflectors may not tell `{Logger? log}` from `{required Dep dep}`:
          // construct the value if possible, and leave it out otherwise.
          // Only failures to construct the type are caught; errors thrown
          // while running constructors or factories are not.
          try {
            named[param.name] = _make(type, resolving);
          } catch (e) {
            if (!isUnconstructible(e)) rethrow;
            // Left out; a required parameter then fails in newInstance.
          }
          continue;
        }

        var value = _make(type, resolving);
        if (param.isNamed) {
          named[param.name] = value;
        } else {
          positional.add(value);
        }
      }

      return _running(
        () => reflectedType.newInstance(
          isDefault(constructor.name) ? '' : constructor.name,
          positional,
          named,
          [],
        ),
      ).reflectee;
    } else {
      throw ReflectionException(
        '$t2 is not a class, and therefore cannot be instantiated.',
      );
    }
  }

  /// Of the errors that look like those of a reflector, whether a constructor
  /// or a factory threw it, or a reflector did, as of a type that one of them
  /// needs.
  static final Expando<bool> _thrownByCode = Expando('thrownByCode');

  /// Runs [code], a constructor or a factory, and marks what it throws for
  /// [isUnconstructible]: a [ReflectionException] is of a type that it needs,
  /// and cannot be constructed itself.
  static T _running<T>(T Function() code) {
    try {
      return code();
    } on UnsupportedError catch (e) {
      _thrownByCode[e] ??= true;
      rethrow;
    } on ArgumentError catch (e) {
      _thrownByCode[e] ??= true;
      rethrow;
    }
  }

  /// Runs [reflect], of the [reflector], and marks what it throws as its own,
  /// also for the factory or constructor that it is thrown through.
  static T _reflecting<T>(T Function() reflect) {
    try {
      return reflect();
    } on UnsupportedError catch (e) {
      _thrownByCode[e] = false;
      rethrow;
    } on ArgumentError catch (e) {
      _thrownByCode[e] = false;
      rethrow;
    }
  }

  /// Whether [error] says that a type cannot be constructed by reflection,
  /// as opposed to being thrown by a constructor or factory: a
  /// [ReflectionException], a reflector that cannot reflect the type
  /// ([UnsupportedError], [ArgumentError]), or an abstract class. One of those
  /// that a constructor or factory threw in [make] is not, unless it is of a
  /// type that it asked a container for.
  ///
  /// Use it to leave an optional dependency out when [make] cannot build it.
  static bool isUnconstructible(Object error) =>
      error is ReflectionException ||
      ((error is UnsupportedError || error is ArgumentError) &&
          _thrownByCode[error] != true) ||
      (error is Error &&
          '$error'.startsWith('Cannot instantiate abstract class'));

  /// Shorthand for registering a factory that injects a singleton when it runs.
  ///
  /// The singleton belongs to the container that resolves it: [f] runs with
  /// that container, and its result is registered there. A child container
  /// (e.g. one per request) therefore gets its own instance, which lets [f]
  /// depend on what that child provides, such as the current request, even
  /// if this container has made one for itself. Children of that child share
  /// the child's instance.
  /// Register a plain [registerSingleton] for one instance shared everywhere.
  ///
  /// In many cases, you might prefer this to [registerFactory].
  ///
  /// Returns [f].
  T Function(Container) registerLazySingleton<T>(
    T Function(Container) f, {
    Type? as,
  }) {
    var current = _current;
    if (!identical(current, this)) {
      return current.registerLazySingleton<T>(f, as: as);
    }
    registerFactory<T>((container) {
      var r = f(container);
      container.registerSingleton<T>(r, as: as);
      container._current._madeTypes.add(
        as ?? (T == dynamic ? r.runtimeType : T),
      );
      return r;
    }, as: as);
    return f;
  }

  /// Registers a factory. Any attempt to resolve the
  /// type within *this* container will return the result of [f].
  ///
  /// Returns [f].
  T Function(Container) registerFactory<T>(
    T Function(Container) f, {
    Type? as,
  }) {
    var current = _current;
    if (!identical(current, this)) return current.registerFactory<T>(f, as: as);
    Type t2 = T;
    if (as != null) {
      t2 = as;
    }

    if (_factories.containsKey(t2)) {
      throw StateError('This container already has a factory for $t2.');
    }

    _factories[t2] = f;
    return f;
  }

  /// Registers [f] as [registerFactory] does, in place of the factory of the
  /// type that this container has, if any, and returns a function that puts
  /// that one back.
  ///
  /// One of a parent is not changed: this container, and its children, use [f]
  /// instead. A singleton of the type that this container has stays, and goes
  /// before [f]: see [unregisterSingleton].
  void Function() replaceFactory<T>(T Function(Container) f, {Type? as}) {
    var factories = _current._factories, t2 = as ?? T;
    var before = factories[t2];
    factories[t2] = f;
    return () {
      before == null ? factories.remove(t2) : factories[t2] = before;
    };
  }

  /// Registers a singleton. Any attempt to resolve the
  /// type within *this* container will return [object].
  ///
  /// Returns [object].
  T registerSingleton<T>(T object, {Type? as}) {
    var current = _current;
    if (!identical(current, this)) {
      return current.registerSingleton<T>(object, as: as);
    }
    Type t2 = T;
    if (as != null) {
      t2 = as;
    } else if (T == dynamic) {
      t2 = as ?? object.runtimeType;
    }
    //as ??= T == dynamic ? as : T;

    if (_singletons.containsKey(t2) && !_overridableTypes.remove(t2)) {
      throw StateError('This container already has a singleton for $t2.');
    }

    _singletons[t2] = object;
    return object;
  }

  /// Whether this container itself has a singleton of the given type, as
  /// opposed to a parent, or a factory: it runs none, as [make] would.
  ///
  /// One of [registerLazySingleton] counts once it is made.
  bool hasSingleton<T>([Type? type]) =>
      _current._singletons.containsKey(type ?? T);

  /// Whether this container, or a parent of it, has a singleton of the given
  /// type, up to and with the nearest that has one of the type [end], which
  /// is the last looked in, or any parent if none has. It runs no factory.
  ///
  /// It tells what was registered since [end] was, as in a scope, from what
  /// parents had before it.
  bool hasSingletonUpTo<T>(Type end, [Type? type]) {
    var t2 = type ?? T;
    for (
      Container? search = _current;
      search != null;
      search = search._parent
    ) {
      if (search._singletons.containsKey(t2)) return true;
      if (search._singletons.containsKey(end)) return false;
    }
    return false;
  }

  /// Whether a singleton or a factory of the given type is registered in this
  /// container, or in a parent of it, as [hasSingletonUpTo] looks for a
  /// singleton: up to and with the nearest that has a singleton of the type
  /// [end], or any parent if none has. It runs no factory.
  bool hasUpTo<T>(Type end, [Type? type]) {
    var t2 = type ?? T;
    for (
      Container? search = _current;
      search != null;
      search = search._parent
    ) {
      if (search._singletons.containsKey(t2) ||
          search._factories.containsKey(t2)) {
        return true;
      }
      if (search._singletons.containsKey(end)) return false;
    }
    return false;
  }

  /// What [make] resolves the given type with, a singleton or a factory of
  /// this container or of the nearest parent that has one, or `null` if there
  /// is none. It runs no factory.
  ///
  /// The value only serves to be compared: it is equal to that of another call
  /// if the registration is the same, in the same container. A singleton that
  /// a factory of [registerLazySingleton] made is of that factory.
  ///
  /// It tells whether a type was registered anew since, as in a scope.
  Object? registrationOf<T>([Type? type]) {
    var t2 = type ?? T;
    for (
      Container? search = _current;
      search != null;
      search = search._parent
    ) {
      if (search._singletons.containsKey(t2) &&
          !search._madeTypes.contains(t2)) {
        return _Registration(search._origin, search._singletons[t2]);
      }
      if (search._factories[t2] case var factory?) {
        return _Registration(search._origin, factory);
      }
    }
    return null;
  }

  /// Whether this container itself has a singleton of the given type that
  /// [registerSingleton] may replace, of an `overridable` [replaceSingleton].
  bool isOverridable<T>([Type? type]) =>
      _current._overridableTypes.contains(type ?? T);

  /// Registers [object] as [registerSingleton] does, in place of the singleton
  /// of the type that this container has, if any.
  ///
  /// One of a parent is not changed: this container, and its children, have
  /// [object] instead, until [unregisterSingleton]. A factory of the type stays
  /// too, and is not used until then.
  ///
  /// If [overridable], [registerSingleton] may replace it, once, where it
  /// would throw: for a default that others may register their own in place of.
  ///
  /// Returns [object].
  T replaceSingleton<T>(T object, {Type? as, bool overridable = false}) {
    var t2 = as ?? (T == dynamic ? object.runtimeType : T);
    unregisterSingleton(t2);
    registerSingleton<T>(object, as: as);
    if (overridable) _current._overridableTypes.add(t2);
    return object;
  }

  /// Removes the singleton of the given type that this container has, and
  /// returns whether it had one.
  ///
  /// One of a parent stays, and is what [make] gives then, as does a factory:
  /// one of [registerLazySingleton] makes a new singleton when next asked.
  bool unregisterSingleton<T>([Type? type]) {
    var current = _current, t2 = type ?? T;
    if (!current._singletons.containsKey(t2)) return false;
    current._singletons.remove(t2);
    current._madeTypes.remove(t2);
    current._overridableTypes.remove(t2);
    return true;
  }

  /// Finds a named singleton.
  ///
  /// In general, prefer using [registerSingleton] and [registerFactory].
  ///
  /// [findByName] is best reserved for internal logic that end users of code should
  /// not see.
  T findByName<T>(String name) {
    var current = _current;
    if (!identical(current, this)) return current.findByName<T>(name);
    if (_namedSingletons.containsKey(name)) {
      return _namedSingletons[name] as T;
    } else if (_parent != null) {
      return _parent!.findByName<T>(name);
    } else {
      throw StateError(
        'This container does not have a singleton named "$name".',
      );
    }
  }

  /// Registers a *named* singleton.
  ///
  /// Note that this is not related to type-based injections, and exists as a mechanism
  /// to enable injecting multiple instances of a type within the same container hierarchy.
  T registerNamedSingleton<T>(String name, T object) {
    var current = _current;
    if (!identical(current, this)) {
      return current.registerNamedSingleton<T>(name, object);
    }
    if (_namedSingletons.containsKey(name)) {
      throw StateError('This container already has a singleton named "$name".');
    }

    _namedSingletons[name] = object;
    return object;
  }
}

/// One that [Container.overlay] added.
class _Overlay {
  /// The lazy singletons that the container had made before.
  Map<Type, dynamic> aside;

  _Overlay(this.aside);
}

/// A singleton or a factory, [value], of [container], for
/// [Container.registrationOf]: equal to another of the same one.
class _Registration {
  final Container container;
  final Object? value;

  _Registration(this.container, this.value);

  @override
  bool operator ==(Object other) =>
      other is _Registration &&
      identical(other.container, container) &&
      identical(other.value, value);

  @override
  int get hashCode =>
      Object.hash(identityHashCode(container), identityHashCode(value));
}
