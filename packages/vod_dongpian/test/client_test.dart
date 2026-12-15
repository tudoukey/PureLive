import 'dart:convert';

import 'package:test/test.dart';
import 'package:vod_dongpian/vod_dongpian.dart';

typedef _Result = ({int status, Map<String, String> headers, String body, Uri finalUri});

_Result _ok(Object? json, Uri uri, {Map<String, String> headers = const {}}) =>
    (status: 200, headers: headers, body: json is String ? json : jsonEncode(json), finalUri: uri);

void main() {
  group('protocol vectors', () {
    test('signature is HMAC-SHA256 hex over method/path/ts/nonce', () {
      expect(
        signDongpianRequest(
          secret: dongpianDefaultHmacSecret,
          method: 'GET',
          pathAndQuery: '/v1/feed/home?scope=public&mode=preview',
          timestamp: '1700000000000',
          nonce: 'abcd',
        ),
        '817e8daf0e4b96a0dbe0b361c48789927ca620a194fde8bb435f19897af6afd2',
      );
    });

    test('secret extraction prefers the hex near the signature header', () {
      const rotated = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
      const near = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      expect(extractDongpianSecret('var a="$rotated"; x-ai-movie-signature:"$near"'), near);
      expect(extractDongpianSecret('var a="$rotated";'), '');
    });

    test('cookie import parsing', () {
      expect(parseDongpianSessionCookie('tok-1'), 'tok-1');
      expect(parseDongpianSessionCookie('Cookie: ai_movie_session=tok-2; Path=/; HttpOnly'), 'tok-2');
      expect(parseDongpianSessionCookie('other=1; ai_movie_session="tok-3"'), 'tok-3');
      expect(() => parseDongpianSessionCookie('other=1'), throwsFormatException);
    });
  });

  DongpianClient clientWith(
    Future<_Result> Function(String method, Uri uri, Map<String, String> headers, String? body) transport, {
    String cookie = '',
  }) => DongpianClient(
    transport: transport,
    cookie: cookie,
    nowMillis: () => 1700000000000,
    nonceProvider: () => 'abcd',
    gatewayRetryDelay: Duration.zero,
  );

  test('home feed sends signed headers and parses sections', () async {
    late Map<String, String> seenHeaders;
    final client = clientWith((method, uri, headers, body) async {
      seenHeaders = headers;
      expect(uri.path, '/v1/feed/home');
      expect(uri.queryParameters['scope'], 'public');
      return _ok({
        'sections': [
          {
            'id': 's1',
            'type': 'hot',
            'title': '热门推荐',
            'cards': [
              {
                'variant_id': 'v1',
                'title': '剧一',
                'year': '2026',
                'score': 8.25,
                'genres': ['动作', ''],
                'availability': {'playable': true, 'disabled': false},
              },
              {'id': '', 'title': ''},
            ],
          },
        ],
        'next_cursor': 'cur-2',
        'has_more': true,
      }, uri);
    });
    final feed = await client.homeFeed();
    expect(feed.sections.single.cards.single.id, 'v1');
    expect(feed.sections.single.cards.single.year, 2026);
    expect(feed.sections.single.cards.single.score, '8.3');
    expect(feed.nextCursor, 'cur-2');
    expect(seenHeaders['x-ai-movie-timestamp'], '1700000000000');
    expect(seenHeaders['x-ai-movie-nonce'], 'abcd');
    expect(seenHeaders['x-ai-movie-client-name'], 'movie-search-frontend');
    expect(seenHeaders['x-ai-movie-signature'], isNotEmpty);
    expect(seenHeaders.containsKey('Cookie'), isFalse);
  });

  test('catalog search sends fast-search params and filters', () async {
    late Uri seenUri;
    final client = clientWith((method, uri, headers, body) async {
      seenUri = uri;
      return _ok({
        'cards': [
          {'variant_id': 'v9', 'title': '搜到的剧', 'content_kind': 'series'},
        ],
        'pagination': {'page': 2, 'has_more': false},
      }, uri);
    });
    final page = await client.browseCatalog(query: '终极', kind: 'series', sort: 'trending', page: 2);
    expect(page.cards.single.title, '搜到的剧');
    expect(page.page, 2);
    expect(seenUri.queryParameters['q'], '终极');
    expect(seenUri.queryParameters['query_mode'], 'fast_v3');
    expect(seenUri.queryParameters['kind'], 'series');
    expect(seenUri.queryParameters['window'], 'week');
  });

  test('detail and episodes parse variants and pagination', () async {
    final client = clientWith((method, uri, headers, body) async {
      if (uri.path.endsWith('/detail')) {
        return _ok({
          'card': {'variant_id': 'v1', 'title': '剧一', 'description': '简介'},
          'current_episode_count': '12',
          'total_episode_count': 24,
          'variants': [
            {'variant_id': 'v1', 'title': '第一季', 'available_episode_count': 12, 'episode_count': 24},
            {'variant_id': 'v2', 'title': '第二季', 'year': 2027},
          ],
        }, uri);
      }
      expect(uri.queryParameters['fallback'], 'default');
      return _ok({
        'episodes': [
          {'id': 'e1', 'number': '1', 'title': '第1集', 'token': 'tok-e1', 'playback_count': '100'},
          {'id': 'e2', 'number': 2, 'title': '第2集', 'token': 'tok-e2'},
        ],
        'episode_pagination': {'offset': 0, 'limit': 48, 'total_count': 24, 'has_more': true},
      }, uri);
    });
    final detail = await client.detail('v1');
    expect(detail.currentEpisodeCount, 12);
    expect(detail.variants.first.remarks, '更新至12集 / 共24集');
    expect(detail.variants.last.remarks, '2027');
    final episodes = await client.episodes('v1');
    expect(episodes.episodes.first.token, 'tok-e1');
    expect(episodes.totalCount, 24);
    expect(episodes.hasMore, isTrue);
  });

  test('resolve sorts lines; resolve-line auto-creates a guest session', () async {
    final seenPaths = <String>[];
    String? resolveLineCookie;
    var resolveLineCalls = 0;
    final client = clientWith((method, uri, headers, body) async {
      seenPaths.add(uri.path);
      switch (uri.path) {
        case '/v1/playback/resolve/tok-e1':
          return _ok({
            'current_episode': {
              'id': 'e1',
              'token': 'tok-e1',
              'display_name': '第1集',
              'episode_number': 1,
              'next_episode_token': 'tok-e2',
            },
            'line_options': [
              {
                'id': 'l2',
                'provider_id': 'yyzy1080',
                'label': '直连',
                'url': 'https://cdn.example.com/a.m3u8',
                'preference_weight': 10,
              },
              {
                'id': 'l1',
                'provider_id': 'official',
                'label': '官方1080',
                'url': 'resolve://ticket-1',
                'preference_weight': 5,
              },
            ],
          }, uri);
        case '/v1/playback/resolve-line':
          resolveLineCalls++;
          resolveLineCookie = headers['Cookie'];
          if (resolveLineCalls == 1) {
            return (
              status: 401,
              headers: const <String, String>{},
              body: jsonEncode({
                'error': {'code': 'playback_user_session_required', 'message': '登录后播放'},
              }),
              finalUri: uri,
            );
          }
          return _ok({
            'line': {
              'id': 'l1',
              'provider_id': 'official',
              'label': '官方1080',
              'url': 'https://cdn.example.com/official.m3u8',
            },
          }, uri);
        case '/v1/users/anonymous':
          return _ok({
            'session_token': 'guest-tok',
            'user': {'id': 'g1', 'display_name': '游客'},
          }, uri);
        default:
          return _ok(const <String, Object?>{}, uri);
      }
    });
    final resolved = await client.resolveEpisode('tok-e1');
    expect(resolved.lines.map((l) => l.id), ['l1', 'l2']);
    expect(resolved.lines.first.resolveRequired, isTrue);
    expect(resolved.nextEpisodeToken, 'tok-e2');

    final stream = await client.resolvePlayable('tok-e1');
    expect(stream.streamUrl, 'https://cdn.example.com/official.m3u8');
    expect(stream.providerId, 'official');
    expect(seenPaths, contains('/v1/users/anonymous'));
    expect(resolveLineCookie, 'ai_movie_session=guest-tok');
    expect(client.guestToken, 'guest-tok');
  });

  test('secret rotation self-heals from the web bundle', () async {
    const rotated = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    final signatures = <String>[];
    final client = clientWith((method, uri, headers, body) async {
      if (uri.path == '/') {
        return _ok('<html><script src="/assets/movie-card-runtime-abc.js"></script></html>', uri);
      }
      if (uri.path.endsWith('.js')) {
        return _ok('const s="x-ai-movie-signature";const k="$rotated";', uri);
      }
      signatures.add(headers['x-ai-movie-signature'] ?? '');
      if (signatures.length == 1) {
        return (
          status: 401,
          headers: const <String, String>{},
          body: jsonEncode({
            'error': {'code': 'invalid_request_signature', 'message': 'bad signature'},
          }),
          finalUri: uri,
        );
      }
      return _ok({'sections': <Object?>[], 'has_more': false}, uri);
    });
    final feed = await client.homeFeed();
    expect(feed.sections, isEmpty);
    expect(client.hmacSecret, rotated);
    expect(signatures.length, 2);
    expect(signatures.first, isNot(signatures.last));
    expect(
      signatures.last,
      signDongpianRequest(
        secret: rotated,
        method: 'GET',
        pathAndQuery: '/v1/feed/home?scope=public&mode=preview&sections=6&cards=12',
        timestamp: '1700000000000',
        nonce: 'abcd',
      ),
    );
  });

  test('imported cookie takes precedence and auth status verifies it', () async {
    String? seenCookie;
    final client = clientWith((method, uri, headers, body) async {
      seenCookie = headers['Cookie'];
      if (uri.path == '/v1/users/me') {
        return _ok({'id': 'u1', 'display_name': '阿懂', 'authenticated': true}, uri);
      }
      if (uri.path == '/v1/users/me/quota') {
        return _ok({
          'quota': {'used_tokens': 30, 'limit_tokens': 100},
        }, uri);
      }
      return _ok(const <String, Object?>{}, uri);
    }, cookie: 'ai_movie_session=account-tok; Path=/');
    final info = await client.authStatus();
    expect(info.signedIn, isTrue);
    expect(info.isGuest, isFalse);
    expect(info.nickname, '阿懂');
    expect(info.quotaUsed, 30);
    expect(info.quotaMax, 100);
    expect(seenCookie, 'ai_movie_session=account-tok');
    client.logout();
    expect(client.hasSession, isFalse);
  });

  test('gateway 503 retries once', () async {
    var calls = 0;
    final client = clientWith((method, uri, headers, body) async {
      calls++;
      if (calls == 1) {
        return (status: 503, headers: const <String, String>{}, body: 'busy', finalUri: uri);
      }
      return _ok({'suggestions': <Object?>[]}, uri);
    });
    expect(await client.suggest('终'), isEmpty);
    expect(calls, 2);
  });
}
