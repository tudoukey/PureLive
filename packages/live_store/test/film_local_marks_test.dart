import 'dart:io';

import 'package:live_store/live_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('a fresh store has the film marks table at schema 9', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    expect(store.database.schemaVersion, 11);
    expect(StoreTables.filmLocalMarks, 'film_local_marks');
    await store.database.run(
      'INSERT INTO film_local_marks (kind, platform, item_id, payload, at) VALUES (?, ?, ?, ?, ?)',
      ['follow', 'renren', 'd1', '{"title":"Fixture"}', 1],
    );
    final rows = await store.database.rows(
      "SELECT payload FROM film_local_marks WHERE kind = 'follow' AND platform = 'renren'",
    );
    expect(rows.single.read<String>('payload'), '{"title":"Fixture"}');
  });

  test('schema7 upgrade preserves existing data and creates only the film marks table', () async {
    final dir = await Directory.systemTemp.createTemp('swipeworld-film-migration-');
    addTearDown(() => dir.delete(recursive: true));
    var store = await LiveStore.open(dir, cipher: const FakeCipher());
    await store.database.run(
      'INSERT INTO overseas_local_marks (kind, platform, item_id, payload, at) VALUES (?, ?, ?, ?, ?)',
      ['collect', 'youtube', 'v1', '{"title":"Kept"}', 1],
    );
    await store.close();
    final path = p.join(dir.path, LiveStore.fileName);
    sqlite3.sqlite3.open(path)
      ..execute('DROP TABLE film_local_marks')
      ..execute('PRAGMA user_version = 7')
      ..close();
    final retained = await File(path).copy(p.join(dir.path, 'retained-schema7.db'));
    final before = await retained.readAsBytes();
    store = await LiveStore.open(dir, cipher: const FakeCipher());
    addTearDown(store.close);
    expect(store.database.schemaVersion, 11);
    expect((await store.database.rows('PRAGMA user_version')).single.read<int>('user_version'), 11);
    final kept = await store.database.rows('SELECT payload FROM overseas_local_marks');
    expect(kept.single.read<String>('payload'), '{"title":"Kept"}');
    expect(await store.database.rows('SELECT * FROM film_local_marks'), isEmpty);
    expect(await retained.readAsBytes(), before);
  });
}
