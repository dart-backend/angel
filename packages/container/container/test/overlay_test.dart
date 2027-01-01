import 'package:angel3_container/angel3_container.dart';
import 'package:test/test.dart';

class Db {
  final String name;

  Db(this.name);
}

class Repo {
  final Db db;

  Repo(this.db);
}

/// Describes every future as one of [T].
class FutureReflector<T> extends EmptyReflector {
  const FutureReflector();

  @override
  ReflectedType reflectFutureOf(Type type) =>
      StaticReflectedType('Future', Future<T>);
}

void main() {
  late Container main, other, request;

  setUp(() {
    main = Container(const EmptyReflector())
      ..registerSingleton(Db('main'))
      ..registerSingleton<int>(1)
      ..registerNamedSingleton('name', 'main');
    other = Container(const EmptyReflector())
      ..registerSingleton(Db('other'))
      ..registerFactory((c) => Repo(c.make<Db>()))
      ..registerNamedSingleton('name', 'other');
    request = main.createChild();
  });

  test('comes before the parents, and after the container itself', () {
    request.registerSingleton<String>('own');
    other.registerSingleton<String>('other');
    var end = request.overlay(other);
    expect(request.make<Db>().name, 'other');
    expect(request.make<Repo>().db.name, 'other');
    expect(request.findByName<String>('name'), 'other');
    expect(request.make<int>(), 1);
    expect(request.make<String>(), 'own');
    expect(request.createChild().make<Db>().name, 'other');
    end();
    expect(request.make<Db>().name, 'main');
    expect(request.has<Repo>(), isFalse);
    expect(request.findByName<String>('name'), 'main');
  });

  test('has what is registered meanwhile, and changes neither parent', () {
    var end = request.overlay(other);
    other.registerSingleton<double>(1.5);
    request.registerSingleton<bool>(true);
    expect(request.make<double>(), 1.5);
    end();
    expect(request.has<double>(), isFalse);
    expect(request.make<bool>(), isTrue);
    expect(main.has<bool>() || other.has<bool>(), isFalse);
    expect(main.make<Db>().name, 'main');
  });

  test('of a container with parents, has theirs too', () {
    var end = request.overlay(other.createChild());
    expect(request.make<Db>().name, 'other');
    end();
    expect(request.make<Db>().name, 'main');
  });

  test('several can end in any order', () {
    var third = Container(const EmptyReflector())
      ..registerSingleton(Db('third'));
    var endOther = request.overlay(other), endThird = request.overlay(third);
    expect(request.make<Db>().name, 'third');
    endOther();
    endOther();
    expect(request.make<Db>().name, 'third');
    expect(request.has<Repo>(), isFalse);
    endThird();
    expect(request.make<Db>().name, 'main');
  });

  test('a lazy singleton is not kept past it, nor used in it', () {
    var made = 0;
    for (var (container, name) in [(main, 'main'), (other, 'other')]) {
      container.registerLazySingleton<List<String>>((_) => ['$name ${++made}']);
    }
    expect(request.make<List<String>>(), ['main 1']);
    var end = request.overlay(other);
    expect(request.make<List<String>>(), ['other 2']);
    expect(request.make<List<String>>(), ['other 2']);
    end();
    expect(request.make<List<String>>(), ['main 1']);
  });

  test('in a scope is of the scope', () {
    request.runScoped(() {
      request.overlay(other);
      expect(request.make<Db>().name, 'other');
    });
    expect(request.make<Db>().name, 'main');
  });

  test('what is made of a type that only one has is not shared', () {
    main.registerLazySingleton<List<Db>>((c) => [c.make<Db>()]);
    main.registerLazySingleton<Set<Db>>((c) => {c.make<Db>()});
    var before = request.make<List<Db>>();
    expect(before.single.name, 'main');

    var end = request.overlay(other);
    expect(request.make<List<Db>>().single.name, 'other');
    expect(request.make<Set<Db>>().single.name, 'other');
    end();
    expect(request.make<List<Db>>(), same(before));
    expect(request.make<Set<Db>>().single.name, 'main');
  });

  test('what is made of several that end in any order is not shared', () {
    main.registerLazySingleton<List<Db>>((c) => [c.make<Db>()]);
    var third = Container(const EmptyReflector())
      ..registerSingleton(Db('third'));
    String made() => request.make<List<Db>>().single.name;

    var before = request.make<List<Db>>();
    var endOther = request.overlay(other);
    expect(made(), 'other');
    var endThird = request.overlay(third);
    expect(made(), 'third');
    endOther();
    expect(made(), 'third');
    endThird();
    expect(request.make<List<Db>>(), same(before));
  });

  test('what is registered in it as a singleton stays', () {
    main.registerLazySingleton<List<int>>((_) => [1]);
    request.make<List<int>>();
    var end = request.overlay(other);
    request.registerSingleton<List<int>>([2]);
    end();
    expect(request.make<List<int>>(), [2]);
  });

  test('addReflector constructs what only that one describes', () {
    var described = StaticReflector(
      types: {
        Repo: StaticReflectedClass(
          'Repo',
          Repo,
          parameters: [
            StaticReflectedParameter(
              'db',
              StaticReflectedType('Db', Db),
              isRequired: true,
              isNamed: false,
            ),
          ],
          create: (args, _) => Repo(args.single as Db),
        ),
      },
    );
    for (var own in [const EmptyReflector(), const ThrowingReflector()]) {
      var parent = Container(own)..registerSingleton(Db('main'));
      var request = parent.createChild();
      expect(() => request.make<Repo>(), throwsA(anything));
      request
        ..addReflector(described)
        ..addReflector(described);
      expect(request.reflectors, [own, described]);
      expect(request.make<Repo>().db.name, 'main');
      expect(request.createChild().make<Repo>().db.name, 'main');
      request.runScoped(() => expect(request.make<Repo>().db.name, 'main'));
      request
        ..overlay(
          Container(const EmptyReflector())..registerSingleton(Db('other')),
        )
        ..runWithoutOverlays(
          () => expect(request.make<Repo>().db.name, 'main'),
        );
      expect(parent.reflectors, [own]);
      expect(() => parent.make<Repo>(), throwsA(anything));
    }
  });

  group('makeAsync', () {
    test('finds a future that only an added reflector describes', () async {
      for (var own in [const EmptyReflector(), const ThrowingReflector()]) {
        var parent = Container(own)
          ..registerSingleton<Future<Repo>>(Future.value(Repo(Db('main'))));
        var request = parent.createChild()
          ..addReflector(const FutureReflector<int>())
          ..addReflector(const FutureReflector<Repo>());
        expect(((await request.makeAsync(Repo)) as Repo).db.name, 'main');
        expect(() => parent.makeAsync(Repo), throwsA(anything));
      }
    });
  });

  group('hasBelow', () {
    test('does not count what is in one', () {
      request.overlay(other);
      expect(request.hasBelow<Db>(main), isFalse);
      expect(request.hasBelow<Repo>(main), isFalse);
      expect(request.createChild().hasBelow<Db>(main), isFalse);
      expect(request.registrationOf<Db>(), other.registrationOf<Db>());
      request.registerSingleton(Db('request'));
      expect(request.hasBelow<Db>(main), isTrue);
      expect(request.createChild().hasBelow<Db>(main), isTrue);
    });

    test('ends at a container that is only in one', () {
      request.overlay(other);
      expect(request.hasBelow<Db>(other), isFalse);
      request.registerSingleton(Db('request'));
      expect(request.hasBelow<Db>(other), isTrue);
    });

    test('goes on past one of a parent', () {
      request.registerSingleton(Db('request'));
      var child = request.createChild()..overlay(main);
      expect(child.hasBelow<Db>(main), isTrue);
    });
  });

  group('runWithoutOverlays', () {
    test('has what there is without them', () async {
      main.registerLazySingleton<List<Db>>((c) => [c.make<Db>()]);
      main.registerLazySingleton<Set<Db>>((c) => {c.make<Db>()});
      request.registerSingleton<String>('request');
      var before = request.make<List<Db>>();
      var end = request.overlay(other);
      var endEmpty = request.overlay(Container(const EmptyReflector()));
      request.make<Set<Db>>();

      await request.runWithoutOverlays(() async {
        await null;
        expect(request.make<Db>().name, 'main');
        expect(request.has<Repo>(), isFalse);
        expect(request.make<String>(), 'request');
        expect(request.hasBelow<String>(main), isTrue);
        expect(request.hasBelow<Db>(main), isFalse);
        expect(request.make<List<Db>>().single.name, 'main');
        expect(request.make<Set<Db>>().single.name, 'main');
        expect(request.createChild().make<Db>().name, 'main');
        request.registerSingleton<double>(1.5);
        expect(request.make<double>(), 1.5);
      });
      expect(request.has<double>(), isFalse);
      expect(request.make<Db>().name, 'other');
      expect(request.make<Set<Db>>().single.name, 'other');
      end();
      endEmpty();
      expect(request.make<List<Db>>(), same(before));
    });

    test('of a child leaves out one of its parent', () {
      request
        ..registerSingleton<String>('request')
        ..overlay(other);
      var child = request.createChild()..registerSingleton<bool>(true);
      child.runWithoutOverlays(() {
        expect(child.make<Db>().name, 'main');
        expect(child.make<String>(), 'request');
        expect(child.make<bool>(), isTrue);
      });
    });

    test('without any is a scope', () {
      request.runWithoutOverlays(() {
        expect(request.make<Db>().name, 'main');
        request.registerSingleton<bool>(true);
      });
      expect(request.has<bool>(), isFalse);
    });
  });
}
