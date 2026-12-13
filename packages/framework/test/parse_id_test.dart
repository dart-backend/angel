import 'package:angel3_framework/angel3_framework.dart';
import 'package:test/test.dart';

void main() {
  test('null', () {
    expect(Service.parseId('null'), 'null');
    expect(Service.parseId(null), 'null');
  });

  test('String', () {
    expect(Service.parseId('23'), '23');
  });

  test('int', () {
    expect(Service.parseId<int>('23'), 23);
  });

  test('double', () {
    expect(Service.parseId<double>('23.4'), 23.4);
  });

  test('num', () {
    expect(Service.parseId<num>('23.4'), 23.4);
  });

  test('bool', () {
    expect(Service.parseId<bool>('true'), true);
    expect(Service.parseId<bool>(true), true);
    expect(Service.parseId<bool>('false'), false);
    expect(Service.parseId<bool>(false), false);
    expect(() => Service.parseId<bool>('hmm'), throwsFormatException);
  });

  test('passes through a value of another Id type', () {
    var date = DateTime(2026);
    expect(Service.parseId<DateTime>(date), same(date));
  });

  test('throws a FormatException that is a 400 for an id that is not one', () {
    for (var parse in <Object? Function()>[
      () => Service.parseId<int>('abc'),
      () => Service.parseId<int>(null),
      () => Service.parseId<double>('abc'),
      () => Service.parseId<num>('abc'),
      () => Service.parseId<bool>('hmm'),
      () => Service.parseId<DateTime>('abc'),
    ]) {
      expect(
        parse,
        throwsA(
          isA<FormatException>().having(
            (e) => (e as AngelHttpException).statusCode,
            'statusCode',
            400,
          ),
        ),
      );
    }
  });

  test('throws FormatException for a value it cannot turn into the type', () {
    expect(() => Service.parseId<DateTime>('abc'), throwsFormatException);
  });
}
