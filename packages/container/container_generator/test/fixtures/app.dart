/// Framework features that read annotations through the reflector, with
/// generated reflection data instead of `dart:mirrors`.
library;

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_framework/angel3_framework.dart';

import 'guards.dart' as guards;

part 'app.g.dart';

@injectable
@Expose('/items')
class ItemController extends Controller {
  String getItem(int id) => 'get $id';
  String putItem(int id) => 'put $id';
  String deleteItem(int id) => 'delete $id';
  // Verb-like prefixes that are not whole words: plain GET routes.
  String posts() => 'posts';
  String headers() => 'headers';
  String getter() => 'getter';

  @Expose('/search')
  String search(@Query('q') String q) => 'search $q';

  @noExpose
  String hidden() => 'hidden';
}

/// An annotation that names a static member of its class.
@injectable
@Expose('/limits')
class LimitsController extends Controller {
  static const maxPath = '/max';

  @Expose(maxPath)
  String max() => 'max';
}

void interceptor(RequestContext req, ResponseContext res) {
  res
    ..write('Middleware')
    ..close();
}

bool interceptService(RequestContext req, ResponseContext res) {
  res.write('Service with ');
  return true;
}

@injectable
@Middleware([interceptService])
class QueryService extends Service {
  @override
  @Middleware([interceptor])
  Future<Map?> read(id, [Map? params]) async => params;
}

int hookCalls = 0;

void countHook(dynamic e) => hookCalls++;

@injectable
@Hooks(before: [countHook])
class CountedService extends Service {
  @override
  @Hooks(after: [countHook])
  Future<List> index([params]) async => [];
}

@injectable
@Middleware([interceptor])
String annotatedHandler(RequestContext req, ResponseContext res) =>
    'This should not be shown.';

@injectable
String hello(String name) => 'Hello, $name!';

/// A private base controller, in this library.
@guards.Refuse('private base')
abstract class _PrivateBase extends Controller {}

@injectable
@Expose('/private')
class PrivateController extends _PrivateBase {
  String index() => 'served';
}

/// A generic base controller, of another library.
@injectable
@Expose('/generic')
class GenericController extends guards.GuardedController<int> {
  String index() => 'served';
}

/// Bases of another library, generic and not, each with an annotation.
@injectable
@Expose('/tagged')
@guards.Tag('own')
class TaggedController extends guards.InnerBase<int> {
  String index() => 'served';
}

/// A private base controller whose method requires what an annotation
/// checks.
abstract class _PrivateMethods extends Controller {
  @guards.Refuse('private method')
  String remove() => 'removed';
}

@injectable
@Expose('/private-methods')
class PrivateMethodsController extends _PrivateMethods {
  @override
  String remove() => 'removed anyway';
}

/// Overrides of the methods of a generic base controller of another library.
@injectable
@Expose('/generic-methods')
class GenericMethodsController extends guards.GuardedMethods<int> {
  @override
  String remove() => 'removed anyway';

  @override
  @guards.Tag('own')
  String tagged() => 'own';
}

/// A base that is not described, with methods that are no routes.
abstract class UndescribedHelpers extends Controller {
  @noExpose
  String helper() => 'base';

  @noExpose
  String published() => 'base';
}

@injectable
@Expose('/helpers')
class HelpersController extends UndescribedHelpers {
  @override
  String helper() => 'secret';

  @override
  @Expose('/published')
  String published() => 'published';
}

/// Controllers with mixins of another library.
@injectable
@Expose('/mixin')
class MixinController extends Controller with guards.Refusing {
  String index() => 'served';
}

abstract class _MixinBase extends Controller with guards.Refusing {}

@injectable
@Expose('/mixin-child')
class MixinChildController extends _MixinBase {
  String index() => 'served';
}

@injectable
@Expose('/mixins')
@guards.Tag('own')
class MixinsController extends guards.OuterBase
    with guards.Tagging, guards.GenericTagging<int> {
  String index() => 'served';
}

@injectable
@Expose('/mixin-methods')
class MixinMethodsController extends Controller
    with guards.GuardedMixinMethods {
  @override
  String remove() => 'removed anyway';

  @override
  String helper() => 'secret';
}

@injectable
@Expose('/middleware')
@Middleware([guards.refuse])
class MiddlewareController extends Controller {
  String index() => 'served';
}

@injectable
@Expose('/middleware-base')
class MiddlewareBaseController extends guards.MiddlewareBase<int> {
  String index() => 'served';
}

@injectable
@Expose('/middleware-mixin')
class MiddlewareMixinController extends Controller with guards.MiddlewareMixin {
  String index() => 'served';
}

@injectable
@Expose('/middleware-methods')
class MiddlewareMethodsController extends guards.MiddlewareMethods<int> {
  @override
  String remove() => 'removed anyway';

  @Middleware([guards.refuse])
  String own() => 'own';

  String open() => 'open';
}

@injectable
@Middleware([guards.refuse])
String guardedHello(String name) => 'Hello, $name!';

@injectable
@guards.Refuse('function')
String refusedHandler(RequestContext req, ResponseContext res) => 'served';

@injectable
@guards.Refuse('function')
String refusedHello(String name) => 'Hello, $name!';

@injectable
class GuardedService extends guards.GuardedServiceBase<int> {
  @override
  Future<List> index([params]) async => [];
}

@injectable
class GuardedMethodService extends Service {
  @override
  @guards.Refuse('service method')
  Future<List> index([params]) async => [];

  @override
  Future<Map> read(id, [params]) async => {'id': id};
}

/// Services that inherit guarded methods without overriding them, of bases
/// that the reflector does not describe.
@injectable
class GenericIndexService extends guards.GuardedIndexBase<int> {}

@injectable
class MixinIndexService extends Service with guards.GuardedIndexMixin {}

@injectable
class OverridingIndexService extends guards.OverridingIndexBase<int> {}

abstract class _PrivateIndexBase extends Service {
  @override
  @guards.Refuse('inherited from a private base')
  Future<List> index([params]) async => [];
}

@injectable
class PrivateIndexService extends _PrivateIndexBase {}

abstract class UndescribedIndexBase extends Service {
  @override
  @guards.Refuse('inherited from a base that is not injectable')
  Future<List> index([params]) async => [];
}

@injectable
class UndescribedIndexService extends UndescribedIndexBase {}

/// Inherits from [MixinIndexService], which the reflector describes.
@injectable
class DescribedIndexService extends MixinIndexService {}

/// Services with `@Hooks` that check access: on the class, on a method, and
/// on one inherited, also through a class that the reflector describes.
@injectable
@Hooks(before: [guards.refuseCall])
class HookedClassService extends Service {
  @override
  Future<List> index([params]) async => [];
}

@injectable
class HookedMethodService extends Service {
  @override
  @Hooks(before: [guards.refuseCall])
  Future<List> index([params]) async => [];

  @override
  Future read(id, [params]) async => {'id': id};
}

@injectable
class HookedMixinService extends Service with guards.HookedIndexMixin {}

@injectable
class HookedChildService extends HookedMethodService {}
