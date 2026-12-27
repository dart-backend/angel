import 'dom_node.dart';

/// A part of a page that renders itself from its [state].
abstract class Component<State> extends DomNode {
  /// What the component is rendered from.
  late State state;

  /// The nodes that show the component.
  DomNode render();

  /// Called after the component was added to the page.
  void afterMount() {}

  /// Called before the component is removed from the page.
  void beforeDestroy() {}

  /// Changes the state to [newState].
  ///
  /// It does nothing by default.
  void setState(State newState) {}
}
