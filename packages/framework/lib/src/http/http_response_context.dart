import 'dart:async';
import 'dart:io' hide BytesBuilder;
import 'dart:math' show min;
import 'dart:typed_data' show BytesBuilder, Uint8List;

import 'package:angel3_http_exception/angel3_http_exception.dart';
import 'package:http_parser/http_parser.dart';
import 'package:meta/meta.dart';

import '../core/abort.dart';
import '../core/core.dart';
import '../core/queued_writes.dart';
import 'http_request_context.dart';

/// An implementation of [ResponseContext] that abstracts over an [HttpResponse].
class HttpResponseContext extends ResponseContext<HttpResponse> {
  /// The underlying [HttpResponse] under this instance.
  @override
  final HttpResponse rawResponse;

  LockableBytesBuilder? _buffer;

  final HttpRequestContext? _correspondingRequest;
  bool _isDetached = false, _isClosed = false, _streamInitialized = false;

  /// Whether the status that was sent is one without a body, which is left out:
  /// the client would take it for the start of the next response. Or whether
  /// this answers a `HEAD` request that `dart:io` does not know for one.
  bool _omitsBody = false;

  /// Whether the status that was sent is one without a body. The [statusCode]
  /// may have changed since.
  bool _hasBodilessStatus = false;

  /// The headers that the [rawResponse] had before this one's were set.
  @internal
  List<(String, List<String>)> defaultHeaders = const [];

  /// Wraps [rawResponse], a response of [app].
  HttpResponseContext(
    this.rawResponse,
    Angel? app, [
    this._correspondingRequest,
  ]) {
    this.app = app;
    // A default of the server, which the response has already, is sent unless
    // the handler sets its own.
    if (rawResponse.headers[HttpHeaders.serverHeader] != null) {
      headers.remove(HttpHeaders.serverHeader);
    }
  }

  @override
  HttpResponse detach() {
    _isDetached = true;
    return rawResponse;
  }

  @override
  bool get isDetached => _isDetached;

  @override
  bool get headersSent => _streamInitialized;

  /// Closes the connection abruptly, which `dart:io` does for an error added
  /// to the [HttpResponse].
  @override
  Future<void> abort(Object error, [StackTrace? stackTrace]) async {
    if (_isDetached || _isClosed) return;
    _isClosed = true;
    _fail(error, stackTrace);
    await super.close();
  }

  @override
  RequestContext? get correspondingRequest {
    return _correspondingRequest;
  }

  @override
  bool get isOpen {
    return !_isClosed && !_isDetached;
  }

  @override
  bool get isBuffered => _buffer != null;

  @override
  BytesBuilder? get buffer => _buffer;

  /// Fails the response: `dart:io` closes the connection abruptly for an
  /// error added to the [HttpResponse], so the response is closed, and the
  /// error is reported as [ResponseContext.addError] does.
  @override
  void addError(Object error, [StackTrace? stackTrace]) {
    if (!_isDetached && !_isClosed) {
      _isClosed = true;
      _fail(error, stackTrace);
    }
    super.addError(error, stackTrace);
  }

  void _fail(Object error, StackTrace? stackTrace) {
    // Its failure is this error, not another. Not to be waited for: it is one
    // of the zone of the server, which never reaches that of a handler.
    void ended([_]) => rawResponse.deadline = null;
    if (_sink.isAdding) {
      // The raw response takes no error while a stream is added to it, and the
      // stream may never end: its client may have stopped reading.
      _sink.drop();
      rawResponse.done.then((_) {}, onError: (_) {});
    } else {
      rawResponse.addError(abortErrorOf(error), stackTrace);
      // The error comes after what was written, which such a client never takes.
      rawResponse.deadline = _stallLimit;
      rawResponse.done.then(ended, onError: ended);
    }
  }

  @override
  void reopenBuffer() {
    if (!isBuffered || !_isClosed || _isDetached) return;
    _isClosed = false;
    _buffer = LockableBytesBuilder();
  }

  @override
  void useBuffer() {
    // What was written to one stays.
    _buffer ??= LockableBytesBuilder();
  }

  @override
  set contentType(MediaType value) {
    super.contentType = value;
    if (!_streamInitialized) {
      rawResponse.headers.contentType = ContentType(
        value.type,
        value.subtype,
        parameters: value.parameters,
      );
    }
  }

  /// Compresses unbuffered output as one stream, created when output starts.
  ///
  /// A single chunked conversion is used for the whole response: encoding
  /// each write separately would emit several concatenated gzip members,
  /// which many clients do not decode past the first.
  Sink<List<int>>? _encoderSink;

  /// What the encoder writes to, and streams are added to.
  late final _HttpResponseSink _sink = _HttpResponseSink(rawResponse);

  bool _openStream() {
    if (!_streamInitialized) {
      // If this is the first stream added to this response,
      // then add headers, status code, etc.
      validateHeaders();
      _hasBodilessStatus = statusCode == 204 || statusCode == 304;
      _omitsBody = _hasBodilessStatus || isHeadByOverride;
      // The server would drop the connection, for want of a body.
      if (isHeadByOverride) headers.remove('content-length');
      var encoding = selectedEncoder;
      if (encoding != null) {
        // A Content-Length set beforehand (e.g. by streamFile) describes the
        // uncompressed size; sending it with a compressed body makes dart:io
        // fail the response. Send the body chunked instead.
        headers.remove('content-length');
        headers['content-encoding'] = encoding.name;
      }

      rawResponse.statusCode = statusCode;
      headers.forEach(_setRawHeader);
      rawResponse.cookies.addAll(cookies);

      rawResponse.headers.date = DateTime.now();

      if (encoding != null) {
        rawResponse.contentLength = -1;
        // Of no body, not even the frame of an empty one is sent.
        if (!_omitsBody) {
          _encoderSink = encoding.encoder.startChunkedConversion(_sink);
        }
      } else if (headers.containsKey('content-length')) {
        rawResponse.contentLength =
            int.tryParse(headers['content-length']!) ??
            rawResponse.contentLength;
      }

      if (headers.containsKey('content-type')) {
        rawResponse.headers.contentType = ContentType(
          contentType.type,
          contentType.subtype,
          charset: contentType.parameters['charset'],
          parameters: contentType.parameters,
        );
      } else {
        // Else the default of the server would be sent.
        rawResponse.headers.removeAll('content-type');
      }

      return _streamInitialized = true;
    }

    return false;
  }

  /// Gives the header [name] of [headers] the value it has in [defaults], or
  /// none.
  @internal
  static void resetHeader(
    HttpHeaders headers,
    String name,
    List<(String, List<String>)> defaults,
  ) {
    name = name.toLowerCase();
    // That of the connection, which outlasts the response.
    if (name == HttpHeaders.connectionHeader) return;
    headers.removeAll(name);
    for (var (key, values) in defaults) {
      if (key.toLowerCase() != name) continue;
      for (var value in values) {
        headers.add(key, value);
      }
    }
  }

  /// Sets a header of the [rawResponse]. One that `dart:io` refuses, such as a
  /// `content-length` that is not a number, is removed, and fails the response,
  /// so that an error can be answered.
  void _setRawHeader(String name, String value) {
    try {
      rawResponse.headers.set(name, value);
    } on Exception catch (e) {
      headers.remove(name);
      // The answer to the error may have none of those set before it.
      for (var other in headers.keys) {
        resetHeader(rawResponse.headers, other, defaultHeaders);
      }
      if (rawResponse.headers.contentLength != -1) {
        rawResponse.headers.contentLength = -1;
      }
      throw AngelHttpException(
        message: 'Invalid response header "$name".',
        error: e,
      );
    }
  }

  /// Writes made while response finalizers run, sent once headers go out.
  final List<List<int>> _queued = [];
  Future<void>? _finalizing;

  /// Whether the headers go out once the finalizers are done: not if what
  /// waited for that was dropped by [discardUnsent], to give another answer.
  bool _isWanted = false;

  /// How often [discardUnsent] was called, and how often to reopen this: what
  /// waits for the finalizers stops if it was meanwhile.
  int _discards = 0, _reopens = 0;
  Object? _finalizerError;
  StackTrace? _finalizerStackTrace;

  /// Sends status and headers, first running response finalizers (if any)
  /// so they can still change them. Writes made meanwhile are queued.
  ///
  /// If a finalizer fails, nothing is sent, so the error handler can still
  /// produce a response.
  Future<void> _commit() {
    if (_streamInitialized) return Future.value();
    _isWanted = true;
    var running = _finalizing;
    if (running != null) return running;
    if (!hasPendingFinalizers) {
      _openStream();
      _flushQueued();
      return Future.value();
    }

    return _finalizing = runFinalizers().then(
      (_) {
        _finalizing = null;
        if (!_isWanted) return;
        _openStream();
        _flushQueued();
      },
      onError: (Object e, StackTrace st) {
        _finalizing = null;
        _queued.clear();
        Error.throwWithStackTrace(e, st);
      },
    );
  }

  /// Like [_commit], but rethrows a finalizer failure that happened during
  /// an earlier [add] (which cannot report errors itself), once.
  Future<void> _commitOrThrow() async {
    var error = _finalizerError;
    if (error != null) {
      _finalizerError = null;
      Error.throwWithStackTrace(error, _finalizerStackTrace!);
    }
    try {
      await _commit();
    } catch (_) {
      // Reported here, so do not report it again later.
      _finalizerError = null;
      rethrow;
    }
  }

  void _write(List<int> data) {
    if (_omitsBody) return;
    var sink = _encoderSink;
    if (sink != null) {
      sink.add(data);
    } else {
      rawResponse.add(data);
    }
  }

  @override
  int get unsentLength => _queued.byteLength + super.unsentLength;

  @override
  void discardUnsent({int keep = 0, bool reopen = false}) {
    if (!isOpen) return;
    super.discardUnsent(keep: _queued.discardAfter(keep));
    _discards++;
    if (reopen) {
      _reopens++;
      _isWanted = false;
    }
  }

  void _flushQueued() {
    for (var data in _queued) {
      _write(data);
    }
    _queued.clear();
  }

  @override
  Future addStream(Stream<List<int>> stream) async {
    if (_isClosed && isBuffered) throw ResponseContext.closed();
    if (isBuffered) {
      // A buffered response is sent as a whole by the driver; writing the
      // stream to the socket here would leave the buffer empty.
      await stream.forEach(buffer!.add);
      return;
    }
    var discards = _discards;
    await _commitOrThrow();
    if (discards != _discards) return stream.drop();

    if (_omitsBody) return stream.drop();
    return _sink.addStream(stream, _encoderSink);
  }

  @override
  void add(List<int> data) {
    if (_isClosed && isBuffered) {
      throw ResponseContext.closed();
    } else if (!isBuffered) {
      if (!_isClosed) {
        if (_streamInitialized) {
          _write(data);
        } else if (_finalizing != null || hasPendingFinalizers) {
          // Headers wait for the finalizers; send this data after them.
          _queued.add(data);
          _commit().catchError((Object e, StackTrace st) {
            _finalizerError ??= e;
            _finalizerStackTrace ??= st;
          });
        } else {
          _openStream();
          // Kept by a discardUnsent since.
          _flushQueued();
          _write(data);
        }
      }
    } else {
      buffer!.add(data);
    }
  }

  @override
  Future close() {
    // Not async, which would cost a Future and a microtask per response; an
    // error still fails the Future returned, as it did.
    try {
      if (_isDetached) return Future.value();
      if (!_isClosed && isBuffered) {
        _buffer!.lock();
        _isClosed = true;
      }
      if (_isClosed) return super.close();
      // Finalizer failures propagate, leaving the response open for the
      // error handler.
      if (_finalizing != null ||
          hasPendingFinalizers ||
          _finalizerError != null) {
        var reopens = _reopens;
        return _commitOrThrow().then((_) {
          if (reopens == _reopens) return _closeStream();
        });
      }
      return _closeStream();
    } catch (e, st) {
      return Future.error(e, st);
    }
  }

  /// Leaves out the length of a response that has no body: `dart:io` sends
  /// one of 0, which a cache may take for that of the file that a 304 is
  /// about, and cannot send another.
  void _leaveOutLength() {
    // In this order: dart:io still knows that the body is empty.
    rawResponse.headers
      ..contentLength = 0
      ..removeAll(HttpHeaders.contentLengthHeader);
  }

  /// Sends what is left of an unbuffered response, and closes it.
  Future<void> _closeStream() {
    if (_sink.isAdding) {
      // A stream added is not waited for, as by a handler that did not.
      _isClosed = true;
      return _sink.stop().then(
        // If not sent, the connection is closed.
        (sent) => sent ? _closeStream() : super.close(),
      );
    }
    // Outside the try below: an invalid header must fail the response
    // (leaving it open for the error handler), not be swallowed with the raw
    // response never closed, which leaves the client waiting.
    if (!_streamInitialized) validateHeaders();
    try {
      _openStream();
      _flushQueued();
      if (_hasBodilessStatus) {
        _leaveOutLength();
      } else if (_omitsBody) {
        // The client, which sent another method, waits for a body without it.
        rawResponse.contentLength = 0;
      }
      // Flushes the compression trailer, if any.
      _encoderSink?.close();
      // Observe the result: an unhandled failure here (e.g. the connection
      // dropped) would otherwise terminate the server.
      rawResponse.close().catchError((Object e, StackTrace st) {
        app?.logger.warning('Failed to send response', e, st);
      });
    } on AngelHttpException {
      // Of a header that cannot be sent, as above.
      rethrow;
    } catch (_) {
      // Of a mock request, or a handler that wrote to the raw response itself.
    }
    _isClosed = true;
    return super.close();
  }
}

/// How long a client may take nothing of a response that has ended, before its
/// connection is closed.
const _stallLimit = Duration(seconds: 10);

/// Writes encoder output to an [HttpResponse], directly or, while a stream is
/// added, through that, as `dart:io` takes nothing else then. A stream that is
/// not encoded is added through this too, so that it can be stopped.
class _HttpResponseSink implements Sink<List<int>> {
  final HttpResponse response;

  StreamController<List<int>>? _adding;
  StreamSubscription<List<int>>? _source;
  Completer<void>? _added;

  /// Completed by [drop], after which nothing can be sent.
  final Completer<void> _dropped = Completer();

  /// How many chunks of the streams added `dart:io` has taken.
  int _taken = 0;

  /// What was written once the stream being added was done.
  final List<List<int>> _late = [];

  _HttpResponseSink(this.response);

  bool get isAdding => _adding != null;

  @override
  void add(List<int> data) {
    var adding = _adding;
    if (adding == null) {
      response.add(data);
    } else if (adding.isClosed) {
      _late.add(data);
    } else {
      _addTo(adding, data);
    }
  }

  /// Adds [data] in parts, so that [_taken] grows while a slow client is sent a
  /// large chunk.
  static void _addTo(StreamController<List<int>> out, List<int> data) {
    const size = 65536;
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
      ..onPause = (() => _source?.pause())
      ..onResume = (() => _source?.resume())
      ..onCancel = () => _source?.cancel();

    var added = _added = Completer<void>();
    try {
      // Which never ends once `dart:io` closes the connection for [drop].
      await Future.any([
        response.addStream(
          out.stream.map((chunk) {
            _taken++;
            return chunk;
          }),
        ),
        _dropped.future,
      ]);
    } finally {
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
  /// which it returns whether it was: if the client takes nothing for the
  /// [_stallLimit], the connection is closed instead.
  Future<bool> stop() async {
    var added = _added;
    if (added == null) return true;
    _end();
    var taken = _taken;
    var timer = Timer.periodic(_stallLimit, (_) {
      if (taken == _taken) drop();
      taken = _taken;
    });
    await added.future;
    timer.cancel();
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
