import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/shared/vod_history/vod_history.dart';
import 'package:swipe_world/shared/vod_history/vod_history_page.dart';

import '../../support.dart';

/// Seeds one history/progress row per source, newest last by `at`
/// steps, plus follow/collect/config rows that must never appear.
Future<void> _seed(StoreDatabase db) async {
  Future<void> run(String sql, List<Object?> args) => db.run(sql, args);
  String payload(Map<String, Object?> map) => jsonEncode(map);

  await run('INSERT INTO douyin_local_marks (kind, video_id, payload, at) VALUES (?, ?, ?, ?)', [
    'history',
    'dy1',
    payload({'desc': '抖音一条', 'author': '作者甲', 'cover': '', 'durationMs': 15000}),
    1000,
  ]);
  await run('INSERT INTO douyin_local_marks (kind, video_id, payload, at) VALUES (?, ?, ?, ?)', [
    'collect',
    'dy2',
    payload({'desc': '收藏不算历史'}),
    9000,
  ]);
  await run('INSERT INTO hongguo_local_marks (kind, series_id, payload, at) VALUES (?, ?, ?, ?)', [
    'progress',
    'hg1',
    payload({'id': 'hg1', 'title': '红果一剧', 'coverUrl': '', 'episodeCount': 80, 'episodeIndex': 12}),
    2000,
  ]);
  await run('INSERT INTO hongguo_local_marks (kind, series_id, payload, at) VALUES (?, ?, ?, ?)', [
    'follow',
    'hg2',
    payload({'id': 'hg2', 'title': '追剧不算历史'}),
    9000,
  ]);
  await VodHistoryStore.recordBilibili(db, 'BV1fixture', {
    'title': 'B站一条',
    'cover': '',
    'author': 'UP主',
    'cid': 42,
    'partIndex': 3,
    'partTitle': '第三P',
    'positionMs': 90000,
    'durationMs': 180000,
  }, at: 3000);
  await VodHistoryStore.recordOverseas(db, 'tiktok', 'tt1', {
    'id': 'tt1',
    'username': 'someone',
    'title': 'TikTok一条',
    'cover': '',
    'durationMs': 20000,
  }, at: 4000);
  await VodHistoryStore.recordOverseas(db, 'youtube', 'yt1', {
    'id': 'yt1',
    'title': 'YouTube一条',
    'author': '频道',
    'authorId': 'UCfixture',
    'cover': '',
    'durationMs': 600000,
    'positionMs': 150000,
  }, at: 5000);
  await run('INSERT INTO film_local_marks (kind, platform, item_id, payload, at) VALUES (?, ?, ?, ?, ?)', [
    'progress',
    'renren',
    'rr1',
    payload({'id': 'rr1', 'title': '人人一剧', 'coverUrl': '', 'episodeIndex': 4, 'episodeNo': 5}),
    6000,
  ]);
  await run('INSERT INTO film_local_marks (kind, platform, item_id, payload, at) VALUES (?, ?, ?, ?, ?)', [
    'progress',
    'tvbox',
    'site1:tb1',
    payload({
      'siteKey': 'site1',
      'siteName': '站点',
      'id': 'tb1',
      'title': 'TVBox一剧',
      'coverUrl': '',
      'episodeIndex': 2,
      'routeFlag': '线路一',
    }),
    7000,
  ]);
  await run('INSERT INTO film_local_marks (kind, platform, item_id, payload, at) VALUES (?, ?, ?, ?, ?)', [
    'config',
    'tvbox',
    'source',
    payload({'url': 'https://example.invalid/sub.json'}),
    9000,
  ]);
  await run('INSERT INTO film_local_marks (kind, platform, item_id, payload, at) VALUES (?, ?, ?, ?, ?)', [
    'progress',
    'dongpian',
    'dp1',
    payload({'id': 'dp1', 'title': '懂片一剧', 'posterUrl': '', 'episodeIndex': 6, 'episodeNumber': 7}),
    8000,
  ]);
  await run(
    'INSERT INTO fanqie_shelf (book_id, payload, chapter_id, chapter_index, chapter_title, '
    'scroll_offset, on_shelf, added_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      'fq1',
      payload({'id': 'fq1', 'title': '番茄一书', 'author': '作者乙', 'coverUrl': '', 'chapterCount': 100}),
      'c50',
      49,
      '第五十章',
      120.0,
      1,
      500,
      9000,
    ],
  );
  // Shelved but never read: not history.
  await run('INSERT INTO fanqie_shelf (book_id, payload, on_shelf, added_at, updated_at) VALUES (?, ?, ?, ?, ?)', [
    'fq2',
    payload({'id': 'fq2', 'title': '只上架没读'}),
    1,
    500,
    9500,
  ]);
  // A corrupt payload row is skipped, never shown.
  await run('INSERT INTO douyin_local_marks (kind, video_id, payload, at) VALUES (?, ?, ?, ?)', [
    'history',
    'dy-broken',
    'not json',
    9900,
  ]);
}

void main() {
  late LiveStore store;
  setUp(() async => store = await LiveStore.memory(cipher: FakeCipher()));
  tearDown(() => store.close());

  test('aggregates all nine sources newest first, progress as recorded', () async {
    await _seed(store.database);
    final entries = await VodHistoryStore.list(store.database);
    expect(entries.map((e) => e.source), [
      VodHistorySource.fanqie,
      VodHistorySource.dongpian,
      VodHistorySource.tvbox,
      VodHistorySource.renren,
      VodHistorySource.youtube,
      VodHistorySource.tiktok,
      VodHistorySource.bilibili,
      VodHistorySource.hongguo,
      VodHistorySource.douyin,
    ]);
    final bySource = {for (final entry in entries) entry.source: entry};
    expect(bySource[VodHistorySource.hongguo]!.episodeIndex, 12);
    expect(bySource[VodHistorySource.hongguo]!.totalCount, 80);
    expect(bySource[VodHistorySource.bilibili]!.fraction, 0.5);
    expect(bySource[VodHistorySource.bilibili]!.episodeLabel, '第三P');
    expect(bySource[VodHistorySource.youtube]!.fraction, 0.25);
    expect(bySource[VodHistorySource.renren]!.episodeLabel, '5');
    expect(bySource[VodHistorySource.dongpian]!.episodeLabel, '7');
    expect(bySource[VodHistorySource.fanqie]!.chapterTitle, '第五十章');
    expect(bySource[VodHistorySource.fanqie]!.totalCount, 100);

    final onlyBili = await VodHistoryStore.list(store.database, source: VodHistorySource.bilibili);
    expect(onlyBili.single.itemId, 'BV1fixture');
  });

  test('delete removes only the history record, follows and shelf stay', () async {
    await _seed(store.database);
    final entries = await VodHistoryStore.list(store.database);
    for (final entry in entries) {
      await VodHistoryStore.delete(store.database, entry);
    }
    expect(await VodHistoryStore.list(store.database), isEmpty);
    // Collect/follow/config rows survive.
    expect(await store.database.rows("SELECT * FROM douyin_local_marks WHERE kind = 'collect'"), hasLength(1));
    expect(await store.database.rows("SELECT * FROM hongguo_local_marks WHERE kind = 'follow'"), hasLength(1));
    expect(await store.database.rows("SELECT * FROM film_local_marks WHERE kind = 'config'"), hasLength(1));
    // The shelved book stays on the shelf with its progress cleared.
    final shelf = await store.database.rows("SELECT on_shelf, chapter_index FROM fanqie_shelf WHERE book_id = 'fq1'");
    expect(shelf.single.read<int>('on_shelf'), 1);
    expect(shelf.single.read<int>('chapter_index'), -1);
  });

  test('clear by source and clear all', () async {
    await _seed(store.database);
    await VodHistoryStore.clear(store.database, source: VodHistorySource.tiktok);
    var entries = await VodHistoryStore.list(store.database);
    expect(entries.where((e) => e.source == VodHistorySource.tiktok), isEmpty);
    expect(entries, hasLength(8));
    await VodHistoryStore.clear(store.database);
    entries = await VodHistoryStore.list(store.database);
    expect(entries, isEmpty);
    // The never-read shelved book is untouched by clearing.
    expect(await store.database.rows("SELECT * FROM fanqie_shelf WHERE book_id = 'fq2'"), hasLength(1));
  });

  test('feed history prunes to the newest rows per source', () async {
    final db = store.database;
    for (var i = 0; i < VodHistoryStore.feedLimit + 5; i++) {
      await VodHistoryStore.recordDouyin(db, 'dy$i', {'desc': '第$i条'}, at: 1000 + i);
    }
    final entries = await VodHistoryStore.list(db, source: VodHistorySource.douyin);
    expect(entries, hasLength(VodHistoryStore.feedLimit));
    expect(entries.first.itemId, 'dy${VodHistoryStore.feedLimit + 4}');
    expect(entries.last.itemId, 'dy5');
  });

  testWidgets('page lists entries, filters by source, deletes and clears', (tester) async {
    await _seed(store.database);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [storeProvider.overrideWithValue(store)],
        child: const MaterialApp(home: VodHistoryPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('vod_history_title'), findsOneWidget);
    expect(find.text('番茄一书'), findsOneWidget);
    expect(find.textContaining('第五十章'), findsOneWidget);

    // Filter to Bilibili: only its entry shows.
    await tester.tap(find.byKey(const ValueKey('vod-history-chip-bilibili')));
    await tester.pump();
    expect(find.text('B站一条'), findsOneWidget);
    expect(find.text('番茄一书'), findsNothing);
    expect(find.textContaining('第三P'), findsOneWidget);

    // Clear the filtered source behind the confirmation dialog.
    await tester.tap(find.byKey(const ValueKey('vod-history-clear')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('vod_history_clear_source_confirm'), findsOneWidget);
    await tester.tap(find.text('vod_history_clear').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('vod_history_empty_source'), findsOneWidget);
    expect(await VodHistoryStore.list(store.database, source: VodHistorySource.bilibili), isEmpty);

    // Back to all: the other eight remain; delete one from its tile.
    await tester.tap(find.byKey(const ValueKey('vod-history-chip-all')));
    await tester.pump();
    expect(find.text('番茄一书'), findsOneWidget);
    final tile = find.byKey(const ValueKey('vod-history-fanqie-fq1'));
    await tester.tap(find.descendant(of: tile, matching: find.byTooltip('vod_history_delete')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('番茄一书'), findsNothing);
  });
}
