import 'package:angel3_http_exception/angel3_http_exception.dart';

/// A [FormatException] of what a client sent, as a body that does not parse,
/// a query of a bad percent-encoding or an id that is not one: a 400
/// [AngelHttpException] too, that a driver answers with its message.
///
/// A driver answers any other [FormatException] that a request fails with
/// as a server error, a 500, as it may tell of the server's own data.
class BadRequestFormatException extends AngelHttpException
    implements FormatException {
  /// A `400` that is answered with [message]. The `error` and `stackTrace` are
  /// those of the original failure.
  BadRequestFormatException(String message, {super.error, super.stackTrace})
    : super(message: message, statusCode: 400);

  @override
  Object? get source => null;

  @override
  int? get offset => null;
}

/// The [BadRequestFormatException] of [error], of what a client sent,
/// [what].
BadRequestFormatException badRequestOf(
  String what,
  FormatException error,
  StackTrace stackTrace,
) => BadRequestFormatException(
  'Invalid $what: ${error.message}',
  error: error,
  stackTrace: stackTrace,
);

/// Runs [read], of what a client sent, [what], and fails with the
/// [badRequestOf] a [FormatException] it fails with.
T readClientInput<T>(String what, T Function() read) {
  try {
    return read();
  } on AngelHttpException {
    rethrow;
  } on FormatException catch (e, st) {
    Error.throwWithStackTrace(badRequestOf(what, e, st), st);
  }
}
