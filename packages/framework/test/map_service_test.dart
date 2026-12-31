import 'dart:convert';

import 'package:angel3_framework/angel3_framework.dart';
import 'package:angel3_framework/http.dart';
import 'package:angel3_mock_request/angel3_mock_request.dart';
import 'package:test/test.dart';

void main() {
  late MapService service;

  setUp(() async {
    service = MapService();
    for (var (text, done, rank) in [
      ('b', false, 2),
      ('a', true, 3),
      ('c', false, 1),
    ]) {
      await service.create({'text': text, 'done': done, 'rank': rank});
    }
  });

  List<Object?> texts(List<Map<String, dynamic>> items) =>
      items.map((i) => i['text']).toList();

  group('index', () {
    test('does not use special query keys as filters', () async {
      var result = await service.index({
        'query': {r'$sort': 'text', 'page': '1', 'token': 'x'},
      });
      expect(result, hasLength(3));
    });

    test(r'applies $limit from the query or params', () async {
      expect(
        await service.index({
          'query': {r'$limit': '2'},
        }),
        hasLength(2),
      );
      expect(await service.index({r'$limit': 1}), hasLength(1));
      expect(
        await service.index({
          'query': {r'$limit': '10'},
        }),
        hasLength(3),
      );
    });

    test(r'rejects an invalid $limit', () {
      expect(
        () => service.index({
          'query': {r'$limit': '-1'},
        }),
        throwsA(
          isA<AngelHttpException>().having((e) => e.statusCode, 'status', 400),
        ),
      );
    });

    test(r'sorts ascending by a field name', () async {
      var result = await service.index({
        'query': {r'$sort': 'text'},
      });
      expect(texts(result), ['a', 'b', 'c']);
    });

    test(r'sorts by a map of fields to 1 / -1', () async {
      var result = await service.index({
        r'$sort': {'rank': -1},
      });
      expect(texts(result), ['a', 'b', 'c']);

      result = await service.index({
        r'$sort': {'done': 1, 'rank': '-1'},
      });
      expect(texts(result), ['b', 'c', 'a']);
    });

    test(r'sorts missing values last, keeping ties stable', () async {
      await service.create({'text': 'no rank'});
      var result = await service.index({r'$sort': 'rank'});
      expect(texts(result), ['c', 'b', 'a', 'no rank']);

      result = await service.index({r'$sort': 'done'});
      expect(texts(result), ['b', 'c', 'a', 'no rank']);
    });

    test(r'sorts missing values last when descending too', () async {
      await service.create({'text': 'no rank'});
      var result = await service.index({
        r'$sort': {'rank': -1},
      });
      expect(texts(result), ['a', 'b', 'c', 'no rank']);
    });

    test(r'combines filter, $sort and $limit', () async {
      var result = await service.index({
        'query': {'done': 'false', r'$sort': 'text', r'$limit': '1'},
      });
      expect(texts(result), ['b']);
    });

    test('matches string query values against other types', () async {
      expect(
        texts(
          await service.index({
            'query': {'done': 'true'},
          }),
        ),
        ['a'],
      );
      expect(
        texts(
          await service.index({
            'query': {'rank': '1'},
          }),
        ),
        ['c'],
      );
      expect(
        texts(
          await service.index({
            'query': {'done': true},
          }),
        ),
        ['a'],
      );
    });

    test('ignores the query when allowQuery is false', () async {
      var closed = MapService(allowQuery: false);
      await closed.create({'text': 'x'});
      await closed.create({'text': 'y'});
      var result = await closed.index({
        'query': {'text': 'y', r'$limit': '1'},
      });
      expect(result, hasLength(2));
    });

    test('returns a copy of the items', () async {
      var result = await service.index();
      result.clear();
      expect(service.items, hasLength(3));
    });
  });

  group('indexQueryParameters', () {
    test(r'are $sort and $limit', () {
      expect(MapService(), isA<DocumentedService>());
      expect(MapService().errorResponses, isEmpty);
      expect(MapService().indexQueryParameters.keys, [r'$sort', r'$limit']);
      expect(MapService().indexQueryParameters[r'$limit'], {
        'type': 'integer',
        'minimum': 0,
        'description': 'The most items to give',
      });
    });

    test('are none if allowQuery is false', () {
      expect(MapService(allowQuery: false).indexQueryParameters, isEmpty);
    });
  });

  group('nested values', () {
    test('keep their types', () async {
      var created = await service.create({
        'tags': <String>['a'],
        'items': <Map<String, String>>[
          {'a': 'b'},
        ],
        'headers': <String, String>{'x': 'y'},
      });
      var read = await service.read(created['id']);
      expect(read['tags'], isA<List<String>>());
      expect(read['items'], isA<List<Map<String, String>>>());
      expect(read['headers'], isA<Map<String, String>>());
    });
  });

  group('returned records', () {
    test('are copies of the stored records', () async {
      (await service.read('0'))['text'] = 'changed';
      (await service.index()).first['text'] = 'changed';
      (await service.create({'text': 'd'}))['text'] = 'changed';
      (await service.modify('1', {}))['text'] = 'changed';
      (await service.update('2', {'text': 'c'}))['text'] = 'changed';
      expect(texts(service.items), isNot(contains('changed')));
    });
  });

  group('concurrent writes to one record', () {
    test('all succeed with modify', () async {
      await Future.wait([
        service.modify('0', {'x': 1}),
        service.modify('0', {'y': 2}),
      ]);
      var record = await service.read('0');
      expect(record['x'], 1);
      expect(record['y'], 2);
    });

    test('all succeed with update', () async {
      await Future.wait([
        service.update('0', {'text': 'x'}),
        service.update('0', {'text': 'y'}),
      ]);
      expect(service.items, hasLength(3));
      expect((await service.read('0'))['text'], 'y');
    });
  });

  group('modify (PATCH) ids', () {
    test('cannot change the id or created_at', () async {
      var before = await service.read('0');
      var result = await service.modify('0', {'id': '1', 'created_at': 'then'});
      expect(result['id'], '0');
      expect(result['created_at'], before['created_at']);
      expect(service.items.where((i) => i['id'] == '1'), hasLength(1));
    });
  });

  group('ids without auto ids', () {
    test('match by their string form', () async {
      var plain = MapService(autoIdAndDateFields: false);
      await plain.create({'id': 1, 'text': 'a'});
      expect((await plain.read('1'))['text'], 'a');
      expect((await plain.modify('1', {'text': 'b'}))['text'], 'b');
      expect((await plain.remove('1'))['text'], 'b');
    });
  });

  group('update (PUT) without auto ids', () {
    test('keeps the record findable', () async {
      var plain = MapService(autoIdAndDateFields: false);
      await plain.update('1', {'id': '1', 'text': 'a'});
      await plain.update('1', {'text': 'b'});
      expect((await plain.read('1'))['text'], 'b');
    });
  });

  group('an id of the data, without auto ids,', () {
    late MapService plain;
    setUp(() async {
      plain = MapService(autoIdAndDateFields: false);
      await plain.create({'id': '1', 'text': 'a'});
      await plain.create({'id': 2, 'text': 'b'});
    });

    test('does not change that of a record', () async {
      expect(await plain.modify('1', {'id': '2'}), {'id': '1', 'text': 'a'});
      expect(await plain.update('1', {'id': '2', 'text': 'c'}), {
        'id': '1',
        'text': 'c',
      });
      // Which keeps its type.
      expect((await plain.modify('2', {'id': '2'}))['id'], 2);
      expect((await plain.read('2'))['text'], 'b');
    });

    test('is not that of a new record at another', () async {
      for (var i = 0; i < 2; i++) {
        expect((await plain.update('9', {'id': '1', 'text': 'z'}))['id'], '9');
      }
      expect([for (var item in plain.items) item['id']], ['1', 2, '9']);
    });
  });

  group('modify (PATCH)', () {
    test('a missing id is a 404 and creates nothing', () async {
      await expectLater(
        service.modify('99', {'text': 'z'}),
        throwsA(
          isA<AngelHttpException>().having((e) => e.statusCode, 'status', 404),
        ),
      );
      expect(service.items, hasLength(3));
    });

    test('merges into an existing record', () async {
      var result = await service.modify('0', {'text': 'B'});
      expect(result['text'], 'B');
      expect(result['rank'], 2);
    });
  });

  group('update (PUT)', () {
    test('keeps the record in its place', () async {
      var a = service.items.firstWhere((i) => i['text'] == 'a');
      await service.update(a['id'], {'text': 'A', 'done': true, 'rank': 3});
      expect(texts(await service.index()), ['b', 'A', 'c']);
    });

    test('a missing id creates the record at that id', () async {
      var result = await service.update('custom', {'text': 'z'});
      expect(result['id'], 'custom');
      expect(result['created_at'], isNotNull);
      expect((await service.read('custom'))['text'], 'z');
    });

    test('new ids skip ids created by update', () async {
      await service.update('3', {'text': 'taken'});
      var created = await service.create({'text': 'next'});
      expect(created['id'], isNot('3'));
    });

    test('adds no created_at the record did not have', () async {
      service.items.add({'id': 'raw', 'text': 'r'});
      var result = await service.update('raw', {'text': 's'});
      expect(result.containsKey('created_at'), isFalse);
      expect(result['updated_at'], isNotNull);
    });

    test('keeps the client id when autoIdAndDateFields is off', () async {
      var plain = MapService(autoIdAndDateFields: false);
      var kept = await plain.update('1', {'id': 1, 'text': 'z'});
      expect(kept, {'id': 1, 'text': 'z'});

      var filled = await plain.update('2', {'text': 'y'});
      expect(filled, {'text': 'y', 'id': '2'});
    });

    test('rejects a "null" id', () {
      expect(
        () => service.update('null', {'text': 'z'}),
        throwsA(
          isA<AngelHttpException>().having((e) => e.statusCode, 'status', 400),
        ),
      );
    });
  });

  group('over REST', () {
    late AngelHttp http;

    setUp(() {
      var app = Angel()..use('/todos', service);
      http = AngelHttp(app);
    });

    Future<(int, dynamic)> send(
      String method,
      String url, [
      Object? body,
    ]) async {
      var rq = MockHttpRequest(method, Uri.parse(url))
        ..headers.set('accept', 'application/json');
      if (body != null) {
        rq
          ..headers.set('content-type', 'application/json')
          ..write(json.encode(body));
      }
      await rq.close();
      await http.handleRequest(rq);
      var text = await rq.response.transform(utf8.decoder).join();
      return (rq.response.statusCode, json.decode(text));
    }

    test(r'GET applies $sort and $limit', () async {
      var (status, body) = await send('GET', r'/todos?$sort=text&$limit=2');
      expect(status, 200);
      expect((body as List).map((i) => i['text']), ['a', 'b']);
    });

    test('PATCH on a missing id is a 404', () async {
      var (status, _) = await send('PATCH', '/todos/99', {'text': 'z'});
      expect(status, 404);
    });

    test('PUT on a missing id creates it there', () async {
      var (status, body) = await send('PUT', '/todos/abc', {'text': 'z'});
      expect(status, 200);
      expect(body['id'], 'abc');
    });
  });

  group('a service made by map, over REST,', () {
    late bool decoderFails;
    late AngelHttp http;

    setUp(() {
      decoderFails = false;
      var mapped = service.map<_Todo>(
        _Todo.fromMap,
        (todo) => decoderFails
            ? throw FormatException('A bug of the app.')
            : {'text': todo.text},
      );
      http = AngelHttp(Angel()..use('/todos', mapped));
    });

    Future<(int, String)> send(
      String method,
      String url, [
      Object? body,
    ]) async {
      var rq = MockHttpRequest(method, Uri.parse(url))
        ..headers.set('accept', 'application/json');
      if (body != null) {
        rq
          ..headers.set('content-type', 'application/json')
          ..write(json.encode(body));
      }
      await rq.close();
      await http.handleRequest(rq);
      return (
        rq.response.statusCode,
        await rq.response.transform(utf8.decoder).join(),
      );
    }

    for (var (method, path) in [
      ('POST', '/todos'),
      ('POST', '/todos/0'),
      ('PUT', '/todos/0'),
      ('PATCH', '/todos/0'),
    ]) {
      test('answers $method $path of a body it cannot convert with a 400 '
          'that tells why', () async {
        var (status, body) = await send(method, path, {'done': true});
        expect(status, 400);
        expect(body, contains('Invalid request body: Missing required field'));
        expect(texts(await service.index()), ['b', 'a', 'c']);
      });
    }

    test('takes a body it can convert', () async {
      var (status, body) = await send('POST', '/todos', {'text': 'z'});
      expect(status, 201);
      expect(json.decode(body), {'text': 'z'});
    });

    test('answers a stored record it cannot convert with a 500', () async {
      await service.create({'done': true});
      expect((await send('GET', '/todos')).$1, 500);
      expect((await send('GET', '/todos/3')).$1, 500);
    });

    test('answers a decoder that fails with a 500', () async {
      decoderFails = true;
      expect((await send('POST', '/todos', {'text': 'z'})).$1, 500);
    });
  });
}

class _Todo {
  final String text;

  _Todo(this.text);

  /// Fails as a generated serializer does.
  factory _Todo.fromMap(Map<String, dynamic> map) => switch (map['text']) {
    String text => _Todo(text),
    _ => throw FormatException("Missing required field 'text' on Todo."),
  };

  Map<String, dynamic> toJson() => {'text': text};
}
