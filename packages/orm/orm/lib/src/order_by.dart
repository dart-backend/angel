import 'identifier.dart';

/// A column that a query sorts its rows by.
class OrderBy {
  /// The name of the column.
  final String key;

  /// Whether the greatest value comes first.
  final bool descending;

  /// Sorts by the column [key], the smallest value first unless [descending] is
  /// `true`.
  const OrderBy(this.key, {this.descending = false});

  /// The column and its order, such as `name ASC`.
  ///
  /// Throws an [ArgumentError] if [key] is not a plain column name.
  String compile() {
    checkIdentifier(key, 'key', 'ORDER BY column');
    return descending ? '$key DESC' : '$key ASC';
  }
}
