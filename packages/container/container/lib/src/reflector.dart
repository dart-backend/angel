import 'package:collection/collection.dart';
import 'package:quiver/core.dart';

import 'exception.dart';

/// What tells a `Container` of the types that it constructs.
///
/// One of your own throws a [ReflectionException] for a type that it cannot
/// describe or instantiate: a `Container` then leaves an optional dependency of
/// that type out. An [UnsupportedError] or an [ArgumentError] of
/// [ReflectedType.newInstance] is taken for one that the constructor threw, and
/// fails `Container.make`.
abstract class Reflector {
  /// Allows subclasses to have `const` constructors.
  const Reflector();

  /// The name of [symbol], or `null` if it is not known.
  String? getName(Symbol symbol);

  /// Describes the class [clazz], or returns `null` if it cannot.
  ReflectedClass? reflectClass(Type clazz);

  /// Describes [function], or returns `null` if it cannot.
  ReflectedFunction? reflectFunction(Function function);

  /// Describes [type], or returns `null` if it cannot.
  ReflectedType? reflectType(Type type);

  /// Describes [object], or returns `null` if it cannot.
  ReflectedInstance? reflectInstance(Object object);

  /// Describes the type `Future<type>`.
  ///
  /// Throws an [UnsupportedError] unless the reflector uses `dart:mirrors`.
  ReflectedType reflectFutureOf(Type type) {
    throw UnsupportedError('`reflectFutureOf` requires `dart:mirrors`.');
  }
}

/// An object, as a [Reflector] describes it.
abstract class ReflectedInstance {
  /// The type of the object.
  final ReflectedType type;

  /// The class of the object.
  final ReflectedClass clazz;

  /// The object itself.
  final Object? reflectee;

  /// Describes [reflectee].
  const ReflectedInstance(this.type, this.clazz, this.reflectee);

  @override
  int get hashCode => hash2(type, clazz);

  @override
  bool operator ==(other) =>
      other is ReflectedInstance && other.type == type && other.clazz == clazz;

  /// Reads the member [name] of the object.
  ReflectedInstance getField(String name);
}

/// A type, as a [Reflector] describes it.
abstract class ReflectedType {
  /// The name of the type.
  final String name;

  /// The type parameters that the type declares.
  final List<ReflectedTypeParameter> typeParameters;

  /// The type itself.
  final Type reflectedType;

  /// Describes [reflectedType].
  const ReflectedType(this.name, this.typeParameters, this.reflectedType);

  @override
  int get hashCode => hash3(name, typeParameters, reflectedType);

  @override
  bool operator ==(other) =>
      other is ReflectedType &&
      other.name == name &&
      const ListEquality<ReflectedTypeParameter>().equals(
        other.typeParameters,
        typeParameters,
      ) &&
      other.reflectedType == reflectedType;

  /// An instance, of the constructor [constructorName]. Throws a
  /// [ReflectionException] if the type cannot be instantiated; what the
  /// constructor throws, it throws too.
  ReflectedInstance newInstance(
    String constructorName,
    List positionalArguments, [
    Map<String, dynamic> namedArguments = const {},
    List<Type> typeArguments = const [],
  ]);

  /// Whether a value of this type can be assigned to a variable of type [other].
  ///
  /// A reflector without `dart:mirrors` may only know whether the types are the
  /// same.
  bool isAssignableTo(ReflectedType? other);
}

/// A class, as a [Reflector] describes it.
abstract class ReflectedClass extends ReflectedType {
  /// The annotations of the class.
  final List<ReflectedInstance> annotations;

  /// The constructors of the class.
  final List<ReflectedFunction> constructors;

  /// The members that the class declares.
  final List<ReflectedDeclaration> declarations;

  /// Describes the class [reflectedType].
  const ReflectedClass(
    String name,
    List<ReflectedTypeParameter> typeParameters,
    this.annotations,
    this.constructors,
    this.declarations,
    Type reflectedType,
  ) : super(name, typeParameters, reflectedType);

  /// The superclasses of the class, nearest first, without `Object`, as far
  /// as the reflector knows them, whose [declarations] the class inherits;
  /// none by default.
  List<Type> get supertypes => const [];

  /// The annotations of the superclasses that the reflector does not
  /// describe through [supertypes], as a generic or a private one, or of
  /// such mixins, farthest first, that apply to the class too, as the [annotations] of a
  /// superclass it describes do; none by default.
  ///
  /// `package:angel3_container_generator` lists those that the framework
  /// applies to a controller's routes, as a role a base controller requires.
  List<ReflectedInstance> get inheritedAnnotations => const [];

  @override
  int get hashCode =>
      hash4(super.hashCode, annotations, constructors, declarations);

  @override
  bool operator ==(other) =>
      other is ReflectedClass &&
      super == other &&
      const ListEquality<ReflectedInstance>().equals(
        other.annotations,
        annotations,
      ) &&
      const ListEquality<ReflectedFunction>().equals(
        other.constructors,
        constructors,
      ) &&
      const ListEquality<ReflectedDeclaration>().equals(
        other.declarations,
        declarations,
      );
}

/// A member that a class declares.
class ReflectedDeclaration {
  /// The name of the member.
  final String name;

  /// Whether the member is static.
  final bool isStatic;

  /// The method, getter or setter, or `null` if the member is a field.
  final ReflectedFunction? function;

  /// Describes the member [name].
  const ReflectedDeclaration(this.name, this.isStatic, this.function);

  @override
  int get hashCode => hash3(name, isStatic, function);

  @override
  bool operator ==(other) =>
      other is ReflectedDeclaration &&
      other.name == name &&
      other.isStatic == isStatic &&
      other.function == function;
}

/// A function, method or constructor, as a [Reflector] describes it.
abstract class ReflectedFunction {
  /// The name of the function: empty for an unnamed constructor.
  final String name;

  /// The type parameters that the function declares.
  final List<ReflectedTypeParameter> typeParameters;

  /// The annotations of the function.
  final List<ReflectedInstance> annotations;

  /// The return type, or `null` if it is not known.
  final ReflectedType? returnType;

  /// The parameters of the function, in order.
  final List<ReflectedParameter> parameters;

  /// Whether the function is a getter or a setter.
  final bool isGetter, isSetter;

  /// Describes the function [name].
  const ReflectedFunction(
    this.name,
    this.typeParameters,
    this.annotations,
    this.parameters,
    this.isGetter,
    this.isSetter, {
    this.returnType,
  });

  /// Of a method that overrides one of a superclass that the reflector does
  /// not describe through [ReflectedClass.supertypes], as a generic or a
  /// private one, the annotations of the method it overrides, farthest
  /// first, that apply to it too; none by default.
  ///
  /// `package:angel3_container_generator` lists those that the framework
  /// applies to a controller method's route, as a role the method of a base
  /// controller requires.
  List<ReflectedInstance> get inheritedAnnotations => const [];

  @override
  int get hashCode => hashObjects([
    name,
    typeParameters,
    annotations,
    returnType,
    parameters,
    isGetter,
    isSetter,
  ]);

  @override
  bool operator ==(other) =>
      other is ReflectedFunction &&
      other.name == name &&
      const ListEquality<ReflectedTypeParameter>().equals(
        other.typeParameters,
        typeParameters,
      ) &&
      const ListEquality<ReflectedInstance>().equals(
        other.annotations,
        annotations,
      ) &&
      other.returnType == returnType &&
      const ListEquality<ReflectedParameter>().equals(
        other.parameters,
        parameters,
      ) &&
      other.isGetter == isGetter &&
      other.isSetter == isSetter;

  /// Calls the function with the arguments of [invocation].
  ///
  /// Throws an [UnsupportedError] if the reflector cannot call functions.
  ReflectedInstance invoke(Invocation invocation);
}

/// A parameter of a [ReflectedFunction].
class ReflectedParameter {
  /// The name of the parameter.
  final String name;

  /// The annotations of the parameter.
  final List<ReflectedInstance> annotations;

  /// The declared type of the parameter.
  final ReflectedType type;

  /// Whether an argument must be given.
  final bool isRequired;

  /// Whether the parameter is named, rather than positional.
  final bool isNamed;

  /// Whether the parameter declares a default value. `false` when the
  /// reflector cannot tell.
  final bool hasDefaultValue;

  /// Describes the parameter [name].
  const ReflectedParameter(
    this.name,
    this.annotations,
    this.type,
    this.isRequired,
    this.isNamed, {
    this.hasDefaultValue = false,
  });

  @override
  int get hashCode => hashObjects([
    name,
    annotations,
    type,
    isRequired,
    isNamed,
    hasDefaultValue,
  ]);

  @override
  bool operator ==(other) =>
      other is ReflectedParameter &&
      other.name == name &&
      const ListEquality<ReflectedInstance>().equals(
        other.annotations,
        annotations,
      ) &&
      other.type == type &&
      other.isRequired == isRequired &&
      other.isNamed == isNamed &&
      other.hasDefaultValue == hasDefaultValue;
}

/// A type parameter, such as the `T` of `List<T>`.
class ReflectedTypeParameter {
  /// The name of the type parameter.
  final String name;

  /// Describes the type parameter [name].
  const ReflectedTypeParameter(this.name);

  @override
  int get hashCode => hashObjects([name]);

  @override
  bool operator ==(other) =>
      other is ReflectedTypeParameter && other.name == name;
}
