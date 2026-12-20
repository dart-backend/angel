import 'package:angel3_serialize/angel3_serialize.dart';

part 'main.g.dart';

void main() {
  var todo = TodoSerializer.fromMap({
    'text': 'Clean your room',
    'completed': false,
  });
  print(todo.copyWith(completed: true).toJson());
}

@serializable
class TodoEntity {
  String? text;
  bool? completed;
}
