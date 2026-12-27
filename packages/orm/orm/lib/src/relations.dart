import 'annotations.dart';

/// The kinds of [Relationship].
abstract class RelationshipType {
  /// Many rows of the other table refer to this one.
  static const int hasMany = 0;

  /// One row of the other table refers to this one.
  static const int hasOne = 1;

  /// This row refers to one of the other table.
  static const int belongsTo = 2;

  /// Rows of both tables are paired by a third. [ManyToMany] itself has the type
  /// [hasMany].
  static const int manyToMany = 3;
}

/// The base of the annotations for a field that holds records of another table.
class Relationship {
  /// The kind of relationship, one of the constants of [RelationshipType].
  final int type;

  /// The column of this model's table that the relationship uses, or `null` for
  /// the default.
  final String? localKey;

  /// The column of the other table that the relationship uses, or `null` for the
  /// default.
  final String? foreignKey;

  /// The name of the other table, or `null` for that of its model.
  final String? foreignTable;

  /// Whether the database deletes the rows that refer to a row with it.
  ///
  /// Those are the rows of the other table, or, of a [ManyToMany], of the
  /// pivot. The model of that table must have a [BelongsTo] with the key of
  /// this relationship: its generated migration makes the reference
  /// `ON DELETE CASCADE`.
  final bool cascadeOnDelete;

  /// How the other table is joined, or `null` for a [JoinType.left].
  final JoinType? joinType;

  /// Creates a relationship of [type], a constant of [RelationshipType].
  const Relationship(
    this.type, {
    this.localKey,
    this.foreignKey,
    this.foreignTable,
    this.cascadeOnDelete = false,
    this.joinType,
  });
}

/// Marks a list of records that refer to this model.
class HasMany extends Relationship {
  /// Creates an annotation, with defaults for the keys and table not given.
  const HasMany({
    super.localKey,
    super.foreignKey,
    super.foreignTable,
    bool cascadeOnDelete = false,
    super.joinType,
  }) : super(
         RelationshipType.hasMany,
         cascadeOnDelete: cascadeOnDelete == true,
       );
}

/// A [HasMany] with the default keys and table.
const HasMany hasMany = HasMany();

/// Marks the one record that refers to this model.
class HasOne extends Relationship {
  /// Creates an annotation, with defaults for the keys and table not given.
  const HasOne({
    super.localKey,
    super.foreignKey,
    super.foreignTable,
    bool cascadeOnDelete = false,
    super.joinType,
  }) : super(RelationshipType.hasOne, cascadeOnDelete: cascadeOnDelete == true);
}

/// A [HasOne] with the default keys and table.
const HasOne hasOne = HasOne();

/// Marks the record that this model refers to, whose key is a column of this
/// model's table.
class BelongsTo extends Relationship {
  /// Creates an annotation, with defaults for the keys and table not given.
  const BelongsTo({
    super.localKey,
    super.foreignKey,
    super.foreignTable,
    super.joinType,
  }) : super(RelationshipType.belongsTo);
}

/// A [BelongsTo] with the default keys and table.
const BelongsTo belongsTo = BelongsTo();

/// Marks a list of records that are paired with this model by a third one,
/// [through].
class ManyToMany extends Relationship {
  /// The model whose table pairs the two, with a reference to each.
  final Type through;

  /// Creates an annotation, with defaults for the keys and table not given.
  const ManyToMany(
    this.through, {
    super.localKey,
    super.foreignKey,
    super.foreignTable,
    bool cascadeOnDelete = false,
    super.joinType,
  }) : super(
         RelationshipType.hasMany,
         cascadeOnDelete: cascadeOnDelete == true,
       );
}
