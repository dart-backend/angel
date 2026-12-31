import 'dart:async';
import 'dart:convert';
import 'dart:io' hide BytesBuilder;
import 'dart:typed_data';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:http_parser/http_parser.dart';

/// The body of a request, as a proxy sends it to another server.
///
/// It is read as it is sent, no further than [RequestContext.maxBodySize]
/// allows.
class RequestBody {
  /// The bodies that were read and then given to other handlers, for another
  /// proxy among those.
  static final Expando<_RestoredBody> _restored = Expando('restored bodies');

  final RequestContext _req;

  /// Whether what is read is kept, for [restore].
  final bool keep;

  /// The length in bytes, or `null` if it is not known.
  int? get length => _bytes?.length ?? _length;
  int? _length;

  /// The `Content-Length` of a request that is not of HTTP/1, whose body may
  /// be of another length, as nothing has checked it.
  int? _unchecked;

  /// The new `Content-Type`, if it is not that of the request.
  String? contentType;

  List<int>? _bytes;

  /// Called for each part of the body that is read, and at its end.
  void Function()? onProgress;

  final BytesBuilder _kept = BytesBuilder(copy: false);
  bool _isRead = false, _isDone = false, _isAbandoned = false;

  /// Whether [prepare] is still reading, whether it left the first part of the
  /// body in [_source], and whether the body was then sent.
  bool _isPreparing = false, _hasFirst = false, _isSent = false;
  AngelHttpException? _failure;

  /// The body of [_req]. Throws a `413` if its `Content-Length` is too large,
  /// and a `501` if it has a `Transfer-Encoding` other than `chunked`.
  RequestBody(this._req, {required this.keep}) {
    var headers = _req.headers;
    var declared = headers?.value('content-length') ?? '';
    if (declared.isNotEmpty && !_digits.hasMatch(declared)) {
      throw _wrongLength();
    }
    _length = int.tryParse(declared);
    // Of HTTP/1, a request without either header has no body.
    if (_req is HttpRequestContext && !_isChunked(headers)) _length ??= 0;

    if (_req.hasParsedBody) {
      if (_length == 0 && _req is! HttpRequestContext && _hasParsedContent) {
        throw _wrongLength();
      }
      _bytes = _length == 0 ? const [] : _bytesOfParsed();
    } else if (_length == 0) {
      if (_req is HttpRequestContext) {
        _bytes = const [];
      } else {
        // Left to [prepare] to find out.
        _unchecked = 0;
        _length = null;
      }
    } else if (_req.maxBodySize case var limit? when (_length ?? 0) > limit) {
      throw _tooLarge(limit);
    } else if (_req is! HttpRequestContext) {
      _unchecked = _length;
    }
  }

  /// Whether the parsed JSON or form is not empty.
  bool get _hasParsedContent =>
      _describeParsed(_req) != null &&
      (_req.bodyAsObject != null || _req.bodyAsMap.isNotEmpty);

  /// Whether the body is chunked, which `dart:io` decodes. It decodes no other
  /// coding, and the server would not be told of it.
  static bool _isChunked(HttpHeaders? headers) {
    // There may be several headers, each with several codings.
    var codings = [
      for (var value in headers?['transfer-encoding'] ?? const <String>[])
        for (var coding in value.split(','))
          if (coding.trim().isNotEmpty) coding.trim().toLowerCase(),
    ];
    if (codings.isEmpty) return false;
    // Nor may a body be chunked twice.
    if (codings.length > 1 || codings.single != 'chunked') {
      throw AngelHttpException.notImplemented(
        message: 'The Transfer-Encoding of the request is not supported.',
      );
    }
    return true;
  }

  static final RegExp _digits = RegExp(r'^\d+$');

  static AngelHttpException _wrongLength() => AngelHttpException.badRequest(
    message: 'The Content-Length is not that of the request body.',
  );

  static AngelHttpException _tooLarge(int limit) => AngelHttpException(
    statusCode: HttpStatus.requestEntityTooLarge,
    message: 'Request body exceeds the limit of $limit bytes.',
  );

  /// The bytes of a body that is already parsed, and can no longer be read:
  /// as they came if another proxy read them, and no handler has changed the
  /// parsed body since.
  List<int> _bytesOfParsed() {
    var restored = _restored[_req];
    if (restored != null && restored.parsed == _describeParsed(_req)) {
      return restored.bytes;
    }
    return _encodeParsed(restored?.fieldsAll ?? _req.bodyFieldsAll);
  }

  /// The parsed body of [req] as text, to tell whether it was changed, or
  /// `null` if it is of a type that cannot be encoded again.
  static String? _describeParsed(RequestContext req) =>
      switch (req.contentType.mimeType) {
        'application/json' ||
        'application/x-www-form-urlencoded' => json.encode([
          req.bodyAsObject,
          req.bodyAsMap,
        ], toEncodable: (value) => '$value'),
        _ => null,
      };

  /// Encodes the parsed body, of a form with every value of [all].
  List<int> _encodeParsed(Map<String, List<String>> all) {
    var type = _req.contentType;
    String encoded;
    if (type.mimeType == 'application/json') {
      encoded = json.encode(_req.bodyAsObject);
    } else if (type.mimeType == 'application/x-www-form-urlencoded') {
      encoded = [
        for (var MapEntry(:key, :value) in _req.bodyAsMap.entries)
          // Every value of a field, unless a handler has changed it.
          for (var item
              in all[key]?.lastOrNull == value ? all[key]! : ['$value'])
            '${Uri.encodeQueryComponent(key)}=${Uri.encodeQueryComponent(item)}',
      ].join('&');
    } else if (_length == null &&
        (_req.method == 'GET' ||
            _req.method == 'HEAD' ||
            _req.headers?.value('content-type') == null)) {
      // Taken to have none: one that has a body tells its length or type.
      return const [];
    } else {
      throw StateError(
        'The request body has already been parsed, and one of type '
        '"${type.mimeType}" cannot be encoded again, to forward it. Run the '
        'proxy before the handler that parses it.',
      );
    }

    if (type.parameters.containsKey('charset')) {
      contentType = type.change(parameters: {'charset': 'utf-8'}).toString();
    }
    return utf8.encode(encoded);
  }

  /// Finds out whether a body of unknown length is empty, as that of most
  /// HTTP/2 requests is: some servers refuse a chunked one, even if empty.
  ///
  /// Reads all of the body of a `GET` or `HEAD` request, which an HTTP client
  /// cannot send without its length.
  Future<void> prepare() async {
    if (length != null) return;

    _isPreparing = true;
    var bytes = BytesBuilder(copy: false);
    while (await _source.moveNext()) {
      if (_source.current.isEmpty) continue;
      if (_req.method != 'GET' && _req.method != 'HEAD') {
        _hasFirst = true;
        break;
      }
      bytes.add(_source.current);
    }
    if (!_hasFirst) _bytes = bytes.takeBytes();
    _isPreparing = false;
  }

  /// The body, to send it.
  Stream<List<int>> open() async* {
    if (_bytes case var bytes?) {
      if (bytes.isNotEmpty) yield bytes;
      return;
    }
    if (_isAbandoned) throw StateError('The request is no longer forwarded.');

    _isSent = true;
    try {
      if (_hasFirst) yield _source.current;
      while (await _source.moveNext()) {
        yield _source.current;
      }
    } finally {
      if (!_isDone) unawaited(_source.cancel());
    }
  }

  late final StreamIterator<List<int>> _source = StreamIterator(_read());

  /// The body of the request, which is kept if [keep] is set.
  Stream<List<int>> _read() async* {
    _isRead = true;
    var limit = _req.maxBodySize;
    var total = 0;
    try {
      await for (var chunk in _req.body ?? const Stream<List<int>>.empty()) {
        total += chunk.length;
        if (limit != null && total > limit) throw _tooLarge(limit);
        if (_unchecked case var length? when total > length) {
          throw _wrongLength();
        }
        if (keep) _kept.add(chunk);
        onProgress?.call();
        yield chunk;
      }
      if (_unchecked case var length? when total != length) {
        throw _wrongLength();
      }
    } on AngelHttpException catch (e) {
      _failure = e;
      rethrow;
    } catch (e, st) {
      _failure = AngelHttpException(
        error: e,
        stackTrace: st,
        statusCode: HttpStatus.badRequest,
        message: 'Could not read the request body.',
      );
      rethrow;
    }
    _isDone = true;
    onProgress?.call();
  }

  /// Throws the error of reading the body, if it failed.
  void throwIfFailed() {
    if (_failure case var failure?) throw failure;
  }

  /// Keeps a client that is late from reading the body, which is now that of
  /// other handlers.
  void abandon() => _isAbandoned = true;

  /// Whether other handlers can have the whole body.
  bool get canRestore =>
      !_isRead || (keep && (_isDone || (!_isSent && !_isPreparing)));

  /// Gives the body to other handlers: parsed, if it was read, as it can only
  /// be read once.
  Future<void> restore() async {
    if (!_isRead) return;
    if (!_isDone) {
      // Only its first part was, to find out whether there is any.
      try {
        while (await _source.moveNext()) {}
      } catch (_) {
        throwIfFailed();
        rethrow;
      }
    }
    var bytes = _kept.takeBytes();
    if (bytes.isEmpty) {
      _req.bodyAsObject = null;
      _restored[_req] = _RestoredBody(bytes, _describeParsed(_req), const {});
      return;
    }

    var parser = _BodyParser(_req, bytes);
    await parser.parseBody();
    var fields = parser.bodyAsMap;
    _req.bodyAsObject = parser.bodyAsObject ?? (fields.isEmpty ? null : fields);
    _req.uploadedFiles?.addAll(parser.uploadedFiles ?? const []);
    _restored[_req] = _RestoredBody(
      bytes,
      _describeParsed(_req),
      parser.bodyFieldsAll,
    );
  }
}

/// A body that a proxy read, and gave to other handlers as [parsed].
class _RestoredBody {
  final List<int> bytes;
  final String? parsed;
  final Map<String, List<String>> fieldsAll;

  _RestoredBody(this.bytes, this.parsed, this.fieldsAll);
}

/// Parses bytes as the body of another request.
class _BodyParser extends RequestContext<Object?> {
  final RequestContext _req;
  final List<int> _bytes;

  _BodyParser(this._req, this._bytes) {
    app = _req.app;
    maxBodySize = _req.maxBodySize;
  }

  @override
  Stream<List<int>> get body => Stream.value(_bytes);

  @override
  MediaType get contentType => _req.contentType;

  @override
  Container? get container => _req.container;

  @override
  List<Cookie> get cookies => _req.cookies;

  @override
  HttpHeaders? get headers => _req.headers;

  @override
  String get hostname => _req.hostname;

  @override
  String get method => _req.method;

  @override
  String get originalMethod => _req.originalMethod;

  @override
  String get path => _req.path;

  @override
  Object? get rawRequest => _req.rawRequest;

  @override
  InternetAddress get remoteAddress => _req.remoteAddress;

  @override
  HttpSession? get session => _req.session;

  @override
  Uri? get uri => _req.uri;
}
