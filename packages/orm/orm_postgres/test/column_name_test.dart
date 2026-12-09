import 'package:angel3_migration_runner/angel3_migration_runner.dart';
import 'package:angel3_orm/angel3_orm.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'common.dart';
import 'models/book.dart';

/// `Author.publisher` is `@Column(name: "pub")`: its column is `pub`, in the
/// table and in every query, while the model keeps its field's name.
void main() {
  late Connection conn;
  late QueryExecutor executor;
  late MigrationRunner runner;

  setUp(() async {
    conn = await openPgConnection();
    executor = await createExecutor(conn);
    runner = await createTables(conn, [AuthorMigration(), BookMigration()]);
  });

  tearDown(() async {
    await dropTables(runner);
    if (conn.isOpen) await conn.close();
  });

  test('the migration names the column as @Column does', () async {
    var result = await conn.execute(
      "SELECT column_name FROM information_schema.columns "
      "WHERE table_name = 'authors' ORDER BY column_name",
    );
    var columns = [for (var row in result) row[0]];
    expect(columns, contains('pub'));
    expect(columns, isNot(contains('publisher')));
  });

  test('inserts, reads, filters and updates the column', () async {
    var insert = AuthorQuery()
      ..values.name = 'J.K. Rowling'
      ..values.publisher = 'Bloomsbury';
    var author = (await insert.insert(executor)).value;
    expect(author.publisher, 'Bloomsbury');

    var stored = await conn.execute(
      Sql.named('SELECT pub FROM authors WHERE id = @id'),
      parameters: {'id': int.parse(author.id!)},
    );
    expect(stored.single[0], 'Bloomsbury');

    var byPublisher = AuthorQuery()..where!.publisher.equals('Bloomsbury');
    var found = await byPublisher.getOne(executor);
    expect(found.value.id, author.id);
    expect(found.value.publisher, 'Bloomsbury');

    var update = AuthorQuery()
      ..where!.id.equals(int.parse(author.id!))
      ..values.publisher = 'Scholastic';
    var updated = await update.updateOne(executor);
    expect(updated.value.publisher, 'Scholastic');
  });

  test('a joined author reads the column', () async {
    var author =
        (await (AuthorQuery()
                  ..values.name = 'J.K. Rowling'
                  ..values.publisher = 'Bloomsbury')
                .insert(executor))
            .value;
    await (BookQuery()
          ..values.authorId = int.parse(author.id!)
          ..values.partnerAuthorId = int.parse(author.id!)
          ..values.name = 'Deathly Hallows')
        .insert(executor);

    var book = (await BookQuery().getOne(executor)).value;
    expect(book.author!.publisher, 'Bloomsbury');
  });

  test('the model\'s JSON keeps the field\'s name', () {
    var json = AuthorSerializer.toMap(
      Author(name: 'J.K. Rowling', publisher: 'Bloomsbury'),
    );
    expect(json['publisher'], 'Bloomsbury');
    expect(json.containsKey('pub'), isFalse);
  });
}
