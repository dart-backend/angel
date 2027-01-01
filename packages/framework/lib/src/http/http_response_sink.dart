/// Not exported: what sends the body of an HTTP/1 response as its client takes it.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data' show Uint8List;

import '../core/queued_writes.dart';

/// Writes encoder output to an [HttpResponse], directly or, while a stream is
/// added, through that, as `dart:io` takes nothing else then. A stream that is
/// not encoded is added through this too, so that it can be stopped.
///
/// If the client takes nothing of a stream for the time given, the connection is
/// closed.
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

  HttpResponseSink(this.response, this._stallTimeout);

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

  bool get isAdding => _adding != null;

  @override
  void add(List<int> data) {
    var adding = _adding;
    if (isDropped) return;
    if (adding == null) {
      response.add(data);
    } else if (adding.isClosed) {
      _late.add(data);
    } else {
      _addTo(adding, data);
    }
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
      ..onListen = (() => _source?.resume())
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
    _late.forEach(response.add);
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
    if (!_adding!.isClosed) _adding!.close();
  }
}
