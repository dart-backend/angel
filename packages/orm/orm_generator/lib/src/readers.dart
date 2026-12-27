import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:angel3_orm/angel3_orm.dart';
import 'package:source_gen/source_gen.dart';

import 'orm_build_context.dart';

/// Matches the [Column] annotations.
const TypeChecker columnTypeChecker = TypeChecker.typeNamed(Column);

/// The [Orm] that the annotation [reader] stands for.
Orm reviveORMAnnotation(ConstantReader reader) {
  return Orm(
    tableName: reader.peek('tableName')?.stringValue,
    generateMigrations: reader.peek('generateMigrations')?.boolValue ?? true,
  );
}

/// Reads a [Column] annotation.
class ColumnReader {
  /// The annotation.
  final ConstantReader reader;

  /// Creates a reader of the annotation [reader].
  ColumnReader(this.reader);

  /// Whether the column allows `NULL`, `true` if not given.
  bool get isNullable => reader.peek('isNullable')?.boolValue ?? true;

  /// The length of the column, or `null` if not given.
  int? get length => reader.peek('length')?.intValue;

  /// The default of the column, or `null` if not given.
  DartObject? get defaultValue => reader.peek('defaultValue')?.objectValue;
}

/// A [Relationship] annotation, with its defaults filled in and the models it
/// refers to.
class RelationshipReader {
  /// The kind of relationship, one of the constants of [RelationshipType].
  final int type;

  /// The column of this model's table that the relationship uses.
  final String? localKey;

  /// The column of the other table that the relationship uses.
  final String? foreignKey;

  /// Whether [foreignKey] is that of the annotation, not a default: the
  /// column of the pivot of a many-to-many that refers to its model is the
  /// pivot's, without it.
  final bool foreignKeyGiven;

  /// The name of the other table.
  final String? foreignTable;

  /// Whether the reference in a generated migration is `ON DELETE CASCADE`.
  final bool cascadeOnDelete;

  /// The model of the pivot table of a many-to-many relationship.
  final DartType? through;

  /// The context of the other model.
  final OrmBuildContext? foreign;

  /// The context of [through].
  final OrmBuildContext? throughContext;

  /// How the other table is joined, or `null` for a [JoinType.left].
  final JoinType? joinType;

  /// Creates a relationship of [type], a constant of [RelationshipType].
  const RelationshipReader(
    this.type, {
    this.localKey,
    this.foreignKey,
    this.foreignKeyGiven = true,
    this.foreignTable,
    this.cascadeOnDelete = false,
    this.through,
    this.foreign,
    this.throughContext,
    this.joinType,
  });

  /// Whether the records are paired by a pivot table.
  bool get isManyToMany =>
      type == RelationshipType.hasMany && throughContext != null;

  /// The name of the method of a query that makes the join, such as `leftJoin`.
  String get joinTypeString {
    switch (joinType ?? JoinType.left) {
      case JoinType.inner:
        return 'join';
      case JoinType.left:
        return 'leftJoin';
      case JoinType.right:
        return 'rightJoin';
      case JoinType.full:
        return 'fullOuterJoin';
      case JoinType.self:
        return 'selfJoin';
      //default:
      //  return 'join';
    }
  }

  /// The field of [ctx] whose column is [localKey].
  ///
  /// Throws a [String] if there is none.
  OrmField findLocalField(OrmBuildContext ctx) {
    return ctx.effectiveFields.firstWhere(
      (f) => ctx.columnName(f.displayName) == localKey,
      orElse: () {
        throw '${ctx.buildContext.clazz.displayName} has no field that maps to the name "$localKey", '
            'but it has a @HasMany() relation that expects such a field.';
      },
    );
  }

  /// The field of the other model, or of the pivot, whose column is
  /// [foreignKey].
  ///
  /// Throws a [String] if there is none.
  OrmField findForeignField(OrmBuildContext ctx) {
    var foreign = throughContext ?? this.foreign!;
    return foreign.effectiveFields.firstWhere(
      (f) => foreign.columnName(f.displayName) == foreignKey,
      orElse: () {
        throw '${foreign.buildContext.clazz.displayName} has no field that maps to the name "$foreignKey", '
            'but ${ctx.buildContext.clazz.displayName} has a @HasMany() relation that expects such a field.';
      },
    );
  }
}
