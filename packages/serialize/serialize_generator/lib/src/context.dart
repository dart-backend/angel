import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:angel3_serialize/angel3_serialize.dart';
import 'package:code_builder/code_builder.dart';
import 'package:recase/recase.dart';
import 'package:source_gen/source_gen.dart';

/// Support prefix for base serializable classes.
final List<String> modelPrefix = ['_', 'Entity'];

/// The suffixes that are removed from the name of a model class to get that of
/// its generated class; see [getGeneratedModelClassName].
final List<String> modelSuffix = ['Entity'];

/// The name of the class generated of the model class [clazz]: [clazz]
/// without one of [modelPrefix], and then without one of [modelSuffix], so
/// that `_UserEntity`, `EntityUser`, `UserEntity` and `_User` are all `User`.
///
/// A prefix or suffix is matched with its case, so that a name that only ends
/// with its letters is kept, as `UserIdentity`, not `UserId`.
String getGeneratedModelClassName(String clazz) {
  var name = clazz;
  for (var prefix in modelPrefix) {
    if (name.startsWith(prefix) && name.length > prefix.length) {
      name = name.substring(prefix.length);
      break;
    }
  }
  for (var suffix in modelSuffix) {
    if (name.endsWith(suffix) && name.length > suffix.length) {
      name = name.substring(0, name.length - suffix.length);
      break;
    }
  }
  return name;
}

/// The name of the class generated of the model class [clazz], as it is
/// declared: [getGeneratedModelClassName] of it, in pascal case, as `Url` of
/// `_URL` and `UserInfo` of `_User_Info`. Its serializer is named after it
/// (`UrlSerializer`), wherever it is referred to.
String generatedClassNameOf(String clazz) =>
    ReCase(getGeneratedModelClassName(clazz)).pascalCase;

/// A base context for building serializable classes.
class BuildContext {
  ReCase? _modelClassNameRecase;
  TypeReference? _modelClassType;

  /// A map of fields that are absolutely required, and error messages for when they are absent.
  final Map<String, String> requiredFields = {};

  /// A map of field names to resolved names from `@Alias()` declarations.
  final Map<String, String> aliases = {};

  /// A map of field names to their default values.
  final Map<String, DartObject> defaults = {};

  /// A map of fields to their related information.
  final Map<String, SerializableFieldMirror> fieldInfo = {};

  /// A map of fields that have been marked as to be excluded from serialization.
  // ignore: deprecated_member_use
  final Map<String, Exclude> excluded = {};

  /// A map of "synthetic" fields, i.e. `id` and `created_at` injected automatically.
  final Map<String, bool> shimmed = {};

  /// Whether the model has the fields `id`, `createdAt` and `updatedAt` without
  /// declaring them.
  final bool autoIdAndDateFields;

  /// Whether the serialized names of the fields are in snake case.
  final bool autoSnakeCaseNames;

  /// The name of the model class, and that of the file it is in.
  final String? originalClassName, sourceFilename;

  /// The fields declared on the original class.
  final List<FieldElement> fields = [];

  /// The parameters of the unnamed constructor of the model class, which the
  /// generated constructor passes to it.
  final List<FormalParameterElement> constructorParameters = [];

  /// The [constructorParameters] that the generated constructor, `copyWith`
  /// and `fromMap` take as parameters of their own: those not named as one of
  /// the [fields], whose named parameter gives their value.
  List<FormalParameterElement> get ownConstructorParameters => [
    for (var param in constructorParameters)
      if (!fields.any((field) => field.name == param.name)) param,
  ];

  /// The arguments of the call of the unnamed constructor of the model class,
  /// each of the parameter of its name: by position or by name, as the
  /// constructor declares it.
  String get superArguments => [
    for (var param in constructorParameters)
      param.isNamed ? '${param.name}: ${param.name}' : param.name,
  ].join(', ');

  /// The annotation of the model class.
  final ConstantReader annotation;

  /// The model class.
  final InterfaceElement clazz;

  /// Any annotations to include in the generated class.
  final List<DartObject> includeAnnotations;

  /// The name of the field that identifies data of this model type.
  String primaryKeyName = 'id';

  /// Creates a context for the model class [clazz].
  BuildContext(
    this.annotation,
    this.clazz, {
    this.originalClassName,
    this.sourceFilename,
    this.autoSnakeCaseNames = true,
    this.autoIdAndDateFields = true,
    this.includeAnnotations = const <DartObject>[],
  });

  /// The name of the generated class.
  String? get modelClassName => generatedClassNameOf(originalClassName!);

  /// A [ReCase] instance reflecting on the [modelClassName].
  ReCase get modelClassNameRecase {
    if (modelClassName == null) {
      throw ArgumentError('Model class cannot be null');
    }

    // [modelClassName] is already stripped of its prefix and suffix.
    _modelClassNameRecase ??= ReCase(modelClassName!);
    return _modelClassNameRecase!;
  }

  /// The type of the generated class.
  TypeReference get modelClassType =>
      _modelClassType ??= TypeReference((b) => b.symbol = modelClassName);

  /// The [FieldElement] pointing to the primary key.
  FieldElement get primaryKeyField =>
      fields.firstWhere((f) => f.name == primaryKeyName);

  /// Whether the library of the model imports `package:meta`.
  bool get importsPackageMeta {
    return clazz.library.firstFragment.libraryImports.any((element) {
      var uri = element.uri;
      if (uri is DirectiveUriWithLibrary) {
        return uri.relativeUriString == 'package:meta/meta.dart';
      }
      return false;
    });
  }

  /// Get the aliased name (if one is defined) for a field.
  String? resolveFieldName(String name) =>
      aliases.containsKey(name) ? aliases[name] : name;

  /// Finds the type that the field [name] should serialize to.
  DartType resolveSerializedFieldType(String name) {
    return fieldInfo[name]?.serializesTo ??
        fields.firstWhere((f) => f.name == name).type;
  }
}

/// The options of a field, read from its [SerializableField] annotation.
class SerializableFieldMirror {
  /// The name of the field in its serialized form, if it was given one.
  final String? alias;

  /// The default value of the field, if it was given one.
  final DartObject? defaultValue;

  /// The names of the functions that serialize and deserialize the field,
  /// such as `colorToCode` of `#colorToCode`.
  final String? serializer, deserializer;

  /// The message of the error for a missing value, if one was given.
  final String? errorMessage;

  /// Whether the field may be `null`.
  final bool isNullable;

  /// Whether the field is read, though it is excluded.
  final bool canDeserialize;

  /// Whether the field is written, though it is excluded.
  final bool canSerialize;

  /// Whether the field is excluded from serialization.
  final bool exclude;

  /// The type of the field in its serialized form, if one was given.
  final DartType? serializesTo;

  /// Creates the options of a field.
  SerializableFieldMirror({
    this.alias,
    this.defaultValue,
    this.serializer,
    this.deserializer,
    this.errorMessage,
    this.isNullable = false,
    this.canDeserialize = true,
    this.canSerialize = true,
    this.exclude = false,
    this.serializesTo,
  });
}
