import 'package:angel3_mock_request/angel3_mock_request.dart';

/// A session of an HTTP/2 client, kept in memory, which behaves as one of
/// `dart:io` does.
class Http2Session extends MockHttpSession {
  final void Function(Http2Session session)? _onDestroy;
  void Function()? _onTimeout;
  bool _isNew = true, _isDestroyed = false;

  /// Creates an empty session of [id], which calls [onDestroy] once it is
  /// destroyed, to be removed from where it is kept.
  Http2Session({required super.id, this._onDestroy});

  /// Whether [destroy] was called, or the session timed out.
  bool get isDestroyed => _isDestroyed;

  /// Whether the client has not been sent the session's id yet.
  @override
  bool get isNew => _isNew;

  /// Notes that the client is sent the session's id, or has it.
  void markKnown() => _isNew = false;

  @override
  void destroy() {
    if (_isDestroyed) return;
    _isDestroyed = true;
    _onDestroy?.call(this);
  }

  @override
  set onTimeout(void Function() callback) => _onTimeout = callback;

  /// Destroys the session, as it was not used for too long, then calls the
  /// callback of [onTimeout].
  void timeOut() {
    if (_isDestroyed) return;
    destroy();
    _onTimeout?.call();
  }
}
