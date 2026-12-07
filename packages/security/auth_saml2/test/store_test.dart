import 'package:angel3_auth_saml2/angel3_auth_saml2.dart';
import 'package:test/test.dart';

import 'common.dart';

void main() {
  late DateTime clock;
  late MemorySaml2Store store;

  setUp(() {
    clock = now;
    store = MemorySaml2Store(maxEntries: 3, clock: () => clock);
  });

  DateTime inMinutes(int minutes) => now.add(Duration(minutes: minutes));

  test('accepts an assertion once, until it expires', () {
    expect(store.useAssertion('a', inMinutes(5)), isTrue);
    expect(store.useAssertion('a', inMinutes(5)), isFalse);
    clock = inMinutes(4);
    expect(store.useAssertion('a', inMinutes(5)), isFalse);
    clock = inMinutes(5);
    expect(store.useAssertion('a', inMinutes(10)), isTrue);
  });

  test('refuses new assertions when full, rather than forget one', () {
    for (final id in ['a', 'b', 'c']) {
      expect(store.useAssertion(id, inMinutes(5)), isTrue);
    }
    expect(
      () => store.useAssertion('d', inMinutes(5)),
      throwsA(isA<Saml2Exception>()),
    );
    // The first is still remembered.
    expect(store.useAssertion('a', inMinutes(5)), isFalse);
  });

  test('makes room as assertions expire, in any order', () {
    expect(store.useAssertion('late', inMinutes(9)), isTrue);
    expect(store.useAssertion('early', inMinutes(2)), isTrue);
    expect(store.useAssertion('middle', inMinutes(5)), isTrue);

    clock = inMinutes(3);
    expect(store.useAssertion('d', inMinutes(8)), isTrue);
    expect(
      () => store.useAssertion('e', inMinutes(8)),
      throwsA(isA<Saml2Exception>()),
    );
    expect(store.useAssertion('late', inMinutes(9)), isFalse);
  });
}
