import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

/// A response of a [ForwardingClient], which has what the ones of
/// `package:http` lose.
class ForwardedResponse extends http.StreamedResponse {
  /// The value of each `Set-Cookie` header.
  final List<String> setCookies;

  /// Whether the body was compressed, and no longer is.
  final bool isDecoded;

  /// Creates a response with the body [stream].
  ForwardedResponse(
    super.stream,
    super.statusCode, {
    required this.setCookies,
    required this.isDecoded,
    super.contentLength,
    super.request,
    super.headers,
    super.reasonPhrase,
  });
}

/// The HTTP client of a proxy.
///
/// Unlike that of `package:http`, it tells `Set-Cookie` headers apart, and
/// does not decode part of a gzip body, a `206`, which cannot be done.
class ForwardingClient extends http.BaseClient {
  final HttpClient _inner = HttpClient()..autoUncompress = false;

  @override
  Future<ForwardedResponse> send(http.BaseRequest request) async {
    var body = request.finalize();
    var isAborted = false;
    HttpClientRequest? sending;
    if (request case http.Abortable(:var abortTrigger?)) {
      unawaited(
        abortTrigger.whenComplete(() {
          isAborted = true;
          sending?.abort();
        }),
      );
    }

    var rq = sending = await _inner.openUrl(request.method, request.url);
    // Its errors are those of the calls below.
    rq.done.ignore();
    HttpClientResponse rs;
    try {
      if (isAborted) throw http.RequestAbortedException(request.url);
      rq
        ..followRedirects = request.followRedirects
        ..maxRedirects = request.maxRedirects
        ..persistentConnection = request.persistentConnection
        ..contentLength = request.contentLength ?? -1;
      request.headers.forEach(rq.headers.set);
      await rq.addStream(body);
      rs = await rq.close();
    } catch (_) {
      rq.abort();
      rethrow;
    } finally {
      // The response is no longer this client's to abort.
      sending = null;
    }

    var headers = <String, String>{};
    rs.headers.forEach((name, values) => headers[name] = values.join(','));
    var isDecoded =
        headers[HttpHeaders.contentEncodingHeader] == 'gzip' &&
        rs.statusCode != HttpStatus.partialContent;

    return ForwardedResponse(
      isDecoded ? rs.cast<List<int>>().transform(gzip.decoder) : rs,
      rs.statusCode,
      setCookies: rs.headers[HttpHeaders.setCookieHeader] ?? const [],
      isDecoded: isDecoded,
      contentLength: isDecoded || rs.contentLength < 0
          ? null
          : rs.contentLength,
      request: request,
      headers: headers,
      reasonPhrase: rs.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close(force: true);
}
