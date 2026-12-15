import 'dart:convert';

import 'package:test/test.dart';
import 'package:vod_hongguo/vod_hongguo.dart';

void main() {
  HongguoGatewayClient clientWith(
    Future<({int status, String body})> Function(String, Uri, Map<String, String>, String?) transport,
  ) => HongguoGatewayClient(
    endpoint: () async => (base: Uri.parse('http://127.0.0.1:9'), token: 'tok'),
    transport: transport,
  );

  test('discover parses series, drops id-less rows and sends the token', () async {
    late Map<String, String> seenHeaders;
    late Uri seenUri;
    final client = clientWith((method, uri, headers, body) async {
      seenHeaders = headers;
      seenUri = uri;
      return (
        status: 200,
        body: jsonEncode({
          'items': [
            {
              'id': 's1',
              'title': '剧一',
              'coverUrl': 'https://cdn.example/c.jpg',
              'score': '9.1',
              'episodeCount': 80,
              'finished': true,
              'actors': ['甲'],
              'tags': ['都市'],
            },
            {'id': '', 'title': 'dropped'},
          ],
          'cursor': 'next',
          'hasMore': true,
        }),
      );
    });
    final page = await client.discover(channel: HongguoChannels.motion);
    expect(seenHeaders['X-Core-Token'], 'tok');
    expect(seenUri.path, '/api/hg/discover');
    expect(seenUri.queryParameters['channel'], '漫剧');
    expect(page.items, hasLength(1));
    expect(page.items.single.episodeCount, 80);
    expect(page.items.single.finished, isTrue);
    expect(page.cursor, 'next');
    expect(page.hasMore, isTrue);
  });

  test('series parses episodes and recommends', () async {
    final client = clientWith((method, uri, headers, body) async {
      expect(uri.path, '/api/hg/series');
      expect(uri.queryParameters['id'], 's1');
      return (
        status: 200,
        body: jsonEncode({
          'series': {'id': 's1', 'title': '剧一', 'episodeCount': 2},
          'episodes': [
            {'id': 'e1', 'index': 1, 'durationMs': 60000},
            {'id': 'e2', 'index': 2, 'durationMs': 61000},
            {'id': '', 'index': 3},
          ],
          'recommends': [
            {'id': 's2', 'title': '剧二'},
          ],
        }),
      );
    });
    final detail = await client.series('s1');
    expect(detail.episodes, hasLength(2));
    expect(detail.episodes.last.durationMs, 61000);
    expect(detail.recommends.single.id, 's2');
  });

  test('play posts the episode and parses the proxy playback', () async {
    late String? seenBody;
    final client = clientWith((method, uri, headers, body) async {
      seenBody = body;
      expect(method, 'POST');
      expect(uri.path, '/api/hg/play');
      return (
        status: 200,
        body: jsonEncode({
          'routeId': 'hg-1',
          'proxyUrl': 'http://127.0.0.1:9/stream/x',
          'durationMs': 60000,
          'quality': '720p',
          'qualities': ['720p', '480p'],
          'encrypted': true,
        }),
      );
    });
    final playback = await client.play('e1', quality: '720p');
    expect(jsonDecode(seenBody!), {'episodeId': 'e1', 'quality': '720p'});
    expect(playback.routeId, 'hg-1');
    expect(playback.encrypted, isTrue);
    expect(playback.qualities, ['720p', '480p']);
  });

  test('rank parses contents, boards and items', () async {
    final client = clientWith(
      (method, uri, headers, body) async => (
        status: 200,
        body: jsonEncode({
          'contents': [
            {
              'id': 'c1',
              'name': '短剧',
              'selected': true,
              'boards': [
                {'id': 'b1', 'name': '热播榜', 'selected': true},
              ],
            },
          ],
          'items': [
            {'position': 1, 'seriesId': 's1', 'title': '剧一', 'episodeCount': 80},
          ],
          'hasMore': false,
        }),
      ),
    );
    final rank = await client.rank();
    expect(rank.contents.single.boards.single.name, '热播榜');
    expect(rank.page.items.single.position, 1);
  });

  test('gateway errors surface status and message', () async {
    final client = clientWith(
      (method, uri, headers, body) async => (status: 502, body: jsonEncode({'error': 'transport failure'})),
    );
    await expectLater(
      client.discover(),
      throwsA(
        isA<HongguoGatewayException>()
            .having((e) => e.status, 'status', 502)
            .having((e) => e.message, 'message', 'transport failure'),
      ),
    );
  });

  test('imageRequest builds the proxy uri with the token header', () async {
    final client = clientWith((method, uri, headers, body) async => (status: 200, body: '{}'));
    final request = await client.imageRequest('https://cdn.example/c.jpg');
    expect(request.uri.path, '/api/image');
    expect(request.uri.queryParameters['url'], 'https://cdn.example/c.jpg');
    expect(request.headers['X-Core-Token'], 'tok');
  });
}
