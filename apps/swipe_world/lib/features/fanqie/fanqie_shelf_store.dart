import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:swipe_world/app/services.dart';

/// One row of `fanqie_shelf` (schema 9): a book's display metadata plus
/// its reading progress. Rows with [onShelf] false carry progress only.
class FanqieShelfEntry {
  /// Creates an entry.
  const new({
    required this.bookId,
    required this.payload,
    required this.chapterId,
    required this.chapterIndex,
    required this.chapterTitle,
    required this.scrollOffset,
    required this.onShelf,
    required this.addedAt,
    required this.updatedAt,
  });

  /// Book id.
  final String bookId;

  /// Display metadata (title, author, cover, ...), never credentials.
  final Map<String, Object?> payload;

  /// Last chapter opened, empty before the first.
  final String chapterId;

  /// Index of [chapterId] in the directory, -1 before the first.
  final int chapterIndex;

  /// Title of [chapterId].
  final String chapterTitle;

  /// Scroll offset inside [chapterId], in logical pixels.
  final double scrollOffset;

  /// Whether the book is on the shelf (false: progress only).
  final bool onShelf;

  /// When the row was created (epoch milliseconds).
  final int addedAt;

  /// When the row last changed (epoch milliseconds).
  final int updatedAt;

  /// Whether a chapter was opened before (resume is possible).
  bool get hasProgress => chapterId.isNotEmpty && chapterIndex >= 0;

  /// Book title from the payload.
  String get title => '${payload['title'] ?? ''}';

  /// Author from the payload.
  String get author => '${payload['author'] ?? ''}';

  /// Cover URL from the payload.
  String get coverUrl => '${payload['coverUrl'] ?? ''}';
}

/// On-device Fanqie bookshelf and reading progress (`fanqie_shelf`).
abstract final class FanqieShelf {
  /// Shelf books, most recently read or added first.
  static Future<List<FanqieShelfEntry>> list(WidgetRef ref) async {
    final rows = await _db(ref).rows('SELECT * FROM fanqie_shelf WHERE on_shelf = 1 ORDER BY updated_at DESC');
    return [for (final row in rows) _entry(row.data)];
  }

  /// The row of [bookId] (shelf or progress only), or null.
  static Future<FanqieShelfEntry?> get(WidgetRef ref, String bookId) async {
    final rows = await _db(ref).rows('SELECT * FROM fanqie_shelf WHERE book_id = ?', [bookId]);
    return rows.isEmpty ? null : _entry(rows.single.data);
  }

  /// Puts the book on the shelf, keeping any progress it already has.
  static Future<void> add(WidgetRef ref, String bookId, Map<String, Object?> payload) async {
    final db = _db(ref);
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.write({StoreTables.fanqieShelf}, () async {
      await db.run(
        'INSERT INTO fanqie_shelf (book_id, payload, on_shelf, added_at, updated_at) VALUES (?, ?, 1, ?, ?) '
        'ON CONFLICT(book_id) DO UPDATE SET payload = excluded.payload, on_shelf = 1, updated_at = excluded.updated_at',
        [bookId, jsonEncode(payload), now, now],
      );
    });
  }

  /// Takes the book off the shelf; its progress row stays for resume.
  static Future<void> remove(WidgetRef ref, String bookId) async {
    final db = _db(ref);
    await db.write({StoreTables.fanqieShelf}, () async {
      await db.run('UPDATE fanqie_shelf SET on_shelf = 0 WHERE book_id = ?', [bookId]);
    });
  }

  /// Saves reading progress, creating a progress-only row when the book
  /// is not shelved; the shelf flag of an existing row is kept.
  static Future<void> saveProgress(
    WidgetRef ref, {
    required String bookId,
    required Map<String, Object?> payload,
    required String chapterId,
    required int chapterIndex,
    required String chapterTitle,
    required double scrollOffset,
  }) async {
    final db = _db(ref);
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.write({StoreTables.fanqieShelf}, () async {
      await db.run(
        'INSERT INTO fanqie_shelf (book_id, payload, chapter_id, chapter_index, chapter_title, scroll_offset, '
        'on_shelf, added_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?) '
        'ON CONFLICT(book_id) DO UPDATE SET payload = excluded.payload, chapter_id = excluded.chapter_id, '
        'chapter_index = excluded.chapter_index, chapter_title = excluded.chapter_title, '
        'scroll_offset = excluded.scroll_offset, updated_at = excluded.updated_at',
        [bookId, jsonEncode(payload), chapterId, chapterIndex, chapterTitle, scrollOffset, now, now],
      );
    });
  }

  static FanqieShelfEntry _entry(Map<String, Object?> row) {
    final decoded = jsonDecode('${row['payload'] ?? '{}'}');
    return FanqieShelfEntry(
      bookId: '${row['book_id'] ?? ''}',
      payload: decoded is Map<String, Object?> ? decoded : const {},
      chapterId: '${row['chapter_id'] ?? ''}',
      chapterIndex: (row['chapter_index'] as num?)?.toInt() ?? -1,
      chapterTitle: '${row['chapter_title'] ?? ''}',
      scrollOffset: (row['scroll_offset'] as num?)?.toDouble() ?? 0,
      onShelf: (row['on_shelf'] as num?)?.toInt() == 1,
      addedAt: (row['added_at'] as num?)?.toInt() ?? 0,
      updatedAt: (row['updated_at'] as num?)?.toInt() ?? 0,
    );
  }

  static StoreDatabase _db(WidgetRef ref) => ref.read(storeProvider).database;
}
