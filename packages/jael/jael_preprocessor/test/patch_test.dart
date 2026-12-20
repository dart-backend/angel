import 'dart:async';

import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:jael3/jael3.dart' as jael;
import 'package:jael3_preprocessor/jael3_preprocessor.dart' as jael;
import 'package:test/test.dart';

void main() {
  final Directory directory = MemoryFileSystem().currentDirectory;
  final original = jael.parseDocument('<b>original</b>')!;
  final other = jael.parseDocument('<i>other</i>')!;

  Future<jael.Document?> patch(jael.Patcher patcher) =>
      jael.resolve(original, directory, patch: [patcher]);

  test('returns the nullable document it is given', () async {
    var result = await jael.resolve(
      original,
      directory,
      // In the list, as its type is then inferred from that of `patch`.
      patch: [
        (document, directory, onError) {
          return document;
        },
      ],
    );
    expect(result?.root.tagName.name, 'b');
  });

  test('returns a document', () async {
    expect(await patch((_, _, _) => other), same(other));
  });

  test('returns a future', () async {
    expect(await patch((_, _, _) async => other), same(other));
    expect(
      await patch((document, _, _) async => document),
      isA<jael.Document>(),
    );
  });

  test('returns null', () async {
    expect(await patch((_, _, _) => null), isNull);
    expect(await patch((_, _, _) async => null), isNull);
  });

  test('is a function of the type before 10.1.1', () async {
    FutureOr<jael.Document>? old(
      jael.Document? document,
      Directory directory,
      void Function(jael.JaelError error)? onError,
    ) => other;
    expect(await patch(old), same(other));
  });

  test('each gets the result of the one before', () async {
    var seen = <jael.Document?>[];
    var result = await jael.resolve(
      original,
      directory,
      patch: [
        (_, _, _) => other,
        (document, _, _) {
          seen.add(document);
          return document;
        },
      ],
    );
    expect(seen.single, same(other));
    expect(result, same(other));
  });
}
