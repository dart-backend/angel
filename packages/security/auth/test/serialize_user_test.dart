import 'package:angel3_auth/angel3_auth.dart';
import 'package:test/test.dart';

class _User {
  final String id;
  _User(this.id);
}

void main() {
  // Held as an `AngelAuth<dynamic>`, as of `container.make<AngelAuth>()`.
  AngelAuth auth = AngelAuth<_User>(
    serializer: (u) => u.id,
    deserializer: (id) => _User(id),
  );

  test('serializer cannot be read through AngelAuth<dynamic>', () {
    expect(() => auth.serializer, throwsA(isA<TypeError>()));
  });

  test('serializeUser gives the ID of a user', () async {
    expect(await auth.serializeUser(_User('a')), 'a');
  });

  test('serializeUser of another type throws a TypeError', () {
    expect(() => auth.serializeUser('a'), throwsA(isA<TypeError>()));
  });
}
