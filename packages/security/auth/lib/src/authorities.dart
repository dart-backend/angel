import 'dart:async';

import 'package:angel3_framework/angel3_framework.dart';

/// The roles and permissions of the user of a request, with the
/// [RoleHierarchy] of its `AngelAuth` already applied.
///
/// `AngelAuth` gives one of each request, which the checks of this package,
/// such as `requireRole`, read: `await req.authorities` in a handler.
/// Roles and permissions are plain strings, compared as they are.
final class Authorities {
  /// The user's roles, with those the [RoleHierarchy] adds.
  final Set<String> roles;

  /// The user's permissions.
  final Set<String> permissions;

  /// Creates the authorities of a user. The default is none.
  const Authorities({this.roles = const {}, this.permissions = const {}});

  /// The authorities of the claims of a JWT's payload, as
  /// `AuthToken.payload`: lists of strings, of [rolesClaim] and
  /// [permissionsClaim]. A claim that is missing, or not a list, gives none.
  factory Authorities.fromClaims(
    Map<String, dynamic> payload, {
    String rolesClaim = 'roles',
    String permissionsClaim = 'permissions',
  }) {
    Set<String> strings(Object? claim) =>
        claim is Iterable ? {for (var s in claim) '$s'} : const {};
    return Authorities(
      roles: strings(payload[rolesClaim]),
      permissions: strings(payload[permissionsClaim]),
    );
  }

  /// Whether the user has [role].
  bool hasRole(String role) => roles.contains(role);

  /// Whether the user has one of the roles [any].
  bool hasAnyRole(Iterable<String> any) => any.any(roles.contains);

  /// Whether the user has every one of the roles [all].
  bool hasAllRoles(Iterable<String> all) => all.every(roles.contains);

  /// Whether the user has [permission].
  bool hasPermission(String permission) => permissions.contains(permission);

  /// Whether the user has one of the permissions [any].
  bool hasAnyPermission(Iterable<String> any) => any.any(permissions.contains);

  @override
  String toString() =>
      'Authorities(roles: ${roles.toList()}, '
      'permissions: ${permissions.toList()})';
}

/// A user type that knows its own roles and permissions: `AngelAuth` reads
/// them unless it has an `authoritiesOf`.
abstract interface class HasAuthorities {
  /// The roles of the user.
  Iterable<String> get roles;

  /// The permissions of the user.
  Iterable<String> get permissions;
}

/// Roles that include others: `RoleHierarchy({'admin': {'editor'},
/// 'editor': {'viewer'}})` gives an `admin` the roles `editor` and `viewer`
/// too.
final class RoleHierarchy {
  final Map<String, Set<String>> _included;

  /// Throws an [ArgumentError] if a role includes itself, through others or
  /// not.
  factory RoleHierarchy(Map<String, Iterable<String>> includes) {
    var direct = {
      for (var MapEntry(:key, :value) in includes.entries) key: value.toSet(),
    };
    var included = <String, Set<String>>{};
    Set<String> expand(String role, List<String> path) {
      if (included[role] case var done?) return done;
      var all = <String>{};
      for (var child in direct[role] ?? const <String>{}) {
        if (child == role || path.contains(child)) {
          throw ArgumentError.value(
            includes,
            'includes',
            'The role "$child" includes itself: '
                '${[...path, role, child].join(' > ')}.',
          );
        }
        all
          ..add(child)
          ..addAll(expand(child, [...path, role]));
      }
      return included[role] = all;
    }

    for (var role in direct.keys) {
      expand(role, const []);
    }
    return RoleHierarchy._(included);
  }

  RoleHierarchy._(this._included);

  /// [roles], with every role they include.
  Set<String> expand(Iterable<String> roles) => {
    for (var role in roles) ...[role, ...?_included[role]],
  };
}

/// Maps the groups of an identity provider, as SAML's `groups` attribute or
/// an OIDC claim, to roles of the app: a group that it does not name gives
/// none, so that a group made at the IdP cannot grant a role by its name.
final class RoleMapping {
  final Map<String, Iterable<String>> _roles;

  /// Creates a mapping from the name of each group to its roles.
  const RoleMapping(Map<String, Iterable<String>> roles) : _roles = roles;

  /// The roles of [groups].
  Set<String> rolesOf(Iterable<String> groups) => {
    for (var group in groups) ...?_roles[group],
  };
}

/// The [Authorities] of a request.
extension RequestAuthorities on RequestContext {
  /// The [Authorities] of the request's user, as `AngelAuth` resolves them.
  /// Throws a 401 if the request has no user, as with no JWT, and a
  /// [StateError] if the app has no `AngelAuth`.
  ///
  /// They are always of `AngelAuth`, of the request's user: an [Authorities]
  /// registered in a container is not read, as one of the app's container
  /// would be of every request, even one without a user.
  Future<Authorities> get authorities async {
    var container = this.container;
    if (container == null) {
      throw StateError('The request has no container, of its Authorities.');
    }
    if (!container.has<Future<Authorities>>()) {
      throw StateError(
        'The request has no Authorities: configure the app with '
        'AngelAuth.configureServer before checking roles.',
      );
    }
    // Not makeAsync, which would take an Authorities registered first.
    return container.make<Future<Authorities>>();
  }
}
