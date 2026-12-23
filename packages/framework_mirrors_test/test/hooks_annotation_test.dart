import 'dart:convert';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_container_mirrors/angel3_container_mirrors.dart';
import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:logging/logging.dart';
import 'package:test/test.dart';

typedef Json = Map<String, dynamic>;

/// What the hooks have run, in order.
final ran = <String>[];

/// Refuses the calls of clients, as the hooks of `angel3_auth` that allow
/// calls of server code, which have no request.
void refuseClients(HookedServiceEvent e) {
  if (e.request != null) throw AngelHttpException.forbidden();
}

void first(HookedServiceEvent e) => ran.add('first ${e.eventName}');
void second(HookedServiceEvent e) => ran.add('second ${e.eventName}');
void third(HookedServiceEvent e) => ran.add('third ${e.eventName}');
void after(HookedServiceEvent e) => ran.add('after ${e.eventName}');

@Hooks(before: [refuseClients])
class GuardedService extends MapService {}

class GuardedMethodService extends MapService {
  @override
  @Hooks(before: [refuseClients])
  Future<List<Json>> index([Json? params]) => super.index(params);
}

class InheritingService extends GuardedMethodService {}

@Hooks(before: [first], after: [after])
@Hooks(before: [second])
class TracedService extends MapService {
  /// The params of the last `index`.
  Json? params;

  @override
  @Hooks(before: [third])
  Future<List<Json>> index([Json? params]) {
    this.params = params;
    return super.index(params);
  }
}

/// Cancels its calls in a hook added by `onHooked`.
@Hooks(before: [refuseClients])
class CancelingService extends MapService {
  @override
  void onHooked(HookedService hookedService) {
    hookedService.beforeIndexed.listen((e) => e.cancel([]));
  }
}

/// Reaches the app in a hook.
void readOther(HookedServiceEvent e) {
  ran.add('${e.getService('other')?.app == e.service.app}');
}

@Hooks(before: [readOther])
class ReadingService extends MapService {}

class Item {
  final String text;
  Item(this.text);
  Json toJson() => {'text': text};
}

/// Sees the data of the service it is on, not that it is mapped to.
void upperCase(HookedServiceEvent e) {
  var data = e.data as Json;
  data['text'] = (data['text'] as String).toUpperCase();
}

class UpperCaseService extends MapService {
  @override
  @Hooks(before: [upperCase])
  Future<Json> create(Json data, [Json? params]) => super.create(data, params);
}

Service<String?, Json> mapped(Service<String?, Json> service) =>
    service.map<Json>((data) => data, (data) => data);

void main() {
  late Angel app;

  setUp(() {
    ran.clear();
    app = Angel(reflector: const MirrorsReflector());
  });

  Future<(int, String)> send(String method, String path, [Json? body]) async {
    var rq = MockHttpRequest(method, Uri.parse(path));
    if (body != null) {
      rq.headers.set('content-type', 'application/json');
      rq.write(json.encode(body));
    }
    await rq.close();
    await AngelHttp(app).handleRequest(rq);
    var text = await utf8.decoder.bind(rq.response).join();
    return (rq.response.statusCode, text);
  }

  for (var (name, service) in <(String, Service<String?, Json> Function())>[
    ('its class', GuardedService.new),
    ('a method', GuardedMethodService.new),
    ('a method it inherits', InheritingService.new),
    ('its class, wrapped already,', () => HookedService(GuardedService())),
    ('a method, wrapped already,', () => HookedService(GuardedMethodService())),
    ('its class, mapped,', () => mapped(GuardedService())),
    ('a method, mapped,', () => mapped(GuardedMethodService())),
    ('its class, mapped twice,', () => mapped(mapped(GuardedService()))),
    (
      'its class, wrapped and mapped,',
      () => HookedService(mapped(HookedService(GuardedService()))),
    ),
  ]) {
    test('of a service, on $name see the request of a client', () async {
      app.use('/service', service());
      expect((await send('GET', '/service')).$1, 403);
    });

    test('of a service, on $name see no request of server code', () async {
      expect(await app.use('/service', service()).index(), isEmpty);
    });
  }

  test('of a method do not run for another', () async {
    app.use('/service', GuardedMethodService());
    expect((await send('POST', '/service', {'text': 'a'})).$1, 201);
    expect((await send('GET', '/service/0')).$1, 200);
  });

  test('all run, once, those of the class first', () async {
    app.use('/service', TracedService());
    expect((await send('GET', '/service')).$1, 200);
    expect(ran, [
      'first indexed',
      'second indexed',
      'third indexed',
      'after indexed',
    ]);
  });

  group('run once if addHooks is also called by hand', () {
    final all = [
      'first indexed',
      'second indexed',
      'third indexed',
      'after indexed',
    ];

    test('on the service that app.use returns', () async {
      app.use('/service', TracedService()).addHooks(app);
      await send('GET', '/service');
      expect(ran, all);
    });

    for (var before in [true, false]) {
      test('on one wrapped already, ${before ? 'before' : 'after'} '
          'app.use', () async {
        var service = HookedService<String?, Json, TracedService>(
          TracedService(),
        );
        if (before) service.addHooks(app);
        app.use('/service', service);
        if (!before) service.addHooks(app);
        await send('GET', '/service');
        expect(ran, all);
      });
    }
  });

  test('run for each path that a service is used at', () async {
    var service = GuardedService();
    app
      ..use('/a', service)
      ..use('/b', service);
    expect((await send('GET', '/a')).$1, 403);
    expect((await send('GET', '/b')).$1, 403);
  });

  test('run before those that onHooked adds, which may cancel', () async {
    app.use('/service', CancelingService());
    expect((await send('GET', '/service')).$1, 403);
  });

  test('of a mapped service see its data', () async {
    app.use(
      '/service',
      UpperCaseService().map<Item>(
        (data) => Item(data['text'] as String),
        (item) => item.toJson(),
      ),
    );
    expect(await send('POST', '/service', {'text': 'a'}), (
      201,
      json.encode({'text': 'A'}),
    ));
  });

  for (var (name, service) in <(String, Service<String?, Json> Function())>[
    ('a service', ReadingService.new),
    ('one wrapped already', () => HookedService(ReadingService())),
    ('one mapped', () => mapped(ReadingService())),
    ('one mapped twice', () => mapped(mapped(ReadingService()))),
    (
      'one wrapped and mapped',
      () => HookedService(mapped(HookedService(ReadingService()))),
    ),
    (
      'one wrapped already, added by hand,',
      () =>
          HookedService<String?, Json, MapService>(MapService())
            ..beforeIndexed.listen(readOther),
    ),
  ]) {
    test('of $name reach the app and its services', () async {
      app
        ..use('/other', MapService())
        ..use('/service', service());
      expect((await send('GET', '/service')).$1, 200);
      expect(ran, ['true']);
    });
  }

  test('a service wrapped already keeps the app it has', () {
    var other = Angel(reflector: const MirrorsReflector());
    var service = MapService()..app = other;
    app.use('/service', HookedService(service));
    expect(service.app, same(other));
  });

  test('the service wrapped is not given the request', () async {
    for (var wrap in <Service<String?, Json> Function(TracedService)>[
      (service) => service,
      HookedService.new,
      mapped,
    ]) {
      var service = TracedService();
      app.use('/service', wrap(service));
      app = Angel(reflector: const MirrorsReflector())
        ..use('/service', wrap(service));
      await send('GET', '/service?a=b');
      expect(service.params, containsPair('provider', Providers.rest));
      expect(service.params!.keys.where((k) => k.startsWith('__')), isEmpty);
    }
  });

  test('a hook on a service wrapped already, added by hand, sees the '
      'request', () async {
    var service = HookedService<String?, Json, MapService>(MapService())
      ..beforeIndexed.listen(refuseClients);
    app.use('/service', service);
    expect((await send('GET', '/service')).$1, 403);
  });

  test('a wrapped service warns of the one it wraps alone, if the reflector '
      'does not describe that', () {
    var warnings = <String>[];
    var logger = Logger.detached('test')
      ..onRecord.listen((record) => warnings.add(record.message));
    Angel(
      reflector: StaticReflector.combine([]),
      logger: logger,
    ).use('/service', HookedService(mapped(HookedService(GuardedService()))));
    expect(warnings, [contains('no information about GuardedService')]);
  });

  test('are ignored without a reflector that describes the service', () async {
    for (var reflector in [
      const ThrowingReflector(),
      StaticReflector.combine([]),
    ]) {
      app = Angel(reflector: reflector, logger: Logger.detached('test'))
        ..use('/service', GuardedService());
      expect((await send('GET', '/service')).$1, 200);
    }
  });
}
