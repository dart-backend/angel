import 'package:angel3_serialize/angel3_serialize.dart';

/// `dart run build_runner build`, with `angel3_serialize_generator`, generates
/// `Todo` and `TodoSerializer` of this class, in a `part` of its file. The
/// example of that package runs the generated code.
@serializable
abstract class TodoEntity {
  String? get text;

  bool? get completed;
}

/// Prints the settings that the generator reads from the annotation.
void main() {
  print('autoSnakeCaseNames: ${serializable.autoSnakeCaseNames}');
  print('serializers: ${serializable.serializers}');
}
