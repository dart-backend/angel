import 'dart:async';

import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';

import 'package:analyzer/dart/element/type.dart';

import 'package:angel3_orm/angel3_orm.dart';
import 'package:angel3_serialize/angel3_serialize.dart';
import 'package:angel3_serialize_generator/angel3_serialize_generator.dart';
import 'package:build/build.dart';
import 'package:inflection3/inflection3.dart';
import 'package:recase/recase.dart';
import 'package:source_gen/source_gen.dart';

import 'readers.dart';

/// Whether [r] is a `HasOne` or `HasMany`, which other tables refer to this one
/// by.
bool isHasRelation(Relationship r) =>
    r.type == RelationshipType.hasOne || r.type == RelationshipType.hasMany;

/// Whether [field] is the `id` of a model that extends `Model`, of any
/// column type.
bool isModelId(OrmBuildContext ctx, OrmField field) {
  return field is ClassOrmField &&
      field.displayName == 'id' &&
      const TypeChecker.typeNamed(Model)
          .isAssignableFromType(ctx.buildContext.clazz.thisType);
}

/// Whether [field] is the `id` of a `Model` that is an integer key, which
/// the database assigns (`serial`): one whose `@Column` or `@PrimaryKey`
/// gives no column type, or an integer one. An `id` of another type, such
/// as `@Column(type: ColumnType('uuid'))`, is a key of that type, a
/// `String`, as any other field is.
bool isSpecialId(OrmBuildContext ctx, OrmField field) =>
    isModelId(ctx, field) &&
    !_declaresNonIntegerType((field as ClassOrmField).element);

/// The column types of integer keys.
const _integerColumnTypes = {
  'serial',
  'bigserial',
  'smallserial',
  'int',
  'bigint',
  'smallint',
  'tinyint',
};

bool _declaresNonIntegerType(FieldElement field) {
  var annotation = columnTypeChecker.firstAnnotationOf(_findElement(field));
  if (annotation == null) return false;
  var reader = ConstantReader(annotation);
  if (!declaresColumnType(reader)) return false;
  return !_integerColumnTypes.contains(reviveColumn(reader).type.name);
}

/// The element whose annotations describe [field].
Element _findElement(FieldElement field) {
  return (field.setter == null ? field.getter : field) ?? field;
}

/// The primary key of [fields]: the one whose `@Column` says so, or else the
/// `id` of a `Model`, or `null` if there is neither.
OrmField? findPrimaryFieldInList(
  OrmBuildContext ctx,
  Iterable<OrmField> fields,
) {
  for (var field in fields) {
    // A relation's column has no annotations of its own.
    if (field is! ClassOrmField) continue;
    var element = _findElement(field.element);
    // print(
    //     'Searching in ${ctx.buildContext.originalClassName}=>${field?.name} (${field.runtimeType})');

    // Check for column annotation...
    var columnAnnotation = columnTypeChecker.firstAnnotationOf(element);

    if (columnAnnotation != null) {
      var column = reviveColumn(ConstantReader(columnAnnotation));
      // print(
      //     '  * Found column on ${field.name} with indexType = ${column.indexType}');
      // print(element.metadata);
      if (column.indexType == IndexType.primaryKey) return field;
    }
  }

  // The `id` of a `Model`, whose key it is, of any type.
  var specialId = fields.firstWhereOrNull((f) => isModelId(ctx, f));
  // print(
  //     'Special ID on ${ctx.buildContext.originalClassName} => ${specialId?.name}');
  return specialId;
}

/// Create ORM Context
/// The name of the model class [clazz] as versions before 10.0.0 gave the
/// generated class, by which the ORM names its tables and keys, so that the
/// tables and columns of an existing database are kept: [clazz] without one
/// prefix (`_` or `entity`) or, if it has none, one suffix (`entity`), of any
/// case.
///
/// The generated class itself is named by [getGeneratedModelClassName], which
/// strips both, matched with their case, so that `_UserEntity` is `User` and
/// `UserIdentity` keeps its name; the table of `_UserEntity` is still
/// `user_entities`, and that of `UserIdentity` `user_ids`.
String legacyModelName(String clazz) {
  for (var prefix in const ['_', 'entity']) {
    if (clazz.toLowerCase().startsWith(prefix)) {
      return clazz.substring(prefix.length);
    }
  }
  for (var suffix in const ['entity']) {
    if (clazz.toLowerCase().endsWith(suffix)) {
      return clazz.substring(0, clazz.length - suffix.length);
    }
  }
  return clazz;
}

/// The name that earlier versions gave the model of [ctx] in the names of
/// foreign tables and keys: [legacyModelName] of it, twice, as they stripped
/// it again.
String _legacyClassName(BuildContext ctx) =>
    legacyModelName(legacyModelName(ctx.originalClassName!));

/// Reads the model [clazz], its `@Orm` [annotation], its columns and its
/// relations. A model is read once, and kept in [cache].
Future<OrmBuildContext?> buildOrmContext(
  Map<String, OrmBuildContext> cache,
  InterfaceElement clazz,
  ConstantReader annotation,
  BuildStep buildStep,
  Resolver resolver,
  bool? autoSnakeCaseNames, {
  bool heedExclude = true,
}) async {
  // Check for @generatedSerializable
  // ignore: unused_local_variable
  DartObject? generatedSerializable;

  while ((generatedSerializable = const TypeChecker.typeNamed(
        GeneratedSerializable,
      ).firstAnnotationOf(clazz)) !=
      null) {
    if (clazz.supertype != null) {
      clazz = clazz.supertype!.element;
    }
  }

  //var id = clazz.location?.components.join('-') ?? '';
  var id = "${clazz.library.baseElement}-${clazz.displayName}";
  if (cache.containsKey(id)) {
    return cache[id];
  }
  var buildCtx = await buildContext(
    clazz,
    annotation,
    buildStep,
    resolver,
    autoSnakeCaseNames!,
    heedExclude: heedExclude,
  );
  var ormAnnotation = reviveORMAnnotation(annotation);
  //print(
  //     'tableName (${annotation.objectValue.type?.getDisplayString() ?? ''}) => ${ormAnnotation.tableName} from ${clazz.name} (${annotation.revive().namedArguments})');
  if (buildCtx == null) {
    log.severe('BuildContext is null');

    return null;
  }

  // TODO: ORM Context Builder
  var ctx = OrmBuildContext(
    buildCtx,
    ormAnnotation,
    (ormAnnotation.tableName?.isNotEmpty == true)
        ? ormAnnotation.tableName!
        : pluralize(ReCase(legacyModelName(clazz.displayName)).snakeCase),
  );
  cache[id] = ctx;

  // Read all fields
  for (var classField in buildCtx.fields) {
    var field = ClassOrmField(classField);
    // Check for column annotation...
    var element = _findElement(classField);
    var columnAnnotation = columnTypeChecker.firstAnnotationOf(element);

    Column? column;
    if (columnAnnotation != null) {
      // print('[ORM_BUILD_CONTEXT] ${element.name} => $columnAnnotation');
      column = reviveColumn(ConstantReader(columnAnnotation));
    }

    if (column == null && isSpecialId(ctx, field)) {
      // This is only for PostgreSQL, so implementations without a `serial` type
      // must handle it accordingly, of course.
      column = const Column(
        type: ColumnType.serial,
        indexType: IndexType.primaryKey,
      );
    }

    column ??= Column(
      type: inferColumnType(
        buildCtx.resolveSerializedFieldType(field.displayName),
      ),
    );
    column = Column(
      isNullable: column.isNullable,
      length: column.length,
      precision: column.precision,
      scale: column.scale,
      name: column.name,
      indexType: column.indexType,
      // The type the annotation declares, if any; otherwise inferred.
      type:
          columnAnnotation != null &&
              declaresColumnType(ConstantReader(columnAnnotation))
          ? column.type
          : inferColumnType(field.type),
      defaultValue: column.defaultValue,
    );

    // Try to find a relationship
    var ann = relationshipTypeChecker.firstAnnotationOf(element);

    if (ann != null) {
      var cr = ConstantReader(ann);
      // Of the name that earlier versions gave the model, as the foreign
      // key's column is named after it.
      var rc = ReCase(_legacyClassName(ctx.buildContext));
      var type = cr.read('type').intValue;
      var localKey = cr.peek('localKey')?.stringValue;
      var foreignKey = cr.peek('foreignKey')?.stringValue;
      var foreignKeyGiven = foreignKey != null;
      var foreignTable = cr.peek('foreignTable')?.stringValue;
      var cascadeOnDelete = cr.peek('cascadeOnDelete')?.boolValue == true;
      var through = cr.peek('through')?.typeValue;
      OrmBuildContext? foreign, throughContext;

      var canUse =
          (field.type is InterfaceType &&
              isListOfModelType(field.type as InterfaceType)) ||
          isModelClass(field.type);
      if (!canUse) {
        // Even with a foreignTable, the related model is needed for its
        // columns and keys.
        throw UnsupportedError(
          'Cannot apply relationship to field "${field.displayName}" - ${field.type} is not assignable to Model.',
        );
      } else {
        try {
          var refType = field.type;

          if (refType is InterfaceType &&
              const TypeChecker.typeNamed(List).isAssignableFromType(refType) &&
              refType.typeArguments.length == 1) {
            refType = refType.typeArguments[0];
          }

          var modelType = firstModelAncestor(refType) ?? refType;
          var modelTypeElement = modelType.element;

          if (modelTypeElement != null) {
            foreign = await buildOrmContext(
              cache,
              modelTypeElement as ClassElement,
              ConstantReader(
                const TypeChecker.typeNamed(Orm)
                    .firstAnnotationOf(modelTypeElement),
              ),
              buildStep,
              resolver,
              autoSnakeCaseNames,
            );

            // Resolve throughType as well
            if (through != null && through is InterfaceType) {
              throughContext = await buildOrmContext(
                cache,
                through.element,
                ConstantReader(
                  const TypeChecker.typeNamed(Orm)
                      .firstAnnotationOf(through.element),
                ),
                buildStep,
                resolver,
                autoSnakeCaseNames,
              );
            }

            var ormAnn = const TypeChecker.typeNamed(Orm)
                .firstAnnotationOf(modelTypeElement);

            // An explicit foreignTable wins over the model's own.
            if (ormAnn != null) {
              foreignTable ??= ConstantReader(ormAnn)
                  .peek('tableName')
                  ?.stringValue;
            }

            if (foreign != null) {
              foreignTable ??= pluralize(
                ReCase(_legacyClassName(foreign.buildContext)).snakeCase,
              );
            }
          } else {
            log.warning(
              'Ancestor model type for [${field.displayName}] is null',
            );
          }
        } on StackOverflowError {
          throw UnsupportedError(
            'There is an infinite cycle between ${clazz.displayName} and ${field.type.getDisplayString()}. This triggered a stack overflow.',
          );
        }
      }

      // Fill in missing keys
      var rcc = ReCase(field.displayName);

      String keyName(OrmBuildContext ctx, String missing) {
        var localKeyName = findPrimaryFieldInList(
          ctx,
          ctx.buildContext.fields.map(ClassOrmField.new),
        )?.displayName;
        // print(
        //     'Keyname for ${buildCtx.originalClassName}.${field.name} maybe = $_keyName??');
        if (localKeyName == null) {
          throw '${ctx.buildContext.originalClassName} has no defined primary key, '
              'so the relation on field ${buildCtx.originalClassName}.${field.displayName} must define a $missing.';
        } else {
          return localKeyName;
        }
      }

      if (type == RelationshipType.hasOne || type == RelationshipType.hasMany) {
        localKey ??= ctx.columnName(keyName(ctx, 'local key'));
        // print(
        //     'Local key on ${buildCtx.originalClassName}.${field.name} defaulted to $localKey');
        foreignKey ??= '${rc.snakeCase}_$localKey';
      } else if (type == RelationshipType.belongsTo) {
        foreignKey ??= ctx.columnName(keyName(foreign!, 'foreign key'));
        localKey ??= '${rcc.snakeCase}_$foreignKey';
      }

      // Figure out the join type.
      var joinType = JoinType.left;
      var joinTypeRdr = cr.peek('joinType')?.objectValue;
      if (joinTypeRdr != null) {
        // Unfortunately, the analyzer library provides little to nothing
        // in the way of reading enums from source, so here's a hack.
        var joinTypeType = (joinTypeRdr.type as InterfaceType);
        var enumFields = joinTypeType.element.fields
            .where((f) => f.isEnumConstant)
            .toList();

        for (var i = 0; i < enumFields.length; i++) {
          if (enumFields[i].computeConstantValue() == joinTypeRdr) {
            joinType = JoinType.values[i];
            break;
          }
        }
      }

      var relation = RelationshipReader(
        type,
        localKey: localKey,
        foreignKey: foreignKey,
        foreignKeyGiven: foreignKeyGiven,
        foreignTable: foreignTable,
        cascadeOnDelete: cascadeOnDelete,
        through: through,
        foreign: foreign,
        throughContext: throughContext,
        joinType: joinType,
      );

      log.fine(
        'Relation on ${buildCtx.originalClassName}.${field.displayName} => '
        'foreignKey=$foreignKey, localKey=$localKey',
      );

      if (relation.type == RelationshipType.belongsTo) {
        var localKey = relation.localKey;

        if (localKey != null) {
          var name = ReCase(localKey).camelCase;
          ctx.buildContext.aliases[name] = localKey;

          if (!ctx.effectiveFields.any(
            (f) => f.displayName == field.displayName,
          )) {
            var foreignField = relation.findForeignField(ctx);
            var foreign = relation.throughContext ?? relation.foreign;
            var type = foreignField.type;

            if (foreign != null) {
              if (isSpecialId(foreign, foreignField)) {
                // Use integer
                type =
                    field.type.element?.library?.typeProvider.intType
                        as DartType;

                //type = field.type.element?.context.typeProvider.intType;
              }
            }

            ctx.effectiveFields.add(
              RelationFieldImpl(name, relation, type, classField),
            );
          }
        }
      }

      ctx.relations[field.displayName] = relation;
    } else {
      /*
      if (column.type == null) {
        throw 'Cannot infer SQL column type for field "${ctx.buildContext.originalClassName}.${field.name}" with type "${field.type.getDisplayString(withNullability: true)}".';
      }
      */

      // Expressions...
      column = Column(
        isNullable: column.isNullable,
        length: column.length,
        precision: column.precision,
        scale: column.scale,
        name: column.name,
        type: column.type,
        indexType: column.indexType,
        defaultValue: column.defaultValue,
        expression: ConstantReader(columnAnnotation)
            .peek('expression')
            ?.stringValue,
      );

      ctx.columns[field.displayName] = column;

      if (!ctx.effectiveFields.any((f) => f.displayName == field.displayName)) {
        ctx.effectiveFields.add(field);
      }
    }
  }

  return ctx;
}

/// Whether [field] is of a `@serializable` class without a relationship
/// annotation, such as `Profile? get profile`, which is stored as JSON: of
/// its serializer's `toMap`, and read back with its `fromMap`.
bool isJsonModelField(OrmBuildContext ctx, OrmField field) =>
    field is! RelationFieldImpl &&
    !ctx.relations.containsKey(field.displayName) &&
    isModelClass(field.type);

/// Whether a `@Column` (or `@PrimaryKey`) annotation passes a column type
/// itself: `Column`'s `type` always has a value, `ColumnType.varChar` when it
/// is not given.
bool declaresColumnType(ConstantReader annotation) {
  var arguments = annotation.revive().namedArguments;
  return arguments.containsKey('type') || arguments.containsKey('columnType');
}

/// Detect and return the correct column type
ColumnType inferColumnType(DartType type) {
  if (const TypeChecker.typeNamed(String).isAssignableFromType(type)) {
    return ColumnType.varChar;
  }
  if (const TypeChecker.typeNamed(int).isAssignableFromType(type)) {
    return ColumnType.int;
  }
  if (const TypeChecker.typeNamed(double).isAssignableFromType(type)) {
    return ColumnType.double;
  }
  if (const TypeChecker.typeNamed(num).isAssignableFromType(type)) {
    return ColumnType.float;
  }
  if (const TypeChecker.typeNamed(bool).isAssignableFromType(type)) {
    return ColumnType.boolean;
  }
  if (const TypeChecker.typeNamed(DateTime).isAssignableFromType(type)) {
    return ColumnType.timeStamp;
  }
  if (const TypeChecker.typeNamed(Map).isAssignableFromType(type)) {
    return ColumnType.jsonb;
  }
  if (const TypeChecker.typeNamed(List).isAssignableFromType(type)) {
    return ColumnType.jsonb;
  }
  // A `@serializable` class that is not a relation, stored as JSON.
  if (isModelClass(type)) {
    return ColumnType.jsonb;
  }
  if (type is InterfaceType && type.element is EnumElement) {
    return ColumnType.int;
  }

  // Default to varChar
  return ColumnType.varChar;
}

/// The column types `ColumnType` defines, by the name of their constant.
const Map<String, ColumnType> _knownColumnTypes = {
  'boolean': ColumnType.boolean,
  'smallSerial': ColumnType.smallSerial,
  'serial': ColumnType.serial,
  'bigSerial': ColumnType.bigSerial,
  'bigInt': ColumnType.bigInt,
  'int': ColumnType.int,
  'smallInt': ColumnType.smallInt,
  'tinyInt': ColumnType.tinyInt,
  'bit': ColumnType.bit,
  'decimal': ColumnType.decimal,
  'numeric': ColumnType.numeric,
  'money': ColumnType.money,
  'smallMoney': ColumnType.smallMoney,
  'float': ColumnType.float,
  'real': ColumnType.real,
  'double': ColumnType.double,
  'dateTime': ColumnType.dateTime,
  'smallDateTime': ColumnType.smallDateTime,
  'date': ColumnType.date,
  'time': ColumnType.time,
  'timeStamp': ColumnType.timeStamp,
  'timeStampWithTimeZone': ColumnType.timeStampWithTimeZone,
  'char': ColumnType.char,
  'varChar': ColumnType.varChar,
  'varCharMax': ColumnType.varCharMax,
  'text': ColumnType.text,
  'nChar': ColumnType.nChar,
  'nVarChar': ColumnType.nVarChar,
  'nVarCharMax': ColumnType.nVarCharMax,
  'nText': ColumnType.nText,
  'binary': ColumnType.binary,
  'varBinary': ColumnType.varBinary,
  'varBinaryMax': ColumnType.varBinaryMax,
  'image': ColumnType.image,
  'json': ColumnType.json,
  'jsonb': ColumnType.jsonb,
  'sqlVariant': ColumnType.sqlVariant,
  'uniqueIdentifier': ColumnType.uniqueIdentifier,
  'uuid': ColumnType.uuid,
  'xml': ColumnType.xml,
  'cursor': ColumnType.cursor,
  'table': ColumnType.table,
};

/// The name of the `ColumnType` constant that [type] is, or null when it is
/// not one of them.
String? columnTypeConstantName(ColumnType type) {
  for (var entry in _knownColumnTypes.entries) {
    if (identical(entry.value, type)) return entry.key;
  }
  return null;
}

/// The [Column] that the annotation [cr] stands for.
Column reviveColumn(ConstantReader cr) {
  ColumnType columnType;

  var indexTypeObj = cr.peek('indexType')?.objectValue;
  indexTypeObj ??= cr.revive().namedArguments['indexType'];

  var columnObj = cr
      .peek('type')
      ?.objectValue
      .getField('name')
      ?.toStringValue();
  var indexType =
      IndexType.values[indexTypeObj?.getField('index')?.toIntValue() ??
          IndexType.none.index];

  if (const TypeChecker.typeNamed(PrimaryKey)
      .isAssignableFromType(cr.objectValue.type!)) {
    indexType = IndexType.primaryKey;
  }

  if (columnObj != null) {
    // The ColumnType constant of that name, which the generator compares
    // types with; ColumnType has no `==` of its own.
    columnType = _knownColumnTypes.values.firstWhere(
      (t) => t.name == columnObj,
      orElse: () => _ColumnType(columnObj),
    );
  } else {
    // Default to varchar
    columnType = ColumnType.varChar;
  }

  return Column(
    isNullable: cr.peek('isNullable')?.boolValue ?? false,
    length: cr.peek('length')?.intValue ?? Column.defaultLength,
    // Left out when not given, as an unbounded numeric on PostgreSQL.
    precision: cr.peek('precision')?.intValue,
    scale: cr.peek('scale')?.intValue,
    defaultValue: cr.peek('defaultValue')?.objectValue,
    name: _columnNameOf(cr),
    type: columnType,
    indexType: indexType,
  );
}

/// The `name` of a `@Column`, or null when it gives none.
String? _columnNameOf(ConstantReader cr) {
  var name = cr.peek('name')?.stringValue;
  return name == null || name.isEmpty ? null : name;
}

/// Matches the [Relationship] annotations.
const TypeChecker relationshipTypeChecker = TypeChecker.typeNamed(Relationship);

// ORM builder context
/// What the generators know of a model: its table, columns and relations.
class OrmBuildContext {
  /// The model, as `angel3_serialize_generator` reads it.
  final BuildContext buildContext;

  /// The `@Orm` annotation of the model.
  final Orm ormAnnotation;

  /// The name of the model's table.
  final String tableName;

  /// The columns, by the name of their field.
  final Map<String, Column> columns = {};

  /// The columns of the model: its fields, and those its relations add
  /// (e.g. `authorId` for a `@BelongsTo Author author`).
  final List<OrmField> effectiveFields = [];

  /// The relations, by the name of their field.
  final Map<String, RelationshipReader> relations = {};

  /// Creates a context without columns or relations.
  OrmBuildContext(this.buildContext, this.ormAnnotation, this.tableName);

  /// The SQL column of the field [name]: the `name` of its `@Column`, if it
  /// gives one, or else its serialized name.
  ///
  /// The annotation is read when [columns] does not hold the field yet, as
  /// for the key of a relation that comes before it.
  String? columnName(String name) {
    var given = columns[name]?.name;
    if (given == null && !columns.containsKey(name)) {
      for (var field in buildContext.fields) {
        if (field.displayName != name) continue;
        var annotation = columnTypeChecker.firstAnnotationOf(
          _findElement(field),
        );
        if (annotation != null) {
          given = _columnNameOf(ConstantReader(annotation));
        }
        break;
      }
    }
    return given ?? buildContext.resolveFieldName(name);
  }

  /// Whether [field] is a column of the table, not a custom SQL expression.
  bool isNotCustomExprField(OrmField field) {
    var col = columns[field.displayName];
    return col?.hasExpression != true;
  }

  /// The [effectiveFields] that are columns of the table, not custom SQL
  /// expressions.
  Iterable<OrmField> get effectiveNormalFields =>
      effectiveFields.where(isNotCustomExprField);
}

class _ColumnType implements ColumnType {
  @override
  final String name;

  @override
  bool hasLength = false;

  @override
  bool hasPrecision = false;

  @override
  bool hasScale = false;

  @override
  bool hasTimezone = false;

  //_ColumnType(this.name, [this.hasSize = false]);
  _ColumnType(this.name);
}

/// A column of an ORM model: a field of its class ([ClassOrmField]), or one
/// that a relation adds ([RelationFieldImpl]).
sealed class OrmField {
  const OrmField();

  /// The name of the field in the generated code.
  String get name;

  /// The name of the field.
  String get displayName => name;

  /// The Dart type of the field.
  DartType get type;
}

/// A field of the model's class.
class ClassOrmField extends OrmField {
  /// The field of the model's class.
  final FieldElement element;

  /// Creates a field of [element].
  const ClassOrmField(this.element);

  @override
  String get name => element.name!;

  @override
  String get displayName => element.displayName;

  @override
  DartType get type => element.type;
}

/// The column a relation adds to its model, such as `authorId` for a
/// `@BelongsTo Author author`. It has no element of its own.
class RelationFieldImpl extends OrmField {
  /// The name of the column's field, such as `authorId`.
  final String fieldName;
  @override
  final DartType type;

  /// The field of the model that has the relation, such as `author`.
  final FieldElement originalField;

  /// The relation that adds the column.
  final RelationshipReader relationship;

  /// Creates the column that [relationship] adds for [originalField].
  const RelationFieldImpl(
    this.fieldName,
    this.relationship,
    this.type,
    this.originalField,
  );

  @override
  String get name => fieldName;

  /// The name of [originalField].
  String get originalFieldName => originalField.displayName;
}

/// The class that extends `Model` directly: [type] or one of its superclasses,
/// or `null` if none does.
InterfaceType? firstModelAncestor(DartType? type) {
  if (type is InterfaceType) {
    if (type.superclass != null &&
        const TypeChecker.typeNamed(Model).isExactlyType(type.superclass!)) {
      return type;
    } else {
      return type.superclass == null
          ? null
          : firstModelAncestor(type.superclass);
    }
  } else {
    return null;
  }
}
