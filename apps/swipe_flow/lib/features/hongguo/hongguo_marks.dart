import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:swipe_flow/app/services.dart';
import 'package:vod_hongguo/vod_hongguo.dart';

/// On-device Hongguo marks: followed series (追剧) and last-watched
/// episode progress. The bridge is anonymous and has no account lists,
/// so both live in `hongguo_local_marks` (schema 6).
abstract final class HongguoMarks {
  /// Followed series, newest first.
  static Future<List<HgSeries>> followed(WidgetRef ref) async {
    final rows = await _db(ref).rows("SELECT payload FROM hongguo_local_marks WHERE kind = 'follow' ORDER BY at DESC");
    return [
      for (final row in rows)
        if (jsonDecode(row.read<String>('payload')) case final Map<String, Object?> json) HgSeries.fromJson(json),
    ];
  }

  /// Whether [seriesId] is followed.
  static Future<bool> isFollowed(WidgetRef ref, String seriesId) async {
    final rows = await _db(ref)
        .rows("SELECT series_id FROM hongguo_local_marks WHERE kind = 'follow' AND series_id = ?", [seriesId]);
    return rows.isNotEmpty;
  }

  /// Follows or unfollows [series]; returns the new state.
  static Future<bool> toggleFollow(WidgetRef ref, HgSeries series) async {
    final db = _db(ref);
    final followed = await isFollowed(ref, series.id);
    await db.write({StoreTables.hongguoLocalMarks}, () async {
      if (followed) {
        await db.run("DELETE FROM hongguo_local_marks WHERE kind = 'follow' AND series_id = ?", [series.id]);
      } else {
        await db.run('INSERT OR REPLACE INTO hongguo_local_marks (kind, series_id, payload, at) VALUES (?, ?, ?, ?)', [
          'follow',
          series.id,
          jsonEncode(series.toJson()),
          DateTime.now().millisecondsSinceEpoch,
        ]);
      }
    });
    return !followed;
  }

  /// Last-watched episode index for [seriesId], or null.
  static Future<int?> progress(WidgetRef ref, String seriesId) async {
    final rows = await _db(ref)
        .rows("SELECT payload FROM hongguo_local_marks WHERE kind = 'progress' AND series_id = ?", [seriesId]);
    if (rows.isEmpty) return null;
    final json = jsonDecode(rows.single.read<String>('payload'));
    return json is Map<String, Object?> ? (json['episodeIndex'] as num?)?.toInt() : null;
  }

  /// Records [episodeIndex] as the last-watched episode of [series].
  static Future<void> saveProgress(WidgetRef ref, HgSeries series, int episodeIndex) async {
    final db = _db(ref);
    await db.write({StoreTables.hongguoLocalMarks}, () async {
      await db.run('INSERT OR REPLACE INTO hongguo_local_marks (kind, series_id, payload, at) VALUES (?, ?, ?, ?)', [
        'progress',
        series.id,
        jsonEncode({...series.toJson(), 'episodeIndex': episodeIndex}),
        DateTime.now().millisecondsSinceEpoch,
      ]);
    });
  }

  /// The most recently watched series and episode, for opening straight
  /// into playback (resume first, like a feed).
  static Future<({HgSeries series, int episodeIndex})?> recentProgress(WidgetRef ref) async {
    final rows = await _db(ref)
        .rows("SELECT payload FROM hongguo_local_marks WHERE kind = 'progress' ORDER BY at DESC LIMIT 1");
    if (rows.isEmpty) return null;
    final json = jsonDecode(rows.single.read<String>('payload'));
    if (json is! Map<String, Object?>) return null;
    final episode = (json['episodeIndex'] as num?)?.toInt();
    if (episode == null) return null;
    return (series: HgSeries.fromJson(json), episodeIndex: episode);
  }

  static StoreDatabase _db(WidgetRef ref) => ref.read(storeProvider).database;
}
