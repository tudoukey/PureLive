import 'dart:convert';

import 'package:test/test.dart';
import 'package:vod_douyin/vod_douyin.dart';

void main() {
  DouyinGatewayClient clientWith(
    Future<({int status, String body})> Function(String, Uri, Map<String, String>, String?) transport,
  ) => DouyinGatewayClient(
    endpoint: () async => (base: Uri.parse('http://127.0.0.1:9'), token: 'tok'),
    transport: transport,
  );

  test('feed parses items and sends the core token', () async {
    late Map<String, String> seenHeaders;
    final client = clientWith((method, uri, headers, body) async {
      seenHeaders = headers;
      expect(uri.path, '/api/dy/feed');
      return (
        status: 200,
        body: jsonEncode({
          'items': [
            {
              'id': '1234567890123',
              'desc': 'hello',
              'author': 'a',
              'authorId': 'sec1',
              'playUrl': 'https://cdn.example/v.mp4',
              'likes': 7,
              'qualities': [
                {'name': '720P', 'playUrl': 'https://cdn.example/720.mp4', 'size': 10},
              ],
            },
            {'id': '', 'desc': 'dropped'},
          ],
        }),
      );
    });
    final items = await client.feed();
    expect(seenHeaders['X-Core-Token'], 'tok');
    expect(items, hasLength(1));
    expect(items.single.likes, 7);
    expect(items.single.qualities.single.name, '720P');
  });

  test('social surfaces login requirement as needsLogin', () async {
    final client = clientWith(
      (method, uri, headers, body) async => (status: 401, body: jsonEncode({'error': 'login required'})),
    );
    await expectLater(
      client.social(section: 'following'),
      throwsA(isA<DouyinGatewayException>().having((e) => e.needsLogin, 'needsLogin', isTrue)),
    );
  });

  test('comments keep guestLimited and hasMore', () async {
    final client = clientWith(
      (method, uri, headers, body) async =>
          (status: 200, body: jsonEncode({'items': <Object?>[], 'hasMore': false, 'guestLimited': true})),
    );
    final page = await client.comments('1234567890123', reset: true);
    expect(page.guestLimited, isTrue);
    expect(page.items, isEmpty);
  });

  test('play exchanges the CDN url for the proxy url', () async {
    final client = clientWith((method, uri, headers, body) async {
      expect(method, 'POST');
      expect(jsonDecode(body!), {'url': 'https://cdn.example/v.mp4'});
      return (status: 200, body: jsonEncode({'routeId': 'rs-1', 'proxyUrl': 'http://127.0.0.1:9/stream/rs-1/v'}));
    });
    expect(await client.playProxyUrl('https://cdn.example/v.mp4'), contains('/stream/rs-1/'));
  });

  test('self is null when signed out', () async {
    final client = clientWith(
      (method, uri, headers, body) async => (status: 200, body: jsonEncode({'loggedIn': false})),
    );
    expect(await client.self(), isNull);
  });
}
