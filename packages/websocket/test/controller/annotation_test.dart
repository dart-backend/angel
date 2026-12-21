import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:angel3_auth/angel3_auth.dart';
import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_websocket/constants.dart';
import 'package:angel3_websocket/server.dart';
import 'package:test/test.dart';

import 'common.dart';

class _User implements HasAuthorities {
  @override
  final Set<String> roles;

  _User(this.roles);

  @override
  Set<String> get permissions => const {};

  Map<String, Object?> toJson() => {'roles': roles.toList()};
}

void main() {
  for (var (type, controller)
      in <(String, WebSocketController Function(AngelWebSocket))>[
        ('GuardedController', GuardedController.new),
        ('SubGuardedController', SubGuardedController.new),
      ]) {
    group('the annotations of $type', () {
      late AngelHttp http;

      setUp(() async {
        Guard.ran.clear();
        var app = Angel(reflector: StaticReflector.combine([commonReflection]));
        http = AngelHttp(app);
        var ws = AngelWebSocket(app);
        await app.configure(ws.configureServer);
        app.get('/ws', ws.handleRequest);
        await app.configure(controller(ws).configureServer);
        await http.startServer('127.0.0.1', 0);
      });

      tearDown(() => http.close());

      /// The event that answers the action [name], of a socket that the guard
      /// [refuse] refuses.
      Future<Map<String, dynamic>> send(String name, {String? refuse}) async {
        var socket = await WebSocket.connect(
          'ws://127.0.0.1:${http.uri.port}/ws?refuse=$refuse',
        );
        addTearDown(socket.close);
        socket.add(json.encode({'eventName': name}));
        return json.decode(
          await socket.first.timeout(const Duration(seconds: 5)) as String,
        ) as Map<String, dynamic>;
      }

      test('run before an action, of the class first', () async {
        expect((await send('method'))['data'], {'name': 'method'});
        expect(Guard.ran, ['class', 'method', 'quiet', 'ran method']);
      });

      test('on a method do not guard another', () async {
        var answer = await send('plain', refuse: 'method');
        expect(answer['data'], {'name': 'plain'});
        expect(Guard.ran, ['class', 'ran plain']);
      });

      for (var name in ['method', 'plain', 'registered']) {
        test('on the class refuse the action "$name"', () async {
          var answer = await send(name, refuse: 'class');
          expect(answer['eventName'], errorEvent);
          expect(answer['data'], containsPair('status_code', 401));
          expect(Guard.ran, ['class']);
        });
      }

      for (var (refuse, status) in [('method', 401), ('quiet', 403)]) {
        test('on a method refuse its action with a $status', () async {
          var answer = await send('method', refuse: refuse);
          expect(answer['eventName'], errorEvent);
          expect(answer['data'], containsPair('status_code', status));
          expect(Guard.ran, isNot(contains('ran method')));
        });
      }
    });
  }

  test('RequireRole on an action follows the user that the socket signs in '
      'as', () async {
    var app = Angel(reflector: StaticReflector.combine([commonReflection]));
    var http = AngelHttp(app);
    var auth = AngelAuth<_User>(
      serializer: (user) => user.roles.join(),
      deserializer: (id) => _User({id}),
    );
    await app.configure(auth.configureServer);
    var ws = AngelWebSocket(app);
    await app.configure(ws.configureServer);
    app.get('/ws', ws.handleRequest);
    await app.configure(AdminController(ws).configureServer);
    await http.startServer('127.0.0.1', 0);
    addTearDown(http.close);

    /// The events that answer the action, sent before a sign in as [role],
    /// the sign in itself, and the action again.
    Future<List<(String, Object?)>> answers(String role) async {
      var socket = await WebSocket.connect(
        'ws://127.0.0.1:${http.uri.port}/ws',
      );
      addTearDown(socket.close);
      var events = StreamIterator(socket.timeout(const Duration(seconds: 5)));
      var jwt = AuthToken(
        userId: role,
        ipAddress: '127.0.0.1',
      ).serialize(auth.hmac);
      var got = <(String, Object?)>[];
      for (var action in [
        {'eventName': 'delete_all'},
        {
          'eventName': authenticateAction,
          'params': {
            'query': {'jwt': jwt},
          },
        },
        {'eventName': 'delete_all'},
      ]) {
        socket.add(json.encode(action));
        await events.moveNext();
        var event = json.decode(events.current as String) as Map;
        got.add((
          event['eventName'] as String,
          (event['data'] as Map)['status_code'],
        ));
      }
      return got;
    }

    expect(await answers('admin'), [
      (errorEvent, 401),
      (authenticatedEvent, null),
      ('deleted', null),
    ]);
    expect(await answers('guest'), [
      (errorEvent, 401),
      (authenticatedEvent, null),
      (errorEvent, 403),
    ]);
  });

  test('@Middleware on an action refuses it', () async {
    var app = Angel(reflector: StaticReflector.combine([commonReflection]));
    var http = AngelHttp(app);
    var ws = AngelWebSocket(app);
    await app.configure(ws.configureServer);
    app.get('/ws', ws.handleRequest);
    await app.configure(AdminController(ws).configureServer);
    await http.startServer('127.0.0.1', 0);
    addTearDown(http.close);

    var socket = await WebSocket.connect('ws://127.0.0.1:${http.uri.port}/ws');
    addTearDown(socket.close);
    socket.add(json.encode({'eventName': 'closed'}));
    var answer = json.decode(
      await socket.first.timeout(const Duration(seconds: 5)) as String,
    ) as Map;
    expect(answer['eventName'], errorEvent);
    expect(answer['data'], containsPair('status_code', 403));
  });

  group('a guard that registers in the container of an action', () {
    late AngelHttp http;
    late AngelWebSocket ws;

    setUp(() async {
      Registers.names.clear();
      var app = Angel(reflector: StaticReflector.combine([commonReflection]));
      http = AngelHttp(app);
      ws = AngelWebSocket(app);
      await app.configure(ws.configureServer);
      app
        ..get('/ws', ws.handleRequest)
        ..use('/tenants', TenantService());
      await app.configure(TenantController(ws).configureServer);
      await http.startServer('127.0.0.1', 0);
    });

    tearDown(() => http.close());

    /// A socket of the tenant `acme`, and a function that sends it an action
    /// and gives the name of the event that answers it, and its data.
    Future<Future<(String, Object?)> Function(Map<String, Object?>)>
    connect() async {
      var socket = await WebSocket.connect(
        'ws://127.0.0.1:${http.uri.port}/ws?tenant=acme',
      );
      addTearDown(socket.close);
      var events = StreamIterator(socket.timeout(const Duration(seconds: 5)));
      return (action) async {
        socket.add(json.encode(action));
        await events.moveNext();
        var event = json.decode(events.current as String) as Map;
        var data = event['data'];
        return (
          event['eventName'] as String,
          event['eventName'] == errorEvent
              ? (data as Map)['status_code']
              : data,
        );
      };
    }

    for (var (action, reply) in [
      ('tenant', 'tenant'),
      ('tenants::index', 'tenants::indexed'),
    ]) {
      test('registers it again for each action $action of a socket, as of '
          'each request', () async {
        var send = await connect();
        for (var i = 0; i < 3; i++) {
          expect((await send({'eventName': action})).$1, reply);
        }
        expect(Registers.names, ['acme', 'acme', 'acme']);
        expect(ws.clients.single.request.container!.has<Tenant>(), isFalse);
      });
    }

    test('does not take what the handler of an action registers, which its '
        'later actions see', () async {
      var send = await connect();
      expect((await send({'eventName': 'join'})).$1, 'joined');
      var (event, data) = await send({'eventName': 'say'});
      expect(event, 'said');
      expect(data, {'room': 'lobby', 'tenant': false});
      expect(Registers.names, ['acme']);
    });

    for (var (action, reply) in [
      ('checked', 'checked'),
      ('tenants::create', 'tenants::created'),
    ]) {
      test('can inject the WebSocketAction of $action', () async {
        var send = await connect();
        expect(
          (await send({
            'eventName': action,
            'data': {'ok': true},
          })).$1,
          reply,
        );
        expect(
          await send({
            'eventName': action,
            'data': {'ok': false},
          }),
          (errorEvent, 403),
        );
      });
    }
  });

  group('a guard made by chain or ioc', () {
    late AngelHttp http;

    setUp(() async {
      Guard.ran.clear();
      var app = Angel(reflector: StaticReflector.combine([commonReflection]));
      http = AngelHttp(app);
      var ws = AngelWebSocket(app);
      await app.configure(ws.configureServer);
      app
        ..get('/ws', ws.handleRequest)
        ..use('/composed', ComposedService());
      await app.configure(ComposedController(ws).configureServer);
      await http.startServer('127.0.0.1', 0);
    });

    tearDown(() => http.close());

    for (var action in [
      'chained',
      'contained',
      'composed::index',
      'composed::create',
    ]) {
      for (var (refuse, status, ran) in [
        (null, null, ['first', 'second']),
        ('first', 401, ['first']),
        ('second', 403, ['first', 'second']),
      ]) {
        test('${refuse == null ? 'allows' : 'refuses, by its $refuse,'} '
            'the action $action', () async {
          var socket = await WebSocket.connect(
            'ws://127.0.0.1:${http.uri.port}/ws?refuse=$refuse',
          );
          addTearDown(socket.close);
          socket.add(
            json.encode({'eventName': action, 'data': <String, Object?>{}}),
          );
          var answer = json.decode(
            await socket.first.timeout(const Duration(seconds: 5)) as String,
          ) as Map;
          expect(
            answer['eventName'],
            status == null ? isNot(errorEvent) : errorEvent,
          );
          if (status != null) {
            expect(answer['data'], containsPair('status_code', status));
          }
          expect(Guard.ran, ran);
        });
      }
    }
  });

  group('the annotations of a service', () {
    late AngelHttp http;

    setUp(() async {
      Guard.ran.clear();
      var app = Angel(reflector: StaticReflector.combine([commonReflection]));
      http = AngelHttp(app);
      var ws = AngelWebSocket(app);
      await app.configure(ws.configureServer);
      app
        ..get('/ws', ws.handleRequest)
        ..use('/guarded', GuardedService())
        ..use('/refused', RefusedService())
        ..use('/mapped', GuardedService().map((data) => data, (data) => data))
        ..use('/inheriting', InheritingService());
      await http.startServer('127.0.0.1', 0);
    });

    tearDown(() => http.close());

    Future<Map<String, dynamic>> send(String name, {String? refuse}) async {
      var socket = await WebSocket.connect(
        'ws://127.0.0.1:${http.uri.port}/ws?refuse=$refuse',
      );
      addTearDown(socket.close);
      socket.add(json.encode({'eventName': name, 'data': <String, Object?>{}}));
      return json.decode(
        await socket.first.timeout(const Duration(seconds: 5)) as String,
      ) as Map<String, dynamic>;
    }

    test('run before its actions, those of the class first', () async {
      expect((await send('guarded::index'))['data'], ['ran']);
      expect(Guard.ran, ['service']);
      Guard.ran.clear();
      expect((await send('guarded::create'))['data'], {'ran': true});
      expect(Guard.ran, ['service', 'create']);
    });

    for (var (action, refuse, status) in [
      ('guarded::index', 'service', 401),
      ('guarded::create', 'service', 401),
      ('guarded::create', 'create', 401),
      ('refused::index', null, 403),
      ('mapped::index', 'service', 401),
      ('mapped::create', 'create', 401),
      ('inheriting::index', 'inherited', 401),
    ]) {
      test('refuse $action, by ${refuse ?? '@Middleware'}', () async {
        var answer = await send(action, refuse: refuse);
        expect(answer['eventName'], errorEvent);
        expect(answer['data'], containsPair('status_code', status));
      });
    }
  });
}
