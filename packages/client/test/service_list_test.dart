import 'dart:convert';

import 'package:angel3_client/io.dart';
import 'package:angel3_client/base_angel_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// The items that a [ServiceList] takes for the same.
void main() {
  late Object? answer;
  late BaseAngelService<int, dynamic> service;

  setUp(() {
    service = BaseAngelService(
      MockClient((rq) async => http.Response('', 200)),
      _Client(
        MockClient((rq) async => http.Response(json.encode(answer), 200)),
      ),
      'http://h/items',
    );
  });

  Future<void> send(Object? value, Future<Object?> Function() request) async {
    answer = value;
    await request();
    await pumpEventQueue();
  }

  test('are not those without an id', () async {
    var list = ServiceList(service);
    var items = [
      {'n': 1},
      {'n': 2},
    ];
    await send(items, service.index);
    await send({'n': 3}, () => service.modify(1, {}));
    await send({'n': 3}, () => service.update(1, {}));
    await send({'n': 3}, () => service.remove(1));
    expect(list, items);
  });

  test('are those of the same id, of any type', () async {
    // The type of the ids of the service is int.
    var list = ServiceList(service);
    await send([
      {'id': '1'},
      {'id': '2'},
    ], service.index);
    await send({'id': '1', 'n': 1}, () => service.modify(1, {}));
    expect(list, [
      {'id': '1', 'n': 1},
      {'id': '2'},
    ]);
    await send({'id': '1'}, () => service.remove(1));
    expect(list, [
      {'id': '2'},
    ]);
  });

  test('that are not Maps are an error of onChange', () async {
    var list = ServiceList(service);
    var errors = <Object>[];
    list.onChange.listen((_) {}, onError: errors.add);
    await send(['a'], service.index);
    await send('b', () => service.modify(1, {}));
    await send('b', () => service.remove(1));
    expect(errors, [isUnsupportedError, isUnsupportedError]);
    expect(list, ['a']);
  });
}

class _Client extends BaseAngelClient {
  _Client(http.BaseClient client) : super(client, 'http://h');

  @override
  Stream<String> authenticateViaPopup(
    String url, {
    String eventName = 'token',
  }) => throw UnsupportedError('popup');
}
