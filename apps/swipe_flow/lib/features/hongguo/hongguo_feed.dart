import 'package:vod_hongguo/vod_hongguo.dart';

/// One entry of the Hongguo clip feed: a series and the episode played
/// as its highlight preview. Swiping moves to another series' clip;
/// tapping through opens the full series (episode list / playback).
///
/// The bridge and its upstream SDK expose no highlight-clip or
/// algorithmic feed endpoint — only the discover channels (bookmall
/// tabs, 推荐 first) and per-series recommendations, and signing in to
/// a Hongguo account adds favorites/cloud history but still no
/// algorithmic feed. The feed is therefore assembled locally from the
/// recommended series list: each series contributes one mid-series
/// episode as its preview, ordered by [hongguoRankClips] with
/// on-device affinity signals plus, when signed in, account affinity
/// from [hongguoAccountAffinity].
final class HongguoClip {
  /// Creates a clip for [detail] previewing episode [position].
  const new({required this.detail, required this.position});

  /// The series and its episodes.
  final HgSeriesDetail detail;

  /// Index into `detail.episodes` played as the preview.
  final int position;
}

/// Which episode previews a series in the clip feed: a mid-series
/// episode (past the setup, where the hooks are), or the first episode
/// for very short series. No highlight markers exist upstream.
int hongguoClipPosition(HgSeriesDetail detail) {
  final count = detail.episodes.length;
  if (count <= 3) return 0;
  return (count ~/ 3).clamp(0, count - 1);
}

/// Local ranking score for one candidate series in the clip feed.
///
/// [rank] is its position in the platform's recommended list (earlier
/// is better); [affinity] holds on-device weights per category/tag
/// learned from dwell time, skips and tap-throughs; [seen] series are
/// pushed far down so the feed keeps showing new dramas.
double hongguoClipScore(
  HgSeries series, {
  required int rank,
  required Map<String, double> affinity,
  required Set<String> seen,
}) {
  var score = -rank * 0.35;
  score += affinity[series.category] ?? 0;
  for (final tag in series.tags) {
    score += (affinity[tag] ?? 0) * 0.7;
  }
  score += (double.tryParse(series.score) ?? 0) * 0.2;
  if (seen.contains(series.id)) score -= 6;
  return score;
}

/// Orders [items] for the clip feed by [hongguoClipScore], keeping the
/// platform order as the tiebreak.
List<HgSeries> hongguoRankClips(
  List<HgSeries> items, {
  required Map<String, double> affinity,
  required Set<String> seen,
}) {
  final scored = [
    for (var i = 0; i < items.length; i++)
      (series: items[i], rank: i, score: hongguoClipScore(items[i], rank: i, affinity: affinity, seen: seen)),
  ];
  scored.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : a.rank.compareTo(b.rank);
  });
  return [for (final entry in scored) entry.series];
}

/// Affinity weight change for one clip viewing: tapping through to the
/// full series is the strongest positive signal, a long dwell is
/// positive, and swiping away within a few seconds is a skip.
double hongguoClipSignalWeight({required Duration dwell, required bool entered}) {
  if (entered) return 3;
  if (dwell >= const Duration(seconds: 20)) return 2;
  if (dwell >= const Duration(seconds: 8)) return 1;
  if (dwell < const Duration(seconds: 3)) return -1.5;
  return 0.3;
}

/// Affinity weights derived from the signed-in account's favorites,
/// cloud watch history and reservations （追剧）: categories and tags of
/// favorited/reserved series weigh most, watched series less. Merged over the on-device affinity when
/// ranking the clip feed; empty when signed out.
Map<String, double> hongguoAccountAffinity({
  required List<HgSeries> favorites,
  required List<HgSeries> history,
  List<HgSeries> reservations = const [],
}) {
  final affinity = <String, double>{};
  void add(HgSeries series, double weight) {
    if (series.category.isNotEmpty) {
      affinity[series.category] = (affinity[series.category] ?? 0) + weight;
    }
    for (final tag in series.tags) {
      affinity[tag] = (affinity[tag] ?? 0) + weight * 0.7;
    }
  }

  for (final series in favorites) {
    add(series, 3);
  }
  for (final series in history) {
    add(series, 2);
  }
  for (final series in reservations) {
    add(series, 3);
  }
  return affinity;
}
