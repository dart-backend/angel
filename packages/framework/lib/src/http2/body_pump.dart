/// Not exported: what sends the body of an HTTP/2 response as its client takes it.
library;

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:http2/transport.dart';

/// Sends data on an HTTP/2 stream, for streams that are added to its response,
/// which it pauses while the stream takes no more, and for more than
/// [BodyPump.threshold] of writes, as `outgoingMessages` tells only what is added
/// to it as a stream.
///
/// If the client takes nothing for the time given, the stream is reset.
class BodyPump {
  final StreamController<StreamMessage> _messages = StreamController();

  /// Completes once all is sent, or the client left.
  late final Future<void> sent;

  final Map<StreamSubscription<Object?>, Completer<void>> _sources =
      Map.identity();

  /// How many streams are being added.
  int _active = 0;

  bool _isEnding = false, _isGone = false, _isDone = false;

  /// Whether no stream is being added.
  bool get isIdle => _active == 0;

  /// Whether [finish] was called.
  bool get isEnding => _isEnding;

  /// Whether the client left before all was sent.
  bool get isGone => _isGone;

  /// What was written once this was ending, to be sent after it.
  final List<StreamMessage> late = [];

  final ServerTransportStream _stream;

  /// How much is sent without one of these, in bytes: so little that [end] need
  /// not know what the client takes of it.
  static const int threshold = 65536;

  final Duration? _stallTimeout;

  /// Resets the stream, while it takes no more.
  Timer? _stall;

  /// Fails if the client left, or something else is added to the stream.
  BodyPump(this._stream, this._stallTimeout) {
    _messages
      ..onPause = () {
        _startStall();
        for (var source in _sources.keys) {
          source.pause();
        }
      }
      ..onResume = () {
        _endStall();
        for (var source in _sources.keys) {
          source.resume();
        }
      }
      ..onCancel = () {
        _endStall();
        // Called once all is sent too, just before it is done: see [finish].
        if (_isEnding) return;
        _isGone = true;
        _cancelSources();
      };
    sent = _stream.outgoingMessages.addStream(
      _messages.stream.transform(
        StreamTransformer.fromHandlers(
          handleData: (message, sink) {
            // One of several that waited: it is resumed only after the last.
            if (_stall != null) _startStall();
            sink.add(message);
          },
          handleDone: (sink) {
            _isDone = true;
            sink.close();
          },
        ),
      ),
    )..ignore();
  }

  void _startStall() {
    _stall?.cancel();
    if (_stallTimeout case var timeout?) {
      _stall = Timer(timeout, _stream.terminate);
    }
  }

  void _endStall() {
    _stall?.cancel();
    _stall = null;
  }

  /// Ends [stream], once nothing is sent by one of these, and waits until the
  /// client has taken the rest, for at most [stallTimeout].
  static Future<void> end(
    ServerTransportStream stream,
    Duration? stallTimeout,
  ) {
    var ended = stream.outgoingMessages.close();
    return stallTimeout == null
        ? ended
        : ended.timeout(stallTimeout, onTimeout: stream.terminate);
  }

  void add(List<int> data) {
    if (_isGone) return;
    if (_isEnding) {
      late.add(DataStreamMessage(data));
    } else {
      // In parts, so that a slow client that is sent a large chunk is seen to
      // take it. Not smaller, as the stream waits for the client after each.
      const size = 65536;
      if (data.length <= size) return _messages.add(DataStreamMessage(data));
      for (var start = 0; start < data.length; start += size) {
        var end = min(start + size, data.length);
        _messages.add(
          DataStreamMessage(
            data is Uint8List
                ? Uint8List.sublistView(data, start, end)
                : data.sublist(start, end),
          ),
        );
      }
    }
  }

  /// Sends [message], which a handler added to the stream itself, after what was
  /// written before it.
  void addMessage(StreamMessage message) {
    if (_isGone) return;
    if (_isEnding) {
      late.add(message);
    } else if (message is DataStreamMessage && !message.endStream) {
      add(message.bytes);
    } else {
      _messages.add(message);
      if (message.endStream) finish().ignore();
    }
  }

  /// Fails the stream, as [error] added to it does.
  void addError(Object error, [StackTrace? stackTrace]) {
    if (!_isGone && !_isEnding) _messages.addError(error, stackTrace);
  }

  /// Gives each chunk of [source] to [write], pausing it as needed. Completes
  /// once it is done, or cancelled, and fails with its first error.
  Future<void> addStream<T>(Stream<T> source, void Function(T data) write) {
    if (_isGone) {
      source.listen(null, onError: (_) {}).cancel().ignore();
      return Future.value();
    }
    var done = Completer<void>();
    late final StreamSubscription<T> sub;
    void end([Object? error, StackTrace? stackTrace]) {
      if (done.isCompleted) return;
      _sources.remove(sub);
      _active--;
      if (error == null) {
        done.complete();
      } else {
        done.completeError(error, stackTrace);
      }
    }

    sub = source.listen(
      (data) {
        try {
          write(data);
        } catch (e, st) {
          sub.cancel().ignore();
          end(e, st);
        }
      },
      onError: end,
      onDone: end,
      cancelOnError: true,
    );
    // Not if it throws, as for a stream that was listened to already.
    _active++;
    _sources[sub] = done;
    if (_messages.isPaused) sub.pause();
    return done.future;
  }

  /// Cancels the streams being added, and waits until what was written is
  /// sent, or the client left.
  Future<void> finish() async {
    if (!_isGone && !_isEnding) {
      _isEnding = true;
      _cancelSources();
      _messages.close().ignore();
    }
    await sent;
    if (!_isDone) _isGone = true;
  }

  void _cancelSources() {
    var sources = Map.of(_sources);
    _sources.clear();
    sources.forEach((source, done) {
      source.cancel().ignore();
      if (done.isCompleted) return;
      _active--;
      done.complete();
    });
  }
}
