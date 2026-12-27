import 'dart:async';

import 'package:collection/collection.dart';
import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:angel3_model/angel3_model.dart';
import 'package:angel3_orm/angel3_orm.dart';
import 'package:angel3_serialize_generator/angel3_serialize_generator.dart';
import 'package:build/build.dart';
import 'package:code_builder/code_builder.dart';
import 'package:dart_style/dart_style.dart';
import 'package:logging/logging.dart';
import 'package:source_gen/source_gen.dart' hide LibraryBuilder;

import 'orm_build_context.dart';
import 'readers.dart';

/// Migration Builder
Builder migrationBuilder(BuilderOptions options) {
  return SharedPartBuilder([
    MigrationGenerator(
      autoSnakeCaseNames: options.config['auto_snake_case_names'] != false,
    ),
  ], 'angel3_migration');
}

/// Generates `<Model>Migration.dart` from an abstract `Model` class.
class MigrationGenerator extends GeneratorForAnnotation<Orm> {
  final _logger = Logger('MigrationGenerator');

  static final Parameter _schemaParam = Parameter(
    (b) => b
      ..name = 'schema'
      ..type = refer('Schema'),
  );
  static final Reference _schema = refer('schema');

  /// If `true` (default), then field names will automatically be (de)serialized as snake_case.
  final bool autoSnakeCaseNames;

  /// Creates a generator that names columns in snake case, unless
  /// [autoSnakeCaseNames] is `false`.
  MigrationGenerator({this.autoSnakeCaseNames = true});

  @override
  Future<String?> generateForAnnotatedElement(
    Element element,
    ConstantReader annotation,
    BuildStep buildStep,
  ) async {
    if (element is! ClassElement) {
      throw 'Only classes can be annotated with @ORM().';
    }

    var generateMigrations =
        annotation.peek('generateMigrations')?.boolValue ?? true;

    if (!generateMigrations) {
      return null;
    }

    var resolver = buildStep.resolver;
    var ctx = await buildOrmContext(
      {},
      element,
      annotation,
      buildStep,
      resolver,
      autoSnakeCaseNames != false,
    );

    if (ctx == null) {
      throw 'Invalid ORM build context';
    }

    _warnOfCascades(ctx);

    // Create `FooMigration` class
    var lib = generateMigrationLibrary(ctx, element, resolver, buildStep);

    //if (lib == null) return null;
    return DartFormatter(languageVersion: DartFormatter.latestLanguageVersion)
        .format(lib.accept(DartEmitter(useNullSafetySyntax: true)).toString());
  }

  /// Whether the model that [reference], a `@BelongsTo` of the model of [ctx],
  /// refers to has a relation to that model with `cascadeOnDelete`.
  static bool _isCascadedBy(
    OrmBuildContext ctx,
    RelationshipReader reference,
  ) =>
      reference.foreign?.relations.values.any(
        (r) => r.cascadeOnDelete && _isOther(r, ctx, reference),
      ) ??
      false;

  /// Whether [reference], a `@BelongsTo` of the model of [ctx], is the other
  /// side of [relation], of the model it refers to: the reference of an item,
  /// or, of a many-to-many, that of its pivot.
  static bool _isOther(
    RelationshipReader relation,
    OrmBuildContext ctx,
    RelationshipReader reference,
  ) {
    if (relation.type == RelationshipType.belongsTo) return false;
    if (relation.isManyToMany) {
      return identical(relation.throughContext, ctx) &&
          (!relation.foreignKeyGiven ||
              relation.foreignKey == reference.localKey);
    }
    return identical(relation.foreign, ctx) &&
        relation.foreignKey == reference.localKey &&
        relation.localKey == reference.foreignKey;
  }

  /// Warns of each `cascadeOnDelete` of the model of [ctx] that has no
  /// reference to cascade by.
  void _warnOfCascades(OrmBuildContext ctx) {
    ctx.relations.forEach((name, relation) {
      if (!relation.cascadeOnDelete ||
          relation.type == RelationshipType.belongsTo) {
        return;
      }
      var other = relation.throughContext ?? relation.foreign;
      if (other == null ||
          other.relations.values.any(
            (r) =>
                r.type == RelationshipType.belongsTo &&
                identical(r.foreign, ctx) &&
                _isOther(relation, other, r),
          )) {
        return;
      }
      log.warning(
        'The cascadeOnDelete of ${ctx.buildContext.originalClassName}.$name '
        'has no effect: ${other.buildContext.originalClassName} has no '
        '@BelongsTo with the key of the relation, whose reference would '
        'cascade.',
      );
    });
  }

  /// Generates the migration of the model of [ctx], which creates and drops its
  /// table.
  Library generateMigrationLibrary(
    OrmBuildContext ctx,
    ClassElement element,
    Resolver resolver,
    BuildStep buildStep,
  ) {
    return Library((lib) {
      lib.body.add(
        Class((clazz) {
          clazz
            // As earlier versions named it, as code that runs it names it,
            // though the generated class of the model may be named otherwise.
            ..name =
                '${legacyModelName(ctx.buildContext.originalClassName!)}Migration'
            ..extend = refer('Migration')
            ..methods.addAll([
              buildUpMigration(ctx, lib),
              buildDownMigration(ctx),
            ]);
        }),
      );
    });
  }

  /// Generate up() method to create tables
  Method buildUpMigration(OrmBuildContext ctx, LibraryBuilder lib) {
    return Method((meth) {
      // Check to see if clazz extends Model class

      var autoIdAndDateFields = const TypeChecker.typeNamed(Model)
          .isAssignableFromType(ctx.buildContext.clazz.thisType);
      meth
        ..name = 'up'
        ..returns = refer('void')
        ..annotations.add(refer('override'))
        ..requiredParameters.add(_schemaParam);

      //var closure = Method.closure()..addPositional(parameter('table'));
      var closure = Method((closure) {
        closure
          ..requiredParameters.add(Parameter((b) => b..name = 'table'))
          ..body = Block((closureBody) {
            var table = refer('table');

            var dup = <String>[];
            ctx.columns.forEach((name, col) {
              // Skip custom-expression columns.
              if (col.hasExpression) return;

              var key = ctx.columnName(name);

              if (dup.contains(key)) {
                return;
              } else {
                // if (key != 'id' || autoIdAndDateFields == false) {
                //   // Check for relationships that might duplicate
                //   for (var rName in ctx.relations.keys) {
                //     var relationship = ctx.relations[rName];
                //     if (relationship.localKey == key) return;
                //   }
                // }

                // Fix from: https://github.com/angel-dart/angel/issues/114#issuecomment-505525729
                if (!(col.indexType == IndexType.primaryKey ||
                    (autoIdAndDateFields != false && name == 'id'))) {
                  // Check for relationships that might duplicate
                  for (var rName in ctx.relations.keys) {
                    var relationship = ctx.relations[rName]!;
                    if (relationship.localKey == key) return;
                  }
                }
                if (key != null) {
                  dup.add(key);
                } else {
                  _logger.fine('Skip: key is null');
                }
              }

              String? methodName;
              var positional = <Expression>[literal(key)];
              var named = <String, Expression>{};

              // The integer `id` of a `Model`, which the database assigns;
              // one of another declared type, as a UUID, is of that type.
              var ormField = ctx.effectiveFields.firstWhereOrNull(
                (f) => f.displayName == name,
              );
              if (ormField != null && isSpecialId(ctx, ormField)) {
                methodName = 'serial';
              }

              if (methodName == null) {
                switch (col.type) {
                  case ColumnType.varChar:
                    methodName = 'varChar';
                    if (col.type.hasLength) {
                      named['length'] = literal(col.length);
                    }
                    break;
                  case ColumnType.serial:
                    methodName = 'serial';
                    break;
                  case ColumnType.int:
                    methodName = 'integer';
                    break;
                  case ColumnType.float:
                    methodName = 'float';
                    break;
                  case ColumnType.double:
                    methodName = 'double';
                    break;
                  case ColumnType.numeric:
                    methodName = 'numeric';
                    if (col.precision != null) {
                      named['precision'] = literal(col.precision);
                    }
                    if (col.scale != null) named['scale'] = literal(col.scale);
                    break;
                  case ColumnType.decimal:
                    methodName = 'decimal';
                    if (col.precision != null) {
                      named['precision'] = literal(col.precision);
                    }
                    if (col.scale != null) named['scale'] = literal(col.scale);
                    break;
                  case ColumnType.boolean:
                    methodName = 'boolean';
                    break;
                  case ColumnType.date:
                    methodName = 'date';
                    break;
                  case ColumnType.timeStamp:
                    methodName = 'timeStamp';
                    break;
                  default:
                    var type = col.type;
                    var typeExpr = _columnTypeExpression(type);
                    var hasLength = type.hasLength && col.length != 0;

                    var hasPrecision =
                        type.hasPrecision && col.precision != null;
                    var hasScale = type.hasScale && col.scale != null;

                    if (hasLength || hasPrecision || hasScale) {
                      methodName = 'declareColumn';
                      positional.add(
                        refer('Column').newInstance([], {
                          'type': typeExpr,
                          if (hasLength) 'length': literal(col.length),
                          if (hasPrecision) 'precision': literal(col.precision),
                          if (hasScale) 'scale': literal(col.scale),
                        }),
                      );
                    } else {
                      methodName = 'declare';
                      positional.add(typeExpr);
                    }
                    break;
                }
              }

              var field = table.property(methodName).call(positional, named);

              var cascade = <Expression>[];

              var defaultValue = ctx.buildContext.defaults[name];
              var isKey =
                  col.indexType == IndexType.primaryKey ||
                  (autoIdAndDateFields != false && name == 'id');
              var fieldName = '${ctx.buildContext.originalClassName}.$name';

              // Handle 'defaultValue' on Column annotation
              if (col.defaultValue case DartObject value?) {
                if (_rawSql(value) case var sql?) {
                  _checkNotKey(isKey, fieldName, sql);
                  cascade.add(
                    refer('defaultsTo').call([
                      refer('RawSql').constInstance([literalString(sql)]),
                    ]),
                  );
                } else {
                  String? defaultCode;
                  try {
                    defaultCode = dartObjectToString(value);
                  } on ArgumentError {
                    throw InvalidGenerationSourceError(
                      'The defaultValue of the @Column of $fieldName is a '
                      '${value.type}: give a bool, a number, a String, a '
                      'List, a Map, an enum value or a RawSql of SQL.',
                    );
                  }
                  if (defaultCode != null) {
                    cascade.add(
                      refer('defaultsTo')
                          .call([CodeExpression(Code(defaultCode))]),
                    );
                  }
                }

                // Handle 'defaultValue' on SerializableField annotation
              } else if (defaultValue != null && !defaultValue.isNull) {
                var type = defaultValue.type;
                Expression? defaultExpr;

                if (_rawSql(defaultValue) case var sql?) {
                  _checkNotKey(isKey, fieldName, sql);
                  defaultExpr = refer('RawSql')
                      .constInstance([literalString(sql)]);
                } else if (type is InterfaceType &&
                    type.element is EnumElement) {
                  // Default to enum index.
                  try {
                    var index = ConstantReader(defaultValue)
                        .read('index')
                        .intValue;
                    defaultExpr = literalNum(index);
                  } catch (error) {
                    _logger.warning(error);
                    // Extremely weird error occurs here: `Not an instance of int`.
                    // Definitely an analyzer issue.
                  }
                } else {
                  var defaultCode = dartObjectToString(defaultValue);
                  if (defaultCode != null) {
                    defaultExpr = CodeExpression(Code(defaultCode));
                  }
                }

                if (defaultExpr != null) {
                  cascade.add(refer('defaultsTo').call([defaultExpr]));
                }
              }

              if (col.indexType == IndexType.primaryKey ||
                  (autoIdAndDateFields != false && name == 'id')) {
                cascade.add(refer('primaryKey').call([]));
              } else if (col.indexType == IndexType.unique) {
                cascade.add(refer('unique').call([]));
              }

              if (!col.isNullable) {
                cascade.add(refer('notNull').call([]));
              }

              if (cascade.isNotEmpty) {
                var b = StringBuffer()
                  ..writeln(
                    field.accept(DartEmitter(useNullSafetySyntax: true)),
                  );

                if (cascade.length == 1) {
                  var ex = cascade[0];
                  b
                    ..write('.')
                    ..writeln(
                      ex.accept(DartEmitter(useNullSafetySyntax: true)),
                    );
                } else {
                  for (var ex in cascade) {
                    b
                      ..write('..')
                      ..writeln(
                        ex.accept(DartEmitter(useNullSafetySyntax: true)),
                      );
                  }
                }

                field = CodeExpression(Code(b.toString()));
              }

              closureBody.addExpression(field);
            });

            ctx.relations.forEach((name, r) {
              var relationship = r;

              if (relationship.type == RelationshipType.belongsTo) {
                // Fix from https://github.com/angel-dart/angel/issues/116#issuecomment-505546479
                // var key = relationship.localKey;

                // var field = table.property('integer').call([literal(key)]);
                // // .references('user', 'id').onDeleteCascade()

                // Check to see if foreign clazz extends Model class
                var foreignTableType =
                    relationship.foreign?.buildContext.clazz.thisType;
                var foreignAautoIdAndDateFields = false;
                if (foreignTableType != null) {
                  foreignAautoIdAndDateFields = const TypeChecker.typeNamed(
                    Model,
                  ).isAssignableFromType(foreignTableType);
                }

                var key = relationship.localKey;

                // Default to `int` if foreign class extends Model with implicit 'id'
                // as primary key
                // The type of the key it refers to: an `int` of the integer
                // `id` of a `Model`, or else that of its column, and its
                // length, as a UUID or `varchar` id.
                var foreign = relationship.foreign;
                var foreignId = foreign?.effectiveFields.firstWhereOrNull(
                  (f) => f.displayName == 'id',
                );
                var foreignColumn = foreign?.columns[relationship.foreignKey!];
                ColumnType keyType;
                if (foreignAautoIdAndDateFields != false &&
                    relationship.foreignKey == "id" &&
                    (foreignId == null || isSpecialId(foreign!, foreignId))) {
                  keyType = ColumnType.int;
                } else {
                  keyType = _foreignKeyType(foreignColumn?.type);
                }

                // Its length if it is not the default one, as of a UUID.
                var field =
                    keyType.hasLength &&
                        foreignColumn != null &&
                        foreignColumn.length != Column.defaultLength
                    ? table.property('declareColumn').call([
                        literal(key),
                        refer('Column').newInstance([], {
                          'type': _columnTypeExpression(keyType),
                          'length': literal(foreignColumn.length),
                        }),
                      ])
                    : table.property('declare').call([
                        literal(key),
                        _columnTypeExpression(keyType),
                      ]);

                var ref = field.property('references').call([
                  literal(relationship.foreignTable),
                  literal(relationship.foreignKey),
                ]);

                if (relationship.cascadeOnDelete ||
                    _isCascadedBy(ctx, relationship)) {
                  ref = ref.property('onDeleteCascade').call([]);
                }
                closureBody.addExpression(ref);
              }
            });
          });
      });

      meth.body = Block((b) {
        b.addExpression(
          _schema.property('create').call([
            literal(ctx.tableName),
            closure.closure,
          ]),
        );
      });
    });
  }

  /// The `ColumnType` constant for [type], or a new `ColumnType` when it is
  /// not one of them. Runners compare column types by identity, so known
  /// types must stay the constants.
  Expression _columnTypeExpression(ColumnType type) {
    var constName = columnTypeConstantName(type);
    if (constName != null) {
      return refer('ColumnType').property(constName);
    }

    return refer('ColumnType').constInstance(
      [literal(type.name)],
      {
        if (type.hasLength) 'hasLength': literal(true),
        if (type.hasPrecision) 'hasPrecision': literal(true),
        if (type.hasScale) 'hasScale': literal(true),
      },
    );
  }

  /// The SQL of [value], if it is a [RawSql], as `currentTimestamp`.
  static String? _rawSql(DartObject value) {
    var type = value.type;
    if (type == null ||
        !const TypeChecker.typeNamed(RawSql).isAssignableFromType(type)) {
      return null;
    }
    return ConstantReader(value).read('value').stringValue;
  }

  /// Refuses the [RawSql] default [sql] of the primary key [field]: a key
  /// the database generates is not supported, as MySQL and MariaDB do not
  /// give back one that is not `AUTO_INCREMENT`, so the inserted row could
  /// not be read. Its value is given on each insert, as a UUID of
  /// `package:uuid`.
  static void _checkNotKey(bool isKey, String field, String sql) {
    if (!isKey) return;
    throw InvalidGenerationSourceError(
      'The primary key $field has a default of SQL, RawSql(\'$sql\'), '
      'which is not supported: give its value on each insert, as '
      '`values.id = Uuid().v4()`. See "String primary keys" in the README '
      'of angel3_orm_generator.',
    );
  }

  /// The column type of a foreign key that references a column of [type]:
  /// serial types become the integer type they auto-increment.
  ColumnType _foreignKeyType(ColumnType? type) {
    if (type == null) return ColumnType.int;
    if (identical(type, ColumnType.serial)) return ColumnType.int;
    if (identical(type, ColumnType.bigSerial)) return ColumnType.bigInt;
    if (identical(type, ColumnType.smallSerial)) return ColumnType.smallInt;
    return type;
  }

  /// Generate down() method to drop tables
  Method buildDownMigration(OrmBuildContext? ctx) {
    return Method((b) {
      b
        ..name = 'down'
        ..returns = refer('void')
        ..annotations.add(refer('override'))
        ..requiredParameters.add(_schemaParam)
        ..body = Block((b) {
          var named = <String, Expression>{};

          if (ctx!.relations.values.any(
            (r) =>
                r.type == RelationshipType.hasOne ||
                r.type == RelationshipType.hasMany ||
                r.isManyToMany,
          )) {
            named['cascade'] = literalTrue;
          }

          b.addExpression(
            _schema.property('drop').call([
              literalString(ctx.tableName),
            ], named),
          );
        });
    });
  }
}
