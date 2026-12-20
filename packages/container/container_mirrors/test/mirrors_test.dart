import 'dart:async';

import 'package:angel3_container/angel3_container.dart';
import 'package:angel3_container_mirrors/angel3_container_mirrors.dart';
import 'package:test/test.dart';

import 'common.dart';

void main() {
  testReflector(const MirrorsReflector());

  test('supertypes are the superclasses, nearest first, without Object', () {
    expect(const MirrorsReflector().reflectClass(_Leaf).supertypes, [
      _Middle,
      _Root,
    ]);
    expect(const MirrorsReflector().reflectClass(_Root).supertypes, isEmpty);
  });

  test('the annotations of a mixin are those of its application', () {
    List<Object?> annotations(Type type) => [
      for (var a in const MirrorsReflector().reflectClass(type).annotations)
        if (a.reflectee case _Tag tag) tag.name,
    ];
    List<Object?> inherited(Type type) => [
      for (var s in const MirrorsReflector().reflectClass(type).supertypes)
        ...annotations(s),
    ];

    expect(annotations(_Mixing), ['own']);
    expect(inherited(_Mixing), ['generic', 'mixin', 'base']);
    // A mixin application with a name has its own, too.
    expect(annotations(_Named), ['named', 'mixin']);
    expect(inherited(_OfNamed), ['named', 'mixin', 'base']);
  });

  test('futureOf', () {
    var r = MirrorsReflector();
    var fStr = r.reflectFutureOf(String);
    expect(fStr.reflectedType.toString(), 'Future<String>');
    // expect(fStr.reflectedType, Future<String>.value(null).runtimeType);
  });

  test('concrete future make', () async {
    var c = Container(MirrorsReflector());
    c.registerFactory<Future<String>>((_) async => 'hey');
    var fStr = c.reflector.reflectFutureOf(String);
    var s1 = await c.make(fStr.reflectedType);
    var s2 = await c.makeAsync(String);
    print([s1, s2]);
    expect(s1, s2);
  });
}

class _Tag {
  final String name;

  const _Tag(this.name);
}

@_Tag('base')
class _Base {}

@_Tag('mixin')
mixin _Mixin on _Base {}

@_Tag('generic')
mixin _Generic<T> {}

@_Tag('own')
class _Mixing extends _Base with _Mixin, _Generic<int> {}

@_Tag('named')
class _Named = _Base with _Mixin;

class _OfNamed extends _Named {}

class _Root {}

class _Middle extends _Root {}

class _Leaf extends _Middle {}
