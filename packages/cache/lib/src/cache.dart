import 'dart:async';
import 'dart:io' show HttpDate;

import 'package:angel3_framework/angel3_framework.dart';
import 'package:logging/logging.dart';

/// A flexible response cache for Angel.
///
/// Use this to improve real and perceived response of Web applications,
/// as well as to memorize expensive responses.
///
/// Only responses that are safe to share are stored: responses to `GET`
/// requests, with status 200, no `Set-Cookie`, no `Cache-Control: no-store`
/// or `private`, no `Vary` other than `Accept-Encoding`, and at most
/// [maxEntryBytes] long. Requests carrying `Authorization`, or cookies
/// (unless [cacheRequestsWithCookies]), bypass the cache: their responses may
/// be specific to a user.
///
/// A response of a matching path is buffered to be stored, so it is not
/// streamed: match only paths whose responses are small and shared.
class ResponseCache {
  /// A set of [Pattern]s for which responses will be cached.
  ///
  /// For example, you can pass a `Glob` matching `**/*.png` files to catch all PNG images.
  final List<Pattern> patterns = [];

  /// An optional timeout, after which a given response will be removed from the cache, and the contents refreshed.
  final Duration timeout;

  /// The maximum number of cached responses; `0` disables storing.
  ///
  /// When full, expired entries are dropped first, then the least recently
  /// used. Without a bound, requests for distinct URLs (e.g. varying query
  /// strings) would grow the cache indefinitely.
  final int maxEntries;

  /// Cached responses by effective path, least recently used first.
  final Map<String, _CachedResponse> _cache = {};

  /// The size of the largest response stored, in bytes. A larger one is
  /// sent, but not stored, so the cache holds at most [maxEntries] times this.
  /// It is checked once the response is buffered, so it does not limit the
  /// memory a request uses.
  final int maxEntryBytes;

  /// If `true` (default: `false`), requests with cookies use the cache too.
  /// Only set it if no response of a matching path depends on the cookies
  /// (e.g. a session), or one user's page would be served to others.
  final bool cacheRequestsWithCookies;

  /// If `true` (default: `false`), then caching of results will discard URI query parameters and fragments.
  final bool ignoreQueryAndFragment;

  /// Logs the errors of the cache.
  final log = Logger('ResponseCache');

  /// Creates a cache whose responses are kept for [timeout].
  ResponseCache({
    this.timeout = const Duration(minutes: 10),
    this.ignoreQueryAndFragment = false,
    this.maxEntries = 1024,
    this.maxEntryBytes = 1024 * 1024,
    this.cacheRequestsWithCookies = false,
  });

  /// Closes the cache, discarding all entries.
  Future close() async {
    _cache.clear();
  }

  /// Removes an entry from the response cache.
  void purge(String path) => _cache.remove(path);

  /// A middleware that handles requests with an `If-Modified-Since` header.
  ///
  /// If the cached response has not changed since that time, it answers
  /// `304 Not Modified` with no body, so the client reuses its copy.
  /// Returns `false` when it has answered.
  Future<bool> ifModifiedSince(RequestContext req, ResponseContext res) async {
    if (!_isCacheableRequest(req)) return true;

    var modifiedSince = req.headers?.ifModifiedSince;
    if (modifiedSince == null) return true;

    var reqPath = _getEffectivePath(req);
    if (!_matches(reqPath)) return true;

    // Compared in whole seconds, as sent in Last-Modified, so a client
    // sending back that exact value is recognized as up to date.
    var response = _lookup(reqPath, DateTime.now().toUtc());
    if (response == null || response.lastModified.isAfter(modifiedSince)) {
      return true;
    }

    _setCachedHeaders(response.lastModified, req, res);
    res.statusCode = 304;
    await res.close();
    return false;
  }

  /// [time] without its fractional second, as HTTP dates have.
  static DateTime _wholeSeconds(DateTime time) =>
      DateTime.fromMillisecondsSinceEpoch(
        time.millisecondsSinceEpoch ~/ 1000 * 1000,
        isUtc: true,
      );

  String _getEffectivePath(RequestContext req) {
    if (req.uri == null) {
      log.severe('Request URI is null');
      throw ArgumentError('Request URI is null');
    }
    return ignoreQueryAndFragment == true ? req.uri!.path : req.uri.toString();
  }

  bool _matches(String path) =>
      patterns.any((pattern) => pattern.allMatches(path).isNotEmpty);

  /// Only `GET` responses are stored (and served to `HEAD` too): a `HEAD`
  /// response has no body.
  bool _isStorableRequest(RequestContext req) =>
      req.method == 'GET' && _isCacheableRequest(req) && maxEntries > 0;

  /// Only `GET`/`HEAD` requests without credentials use the cache: a
  /// response to an authenticated request may be specific to that user.
  bool _isCacheableRequest(RequestContext req) =>
      (req.method == 'GET' || req.method == 'HEAD') &&
      (req.headers?['authorization'] ?? const []).isEmpty &&
      (cacheRequestsWithCookies ||
          (req.headers?['cookie'] ?? const []).isEmpty);

  /// Whether [res] may be stored and replayed to other clients.
  static bool _isCacheableResponse(ResponseContext res) {
    if (res.statusCode != 200) return false;
    if (res.cookies.isNotEmpty || res.headers.containsKey('set-cookie')) {
      return false;
    }
    var directives = (res.headers['cache-control'] ?? '')
        .toLowerCase()
        .split(',')
        .map((d) => d.trim().split('=').first);
    // `no-cache` asks to revalidate each time, which a stored copy is not.
    if (directives.contains('no-store') ||
        directives.contains('private') ||
        directives.contains('no-cache')) {
      return false;
    }
    // Encoded by the handler (e.g. a precompressed file): not for clients
    // that did not accept that encoding.
    if (res.headers.containsKey('content-encoding')) return false;
    // The cache keeps one response per path; one that varies by other
    // request headers (e.g. `Vary: Cookie` or `Accept-Language`) would be
    // served to every client. The encoding is applied when it is sent.
    return (res.headers['vary'] ?? '')
        .toLowerCase()
        .split(',')
        .map((v) => v.trim())
        .every((v) => v.isEmpty || v == 'accept-encoding');
  }

  /// Returns the fresh entry for [path], dropping it if it has expired.
  _CachedResponse? _lookup(String path, DateTime now) {
    var response = _cache.remove(path);
    if (response == null) return null;
    if (now.difference(response.timestamp) >= timeout) return null;
    // Re-inserting marks it most recently used.
    return _cache[path] = response;
  }

  void _store(String path, _CachedResponse response, DateTime now) {
    _cache.remove(path);
    if (maxEntries <= 0) return;

    if (_cache.length >= maxEntries) {
      _cache.removeWhere((_, r) => now.difference(r.timestamp) >= timeout);
    }
    while (_cache.length >= maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[path] = response;
  }

  Future<void> _send(
    _CachedResponse response,
    RequestContext req,
    ResponseContext res,
  ) async {
    _setCachedHeaders(response.lastModified, req, res);
    res
      ..statusCode = response.statusCode
      ..headers.addAll(response.headers)
      // Streamed, so the length is not set unless given here.
      ..contentLength = response.body.length
      ..add(response.body);
    await res.close();
  }

  /// Serves content from the cache, if applicable.
  ///
  /// Answers `304 Not Modified` when the client's copy is current (see
  /// [ifModifiedSince]), otherwise serves a fresh cached response. On a
  /// cache miss it buffers the response, so that [responseFinalizer] can
  /// store it without the handler calling `useBuffer()`.
  Future<bool> handleRequest(RequestContext req, ResponseContext res) async {
    if (!await ifModifiedSince(req, res)) return false;
    if (!_isCacheableRequest(req)) return true;
    if (!res.isOpen) return true;

    var reqPath = _getEffectivePath(req);
    if (!_matches(reqPath)) return true;

    var response = _lookup(reqPath, DateTime.now().toUtc());
    if (response != null) {
      await _send(response, req, res);
      return false;
    }

    if (_isStorableRequest(req) && !res.isBuffered) res.useBuffer();
    return true;
  }

  /// A response finalizer that saves responses to the cache.
  ///
  /// Only buffered responses can be stored; [handleRequest] buffers responses
  /// for matching paths. Cache headers are added only to responses that are
  /// safe to cache.
  Future<bool> responseFinalizer(
    RequestContext req,
    ResponseContext res,
  ) async {
    if (!_isStorableRequest(req) || !_isCacheableResponse(res)) return true;

    var reqPath = _getEffectivePath(req);
    if (!_matches(reqPath)) return true;

    var now = DateTime.now().toUtc();

    // Keep a fresh entry; replace an expired one.
    if (_lookup(reqPath, now) != null) return true;

    var buffer = res.buffer;
    if (buffer == null || buffer.length > maxEntryBytes) {
      // Not stored, so not marked as cacheable either.
      return true;
    }
    _store(
      reqPath,
      _CachedResponse(
        res.statusCode,
        Map.from(res.headers),
        buffer.toBytes(),
        now,
      ),
      now,
    );
    _setCachedHeaders(_wholeSeconds(now), req, res);
    return true;
  }

  /// Adds the headers of a cached response; a `Cache-Control` the handler
  /// set is kept, and sent with the stored copy too.
  void _setCachedHeaders(
    DateTime modified,
    RequestContext req,
    ResponseContext res,
  ) {
    var privacy = 'public';

    res.headers
      ..putIfAbsent(
        'cache-control',
        () => '$privacy, max-age=${timeout.inSeconds}',
      )
      ..['last-modified'] = HttpDate.format(modified);

    var expiry = DateTime.now().add(timeout);
    res.headers['expires'] = HttpDate.format(expiry);
  }
}

class _CachedResponse {
  final int statusCode;
  final Map<String, String> headers;
  final List<int> body;

  /// When the response was stored; used for expiry.
  final DateTime timestamp;

  /// [timestamp] in whole seconds, as sent in `Last-Modified`.
  final DateTime lastModified;

  _CachedResponse(this.statusCode, this.headers, this.body, this.timestamp)
    : lastModified = ResponseCache._wholeSeconds(timestamp);
}
