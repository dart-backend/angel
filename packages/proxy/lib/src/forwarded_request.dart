import 'package:http/http.dart' as http;

import 'request_body.dart';

/// A request whose [body] is only read once it is sent. An HTTP client that
/// cannot connect has then not read it, so that other handlers still can.
class ForwardedRequest extends http.BaseRequest with http.Abortable {
  /// The body to send.
  final RequestBody body;

  @override
  final Future<void>? abortTrigger;

  /// Creates a request of [method] to [url] with a [body], whose redirects are
  /// not followed.
  ForwardedRequest(
    super.method,
    super.url, {
    required this.body,
    this.abortTrigger,
  }) {
    followRedirects = false;
    contentLength = body.length;
  }

  @override
  http.ByteStream finalize() {
    super.finalize();
    return http.ByteStream(body.open());
  }
}
