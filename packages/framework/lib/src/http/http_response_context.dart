import 'dart:async';
import 'dart:io' hide BytesBuilder;
import 'dart:typed_data' show BytesBuilder;

import 'package:angel3_http_exception/angel3_http_exception.dart';
import 'package:http_parser/http_parser.dart';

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
  /// the client would take it for the start of the next response.
  bool _omitsBody = false;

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
    await _sink.stop();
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
      // The raw response takes no error while a stream is added to it.
      _sink.isAdding
          ? _sink.stop().then((_) => _fail(error, stackTrace))
          : _fail(error, stackTrace);
    }
    super.addError(error, stackTrace);
  }

  void _fail(Object error, StackTrace? stackTrace) {
    rawResponse.addError(abortErrorOf(error), stackTrace);
    // Its failure is this error, not another. Not to be waited for: it is one
    // of the zone of the server, which never reaches that of a handler.
    rawResponse.done.then((_) {}, onError: (_) {});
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
      _omitsBody = statusCode == 204 || statusCode == 304;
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
        _encoderSink = encoding.encoder.startChunkedConversion(_sink);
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

  /// Sets a header of the [rawResponse]. One that `dart:io` refuses, such as a
  /// `content-length` that is not a number, is removed, and fails the response,
  /// so that an error can be answered.
  void _setRawHeader(String name, String value) {
    try {
      rawResponse.headers.set(name, value);
    } on Exception catch (e) {
      headers.remove(name);
      // Those of the body that is not sent.
      rawResponse.headers.removeAll('content-encoding');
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
      return _sink.stop().then((_) => _closeStream());
    }
    // Outside the try below: an invalid header must fail the response
    // (leaving it open for the error handler), not be swallowed with the raw
    // response never closed, which leaves the client waiting.
    if (!_streamInitialized) validateHeaders();
    try {
      _openStream();
      _flushQueued();
      if (_omitsBody) _leaveOutLength();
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

/// Writes encoder output to an [HttpResponse], directly or, while a stream is
/// added, through that, as `dart:io` takes nothing else then. A stream that is
/// not encoded is added through this too, so that it can be stopped.
class _HttpResponseSink implements Sink<List<int>> {
  final HttpResponse response;

  StreamController<List<int>>? _adding;
  StreamSubscription<List<int>>? _source;
  Completer<void>? _added;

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
      adding.add(data);
    }
  }

  @override
  void close() {}

  /// Gives [source] to [encoder], which writes to this, or, without one, sends
  /// it as it is, as fast as the client takes it. It is cancelled if the client leaves, as `dart:io` cancels a
  /// stream that it is given.
  Future<void> addStream(
    Stream<List<int>> source,
    Sink<List<int>>? encoder,
  ) async {
    if (isAdding) {
      throw StateError('A stream is being added to the response already.');
    }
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

    out
      ..onListen = () {
        _source = source.listen(
          (chunk) {
            // Stopped, and not cancelled yet.
            if (out.isClosed) return;
            if (encoder == null) return out.add(chunk);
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
        );
      }
      ..onPause = (() => _source?.pause())
      ..onResume = (() => _source?.resume())
      ..onCancel = () => _source?.cancel();

    _adding = out;
    var added = _added = Completer<void>();
    try {
      await response.addStream(out.stream);
    } finally {
      // Of a HEAD request, whose body is not waited for, it may go on.
      _source == null ? source.drop() : _source!.cancel().ignore();
      _adding = _source = _added = null;
      added.complete();
    }
    _late.forEach(response.add);
    _late.clear();
    if (failure case (var error, var stackTrace)?) {
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  /// Ends the stream being added, if any, and waits for what it wrote.
  Future<void> stop() {
    var added = _added;
    if (added == null) return Future.value();
    _source?.cancel().ignore();
    if (!_adding!.isClosed) _adding!.close();
    return added.future;
  }
}
