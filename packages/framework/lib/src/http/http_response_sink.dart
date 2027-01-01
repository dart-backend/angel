/// Not exported: what sends the body of an HTTP/1 response as its client takes it.
library;

import 'dart:async';
import 'dart:collection' show Queue;
import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data' show Uint8List;

import '../core/queued_writes.dart';

/// Writes encoder output to an [HttpResponse], directly or, while a stream is
/// added, through that, as `dart:io` takes nothing else then. A stream that is
/// not encoded is added through this too, so that it can be stopped.
///
/// What is written without a stream is sent as one too, once it is more than
/// [_maxDirect]: `dart:io` does not tell whether the client takes the rest.
///
/// If the client takes nothing of what waits for it for the time given, the
/// connection is closed.
class HttpResponseSink implements Sink<List<int>> {
  final HttpResponse response;

  StreamController<List<int>>? _adding;
  StreamSubscription<List<int>>? _source;
  Completer<void>? _added;

  /// Completed by [drop], after which nothing can be sent.
  final Completer<void> _dropped = Completer();

  final Duration? Function() _stallTimeout;

  /// Closes the connection, while `dart:io` takes no more.
  Timer? _stall;

  /// What was written once the stream being added was done.
  final List<List<int>> _late = [];

  /// The request, if its body is to be read before the [response] is sent.
  final HttpRequest? _request;

  /// Whether the user has taken the [response] over: what is written since is
  /// not limited.
  bool isDetached = false;

  /// How much is given to the [response] without waiting for the client.
  static const _maxDirect = 65536;

  /// How much was, since the client last took everything.
  int _direct = 0;

  /// Whether anything was, even if empty, as that sends the headers.
  bool _hasDirect = false;

  /// What was written and waits for the client, while [_draining].
  final Queue<List<int>> _waiting = Queue();
  Future<void>? _draining;

  /// Whether [finish] was called.
  bool _isFinished = false;

  HttpResponseSink(this.response, this._stallTimeout, [this._request]);

  Future<void>? _receiving;
  bool _isRequestChecked = false;

  /// Completes once the body of the request was received, if no one reads it;
  /// `null` if there is nothing to wait for. `dart:io` does the same before it
  /// sends the headers, but does not tell when: that time is the client's to
  /// send, not to take the response.
  Future<void>? _received() {
    if (_isRequestChecked || isDetached || _stallTimeout() == null) {
      return _receiving;
    }
    _isRequestChecked = true;
    var request = _request;
    if (request == null ||
        (request.contentLength <= 0 &&
            request.headers[HttpHeaders.transferEncodingHeader] == null)) {
      return null;
    }
    var received = Completer<void>();
    void end([_]) {
      _receiving = null;
      if (!received.isCompleted) received.complete();
    }

    try {
      request.listen((_) {}, onError: end, onDone: end, cancelOnError: true);
    } on StateError {
      // A handler reads it, or has: `dart:io` does not wait for it either.
      return null;
    }
    return _receiving = received.future;
  }

  /// Whether the connection was closed by [drop].
  bool get isDropped => _dropped.isCompleted;

  void _startStall() {
    _endStall();
    if (_added == null) return;
    if (_stallTimeout() case var timeout?) _stall = Timer(timeout, drop);
  }

  void _endStall() {
    _stall?.cancel();
    _stall = null;
  }

  /// Whether a stream of the handler's is being added.
  bool get isAdding => _adding != null && _draining == null;

  /// Whether the [response] takes nothing but what is given to this.
  bool get isBusy => _adding != null || _draining != null;

  @override
  void add(List<int> data) {
    var adding = _adding;
    if (isDropped) return;
    if (adding == null || _draining != null) {
      _write(data);
    } else if (adding.isClosed) {
      _late.add(data);
    } else {
      _addTo(adding, data);
    }
  }

  /// Adds [data], which is refused while a stream of the handler's is added, as
  /// it is not known where in that it belongs.
  void addPlain(List<int> data) => isAdding ? response.add(data) : add(data);

  void _write(List<int> data) {
    if (_isFinished) throw StateError('The response is closed.');
    if (_draining != null) {
      _waiting.add(data);
    } else if (isDetached ||
        _stallTimeout() == null ||
        (_direct + data.length <= _maxDirect && _received() == null)) {
      _direct += data.length;
      _hasDirect = true;
      response.add(data);
    } else {
      _waiting.add(data);
      _startDrain();
    }
  }

  Future<void> _startDrain() {
    // Set before it runs, as that is what tells its stream from a handler's.
    var drained = Completer<void>();
    _draining = drained.future;
    _drain().whenComplete(drained.complete);
    return drained.future;
  }

  /// Sends what is [_waiting], also what is written meanwhile, and waits until
  /// the client has taken that, and what was written before.
  Future<void> _drain() async {
    Stream<List<int>> take() async* {
      while (_waiting.isNotEmpty) {
        yield _waiting.removeFirst();
      }
    }

    try {
      do {
        await _send(take(), null);
      } while (_waiting.isNotEmpty && !isDropped);
    } catch (_) {
      // If the client left, closing the response tells.
    }
    _waiting.clear();
    _draining = null;
  }

  /// Waits until the client has taken what was written. Fails if it takes
  /// nothing for too long: a handler that writes for ever would else go on.
  Future<void> flush() async {
    if (_draining == null &&
        !isDropped &&
        (isAdding || isDetached || !_hasDirect || _stallTimeout() == null)) {
      await response.flush();
      return;
    }
    if (!isDropped) await (_draining ?? _startDrain());
    if (isDropped) {
      throw const HttpException('The client took nothing for too long.');
    }
  }

  /// Adds [source] as the handler's own, not encoded.
  Future<void> addRaw(Stream<List<int>> source) async {
    if (!isDetached) return addStream(source, null);
    while (_draining != null) {
      await _draining;
    }
    if (isDropped) return source.drop();
    await response.addStream(source);
  }

  /// Closes the [response] once what was written is sent, or its connection if
  /// the client takes nothing of it for too long.
  Future<void> finish() {
    // Which `dart:io` refuses.
    if (isAdding) return response.close();
    _isFinished = true;
    var draining = _draining;
    return draining == null ? _close() : draining.then((_) => _close());
  }

  Future<void> _close() {
    if (isDropped) return Future.value();
    if (_received() case var received?) {
      return Future.any([received, _dropped.future]).then((_) => _close());
    }
    var closed = response.close();
    var timeout = _stallTimeout();
    if (timeout == null || isDetached) return closed;
    _endStall();
    _stall = Timer(timeout, drop);
    // `dart:io` may never end it once the connection is closed.
    return Future.any([closed, _dropped.future]).whenComplete(_endStall);
  }

  /// Adds [data] in parts, so that a slow client that is sent a large chunk is
  /// seen to take it.
  static void _addTo(StreamController<List<int>> out, List<int> data) {
    const size = 16384;
    if (data.length <= size) return out.add(data);
    for (var start = 0; start < data.length; start += size) {
      // Cancelled, as the client has left.
      if (out.isClosed) return;
      var end = min(start + size, data.length);
      out.add(
        data is Uint8List
            ? Uint8List.sublistView(data, start, end)
            : data.sublist(start, end),
      );
    }
  }

  @override
  void close() {}

  /// Gives [source] to [encoder], which writes to this, or, without one, sends
  /// it as it is, as fast as the client takes it. It is cancelled if the client
  /// leaves, as `dart:io` cancels a stream that it is given.
  Future<void> addStream(
    Stream<List<int>> source,
    Sink<List<int>>? encoder,
  ) async {
    if (isAdding) {
      throw StateError('A stream is being added to the response already.');
    }
    while (_draining != null) {
      await _draining;
      // Not waited for by the handler.
      if (_isFinished) return source.drop();
    }
    if (isAdding) {
      throw StateError('A stream is being added to the response already.');
    }
    return _send(source, encoder);
  }

  Future<void> _send(Stream<List<int>> source, Sink<List<int>>? encoder) async {
    if (_dropped.isCompleted) return source.drop();
    (Object, StackTrace)? failure;
    var out = StreamController<List<int>>(sync: true);
    void end([Object? error, StackTrace? stackTrace]) {
      if (out.isClosed) return;
      if (error != null) {
        if (encoder == null) {
          // As if the source were added itself: it fails the raw response.
          out.addError(error, stackTrace);
        } else {
          failure ??= (error, stackTrace ?? StackTrace.empty);
        }
      }
      out.close();
    }

    _adding = out;
    try {
      // Before the response has the stream, as this throws if it was listened to
      // already: the caller gets that, and can still send something else.
      _source = source.listen(
        (chunk) {
          // Stopped, and not cancelled yet.
          if (out.isClosed) return;
          if (encoder == null) return _addTo(out, chunk);
          try {
            encoder.add(chunk);
          } catch (e, st) {
            _source?.cancel().ignore();
            end(e, st);
          }
        },
        onError: end,
        onDone: end,
        cancelOnError: true,
      )..pause();
    } catch (_) {
      _adding = null;
      rethrow;
    }

    out
      ..onListen = (() {
        _endStall();
        _source?.resume();
      })
      ..onPause = (() {
        _startStall();
        _source?.pause();
      })
      ..onResume = (() {
        _endStall();
        _source?.resume();
      })
      ..onCancel = () => _source?.cancel();

    var added = _added = Completer<void>();
    try {
      if (_received() case var received?) {
        await Future.any([received, _dropped.future]);
        if (isDropped) return;
      }
      // What was written before it may wait for the client, until this is
      // listened to.
      if (!isDetached) _startStall();
      // Which never ends once `dart:io` closes the connection for [drop].
      await Future.any([
        response.addStream(
          out.stream.transform(
            StreamTransformer.fromHandlers(
              handleData: (chunk, sink) {
                // One of several that waited: it is resumed only after the last.
                if (_stall != null) _startStall();
                sink.add(chunk);
              },
              handleDone: (sink) {
                // The last may yet wait for the client.
                _startStall();
                sink.close();
              },
            ),
          ),
        ),
        _dropped.future,
      ]);
    } finally {
      _endStall();
      // Of a HEAD request, whose body is not waited for, it may go on.
      _source?.cancel().ignore();
      _adding = _source = _added = null;
      added.complete();
    }
    if (_dropped.isCompleted) return;
    _direct = 0;
    _hasDirect = false;
    _late.forEach(_write);
    _late.clear();
    if (failure case (var error, var stackTrace)?) {
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  /// Ends the stream being added, if any, and waits until what it wrote is sent,
  /// which it returns whether it was: else the connection is closed.
  Future<bool> stop() async {
    var added = _added;
    if (added == null) return true;
    _end();
    await added.future;
    return !_dropped.isCompleted;
  }

  /// Ends the stream being added, and closes the connection, without waiting for
  /// what it wrote.
  void drop() {
    _end();
    response.deadline = Duration.zero;
    if (!_dropped.isCompleted) _dropped.complete();
  }

  void _end() {
    _source?.cancel().ignore();
    _waiting.clear();
    var adding = _adding;
    if (adding != null && !adding.isClosed) adding.close();
  }
}
