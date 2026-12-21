import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_websocket/server.dart';
import 'package:quiver/core.dart';

part 'common.g.dart';

class Game {
  final String? playerOne, playerTwo;

  const Game({this.playerOne, this.playerTwo});

  factory Game.fromJson(Map data) => Game(
    playerOne: data['playerOne'].toString(),
    playerTwo: data['playerTwo'].toString(),
  );

  Map<String, dynamic> toJson() {
    return {'playerOne': playerOne, 'playerTwo': playerTwo};
  }

  @override
  bool operator ==(other) =>
      other is Game &&
      other.playerOne == playerOne &&
      other.playerTwo == playerTwo;

  @override
  int get hashCode => hash2(playerOne, playerTwo);
}

const Game johnVsBob = Game(playerOne: 'John', playerTwo: 'Bob');

/// Of `@ExposeWs`, found through the reflection data generated for it
/// (regenerate it with `dart run build_runner build`).
@injectable
@Expose('/game')
class GameController extends WebSocketController {
  GameController(super.ws);

  @ExposeWs('search')
  dynamic search(WebSocketContext socket) async {
    print('User is searching for a game...');
    socket.send('searched', johnVsBob);
  }
}

/// The [GameController] of [WebSocketController.exposeWs], which needs no
/// reflection.
@Expose('/game')
class RegisteredGameController extends WebSocketController {
  RegisteredGameController(super.ws);

  @override
  void configureWs() {
    exposeWs('search', (action, socket) => socket.send('searched', johnVsBob));
  }
}

/// Of the `@ExposeWs` methods of [GameController], which it inherits.
@injectable
@Expose('/sub')
class SubGameController extends GameController {
  SubGameController(super.ws);
}

/// Another controller of the same sockets as [GameController].
@Expose('/ping')
class PingController extends WebSocketController {
  PingController(super.ws);

  @override
  void configureWs() {
    exposeWs('ping', (action, socket) => socket.send('pong', {'ok': true}));
  }
}

/// Adds [name] to [ran], and refuses a socket whose request has it in its
/// `refuse` query, by throwing, or by returning `false` if [quietly].
class Guard extends HandlerAnnotation {
  static final ran = <String>[];

  final String name;
  final bool quietly;

  const Guard(this.name, {this.quietly = false});

  @override
  RequestHandler get handler => (req, res) {
    ran.add(name);
    if (req.uri?.queryParameters['refuse'] != name) return true;
    if (quietly) return false;
    throw AngelHttpException.notAuthenticated(message: 'Refused by $name');
  };
}

/// Of actions that [Guard]s of the class and of the methods guard.
@injectable
@Expose('/guarded')
@Guard('class')
class GuardedController extends WebSocketController {
  GuardedController(super.ws);

  @override
  void configureWs() {
    exposeWs('registered', (action, socket) => _run('registered', socket));
  }

  @ExposeWs('method')
  @Guard('method')
  @Guard('quiet', quietly: true)
  void method(WebSocketContext socket) => _run('method', socket);

  @ExposeWs('plain')
  void plain(WebSocketContext socket) => _run('plain', socket);

  void _run(String name, WebSocketContext socket) {
    Guard.ran.add('ran $name');
    socket.send('ran', {'name': name});
  }
}

/// Of the guarded actions of [GuardedController], one of them overridden.
@injectable
@Expose('/sub-guarded')
class SubGuardedController extends GuardedController {
  SubGuardedController(super.ws);

  @override
  @ExposeWs('method')
  void method(WebSocketContext socket) => _run('method', socket);
}

/// Of an action that only an admin may run.
@injectable
@Expose('/admin')
class AdminController extends WebSocketController {
  AdminController(super.ws);

  @ExposeWs('delete_all')
  @RequireRole('admin')
  void deleteAll(WebSocketContext socket) => socket.send('deleted', {});

  @ExposeWs('closed')
  @Middleware([refuse])
  void closed(WebSocketContext socket) => socket.send('ran', {});
}

/// The [Guard]s `first` and `second`, in a `chain`, or in an `ioc`.
class Composed extends HandlerAnnotation {
  final bool contained;

  const Composed({this.contained = false});

  @override
  RequestHandler get handler => contained
      ? ioc(
          (RequestContext req, ResponseContext res) async =>
              await const Guard('first').handler(req, res) == true &&
              await const Guard('second', quietly: true).handler(req, res) ==
                  true,
          injection: const InjectionRequest.constant(
            required: [RequestContext, ResponseContext],
          ),
        )
      : chain([
          const Guard('first').handler,
          const Guard('second', quietly: true).handler,
        ]);
}

/// Of actions, guarded by handlers made by `chain` and `ioc`.
@injectable
@Expose('/composed')
class ComposedController extends WebSocketController {
  ComposedController(super.ws);

  @ExposeWs('chained')
  @Composed()
  void chained(WebSocketContext socket) => socket.send('ran', {});

  @ExposeWs('contained')
  @Composed(contained: true)
  void contained(WebSocketContext socket) => socket.send('ran', {});
}

/// As [ComposedController], of a service.
@injectable
class ComposedService extends Service {
  @override
  @Composed()
  Future<List> index([params]) async => ['ran'];

  @override
  @Composed(contained: true)
  Future<Map> create(data, [params]) async => {'ran': true};
}

/// What [Registers] registers in the container of each action that it
/// guards, as a guard of a request does.
class Tenant {
  final String name;

  const Tenant(this.name);
}

/// Registers a [Tenant] of the `tenant` query of the socket, which throws if
/// one is registered already.
class Registers extends HandlerAnnotation {
  const Registers();

  @override
  RequestHandler get handler => (req, res) {
    req.container!.registerSingleton(
      Tenant('${req.uri?.queryParameters['tenant']}'),
    );
    return true;
  };
}

/// Of an action that a [Registers] guards, whose handler is given the
/// [Tenant].
@injectable
@Expose('/tenant')
class TenantController extends WebSocketController {
  TenantController(super.ws);

  @ExposeWs('tenant')
  @Registers()
  void tenant(WebSocketContext socket, Tenant tenant) =>
      socket.send('tenant', {'name': tenant.name});
}

/// As [TenantController], of a service, whose hooks read the [Tenant].
@injectable
@Registers()
class TenantService extends Service {
  @override
  Future<List> index([params]) async => [];
}

bool refuse(RequestContext req, ResponseContext res) =>
    throw AngelHttpException.forbidden();

/// A service whose methods, or one of them, an annotation guards.
@injectable
@Guard('service')
class GuardedService extends Service {
  @override
  Future<List> index([params]) async => ['ran'];

  @override
  @Guard('create')
  Future<Map> create(data, [params]) async => {'ran': true};
}

@injectable
@Middleware([refuse])
class RefusedService extends Service {
  @override
  Future<List> index([params]) async => ['ran'];
}

/// A service that inherits a guarded method, of a mixin that the reflector
/// does not describe.
mixin GuardedIndex on Service {
  @override
  @Guard('inherited')
  Future<List> index([params]) async => ['ran'];
}

@injectable
class InheritingService extends Service with GuardedIndex {}
