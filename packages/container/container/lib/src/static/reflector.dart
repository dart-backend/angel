import '../reflector.dart';
import 'reflected.dart';

/// A [Reflector] implementation that performs simple [Map] lookups.
///
/// `package:angel3_container_generator` uses this to create reflectors from analysis metadata.
class StaticReflector extends Reflector {
  /// The names of symbols, for [getName].
  final Map<Symbol, String> names;

  /// The types described, classes included.
  final Map<Type, ReflectedType> types;

  /// The functions described.
  final Map<Function, ReflectedFunction> functions;

  /// The objects described. Another object is described by the class of its type
  /// in [types].
  final Map<Object, ReflectedInstance> instances;

  /// Creates a reflector that only knows what it is given.
  const StaticReflector({
    this.names = const {},
    this.types = const {},
    this.functions = const {},
    this.instances = const {},
  });

  /// A reflector for the types and functions in all of [data], such as the
  /// [ReflectionData] that `package:angel3_container_generator` generates for
  /// each library. Later entries win when two describe the same type.
  factory StaticReflector.combine(Iterable<ReflectionData> data) =>
      StaticReflector(
        types: {for (var d in data) ...d.types},
        functions: {for (var d in data) ...d.functions},
      );

  @override
  String? getName(Symbol symbol) {
    if (!names.containsKey(symbol)) {
      throw ArgumentError(
        'The value of $symbol is unknown - it was not generated.',
      );
    }

    return names[symbol];
  }

  @override
  ReflectedClass? reflectClass(Type clazz) =>
      reflectType(clazz) as ReflectedClass?;

  @override
  ReflectedFunction? reflectFunction(Function function) {
    if (!functions.containsKey(function)) {
      throw ArgumentError(
        'There is no reflection information available about $function.',
      );
    }

    return functions[function];
  }

  /// Describes [object] from [instances], or else from the
  /// [StaticReflectedClass] of its runtime type in [types], whose
  /// [StaticReflectedClass.getMember] then reads its members.
  @override
  ReflectedInstance? reflectInstance(Object object) {
    var clazz = types[object.runtimeType];
    if (!instances.containsKey(object) && clazz is StaticReflectedClass) {
      return StaticReflectedInstance(object, clazz);
    }
    if (!instances.containsKey(object)) {
      throw ArgumentError(
        'There is no reflection information available about $object.',
      );
    }

    return instances[object];
  }

  @override
  ReflectedType? reflectType(Type type) {
    if (!types.containsKey(type)) {
      throw ArgumentError(
        'There is no reflection information available about $type.',
      );
    }

    return types[type];
  }
}
