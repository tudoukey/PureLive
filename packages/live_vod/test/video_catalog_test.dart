import 'dart:convert';

import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:test/test.dart';

class _Http implements LiveHttp {
  new(this.body);
  final String body;
  final requests = <LiveRequest>[];
  @override
  Future<LiveResponse> send(LiveRequest r) async {
    requests.add(r);
    return LiveResponse(status: 200, bytes: utf8.encode(body), url: r.url);
  }

  @override
  Future<LiveStreamedResponse> open(LiveRequest r) => throw UnimplementedError();
  @override
  void close() {}
}

void main() {
  test('Bilibili current KV order excludes PGC and duplicate ids, with a finite ranking', () async {
    final categories = BilibiliVideoCatalog.parseCategories(
      jsonEncode({
        'code': 0,
        'data': {
          'data': {
            'channel_list.popular_page_sort': jsonEncode(['game', 'anime', 'tv', 'duplicate']),
            'channel_list.game': jsonEncode({'tid': 1008, 'name': '游戏'}),
            'channel_list.anime': jsonEncode({'tid': 1005, 'name': '动画'}),
            'channel_list.tv': jsonEncode({'tid': 15, 'name': '电视剧', 'seasonType': 5}),
            'channel_list.duplicate': jsonEncode({'tid': 1008, 'name': '重复'}),
          },
        },
      }),
    );
    expect(categories.map((c) => c.id), ['popular', '1008', '1005']);
    final http = _Http('{}');
    final page = await BilibiliVideoCatalog(http).page(categories[1], page: 2);
    expect(page.items, isEmpty);
    expect(page.hasMore, isFalse);
    expect(http.requests, isEmpty, reason: 'a finite ranking has no fabricated server page 2');
  });
}
