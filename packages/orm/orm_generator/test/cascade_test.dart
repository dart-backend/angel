import 'package:angel3_orm_generator/angel3_orm_generator.dart';
import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:test/test.dart';

/// The warnings and errors, and the generated migrations, of the models
/// [source].
Future<(List<String>, String)> migrationOf(String source) async {
  var readerWriter = TestReaderWriter(rootPackage: 'a');
  await readerWriter.testing.loadIsolateSources();
  var errors = <String>[];
  await testBuilder(
    migrationBuilder(BuilderOptions.empty),
    {
      'a|lib/model.dart':
          '''
import 'package:angel3_migration/angel3_migration.dart';
import 'package:angel3_orm/angel3_orm.dart';
import 'package:angel3_serialize/angel3_serialize.dart';
part 'model.g.dart';
$source
''',
    },
    rootPackage: 'a',
    readerWriter: readerWriter,
    onLog: (log) {
      if (log.level.value >= 900) errors.add(log.message);
    },
  );
  var output = AssetId(
    'a',
    '.dart_tool/build/generated/a/lib/model.angel3_migration.g.part',
  );
  return (
    errors,
    readerWriter.testing.exists(output)
        ? readerWriter.testing.readString(output)
        : '',
  );
}

/// An author with books, whose relation to them is [relation], and a book with
/// [bookFields].
String library(String relation, String bookFields) =>
    '''
@serializable
@orm
abstract class AuthorEntity extends Model {
  $relation
}

@serializable
@orm
abstract class BookEntity extends Model {
  String? get title;

  $bookFields
}
''';

/// The references to [table], with what follows them, in [migrations].
List<String> referencesTo(String table, String migrations) => [
  for (var m in RegExp(
    "references\\(\\s*'$table',\\s*'id',?\\s*\\)([^;]*);",
  ).allMatches(migrations))
    m[1]!.replaceAll(RegExp(r'\s'), ''),
];

void main() {
  const author = '@belongsTo\n  AuthorEntity? get author;';

  for (var (kind, relation) in [
    (
      'HasMany',
      '@HasMany(cascadeOnDelete: true)\n  List<BookEntity> get books;',
    ),
    ('HasOne', '@HasOne(cascadeOnDelete: true)\n  BookEntity? get book;'),
  ]) {
    test('of a $kind cascades to the rows that refer to it', () async {
      var (errors, migrations) = await migrationOf(library(relation, author));
      expect(errors, isEmpty);
      expect(referencesTo('authors', migrations), ['.onDeleteCascade()']);
    });
  }

  test('without it, nothing cascades', () async {
    var (errors, migrations) = await migrationOf(
      library('@hasMany\n  List<BookEntity> get books;', author),
    );
    expect(errors, isEmpty);
    expect(referencesTo('authors', migrations), ['']);
  });

  test('cascades by its own key only', () async {
    var (errors, migrations) = await migrationOf(
      library(
        "@HasMany(foreignKey: 'editor_id', cascadeOnDelete: true)\n"
            '  List<BookEntity> get edited;',
        '$author\n\n  @belongsTo\n  AuthorEntity? get editor;',
      ),
    );
    expect(errors, isEmpty);
    expect(referencesTo('authors', migrations), ['', '.onDeleteCascade()']);
  });

  test('cascades from a model to itself', () async {
    var (errors, migrations) = await migrationOf('''
@serializable
@orm
abstract class PageEntity extends Model {
  @HasMany(foreignKey: 'parent_id', cascadeOnDelete: true)
  List<PageEntity> get children;

  @belongsTo
  PageEntity? get parent;
}
''');
    expect(errors, isEmpty);
    expect(referencesTo('pages', migrations), ['.onDeleteCascade()']);
  });

  test('of a ManyToMany cascades to the pivot, on its side only', () async {
    var (errors, migrations) = await migrationOf('''
@serializable
@orm
abstract class MemberEntity extends Model {
  @ManyToMany(MemberBadgeEntity, cascadeOnDelete: true)
  List<BadgeEntity> get badges;
}

@serializable
@orm
abstract class BadgeEntity extends Model {
  @ManyToMany(MemberBadgeEntity)
  List<MemberEntity> get members;
}

@serializable
@orm
abstract class MemberBadgeEntity {
  @belongsTo
  MemberEntity? get member;

  @belongsTo
  BadgeEntity? get badge;
}
''');
    expect(errors, isEmpty);
    expect(referencesTo('members', migrations), ['.onDeleteCascade()']);
    expect(referencesTo('badges', migrations), ['']);
  });

  test('warns if no @BelongsTo refers to the model', () async {
    var (errors, _) = await migrationOf(
      library(
        '@HasMany(cascadeOnDelete: true)\n  List<BookEntity> get books;',
        'int? get authorId;',
      ),
    );
    expect(errors.single, contains('AuthorEntity.books'));
    expect(errors.single, contains('@BelongsTo'));
  });
}
