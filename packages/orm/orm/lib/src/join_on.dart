import 'builder.dart';

/// The two columns that a join compares.
class JoinOn {
  /// The first column.
  final SqlExpressionBuilder key;

  /// The column that [key] is compared with.
  final SqlExpressionBuilder value;

  /// Creates a pair of [key] and [value].
  JoinOn(this.key, this.value);
}
