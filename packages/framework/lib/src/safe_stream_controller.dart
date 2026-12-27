import 'dart:async';

typedef _InitCallback = void Function();

/// A [StreamController] boilerplate that prevents memory leaks.
abstract class SafeCtrl<T> {
  /// A controller of a stream that takes a single listener.
  factory SafeCtrl() => _SingleSafeCtrl();

  /// A controller of a broadcast stream.
  factory SafeCtrl.broadcast() => _BroadcastSafeCtrl();

  /// The stream of the events.
  Stream<T> get stream;

  /// Sends [event], or drops it if nothing listens.
  void add(T event);

  /// Sends [error], or drops it if nothing listens.
  void addError(Error error, [StackTrace? stackTrace]);

  /// Closes the [stream].
  Future close();

  /// Sets a [callback] to run once, when the [stream] is first listened to.
  void whenInitialized(void Function() callback);
}

class _SingleSafeCtrl<T> implements SafeCtrl<T> {
  late StreamController<T> _stream;
  bool _hasListener = false, _initialized = false;
  _InitCallback? _initializer;

  _SingleSafeCtrl() {
    _stream = StreamController<T>(
      onListen: () {
        _hasListener = true;

        if (!_initialized && _initializer != null) {
          _initializer!();
          _initialized = true;
        }
      },
      onPause: () {
        _hasListener = false;
      },
      onResume: () {
        _hasListener = true;
      },
      onCancel: () {
        _hasListener = false;
      },
    );
  }

  @override
  Stream<T> get stream => _stream.stream;

  @override
  void add(T event) {
    if (_hasListener) _stream.add(event);
  }

  @override
  void addError(error, [StackTrace? stackTrace]) {
    if (_hasListener) _stream.addError(error as Object, stackTrace);
  }

  @override
  Future close() {
    return _stream.close();
  }

  @override
  void whenInitialized(void Function() callback) {
    if (!_initialized) {
      if (!_hasListener) {
        _initializer = callback;
      } else {
        _initializer!();
        _initialized = true;
      }
    }
  }
}

class _BroadcastSafeCtrl<T> implements SafeCtrl<T> {
  late StreamController<T> _stream;
  int _listeners = 0;
  bool _initialized = false;
  _InitCallback? _initializer;

  _BroadcastSafeCtrl() {
    _stream = StreamController<T>.broadcast(
      onListen: () {
        _listeners++;

        if (!_initialized && _initializer != null) {
          _initializer!();
          _initialized = true;
        }
      },
      onCancel: () {
        _listeners--;
      },
    );
  }

  @override
  Stream<T> get stream => _stream.stream;

  @override
  void add(T event) {
    if (_listeners > 0) _stream.add(event);
  }

  @override
  void addError(error, [StackTrace? stackTrace]) {
    if (_listeners > 0) _stream.addError(error as Object, stackTrace);
  }

  @override
  Future close() {
    return _stream.close();
  }

  @override
  void whenInitialized(void Function() callback) {
    if (!_initialized) {
      if (_listeners <= 0) {
        _initializer = callback;
      } else {
        _initializer!();
        _initialized = true;
      }
    }
  }
}
