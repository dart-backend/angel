import 'package:angel3_framework/angel3_framework.dart';

/// Asks the client of [res] for a `Bearer` JWT, as a `401` does.
void challenge(ResponseContext res) {
  if (res.isOpen) res.headers['www-authenticate'] = 'Bearer';
}
