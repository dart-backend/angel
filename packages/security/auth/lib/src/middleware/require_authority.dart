import 'dart:async';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:logging/logging.dart';

import '../auth_token.dart';
import '../authorities.dart';
import 'challenge.dart';

final _log = Logger('angel3_auth');

/// Requires the request's user to have [role]: of the [Authorities] that
/// `AngelAuth` gives, with its role hierarchy.
///
/// Like the other checks of this file: `OPTIONS` passes, for CORS; a request
/// without a user, as with no JWT, or an invalid or expired one, is a `401`,
/// with `WWW-Authenticate: Bearer`; a user without the authority is a `403`,
/// whose body does not name it. It is tagged with a [SecurityRequirement]
/// of a `Bearer` JWT and the roles, which documents of the API list.
RequestHandler requireRole(String role) => _authorize(
  [
    [role],
  ],
  'the role "$role"',
  (req, authorities) => authorities.hasRole(role),
);

/// Requires the request's user to have one of [roles], as [requireRole]
/// does.
RequestHandler requireAnyRole(Iterable<String> roles) {
  var any = roles.toList();
  return _authorize(
    [
      for (var role in any) [role],
    ],
    'one of the roles ${any.join(', ')}',
    (req, authorities) => authorities.hasAnyRole(any),
  );
}

/// Requires the request's user to have every one of [roles], as
/// [requireRole] does.
RequestHandler requireAllRoles(Iterable<String> roles) {
  var all = roles.toList();
  return _authorize(
    [all],
    'the roles ${all.join(', ')}',
    (req, authorities) => authorities.hasAllRoles(all),
  );
}

/// Requires the request's user to have [permission], as [requireRole]
/// does. Documents list permissions as roles, as OpenAPI has no place of
/// their own for them.
RequestHandler requirePermission(String permission) => _authorize(
  [
    [permission],
  ],
  'the permission "$permission"',
  (req, authorities) => authorities.hasPermission(permission),
);

/// Requires the request's user to have one of [permissions], as
/// [requirePermission] does.
RequestHandler requireAnyPermission(Iterable<String> permissions) {
  var any = permissions.toList();
  return _authorize(
    [
      for (var permission in any) [permission],
    ],
    'one of the permissions ${any.join(', ')}',
    (req, authorities) => authorities.hasAnyPermission(any),
  );
}

/// Requires [test] of the request and its user's [Authorities] to pass, as
/// [requireRole] does, for a check that roles cannot express, such as a role
/// during office hours. [description] says what it requires, in the log and
/// in documents of the API.
RequestHandler requireThat(
  String description,
  FutureOr<bool> Function(RequestContext req, Authorities authorities) test,
) => _authorize(const [[]], description, test, description: description);

RequestHandler _authorize(
  List<List<String>> roles,
  String required,
  FutureOr<bool> Function(RequestContext req, Authorities authorities) test, {
  String? description,
}) {
  var requirement = SecurityRequirement(
    const [SecurityScheme.bearer],
    roles: roles,
    forbiddenStatus: 403,
    description: description,
  );
  return requirement.tag((RequestContext req, ResponseContext res) async {
    if (req.method == 'OPTIONS') return true;
    var authorities = await _authoritiesOf(req, res);
    if (await test(req, authorities)) return true;

    var container = req.container;
    var userId = container != null && container.has<AuthToken>()
        ? container.make<AuthToken>().userId
        : null;
    _log.fine(
      'Forbidden: the user $userId lacks $required for '
      '${req.method} ${req.uri?.path}',
    );
    throw AngelHttpException.forbidden();
  });
}

/// The [Authorities] of [req], or a `401` that asks for a JWT.
Future<Authorities> _authoritiesOf(
  RequestContext req,
  ResponseContext res,
) async {
  var container = req.container;
  if (container == null || !container.has<Future<Authorities>>()) {
    throw StateError(
      'The request has no Authorities: configure the app with '
      'AngelAuth.configureServer before checking roles.',
    );
  }
  try {
    return await container.makeAsync<Authorities>();
  } on AngelHttpException catch (e) {
    if (e.statusCode == 401) challenge(res);
    rethrow;
  }
}
