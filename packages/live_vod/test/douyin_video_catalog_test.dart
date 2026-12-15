import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_vod/live_vod.dart';
import 'package:test/test.dart';
import 'package:vod_douyin/vod_douyin.dart';

DouyinVideoCatalog catalogWith(
  Future<({int status, String body})> Function(String, Uri, Map<String, String>, String?) transport,
) {
  final client = DouyinGatewayClient(
    endpoint: () async => (base: Uri.parse('http://127.0.0.1:9'), token: 'tok'),
    transport: transport,
  );
  return DouyinVideoCatalog(client: () => client);
}

Map<String, Object?> videoJson(String id) => {
  'id': id,
  'desc': 'caption $id',
  'author': 'author',
  'authorId': 'sec1',
  'playUrl': 'https://cdn.example/$id.mp4',
  'cover': 'https://img.example/$id.jpg',
  'durationMs': 15000,
  'createdAt': 1700000000000,
};

void main() {
  test('categories are feed plus gateway picks tabs', () async {
    final catalog = catalogWith((method, uri, headers, body) async {
      expect(uri.path, '/api/dy/picks');
      return (
        status: 200,
        body: jsonEncode({
          'tabs': [
            {'id': 0, 'name': '全部'},
            {'id': 300214, 'name': '小剧场'},
          ],
          'items': <Object?>[],
        }),
      );
    });
    final categories = await catalog.categories();
    expect(categories.map((c) => c.id), ['feed', 'picks:0', 'picks:300214']);
  });

  test('feed page maps gateway items and keeps paging open', () async {
    final catalog = catalogWith(
      (method, uri, headers, body) async => (
        status: 200,
        body: jsonEncode({
          'items': [videoJson('1234567890123')],
        }),
      ),
    );
    final page = await catalog.page(const VideoCatalogCategory(site: 'douyin', id: 'feed', name: '推荐'));
    expect(page.hasMore, isTrue);
    expect(page.items.single.id, '1234567890123');
    expect(page.items.single.duration, const Duration(seconds: 15));
  });

  test('detail resolves renditions through the play proxy', () async {
    final catalog = catalogWith((method, uri, headers, body) async {
      if (uri.path == '/api/dy/video') {
        return (status: 200, body: jsonEncode({'video': videoJson('1234567890123')}));
      }
      expect(uri.path, '/api/dy/play');
      return (status: 200, body: jsonEncode({'proxyUrl': 'http://127.0.0.1:9/stream/rs-1/v'}));
    });
    final parts = await catalog.detail(const PublicWebVideo(site: 'douyin', id: '1234567890123', title: 't'));
    expect(parts.single.id, '1234567890123:1');
    expect(parts.single.qualities.single.url, contains('/stream/rs-1/'));
  });

  test('detail rejects a mismatched id and invalid ids', () async {
    final catalog = catalogWith(
      (method, uri, headers, body) async => (status: 200, body: jsonEncode({'video': videoJson('9999999999999')})),
    );
    await expectLater(
      catalog.detail(const PublicWebVideo(site: 'douyin', id: '1234567890123', title: 't')),
      throwsA(isA<ApiChanged>()),
    );
    await expectLater(
      catalog.detail(const PublicWebVideo(site: 'douyin', id: 'abc', title: 't')),
      throwsA(isA<NotFound>()),
    );
  });

  test('gateway 401 maps to NeedsLogin', () async {
    final catalog = catalogWith(
      (method, uri, headers, body) async => (status: 401, body: jsonEncode({'error': 'login required'})),
    );
    await expectLater(catalog.categories(), throwsA(isA<NeedsLogin>()));
  });
}
