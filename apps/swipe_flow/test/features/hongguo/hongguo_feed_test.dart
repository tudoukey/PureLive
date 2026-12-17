import 'package:flutter_test/flutter_test.dart';
import 'package:swipe_flow/features/hongguo/hongguo_feed.dart';
import 'package:vod_hongguo/vod_hongguo.dart';

HgSeries _series(String id, {String category = '', List<String> tags = const [], String score = ''}) =>
    HgSeries(id: id, title: id, category: category, tags: tags, score: score);

void main() {
  test('clip position previews a mid-series episode', () {
    HgSeriesDetail detail(int count) => HgSeriesDetail(
      series: _series('s'),
      episodes: [for (var i = 0; i < count; i++) HgEpisode(id: 'e$i', index: i + 1)],
    );
    expect(hongguoClipPosition(detail(1)), 0);
    expect(hongguoClipPosition(detail(3)), 0);
    expect(hongguoClipPosition(detail(90)), 30);
  });

  test('ranking keeps platform order without signals', () {
    final items = [_series('a'), _series('b'), _series('c')];
    expect(
      hongguoRankClips(items, affinity: const {}, seen: const {}).map((s) => s.id),
      ['a', 'b', 'c'],
    );
  });

  test('affinity lifts matching category and tags, seen sinks', () {
    final items = [
      _series('seen-first'),
      _series('plain'),
      _series('liked', category: '逆袭', tags: ['爽剧']),
    ];
    final ranked = hongguoRankClips(
      items,
      affinity: const {'逆袭': 3, '爽剧': 2},
      seen: const {'seen-first'},
    );
    expect(ranked.first.id, 'liked');
    expect(ranked.last.id, 'seen-first');
  });

  test('signal weights: entered > dwell > skip', () {
    expect(hongguoClipSignalWeight(dwell: Duration.zero, entered: true), 3);
    expect(hongguoClipSignalWeight(dwell: const Duration(seconds: 30), entered: false), 2);
    expect(hongguoClipSignalWeight(dwell: const Duration(seconds: 1), entered: false), -1.5);
  });

  test('account affinity weights favorites over history', () {
    final affinity = hongguoAccountAffinity(
      favorites: [_series('fav', category: '逆袭', tags: ['爽剧'])],
      history: [_series('watched', category: '逆袭')],
      reservations: [_series('reserved', category: '逆袭')],
    );
    expect(affinity['逆袭'], 8);
    expect(affinity['爽剧'], closeTo(2.1, 0.001));
    expect(hongguoAccountAffinity(favorites: const [], history: const []), isEmpty);
  });
}
