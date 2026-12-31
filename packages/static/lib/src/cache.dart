import 'dart:async';
import 'dart:io' show HttpDate, HttpException, HttpHeaders;

import 'package:angel3_framework/angel3_framework.dart';
import 'package:file/file.dart';

import 'virtual_directory.dart';

/// A `VirtualDirectory` that also sets `Cache-Control` headers, and answers
/// conditional requests (`If-None-Match`, `If-Modified-Since`, `If-Range`)
/// from the file as it is when it is requested.
class CachingVirtualDirectory extends VirtualDirectory {
  /// Either `public` or `private`.
  final CacheAccessLevel accessLevel;

  /// If `true`, responses will always have `private, max-age=0` as their `Cache-Control` header.
  final bool noCache;

  /// If `true` (default), `Cache-Control` headers will only be set if the application is in production mode.
  final bool onlyInProduction;

  /// If `true` (default), ETags will be computed and sent along with responses.
  final bool useEtags;

  /// The `max-age` for `Cache-Control`, in seconds, and how far ahead the
  /// `Expires` header is.
  final int maxAge;

  /// Serves the files of a directory, with headers that let clients cache them.
  CachingVirtualDirectory(
    super.app,
    super.fileSystem, {
    this.accessLevel = CacheAccessLevel.public,
    super.source,
    @Deprecated('Not used.') bool debug = false,
    super.indexFileNames,
    this.maxAge = 0,
    this.noCache = false,
    this.onlyInProduction = false,
    this.useEtags = true,
    super.allowDirectoryListing,
    super.useBuffer,
    super.publicPath,
    super.callback,
    super.followLinksOutsideSource,
  });

  /// The strong ETag of a file of [stat]: of its modification time and size,
  /// so it changes when the file does.
  ///
  /// It is sent weak, with a `W/` before it, with a file that the framework
  /// encodes, as with gzip, whose bytes are others: a client may only ask for
  /// the rest of a file, with `If-Range`, by a strong one.
  static String etagOf(FileStat stat) =>
      '"${stat.modified.millisecondsSinceEpoch.toRadixString(16)}-'
      '${stat.size.toRadixString(16)}"';

  /// [time] to the second, as HTTP dates are.
  static DateTime _toSeconds(DateTime time) {
    var utc = time.toUtc();
    return DateTime.utc(
      utc.year,
      utc.month,
      utc.day,
      utc.hour,
      utc.minute,
      utc.second,
    );
  }

  /// The entity tags of the [name] headers, which may each list several.
  static List<String> _etagsOf(HttpHeaders headers, String name) => [
    for (var value in headers[name] ?? const <String>[])
      for (var tag in value.split(','))
        if (tag.trim().isNotEmpty) tag.trim(),
  ];

  /// Whether the entity tags [a] and [b] are the same, ignoring a weak `W/`
  /// prefix (the weak comparison of `If-None-Match`).
  static bool _weaklyEqual(String a, String b) =>
      a.replaceFirst('W/', '') == b.replaceFirst('W/', '');

  @override
  Future<bool> serveFile(
    File file,
    FileStat stat,
    RequestContext req,
    ResponseContext res,
  ) {
    res.headers['accept-ranges'] = 'bytes';

    if (onlyInProduction == true && req.app?.environment.isProduction != true) {
      return sendFile(file, stat, req, res);
    }

    var reqHeaders = req.headers;
    if (reqHeaders == null) {
      throw ArgumentError('Missing headers in the RequestContext');
    }

    var modified = _toSeconds(stat.modified);
    var etag = useEtags ? etagOf(stat) : null;

    var before = {for (var name in _fileHeaders) name: res.headers[name]};
    if (noCache) {
      res.headers['cache-control'] = 'private, max-age=0, no-cache';
    } else {
      setCachedHeaders(modified, req, res);
    }
    if (etag != null) res.headers['etag'] = etag;
    _headersOfFile[res] = (
      before: before,
      set: {for (var name in _fileHeaders) name: res.headers[name]},
      modified: modified,
      etag: etag,
    );

    return sendFile(
      file,
      stat,
      req,
      res,
      ignoreRange: !_ifRangeMatches(reqHeaders, modified, etag),
    );
  }

  /// The headers that this sets, which tell of the file.
  static const List<String> _fileHeaders = [
    'cache-control',
    'last-modified',
    'expires',
    'etag',
  ];

  /// The [_fileHeaders] of a response, before and after they were set, and what
  /// the conditions of its request are compared to.
  static final Expando<
    ({
      Map<String, String?> before,
      Map<String, String?> set,
      DateTime modified,
      String? etag,
    })
  >
  _headersOfFile = Expando();

  @override
  bool isNotModified(RequestContext req, ResponseContext res) {
    var file = _headersOfFile[res];
    if (file == null) return false;
    // A client asking to revalidate (`Cache-Control: no-cache`) gets the
    // file, not a 304.
    var headers = req.headers!;
    if (_asksNotToCache(headers, 'cache-control') ||
        _asksNotToCache(headers, 'pragma') ||
        !_notModified(headers, file.modified, file.etag)) {
      return false;
    }
    // The one that the file would be sent with.
    _weakenIfEncoded(req, res);
    return true;
  }

  /// Also restores the caching headers to what they were before the file's
  /// were set, but for those that the [callback] changed since.
  @override
  void removeFileHeaders(ResponseContext res) {
    super.removeFileHeaders(res);
    var headers = _headersOfFile[res];
    if (headers == null) return;
    for (var name in _fileHeaders) {
      if (res.headers[name] != headers.set[name]) continue;
      if (headers.before[name] case var value?) {
        res.headers[name] = value;
      } else {
        res.headers.remove(name);
      }
    }
  }

  @override
  void beforeWholeFile(RequestContext req, ResponseContext res) =>
      _weakenIfEncoded(req, res);

  /// Makes the ETag weak if the framework will encode the file for [req].
  static void _weakenIfEncoded(RequestContext req, ResponseContext res) {
    var etag = res.headers['etag'];
    if (etag == null || !etag.startsWith('"')) return;
    // Not `res.selectedEncoder`, which would settle on one now.
    var encoder = res.headers.containsKey('content-encoding')
        ? null
        : ResponseContext.selectEncoder(
            res.encoders,
            req.headers?['accept-encoding']?.join(','),
          );
    if (encoder != null) res.headers['etag'] = 'W/$etag';
  }

  /// Whether a header [name], of which there may be several, has `no-cache`.
  static bool _asksNotToCache(HttpHeaders headers, String name) =>
      headers[name]
          ?.expand((value) => value.split(','))
          .any((item) => item.trim().toLowerCase() == 'no-cache') ??
      false;

  /// Whether the conditions of the request say that the client's copy is
  /// the file as it is: `If-None-Match`, or else, without it,
  /// `If-Modified-Since` (RFC 9110).
  bool _notModified(HttpHeaders headers, DateTime modified, String? etag) {
    var noneMatch = _etagsOf(headers, 'if-none-match');
    if (noneMatch.isNotEmpty) {
      return noneMatch.any(
        (tag) => tag == '*' || (etag != null && _weaklyEqual(tag, etag)),
      );
    }

    var since = headers.value('if-modified-since');
    if (since == null) return false;
    try {
      return !modified.isAfter(HttpDate.parse(since));
    } on FormatException {
      // An invalid date is ignored.
      return false;
    } on HttpException {
      return false;
    }
  }

  /// Whether the `Range` of the request applies: it has no `If-Range`, or
  /// its `If-Range` is the file's strong ETag or its exact `Last-Modified`.
  /// Otherwise the file has changed, and is sent whole, as it is for several
  /// `If-Range` headers, which are invalid.
  bool _ifRangeMatches(HttpHeaders headers, DateTime modified, String? etag) {
    var values = headers['if-range'] ?? const <String>[];
    if (values.length > 1) return false;
    var ifRange = values.firstOrNull?.trim();
    if (ifRange == null || ifRange.isEmpty) return true;
    if (ifRange.startsWith('"') || ifRange.startsWith('W/')) {
      // A weak tag never matches (strong comparison).
      return etag != null && ifRange == etag;
    }
    try {
      return HttpDate.parse(ifRange).isAtSameMomentAs(modified);
    } on FormatException {
      return false;
    } on HttpException {
      return false;
    }
  }

  /// Sets the `Cache-Control`, `Last-Modified` and `Expires` headers of [res],
  /// for a file last changed at [modified].
  void setCachedHeaders(
    DateTime modified,
    RequestContext req,
    ResponseContext res,
  ) {
    var privacy = accessLevel.level;

    res.headers
      ..['cache-control'] = '$privacy, max-age=$maxAge'
      ..['last-modified'] = HttpDate.format(modified);

    var expiry = DateTime.now().add(Duration(seconds: maxAge));
    res.headers['expires'] = HttpDate.format(expiry);
  }
}

/// Who may cache a response.
enum CacheAccessLevel {
  /// Any cache, such as that of a proxy.
  public('public'),

  /// Only the client's own cache.
  private('private');

  const CacheAccessLevel(this.level);

  /// The level as `Cache-Control` names it.
  final String level;
}
