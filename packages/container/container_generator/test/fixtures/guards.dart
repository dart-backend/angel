/// Base controllers in another library than their subclasses, which require
/// what an annotation checks: under a `StaticReflector`, their annotations
/// apply through the subclasses' generated data.
library;

import 'package:angel3_framework/angel3_framework.dart';

/// Refuses the request, with [reason], as a role check would.
class Refuse extends HandlerAnnotation {
  final String reason;

  const Refuse(this.reason);

  @override
  RequestHandler get handler =>
      (req, res) => throw AngelHttpException.forbidden(message: reason);
}

/// Writes [label] before the response, to show in which order the
/// annotations of a controller and its superclasses run.
class Tag extends HandlerAnnotation {
  final String label;

  const Tag(this.label);

  @override
  RequestHandler get handler => (req, res) {
    res.write('$label ');
    return true;
  };
}

const genericReason = 'generic base';

/// A generic base controller, which the generator cannot list as a
/// supertype of its subclasses.
@Refuse(genericReason)
abstract class GuardedController<T> extends Controller {}

/// A chain of bases: a generic one, on a plain one that is not `@injectable`.
@Tag('outer')
abstract class OuterBase extends Controller {}

@Tag('inner')
abstract class InnerBase<T> extends OuterBase {}

/// A generic base controller whose methods require what an annotation
/// checks, which their overrides keep.
abstract class GuardedMethods<T> extends Controller {
  @Refuse(genericReason)
  String remove() => 'removed';

  @Tag('base')
  String tagged() => 'base';
}

/// Mixins of controllers, which the reflector does not describe.
@Refuse('mixin')
mixin Refusing on Controller {}

@Tag('mixin')
mixin Tagging on Controller {}

@Tag('generic mixin')
mixin GenericTagging<T> on Controller {}

/// A mixin whose methods require what an annotation checks, or are no
/// routes, which their overrides keep.
mixin GuardedMixinMethods on Controller {
  @Refuse('mixin method')
  String remove() => 'removed';

  @noExpose
  String helper() => 'helper';
}

/// Middleware of functions, as of `@Middleware`.
bool refuse(RequestContext req, ResponseContext res) =>
    throw AngelHttpException.forbidden(message: 'middleware');

@Middleware([refuse])
abstract class MiddlewareBase<T> extends Controller {}

@Middleware([refuse])
mixin MiddlewareMixin on Controller {}

abstract class MiddlewareMethods<T> extends Controller {
  @Middleware([refuse])
  String remove() => 'removed';
}

@Refuse('service base')
abstract class GuardedServiceBase<T> extends Service {}

/// Bases and mixins of services whose methods require what an annotation
/// checks, which the services inherit without overriding them.
abstract class GuardedIndexBase<T> extends Service {
  @override
  @Refuse('inherited from a generic base')
  Future<List> index([params]) async => [];

  @override
  Future read(id, [params]) async => {'id': id};
}

mixin GuardedIndexMixin on Service {
  @override
  @Refuse('inherited from a mixin')
  Future<List> index([params]) async => [];

  @override
  @Middleware([refuse])
  Future remove(id, [params]) async => {'id': id};

  @override
  Future read(id, [params]) async => {'id': id};
}

/// A hook that refuses the call.
void refuseCall(HookedServiceEvent e) =>
    throw AngelHttpException.forbidden(message: 'hook');

mixin HookedIndexMixin on Service {
  @override
  @Hooks(before: [refuseCall])
  Future<List> index([params]) async => [];

  @override
  Future read(id, [params]) async => {'id': id};
}

/// An unguarded override of a guarded method, inherited in its turn.
abstract class OverridingIndexBase<T> extends GuardedIndexBase<T> {
  @override
  @Tag('override')
  Future<List> index([params]) async => [];
}
