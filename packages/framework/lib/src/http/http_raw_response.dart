/// Not exported: the raw response that a handler gets.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'http_response_sink.dart';

/// Passes everything on to the [HttpResponse] of [_sink], what is written
/// through that, so that it keeps its order with what else the response was
/// given, and is limited by the same stall timeout.
class HttpRawResponse implements HttpResponse {
  final HttpResponseSink _sink;

  HttpRawResponse(this._sink);

  HttpResponse get _response => _sink.response;

  @override
  void add(List<int> data) => _sink.addPlain(data);

  @override
  void write(Object? object) {
    var text = '$object';
    if (text.isNotEmpty) add(encoding.encode(text));
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      write(objects.join(separator));

  @override
  void writeln([Object? object = '']) => write('$object\n');

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));

  @override
  void addError(Object error, [StackTrace? stackTrace]) {
    if (_sink.isAdding || !_sink.isBusy) {
      _response.addError(error, stackTrace);
    } else {
      // Refused while what was written is sent: it closes the connection.
      _sink.drop();
    }
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) => _sink.addRaw(stream);

  @override
  Future<void> flush() => _sink.flush();

  @override
  Future<void> close() => _sink.finish();

  @override
  Future<void> get done => _response.done;

  @override
  Future<Socket> detachSocket({bool writeHeaders = true}) {
    var socket = _response.detachSocket(writeHeaders: writeHeaders);
    _sink.isDetached = true;
    return socket;
  }

  @override
  Future<void> redirect(
    Uri location, {
    int status = HttpStatus.movedTemporarily,
  }) => _response.redirect(location, status: status);

  @override
  int get contentLength => _response.contentLength;

  @override
  set contentLength(int value) => _response.contentLength = value;

  @override
  int get statusCode => _response.statusCode;

  @override
  set statusCode(int value) => _response.statusCode = value;

  @override
  String get reasonPhrase => _response.reasonPhrase;

  @override
  set reasonPhrase(String value) => _response.reasonPhrase = value;

  @override
  bool get persistentConnection => _response.persistentConnection;

  @override
  set persistentConnection(bool value) =>
      _response.persistentConnection = value;

  @override
  Duration? get deadline => _response.deadline;

  @override
  set deadline(Duration? value) => _response.deadline = value;

  @override
  bool get bufferOutput => _response.bufferOutput;

  @override
  set bufferOutput(bool value) => _response.bufferOutput = value;

  @override
  Encoding get encoding => _response.encoding;

  @override
  set encoding(Encoding value) => _response.encoding = value;

  @override
  HttpHeaders get headers => _response.headers;

  @override
  List<Cookie> get cookies => _response.cookies;

  @override
  HttpConnectionInfo? get connectionInfo => _response.connectionInfo;
}
