import 'dart:async';

import 'package:angel3_container/angel3_container.dart';
import 'package:test/test.dart';

class Dummy {
  final String name;

  Dummy(this.name);
}

/// [Container.runScoped], of which a container that lasts, as that of a
/// WebSocket's request, gets what is registered for one unit of work only.
void main() {
  late Container container;

  setUp(() {
    container = Container(const EmptyReflector())
      ..registerSingleton<String>('kept');
  });

  test('keeps what is registered in it to it', () {
    container.runScoped(() {
      container.registerSingleton(Dummy('scoped'));
      container.registerNamedSingleton('named', 1);
      expect(container.make<Dummy>().name, 'scoped');
      expect(container.has<Dummy>(), isTrue);
      expect(container.findByName<int>('named'), 1);
      expect(container.make<String>(), 'kept');
    });
    expect(container.has<Dummy>(), isFalse);
    expect(container.hasNamed('named'), isFalse);
  });

  test('can register the same type again, each time', () {
    for (var name in ['a', 'b']) {
      container.runScoped(() {
        container.registerSingleton(Dummy(name));
        container.registerFactory<int>((_) => 1);
        container.registerLazySingleton<double>((_) => 1.0);
        expect(container.make<Dummy>().name, name);
      });
    }
  });

  test('is kept apart from another that runs at the same time', () async {
    var gate = Completer<void>();
    Future<String> run(String name) => container.runScoped(() async {
      container.registerSingleton(Dummy(name));
      await gate.future;
      return container.make<Dummy>().name;
    });
    var a = run('a'), b = run('b');
    gate.complete();
    expect(await Future.wait([a, b]), ['a', 'b']);
    expect(container.has<Dummy>(), isFalse);
  });

  test('lasts through what its body starts, as callbacks', () async {
    var name = await container.runScoped(() {
      container.registerSingleton(Dummy('scoped'));
      return Future.delayed(Duration.zero, () => container.make<Dummy>().name);
    });
    expect(name, 'scoped');
  });

  test('is seen by a child created in it', () {
    container.runScoped(() {
      container.registerSingleton(Dummy('scoped'));
      expect(container.createChild().make<Dummy>().name, 'scoped');
    });
  });

  test('of a scope in another, keeps each to its own', () {
    container.runScoped(() {
      container.registerSingleton(Dummy('outer'));
      container.runScoped(() {
        expect(container.make<Dummy>().name, 'outer');
        container.registerSingleton<int>(1);
      });
      expect(container.has<int>(), isFalse);
      expect(container.make<Dummy>().name, 'outer');
    });
  });

  test('does not scope another container', () {
    var other = Container(const EmptyReflector());
    container.runScoped(() => other.registerSingleton(Dummy('other')));
    expect(other.make<Dummy>().name, 'other');
  });
}
