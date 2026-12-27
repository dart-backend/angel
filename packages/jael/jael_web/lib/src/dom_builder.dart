/// Builds the contents of an element, whose finished form is a [T].
abstract class DomBuilder<T> {
  /// Adds an element called [tagName], which the function given fills in.
  DomBuilderElement<T> append(
    String tagName,
    void Function(DomBuilderElement<T>) f,
  );

  /// Adds the text [value].
  void text(String value);
}

/// Builds an element, with its attributes and contents.
abstract class DomBuilderElement<T> extends DomBuilder<T> {
  /// Sets the attribute [name] to [value], or without a value if it is not
  /// given.
  void attr(String name, [String? value]);

  /// Sets each attribute of [map].
  void attrs(Map<String, String> map);

  /// Finishes the element, and returns it.
  T close();
}
