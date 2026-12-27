export 'dart:convert' show json, Codec, Converter;

export 'package:angel3_model/angel3_model.dart';
export 'package:collection/collection.dart';

/// Excludes a field from serialization: it is left out of `toMap` and
/// ignored by `fromMap`, unless [canSerialize] or [canDeserialize] allow one
/// direction.
class Exclude extends SerializableField {
  /// Excludes a field, in both directions by default.
  const Exclude({super.canDeserialize, super.canSerialize})
    : super(exclude: true);
}

/// No longer necessary, as this is the default.
//@deprecated
//const SerializableField nullable = SerializableField(isNullable: true);

/// Marks a field as not accepting `null` values.
const SerializableField notNull = SerializableField(isNullable: false);

/// Excludes a field from serialization, as `@exclude`; see [Exclude].
const Exclude exclude = Exclude();

/// Shorthand for [SerializableField].
class DefaultsTo extends SerializableField {
  /// Gives a field the default value [value].
  const DefaultsTo(dynamic value) : super(defaultValue: value);
}

/// Shorthand for [SerializableField].
class HasAlias extends SerializableField {
  /// Gives a field the name [name] in its serialized form.
  const HasAlias(String name) : super(alias: name);
}

/// Attaches options to a field.
class SerializableField {
  /// An alternative name for this field.
  final String? alias;

  /// A default for this field.
  final dynamic defaultValue;

  /// A custom serializer for this field: the function that converts its value
  /// for `toMap`.
  final Symbol? serializer;

  /// A custom deserializer for this field: the function that converts the
  /// value read by `fromMap`.
  final Symbol? deserializer;

  /// An error message to be printed when the provided value is invalid.
  final String? errorMessage;

  /// Whether this field can be set to `null`.
  final bool isNullable;

  /// Whether to exclude this field from serialization. Defaults to `false`.
  final bool exclude;

  /// Whether an excluded field is still read by `fromMap`. Only used when
  /// [exclude] is `true`. Defaults to `false`.
  ///
  /// E.g. a password can be accepted from input but never sent out:
  /// `@Exclude(canDeserialize: true)`.
  final bool canDeserialize;

  /// Whether an excluded field is still written by `toMap`. Only used when
  /// [exclude] is `true`. Defaults to `false`.
  final bool canSerialize;

  /// May be used with [serializer] and [deserializer].
  ///
  /// Specifies the [Type] that this field serializes to.
  ///
  /// Ex. If you have a field that serializes to a JSON string,
  /// specify `serializesTo: String`.
  final Type? serializesTo;

  /// Creates the options of a field.
  const SerializableField({
    this.alias,
    this.defaultValue,
    this.serializer,
    this.deserializer,
    this.errorMessage,
    this.isNullable = true,
    this.exclude = false,
    this.canDeserialize = false,
    this.canSerialize = false,
    this.serializesTo,
  });
}

/// Marks a class as eligible for serialization.
class Serializable {
  /// Creates the options of a class.
  const Serializable({
    this.serializers = const [Serializers.map, Serializers.json],
    this.autoSnakeCaseNames = true,
    this.includeAnnotations = const [],
  });

  /// The enabled serialization modes.
  final List<Serializers> serializers;

  /// Overrides the setting in `SerializerGenerator`.
  final bool autoSnakeCaseNames;

  /// Annotations to put on the generated class: constant instances of
  /// classes, such as `const Deprecated('...')`.
  final List<Object> includeAnnotations;
}

/// Marks a class as eligible for serialization, as `@serializable`, with the
/// default options of [Serializable].
const Serializable serializable = Serializable();

/// Used by `package:angel3_serialize_generator` to reliably identify generated models.
class GeneratedSerializable {
  /// Marks a generated model. Generated code does this.
  const GeneratedSerializable();
}

/// Marks a generated model, as `@generatedSerializable`; see
/// [GeneratedSerializable].
const GeneratedSerializable generatedSerializable = GeneratedSerializable();

/// The supported serialization types.
enum Serializers {
  /// Enable `fromMap` and `toMap` methods on the model class.
  map,

  /// Enable a `toJson` method on the model class.
  json,

  /// Generate a TypeScript definition file (`.d.ts`) for use on the client-side.
  typescript;

  /// All supported serialization types.
  static const List<Serializers> all = [map, json, typescript];
}
