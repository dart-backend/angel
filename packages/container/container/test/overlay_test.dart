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
      container.registerLazySingleton<List<String>>(
        (_) => ['$name ${++made}'],
      );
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

  test('hasBelow stops at a container that is in one', () {
    request.overlay(other);
    expect(request.hasBelow<Db>(other), isFalse);
    expect(request.hasBelow<Db>(main), isTrue);
    expect(request.registrationOf<Db>(), other.registrationOf<Db>());
  });
}
