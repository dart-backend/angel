/// [values] as a list, which must not be empty: an empty list of roles or
/// permissions would let every user through, or none.
List<String> nonEmpty(Iterable<String> values, String name) {
  var list = values.toList();
  if (list.isEmpty) throw ArgumentError.value(values, name, 'is empty');
  return list;
}
