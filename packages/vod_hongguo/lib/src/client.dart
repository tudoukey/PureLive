import 'dart:convert';
import 'dart:io';

import 'package:vod_hongguo/src/models.dart';

/// Where the local hg-bridge gateway listens and how to authenticate.
typedef HongguoEndpoint = ({Uri base, String token});

/// Supplies the running gateway endpoint, starting the bridge if needed.
typedef HongguoEndpointProvider = Future<HongguoEndpoint> Function();

/// One HTTP exchange with the gateway; injectable for tests.
typedef HongguoTransport = Future<({int status, String body})> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
);

/// A gateway failure: [status] is the HTTP status, [message] the gateway's
/// `error` field when it sent one.
final class HongguoGatewayException implements Exception {
  /// Creates the exception.
  const new(this.status, this.message);

  /// HTTP status from the gateway.
  final int status;

  /// Gateway error text.
  final String message;

  @override
  String toString() => 'HongguoGatewayException($status): $message';
}

/// Discover channels the bridge understands (bookmall tabs).
abstract final class HongguoChannels {
  /// Recommended feed.
  static const recommend = '推荐';

  /// Motion-comic dramas.
  static const motion = '漫剧';

  /// Live-action dramas.
  static const live = '真人剧';

  /// Find-a-drama mall.
  static const find = '找剧';

  /// All channels, in tab order.
  static const List<String> all = [recommend, motion, live, find];
}

/// Dart client for the hg-bridge Hongguo gateway (`/api/hg/*`).
///
/// Everything here is anonymous: the bridge registers its own device
/// identity, so discover/rank/search/series/playback/comments/danmaku need
/// no Hongguo login. Playback returns a loopback proxy URL; CENC
/// decryption and DASH audio/video muxing happen inside the bridge.
final class HongguoGatewayClient {
  /// Creates a client; transport defaults to dart:io.
  new({required this._endpoint, HongguoTransport? transport}) : _transport = transport ?? _ioTransport;

  final HongguoEndpointProvider _endpoint;
  final HongguoTransport _transport;

  /// Discover feed for [channel] (see [HongguoChannels]); [cursor]
  /// continues a previous page.
  Future<HgPage<HgSeries>> discover({String channel = HongguoChannels.recommend, String? cursor}) async {
    final json = await _get('/api/hg/discover', {'channel': channel, 'cursor': ?cursor});
    return HgPage(_series(json), cursor: json['cursor']?.toString(), hasMore: json['hasMore'] == true);
  }

  /// Rank boards; empty [content]/[board] lets the gateway pick defaults,
  /// and the returned contents describe every board on offer.
  Future<({List<HgRankContent> contents, HgPage<HgRankItem> page})> rank({
    String content = '',
    String board = '',
    String? cursor,
  }) async {
    final json = await _get('/api/hg/rank', {
      if (content.isNotEmpty) 'content': content,
      if (board.isNotEmpty) 'board': board,
      'cursor': ?cursor,
    });
    return (
      contents: [
        for (final c in _items(json['contents']))
          if (c is Map<String, Object?>) HgRankContent.fromJson(c),
      ],
      page: HgPage(
        [
          for (final it in _items(json['items']))
            if (it is Map<String, Object?> && (it['seriesId']?.toString().isNotEmpty ?? false)) HgRankItem.fromJson(it),
        ],
        cursor: json['cursor']?.toString(),
        hasMore: json['hasMore'] == true,
      ),
    );
  }

  /// Keyword search.
  Future<HgPage<HgSeries>> search(String query, {String? cursor}) async {
    final json = await _get('/api/hg/search', {'q': query, 'cursor': ?cursor});
    return HgPage(_series(json), cursor: json['cursor']?.toString(), hasMore: json['hasMore'] == true);
  }

  /// Hot-search guesses and boards.
  Future<HgHotSearch> hotSearch() async {
    final json = await _get('/api/hg/hot');
    return HgHotSearch(
      guesses: [
        for (final g in _items(json['guesses']))
          if (g != null) g.toString(),
      ],
      boards: [
        for (final b in _items(json['boards']))
          if (b is Map<String, Object?>)
            HgHotBoard(
              name: b['name']?.toString() ?? '',
              items: [
                for (final it in _items(b['items']))
                  if (it is Map<String, Object?>)
                    HgHotWord(
                      word: it['word']?.toString() ?? '',
                      seriesId: it['seriesId']?.toString() ?? '',
                      score: it['score']?.toString() ?? '',
                    ),
              ],
            ),
      ],
    );
  }

  /// Series detail with episodes and recommendations.
  Future<HgSeriesDetail> series(String id) async {
    final json = await _get('/api/hg/series', {'id': id});
    final raw = json['series'];
    if (raw is! Map<String, Object?>) throw const HongguoGatewayException(502, 'series missing');
    return HgSeriesDetail(
      series: HgSeries.fromJson(raw),
      episodes: [
        for (final ep in _items(json['episodes']))
          if (ep is Map<String, Object?> && (ep['id']?.toString().isNotEmpty ?? false)) HgEpisode.fromJson(ep),
      ],
      recommends: [
        for (final s in _items(json['recommends']))
          if (s is Map<String, Object?> && (s['id']?.toString().isNotEmpty ?? false)) HgSeries.fromJson(s),
      ],
    );
  }

  /// Resolves one episode to a loopback proxy URL (decrypted/muxed by the
  /// bridge). [quality] empty picks the bridge default.
  Future<HgPlayback> play(String episodeId, {String quality = ''}) async {
    final json = await _post('/api/hg/play', {'episodeId': episodeId, if (quality.isNotEmpty) 'quality': quality});
    final proxy = json['proxyUrl'];
    if (proxy is! String || proxy.isEmpty) throw const HongguoGatewayException(502, 'proxyUrl missing');
    return HgPlayback(
      routeId: json['routeId']?.toString() ?? '',
      proxyUrl: proxy,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      quality: json['quality']?.toString() ?? '',
      qualities: [
        for (final q in _items(json['qualities']))
          if (q != null) q.toString(),
      ],
      encrypted: json['encrypted'] == true,
    );
  }

  /// Releases a playback route from [play]; best-effort.
  Future<void> releaseStream(String routeId) async {
    if (routeId.isEmpty) return;
    await _post('/api/stream/release', {'routeId': routeId});
  }

  /// Comments for a series, or one episode when [episodeId] is given.
  Future<({HgPage<HgComment> page, int total})> comments(
    String seriesId, {
    String episodeId = '',
    String? cursor,
  }) async {
    final json = await _get('/api/hg/comments', {
      'seriesId': seriesId,
      if (episodeId.isNotEmpty) 'episodeId': episodeId,
      'cursor': ?cursor,
    });
    return (
      page: HgPage(
        [
          for (final c in _items(json['items']))
            if (c is Map<String, Object?>) HgComment.fromJson(c),
        ],
        cursor: json['cursor']?.toString(),
        hasMore: json['hasMore'] == true,
      ),
      total: (json['total'] as num?)?.toInt() ?? 0,
    );
  }

  /// Danmaku for one episode from [startMs] on.
  Future<({HgPage<HgDanmaku> page, int total})> danmaku(
    String seriesId,
    String episodeId, {
    int startMs = 0,
    String? cursor,
  }) async {
    final json = await _get('/api/hg/danmaku', {
      'seriesId': seriesId,
      'episodeId': episodeId,
      if (startMs > 0) 'startMs': '$startMs',
      'cursor': ?cursor,
    });
    return (
      page: HgPage(
        [
          for (final d in _items(json['items']))
            if (d is Map<String, Object?>) HgDanmaku.fromJson(d),
        ],
        cursor: json['cursor']?.toString(),
        hasMore: json['hasMore'] == true,
      ),
      total: (json['total'] as num?)?.toInt() ?? 0,
    );
  }

  /// The gateway image-proxy request for a cover URL: the bridge fetches
  /// it with the headers the CDN requires. Pass both to the image widget.
  Future<({Uri uri, Map<String, String> headers})> imageRequest(String url) async {
    final endpoint = await _endpoint();
    return (
      uri: endpoint.base.replace(path: '/api/image', queryParameters: {'url': url}),
      headers: {'X-Core-Token': endpoint.token},
    );
  }

  List<HgSeries> _series(Map<String, Object?> json) => [
    for (final s in _items(json['items']))
      if (s is Map<String, Object?> && (s['id']?.toString().isNotEmpty ?? false)) HgSeries.fromJson(s),
  ];

  List<Object?> _items(Object? value) => value is List<Object?> ? value : const [];

  Future<Map<String, Object?>> _get(String path, [Map<String, String> query = const {}]) =>
      _send('GET', path, query, null);

  Future<Map<String, Object?>> _post(String path, Map<String, Object?> body) =>
      _send('POST', path, const {}, jsonEncode(body));

  Future<Map<String, Object?>> _send(String method, String path, Map<String, String> query, String? body) async {
    final endpoint = await _endpoint();
    final uri = endpoint.base.replace(path: path, queryParameters: query.isEmpty ? null : query);
    final result = await _transport(method, uri, {
      'X-Core-Token': endpoint.token,
      if (body != null) 'Content-Type': 'application/json',
    }, body);
    Object? decoded;
    try {
      decoded = jsonDecode(result.body);
    } on FormatException {
      throw HongguoGatewayException(result.status, 'gateway returned non-JSON');
    }
    final json = decoded is Map<String, Object?> ? decoded : const <String, Object?>{};
    if (result.status < 200 || result.status >= 300) {
      throw HongguoGatewayException(result.status, json['error']?.toString() ?? 'gateway error');
    }
    return json;
  }

  static Future<({int status, String body})> _ioTransport(
    String method,
    Uri uri,
    Map<String, String> headers,
    String? body,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.openUrl(method, uri).timeout(const Duration(seconds: 30));
      headers.forEach(request.headers.set);
      if (body != null) request.write(body);
      final response = await request.close().timeout(const Duration(seconds: 60));
      final text = await response.transform(utf8.decoder).join();
      return (status: response.statusCode, body: text);
    } finally {
      client.close(force: true);
    }
  }
}
