import 'package:angel3_framework/angel3_framework.dart';

import 'middleware/require_authority.dart';

/// Requires the user to have [role], as [requireRole] does, for the routes
/// of the [Controller], or the controller method, it is on. A method's
/// annotations add to its class's.
class RequireRole extends HandlerAnnotation {
  final String role;

  const RequireRole(this.role);

  @override
  RequestHandler get handler => requireRole(role);
}

/// Requires the user to have one of [roles], as [requireAnyRole] does, for
/// the routes of the [Controller], or the controller method, it is on.
class RequireAnyRole extends HandlerAnnotation {
  final List<String> roles;

  const RequireAnyRole(this.roles);

  @override
  RequestHandler get handler => requireAnyRole(roles);
}

/// Requires the user to have every one of [roles], as [requireAllRoles]
/// does, for the routes of the [Controller], or the controller method, it is
/// on.
class RequireAllRoles extends HandlerAnnotation {
  final List<String> roles;

  const RequireAllRoles(this.roles);

  @override
  RequestHandler get handler => requireAllRoles(roles);
}

/// Requires the user to have [permission], as [requirePermission] does,
/// for the routes of the [Controller], or the controller method, it is on.
class RequirePermission extends HandlerAnnotation {
  final String permission;

  const RequirePermission(this.permission);

  @override
  RequestHandler get handler => requirePermission(permission);
}

/// Requires the user to have one of [permissions], as
/// [requireAnyPermission] does, for the routes of the [Controller], or the
/// controller method, it is on.
class RequireAnyPermission extends HandlerAnnotation {
  final List<String> permissions;

  const RequireAnyPermission(this.permissions);

  @override
  RequestHandler get handler => requireAnyPermission(permissions);
}
