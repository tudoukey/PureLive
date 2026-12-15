import 'dart:convert';
import 'dart:io';

import 'package:live_store/live_store.dart';

/// The unified on-demand history ships on Android only, like the nine
/// sources it aggregates; other platforms hide the entry.
bool get vodHistorySupported => Platform.isAndroid;

/// One of the nine on-demand sources in the unified history. The live
/// watch history (`features/history`) is a separate page and stays so.
enum VodHistorySource {
  /// Douyin short videos (`douyin_local_marks`, kind `history`).
  douyin('douyin_feed_title'),

  /// Hongguo short dramas (`hongguo_local_marks`, kind `progress`).
  hongguo('hongguo_title'),

  /// Bilibili videos (`bilibili_local_marks`, kind `history`).
  bilibili('bilibili_vod_title'),

  /// TikTok videos (`overseas_local_marks`, kind `history`).
  tiktok('tiktok_vod_title'),

  /// YouTube videos (`overseas_local_marks`, kind `history`).
  youtube('youtube_vod_title'),

  /// Renren dramas (`film_local_marks`, kind `progress`).
  renren('renren_title'),

  /// TVBox subscription videos (`film_local_marks`, kind `progress`).
  tvbox('tvbox_title'),

  /// Dongpian works (`film_local_marks`, kind `progress`).
  dongpian('dongpian_title'),

  /// Fanqie novels (`fanqie_shelf` rows carrying reading progress).
  fanqie('fanqie_title');

  new(this.labelKey);

  /// The source name's translation key (the source page's own title).
  final String labelKey;
}

/// One row of the unified history: display data plus whatever progress
/// the source actually recorded. Fields a source does not record stay
/// at their empty defaults; nothing is invented.
class VodHistoryEntry {
  /// Creates an entry.
  const new({
    required this.source,
    required this.itemId,
    required this.title,
    required this.at,
    this.coverUrl = '',
    this.author = '',
    this.payload = const {},
    this.episodeIndex,
    this.episodeLabel = '',
    this.totalCount = 0,
    this.chapterTitle = '',
    this.chapterIndex = -1,
    this.positionMs = 0,
    this.durationMs = 0,
  });

  /// Which source the entry belongs to.
  final VodHistorySource source;

  /// The source's own item id (video/series/drama/book id; TVBox ids
  /// are site-scoped as stored).
  final String itemId;

  /// Display title (caption for the short-video sources).
  final String title;

  /// When it was last watched/read (epoch milliseconds).
  final int at;

  /// Cover URL, empty when the source stored none.
  final String coverUrl;

  /// Author/uploader name, empty when not recorded.
  final String author;

  /// The stored display payload, for rebuilding the source's own
  /// detail page arguments (TVBox site, TikTok/YouTube video, ...).
  final Map<String, Object?> payload;

  /// Last-watched episode index (Hongguo/film/Bilibili part), or null.
  final int? episodeIndex;

  /// Episode wording the source recorded (episode number or part
  /// title), empty when only the index is known.
  final String episodeLabel;

  /// Total episodes/chapters when the payload carries it (Hongguo
  /// episodes, Fanqie chapters), else 0.
  final int totalCount;

  /// Last chapter read (Fanqie), empty for the video sources.
  final String chapterTitle;

  /// Index of [chapterTitle] in the directory, -1 when none.
  final int chapterIndex;

  /// Playback position last recorded (Bilibili/YouTube), else 0.
  final int positionMs;

  /// Whole duration when recorded, else 0.
  final int durationMs;

  /// Watched fraction when both position and duration are known.
  double? get fraction => positionMs > 0 && durationMs > positionMs ? positionMs / durationMs : null;
}

/// Aggregates the nine sources' on-device history/progress tables into
/// one newest-first list. No table is reshaped: sources that already
/// record progress (Hongguo, Renren, TVBox, Dongpian, Fanqie) are read
/// as they are; the ones that only had collect/watch-later marks
/// (Douyin, TikTok, YouTube) gain `history` rows in their existing
/// marks tables, and Bilibili, which had no local table at all, uses
/// `bilibili_local_marks` (schema 11).
abstract final class VodHistoryStore {
  /// Newest history rows kept per short-video source; swiping a feed
  /// records every video, so the feed sources prune to this many.
  static const int feedLimit = 200;

  /// Every entry, newest first; [source] narrows to one source.
  static Future<List<VodHistoryEntry>> list(StoreDatabase db, {VodHistorySource? source}) async {
    final entries = <VodHistoryEntry>[];
    for (final each in VodHistorySource.values) {
      if (source != null && each != source) continue;
      entries.addAll(await _listSource(db, each));
    }
    entries.sort((a, b) {
      final byTime = b.at.compareTo(a.at);
      if (byTime != 0) return byTime;
      final bySource = a.source.index.compareTo(b.source.index);
      return bySource != 0 ? bySource : a.itemId.compareTo(b.itemId);
    });
    return entries;
  }

  /// Deletes [entry]'s local record. Follows/collects and the Fanqie
  /// shelf flag are separate records and stay; deleting a Fanqie entry
  /// clears its reading progress (and drops the row when the book is
  /// not shelved, where progress was all it carried).
  static Future<void> delete(StoreDatabase db, VodHistoryEntry entry) async {
    await db.write(_tablesOf(entry.source), () async {
      switch (entry.source) {
        case VodHistorySource.douyin:
          await db.run("DELETE FROM douyin_local_marks WHERE kind = 'history' AND video_id = ?", [entry.itemId]);
        case VodHistorySource.hongguo:
          await db.run("DELETE FROM hongguo_local_marks WHERE kind = 'progress' AND series_id = ?", [entry.itemId]);
        case VodHistorySource.bilibili:
          await db.run("DELETE FROM bilibili_local_marks WHERE kind = 'history' AND bvid = ?", [entry.itemId]);
        case VodHistorySource.tiktok || VodHistorySource.youtube:
          await db.run("DELETE FROM overseas_local_marks WHERE kind = 'history' AND platform = ? AND item_id = ?", [
            entry.source.name,
            entry.itemId,
          ]);
        case VodHistorySource.renren || VodHistorySource.tvbox || VodHistorySource.dongpian:
          await db.run("DELETE FROM film_local_marks WHERE kind = 'progress' AND platform = ? AND item_id = ?", [
            entry.source.name,
            entry.itemId,
          ]);
        case VodHistorySource.fanqie:
          await db.run('DELETE FROM fanqie_shelf WHERE book_id = ? AND on_shelf = 0', [entry.itemId]);
          await db.run(
            "UPDATE fanqie_shelf SET chapter_id = '', chapter_index = -1, chapter_title = '', "
            'scroll_offset = 0 WHERE book_id = ?',
            [entry.itemId],
          );
      }
    });
  }

  /// Clears one [source]'s history, or every source's when null. The
  /// same records [delete] removes, in bulk; follows, collects, the
  /// TVBox subscription config and shelved books stay.
  static Future<void> clear(StoreDatabase db, {VodHistorySource? source}) async {
    final sources = source == null ? VodHistorySource.values : [source];
    await db.write({for (final each in sources) ..._tablesOf(each)}, () async {
      for (final each in sources) {
        switch (each) {
          case VodHistorySource.douyin:
            await db.run("DELETE FROM douyin_local_marks WHERE kind = 'history'");
          case VodHistorySource.hongguo:
            await db.run("DELETE FROM hongguo_local_marks WHERE kind = 'progress'");
          case VodHistorySource.bilibili:
            await db.run("DELETE FROM bilibili_local_marks WHERE kind = 'history'");
          case VodHistorySource.tiktok || VodHistorySource.youtube:
            await db.run("DELETE FROM overseas_local_marks WHERE kind = 'history' AND platform = ?", [each.name]);
          case VodHistorySource.renren || VodHistorySource.tvbox || VodHistorySource.dongpian:
            await db.run("DELETE FROM film_local_marks WHERE kind = 'progress' AND platform = ?", [each.name]);
          case VodHistorySource.fanqie:
            await db.run('DELETE FROM fanqie_shelf WHERE on_shelf = 0 AND chapter_index >= 0');
            await db.run(
              "UPDATE fanqie_shelf SET chapter_id = '', chapter_index = -1, chapter_title = '', "
              'scroll_offset = 0 WHERE chapter_index >= 0',
            );
        }
      }
    });
  }

  /// Records a Douyin video as watched (display payload only, never a
  /// play URL: those expire and the gateway refetches by id).
  static Future<void> recordDouyin(StoreDatabase db, String videoId, Map<String, Object?> payload, {int? at}) async {
    await db.write({StoreTables.douyinLocalMarks}, () async {
      await db.run('INSERT OR REPLACE INTO douyin_local_marks (kind, video_id, payload, at) VALUES (?, ?, ?, ?)', [
        'history',
        videoId,
        jsonEncode(payload),
        at ?? _now(),
      ]);
      await db.run(
        "DELETE FROM douyin_local_marks WHERE kind = 'history' AND video_id NOT IN "
        "(SELECT video_id FROM douyin_local_marks WHERE kind = 'history' ORDER BY at DESC LIMIT ?)",
        [feedLimit],
      );
    });
  }

  /// Records a TikTok/YouTube video as watched. [platform] is the
  /// marks table's own platform word (`tiktok` / `youtube`).
  static Future<void> recordOverseas(
    StoreDatabase db,
    String platform,
    String itemId,
    Map<String, Object?> payload, {
    int? at,
  }) async {
    await db.write({StoreTables.overseasLocalMarks}, () async {
      await db.run(
        'INSERT OR REPLACE INTO overseas_local_marks (kind, platform, item_id, payload, at) '
        'VALUES (?, ?, ?, ?, ?)',
        ['history', platform, itemId, jsonEncode(payload), at ?? _now()],
      );
      await db.run(
        "DELETE FROM overseas_local_marks WHERE kind = 'history' AND platform = ? AND item_id NOT IN "
        "(SELECT item_id FROM overseas_local_marks WHERE kind = 'history' AND platform = ? "
        'ORDER BY at DESC LIMIT ?)',
        [platform, platform, feedLimit],
      );
    });
  }

  /// Records a Bilibili video as watched, with the part and playback
  /// position so the detail page can resume in place.
  static Future<void> recordBilibili(StoreDatabase db, String bvid, Map<String, Object?> payload, {int? at}) async {
    await db.write({StoreTables.bilibiliLocalMarks}, () async {
      await db.run('INSERT OR REPLACE INTO bilibili_local_marks (kind, bvid, payload, at) VALUES (?, ?, ?, ?)', [
        'history',
        bvid,
        jsonEncode(payload),
        at ?? _now(),
      ]);
      await db.run(
        "DELETE FROM bilibili_local_marks WHERE kind = 'history' AND bvid NOT IN "
        "(SELECT bvid FROM bilibili_local_marks WHERE kind = 'history' ORDER BY at DESC LIMIT ?)",
        [feedLimit],
      );
    });
  }

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  static Set<String> _tablesOf(VodHistorySource source) => switch (source) {
    VodHistorySource.douyin => {StoreTables.douyinLocalMarks},
    VodHistorySource.hongguo => {StoreTables.hongguoLocalMarks},
    VodHistorySource.bilibili => {StoreTables.bilibiliLocalMarks},
    VodHistorySource.tiktok || VodHistorySource.youtube => {StoreTables.overseasLocalMarks},
    VodHistorySource.renren || VodHistorySource.tvbox || VodHistorySource.dongpian => {StoreTables.filmLocalMarks},
    VodHistorySource.fanqie => {StoreTables.fanqieShelf},
  };

  static Future<List<VodHistoryEntry>> _listSource(StoreDatabase db, VodHistorySource source) async {
    switch (source) {
      case VodHistorySource.douyin:
        final rows = await db.rows(
          "SELECT video_id, payload, at FROM douyin_local_marks WHERE kind = 'history' ORDER BY at DESC",
        );
        return [
          for (final row in rows)
            if (_payload(row.data['payload']) case final payload?)
              VodHistoryEntry(
                source: source,
                itemId: '${row.data['video_id']}',
                title: _text(payload, 'desc'),
                coverUrl: _text(payload, 'cover'),
                author: _text(payload, 'author'),
                payload: payload,
                at: _int(row.data['at']),
                durationMs: _int(payload['durationMs']),
              ),
        ];
      case VodHistorySource.hongguo:
        final rows = await db.rows(
          "SELECT series_id, payload, at FROM hongguo_local_marks WHERE kind = 'progress' ORDER BY at DESC",
        );
        return [
          for (final row in rows)
            if (_payload(row.data['payload']) case final payload?)
              VodHistoryEntry(
                source: source,
                itemId: '${row.data['series_id']}',
                title: _text(payload, 'title'),
                coverUrl: _text(payload, 'coverUrl'),
                payload: payload,
                at: _int(row.data['at']),
                episodeIndex: _intOrNull(payload['episodeIndex']),
                totalCount: _int(payload['episodeCount']),
              ),
        ];
      case VodHistorySource.bilibili:
        final rows = await db.rows(
          "SELECT bvid, payload, at FROM bilibili_local_marks WHERE kind = 'history' ORDER BY at DESC",
        );
        return [
          for (final row in rows)
            if (_payload(row.data['payload']) case final payload?)
              VodHistoryEntry(
                source: source,
                itemId: '${row.data['bvid']}',
                title: _text(payload, 'title'),
                coverUrl: _text(payload, 'cover'),
                author: _text(payload, 'author'),
                payload: payload,
                at: _int(row.data['at']),
                episodeIndex: _intOrNull(payload['partIndex']),
                episodeLabel: _text(payload, 'partTitle'),
                positionMs: _int(payload['positionMs']),
                durationMs: _int(payload['durationMs']),
              ),
        ];
      case VodHistorySource.tiktok || VodHistorySource.youtube:
        final rows = await db.rows(
          'SELECT item_id, payload, at FROM overseas_local_marks '
          "WHERE kind = 'history' AND platform = ? ORDER BY at DESC",
          [source.name],
        );
        return [
          for (final row in rows)
            if (_payload(row.data['payload']) case final payload?)
              VodHistoryEntry(
                source: source,
                itemId: '${row.data['item_id']}',
                title: _text(payload, 'title'),
                coverUrl: _text(payload, 'cover'),
                author: source == VodHistorySource.tiktok ? _text(payload, 'username') : _text(payload, 'author'),
                payload: payload,
                at: _int(row.data['at']),
                positionMs: _int(payload['positionMs']),
                durationMs: _int(payload['durationMs']),
              ),
        ];
      case VodHistorySource.renren || VodHistorySource.tvbox || VodHistorySource.dongpian:
        final rows = await db.rows(
          'SELECT item_id, payload, at FROM film_local_marks '
          "WHERE kind = 'progress' AND platform = ? ORDER BY at DESC",
          [source.name],
        );
        return [
          for (final row in rows)
            if (_payload(row.data['payload']) case final payload?)
              VodHistoryEntry(
                source: source,
                itemId: '${row.data['item_id']}',
                title: _text(payload, 'title'),
                coverUrl: source == VodHistorySource.dongpian
                    ? _text(payload, 'posterUrl')
                    : _text(payload, 'coverUrl'),
                payload: payload,
                at: _int(row.data['at']),
                episodeIndex: _intOrNull(payload['episodeIndex']),
                episodeLabel: switch (source) {
                  VodHistorySource.renren => '${payload['episodeNo'] ?? ''}',
                  VodHistorySource.dongpian => '${payload['episodeNumber'] ?? ''}',
                  _ => '',
                },
              ),
        ];
      case VodHistorySource.fanqie:
        final rows = await db.rows(
          'SELECT book_id, payload, chapter_index, chapter_title, updated_at FROM fanqie_shelf '
          'WHERE chapter_index >= 0 ORDER BY updated_at DESC',
        );
        return [
          for (final row in rows)
            if (_payload(row.data['payload']) case final payload?)
              VodHistoryEntry(
                source: source,
                itemId: '${row.data['book_id']}',
                title: _text(payload, 'title'),
                coverUrl: _text(payload, 'coverUrl'),
                author: _text(payload, 'author'),
                payload: payload,
                at: _int(row.data['updated_at']),
                totalCount: _int(payload['chapterCount']),
                chapterTitle: '${row.data['chapter_title'] ?? ''}',
                chapterIndex: _int(row.data['chapter_index'], -1),
              ),
        ];
    }
  }

  /// A stored payload, or null when the row is not a JSON object (a
  /// corrupt row is skipped, never shown as a fake entry).
  static Map<String, Object?>? _payload(Object? raw) {
    try {
      final decoded = jsonDecode('${raw ?? ''}');
      return decoded is Map<String, Object?> ? decoded : null;
    } on Object {
      return null;
    }
  }

  static String _text(Map<String, Object?> payload, String key) => '${payload[key] ?? ''}';

  static int _int(Object? value, [int fallback = 0]) => value is num ? value.toInt() : fallback;

  static int? _intOrNull(Object? value) => value is num ? value.toInt() : null;
}
