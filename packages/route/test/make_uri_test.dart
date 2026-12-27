import 'package:angel3_route/angel3_route.dart';
import 'package:test/test.dart';

void main() {
  String uriOf(String path, Map<String, dynamic> params) =>
      Router<String>().get(path, 'h').makeUri(params);

  test('replaces parameters', () {
    expect(uriOf('/users/:id/posts', {'id': 5}), 'users/5/posts');
    expect(uriOf('/users/:id([0-9]+)', {'id': 5}), 'users/5');
  });

  test('replaces typed parameters', () {
    expect(uriOf('/users/int:id', {'id': 5}), 'users/5');
    expect(uriOf('/at/double:x/num:y', {'x': 1.5, 'y': 2}), 'at/1.5/2');
    expect(uriOf('/users/int:id([0-9]+)/posts', {'id': 5}), 'users/5/posts');
  });

  test('keeps the text around a parameter', () {
    expect(uriOf('/files/file-:id.json', {'id': 7}), 'files/file-7.json');
    expect(uriOf(r'/files/a+:id.b', {'id': 7}), 'files/a+7.b');
  });

  test('leaves out an optional parameter that is missing', () {
    expect(uriOf('/users/:id?', {}), 'users');
    expect(uriOf('/users/:id?', {'id': 5}), 'users/5');
    expect(uriOf('/:lang?/about', {}), 'about');
  });

  test('throws if a parameter is missing', () {
    expect(() => uriOf('/users/:id', {}), throwsArgumentError);
    expect(() => uriOf('/users/int:id', {}), throwsArgumentError);
  });

  test('makes a path that the route matches', () {
    for (var path in [
      '/users/:id',
      '/users/int:id',
      '/files/file-:id.json',
      '/v/:id([0-9]+)x',
      '/users/:id?',
    ]) {
      var router = Router<String>();
      var route = router.get(path, 'h');
      var results = router.resolveAbsolute('/${route.makeUri({'id': 7})}');
      expect(results, isNotEmpty, reason: path);
      expect('${results.first.allParams['id']}', '7', reason: path);
    }
  });

  test('navigate gives the value of a typed parameter', () {
    var router = Router<String>()..get('/users/int:id', 'h');
    expect(
      router.navigate([
        'users/1',
        {'id': 5},
      ]),
      '/users/5',
    );
  });
}
