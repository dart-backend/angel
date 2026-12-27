import 'query_values.dart';

/// A [QueryValues] implementation that simply writes to a [Map].
class MapQueryValues extends QueryValues {
  /// The values, by column name.
  final Map<String, dynamic> values = {};

  @override
  Map<String, dynamic> toMap() => values;
}
