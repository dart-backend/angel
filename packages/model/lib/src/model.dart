/// Represents a generic data model with an ID and timestamps.
class Model {
  /// A unique identifier corresponding to this item.
  String? id;

  /// The time at which this item was created.
  DateTime? createdAt;

  /// The last time at which this item was updated.
  DateTime? updatedAt;

  /// Creates a record.
  Model({this.id, this.createdAt, this.updatedAt});

  /// Returns the [id], parsed as an [int], or `-1` if it is `null` or not an
  /// integer.
  ///
  /// For an integer key only: of an id that is not an integer, such as a
  /// UUID, it is `-1` for every record, so use [id] or [idAsString].
  @Deprecated(
    'Of a UUID or other text key it is -1 for every record. Use id, or '
    'int.parse(id!) of an integer key. To be removed in 11.0.0.',
  )
  int get idAsInt => int.tryParse(id ?? "") ?? -1;

  /// Returns the [id] or "" if null.
  String get idAsString => id ?? "";
}

/// Represents a generic data model with audit log feature.
class AuditableModel extends Model {
  /// The authorized user who created the record.
  String? createdBy;

  /// The user who updated the record last time.
  String? updatedBy;

  /// Creates a record.
  AuditableModel({
    super.id,
    super.createdAt,
    this.createdBy,
    super.updatedAt,
    this.updatedBy,
  });
}

/// Data type to represent no data. Final, so equality stays symmetric.
final class None {
  /// The only value, as every [None] is equal.
  const None();

  // Every None means the same thing, const or not.
  @override
  bool operator ==(Object other) => other is None;

  @override
  int get hashCode => 0;

  @override
  String toString() => 'None';
}

/// Canonical instance of [None]. Implies no data.
const none = None();
