import 'dart:convert';

import 'package:test/test.dart';
import 'package:vod_bilibili/vod_bilibili.dart';

void main() {
  BilibiliGatewayClient clientWith(
    Future<({int status, String body})> Function(String, Uri, Map<String, String>, String?) transport,
  ) => BilibiliGatewayClient(
    endpoint: () async => (base: Uri.parse('http://127.0.0.1:9'), token: 'tok'),
    transport: transport,
  );

  Map<String, Object?> video(String bvid) => {
    'aid': 42,
    'bvid': bvid,
    'cid': 7,
    'title': '视频一',
    'cover': 'https://cdn.example/c.jpg',
    'durationMs': 61000,
    'pubDate': 1700000000000,
    'author': 'UP甲',
    'authorMid': 100,
    'view': 1234,
    'danmaku': 56,
    'reply': 7,
    'like': 89,
    'desc': '简介',
  };

  test('partitions parses home and rank, sends the token', () async {
    late Map<String, String> seenHeaders;
    final client = clientWith((method, uri, headers, body) async {
      seenHeaders = headers;
      expect(uri.path, '/api/bili/partitions');
      return (
        status: 200,
        body: jsonEncode({
          'home': [
            {'id': 0, 'name': '推荐'},
            {'id': 1005, 'name': '动画'},
          ],
          'rank': [
            {'id': 0, 'name': '全站'},
          ],
        }),
      );
    });
    final partitions = await client.partitions();
    expect(seenHeaders['X-Core-Token'], 'tok');
    expect(partitions.home.map((p) => p.name), ['推荐', '动画']);
    expect(partitions.rank.single.id, 0);
  });

  test('recommend drops bvid-less rows and clamps the index', () async {
    late Uri seenUri;
    final client = clientWith((method, uri, headers, body) async {
      seenUri = uri;
      return (
        status: 200,
        body: jsonEncode({
          'items': [
            video('BV1'),
            {'bvid': '', 'title': 'dropped'},
          ],
        }),
      );
    });
    final items = await client.recommend(idx: 0);
    expect(seenUri.path, '/api/bili/recommend');
    expect(seenUri.queryParameters['idx'], '1');
    expect(items, hasLength(1));
    expect(items.single.authorMid, 100);
    expect(items.single.view, 1234);
  });

  test('region, popular, ranking, search page through their routes', () async {
    final seen = <String>[];
    final client = clientWith((method, uri, headers, body) async {
      seen.add('${uri.path}?${uri.query}');
      return (
        status: 200,
        body: jsonEncode({
          'items': [video('BV1')],
          'hasMore': true,
        }),
      );
    });
    expect((await client.region(1005, page: 2)).hasMore, isTrue);
    expect((await client.popular(page: 3)).items.single.bvid, 'BV1');
    expect((await client.ranking(rid: 1)).single.bvid, 'BV1');
    expect((await client.search('猫', page: 2)).hasMore, isTrue);
    expect(seen, [
      '/api/bili/region?tid=1005&page=2',
      '/api/bili/popular?page=3',
      '/api/bili/ranking?rid=1',
      '/api/bili/search?q=%E7%8C%AB&page=2',
    ]);
  });

  test('hot parses words', () async {
    final client = clientWith(
      (method, uri, headers, body) async => (
        status: 200,
        body: jsonEncode({
          'items': [
            {'keyword': '猫', 'showName': '猫猫'},
            {'keyword': '', 'showName': 'dropped'},
          ],
        }),
      ),
    );
    final hot = await client.hot();
    expect(hot.single.keyword, '猫');
    expect(hot.single.showName, '猫猫');
  });

  test('detail parses parts, season, related and relation', () async {
    final client = clientWith((method, uri, headers, body) async {
      expect(uri.path, '/api/bili/detail');
      expect(uri.queryParameters['bvid'], 'BV1');
      return (
        status: 200,
        body: jsonEncode({
          'video': video('BV1'),
          'pages': [
            {'cid': 7, 'index': 1, 'part': '上', 'durationMs': 1000},
            {'cid': 8, 'index': 2, 'part': '下', 'durationMs': 2000},
          ],
          'season': {
            'id': 9,
            'title': '合集一',
            'episodes': [
              {'aid': 42, 'bvid': 'BV1', 'cid': 7, 'title': '第一集', 'cover': '', 'durationMs': 1000},
            ],
          },
          'related': [video('BV2')],
          'relation': {'liked': true, 'coins': 1, 'favorited': false, 'watchLater': true},
        }),
      );
    });
    final detail = await client.detail('BV1');
    expect(detail.parts.map((p) => p.cid), [7, 8]);
    expect(detail.season?.episodes.single.bvid, 'BV1');
    expect(detail.related.single.bvid, 'BV2');
    expect(detail.relation.liked, isTrue);
    expect(detail.relation.coins, 1);
    expect(detail.relation.watchLater, isTrue);
  });

  test('play posts bvid/cid/qn and parses qualities; release posts the route', () async {
    final bodies = <String, Object?>{};
    final client = clientWith((method, uri, headers, body) async {
      bodies[uri.path] = jsonDecode(body!);
      if (uri.path == '/api/bili/play') {
        return (
          status: 200,
          body: jsonEncode({
            'routeId': 'r1',
            'proxyUrl': 'http://127.0.0.1:9/stream/r1',
            'quality': 80,
            'qualityLabel': '1080P',
            'acceptQualities': [
              {'qn': 80, 'label': '1080P', 'needLogin': false, 'needVip': false},
              {'qn': 112, 'label': '1080P+', 'needLogin': true, 'needVip': true},
            ],
            'durationMs': 61000,
          }),
        );
      }
      return (status: 200, body: jsonEncode({'released': true}));
    });
    final play = await client.play('BV1', 7, qn: 80);
    expect(bodies['/api/bili/play'], {'bvid': 'BV1', 'cid': 7, 'qn': 80});
    expect(play.proxyUrl, contains('/stream/r1'));
    expect(play.acceptQualities.last.needVip, isTrue);
    await client.releaseStream(play.routeId);
    expect(bodies['/api/stream/release'], {'routeId': 'r1'});
    await client.releaseStream('');
    expect(bodies, hasLength(2));
  });

  test('danmaku, comments and replies parse', () async {
    final client = clientWith((method, uri, headers, body) async {
      switch (uri.path) {
        case '/api/bili/danmaku':
          expect(uri.queryParameters, {'cid': '7', 'durationMs': '61000'});
          return (
            status: 200,
            body: jsonEncode({
              'items': [
                {'id': 'd1', 'atMs': 1500, 'mode': 1, 'color': 16777215, 'text': '好'},
              ],
            }),
          );
        case '/api/bili/comments':
          expect(uri.queryParameters['aid'], '42');
          expect(uri.queryParameters['sort'], '3');
          return (
            status: 200,
            body: jsonEncode({
              'items': [
                {
                  'id': '11',
                  'rpid': 11,
                  'mid': 5,
                  'author': '甲',
                  'text': '评论一',
                  'likes': 3,
                  'replies': 2,
                  'pinned': true,
                },
              ],
              'nextOffset': 'next',
              'hasMore': true,
              'total': 25,
              'guestLimited': false,
            }),
          );
        default:
          expect(uri.path, '/api/bili/replies');
          expect(uri.queryParameters['rpid'], '11');
          return (
            status: 200,
            body: jsonEncode({
              'items': [
                {'rpid': 12, 'author': '乙', 'text': '回复一'},
              ],
              'hasMore': false,
              'total': 1,
            }),
          );
      }
    });
    expect((await client.danmaku(7, durationMs: 61000)).single.text, '好');
    final comments = await client.comments(42);
    expect(comments.items.single.pinned, isTrue);
    expect(comments.nextOffset, 'next');
    expect(comments.total, 25);
    final replies = await client.replies(42, 11);
    expect(replies.items.single.text, '回复一');
    expect(replies.hasMore, isFalse);
  });

  test('auth status, QR generate/poll and logout', () async {
    final client = clientWith((method, uri, headers, body) async {
      switch (uri.path) {
        case '/api/bili/auth/status':
          return (
            status: 200,
            body: jsonEncode({
              'loggedIn': true,
              'account': {'mid': 100, 'name': '甲', 'level': 6, 'coins': 12.5},
            }),
          );
        case '/api/bili/auth/qr':
          expect(method, 'POST');
          return (
            status: 200,
            body: jsonEncode({'url': 'https://passport.example/q', 'key': 'k1', 'qrPngBase64': 'aGk='}),
          );
        case '/api/bili/auth/poll':
          expect(uri.queryParameters['key'], 'k1');
          return (
            status: 200,
            body: jsonEncode({
              'status': 'success',
              'message': '登录成功',
              'account': {'mid': 100, 'name': '甲'},
            }),
          );
        default:
          expect(uri.path, '/api/bili/auth/logout');
          return (status: 200, body: jsonEncode({'ok': true}));
      }
    });
    final status = await client.authStatus();
    expect(status.loggedIn, isTrue);
    expect(status.account.coins, 12.5);
    final qr = await client.qrGenerate();
    expect(qr.key, 'k1');
    expect((await client.qrPoll(qr.key)).status, 'success');
    await client.logout();
  });

  test('interact posts the wire action and parses the relation', () async {
    late Object? seenBody;
    final client = clientWith((method, uri, headers, body) async {
      seenBody = jsonDecode(body!);
      return (
        status: 200,
        body: jsonEncode({
          'ok': true,
          'relation': {'liked': true, 'coins': 2, 'favorited': true, 'watchLater': false},
        }),
      );
    });
    final relation = await client.interact(BiliInteractAction.watchLater, 'BV1', aid: 42, on: false);
    expect(seenBody, {'action': 'watch_later', 'bvid': 'BV1', 'aid': 42, 'like': false});
    expect(relation.coins, 2);
    expect(relation.watchLater, isFalse);
  });

  test('up videos, favourites and watch later page through their routes', () async {
    final seen = <String>[];
    final client = clientWith((method, uri, headers, body) async {
      seen.add('${uri.path}?${uri.query}');
      return (
        status: 200,
        body: jsonEncode({
          'items': [video('BV1')],
          'hasMore': false,
        }),
      );
    });
    expect((await client.upVideos(100, page: 2)).items.single.bvid, 'BV1');
    expect((await client.favorites()).items.single.bvid, 'BV1');
    expect((await client.watchLater()).single.bvid, 'BV1');
    expect(seen, ['/api/bili/up?mid=100&page=2', '/api/bili/favorites?page=1', '/api/bili/watchlater?']);
  });

  test('gateway errors surface status and message', () async {
    final client = clientWith(
      (method, uri, headers, body) async => (status: 502, body: jsonEncode({'error': '请先登录 B 站账号'})),
    );
    await expectLater(
      client.favorites(),
      throwsA(
        isA<BilibiliGatewayException>()
            .having((e) => e.status, 'status', 502)
            .having((e) => e.message, 'message', '请先登录 B 站账号'),
      ),
    );
  });

  test('image request goes through the bili image proxy', () async {
    final client = clientWith((method, uri, headers, body) async => (status: 200, body: '{}'));
    final request = await client.imageRequest('https://cdn.example/c.jpg');
    expect(request.uri.path, '/api/image');
    expect(request.uri.queryParameters, {'src': 'bili', 'url': 'https://cdn.example/c.jpg'});
    expect(request.headers['X-Core-Token'], 'tok');
  });
}
