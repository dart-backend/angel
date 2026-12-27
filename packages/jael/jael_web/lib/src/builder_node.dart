import 'dom_builder.dart';
import 'dom_node.dart';

/// A [DomNode] that writes itself to a [DomBuilder].
abstract class BuilderNode extends DomNode {
  /// Writes this node to [dom], and returns the element, if it opened one.
  DomBuilderElement<T>? build<T>(DomBuilder<T> dom);

  /// Cleans up before [el], which [build] returned, is removed.
  void destroy<T>(DomBuilderElement<T> el);
}

/// Creates an element called [tagName], with attributes and children.
DomNode h(
  String tagName, [
  Map<String, dynamic> props = const {},
  Iterable<DomNode> children = const [],
]) {
  return _H(tagName, props, children);
}

/// Creates a text of [value].
DomNode text(String value) => _Text(value);

class _Text extends BuilderNode {
  final String text;

  _Text(this.text);

  @override
  DomBuilderElement<T>? build<T>(DomBuilder<T> dom) {
    dom.text(text);
    // TODO: implement build
    return null;
  }

  @override
  void destroy<T>(DomBuilderElement<T> el) {
    // TODO: implement destroy
  }
}

class _H extends BuilderNode {
  final String tagName;
  final Map<String, dynamic> props;
  final Iterable<DomNode> children;

  _H(this.tagName, this.props, this.children);

  @override
  DomBuilderElement<T>? build<T>(DomBuilder<T> dom) {
    // TODO: implement build
    return null;
  }

  @override
  void destroy<T>(DomBuilderElement<T> el) {
    // TODO: implement destroy
  }
}
