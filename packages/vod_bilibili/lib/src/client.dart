import 'dart:convert';
import 'dart:io';

import 'package:vod_bilibili/src/models.dart';

/// Where the local rust-core gateway listens and how to authenticate.
typedef BilibiliEndpoint = ({Uri base, String token});

/// Supplies the running gateway endpoint, starting the core if needed.
typedef BilibiliEndpointProvider = Future<BilibiliEndpoint> Function();

/// One HTTP exchange with the gateway; injectable for tests.
typedef BilibiliTransport = Future<({int status, String body})> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
);

/// A gateway failure: [status] is the HTTP status, [message] the gateway's
/// `error` field when it sent one.
final class BilibiliGatewayException implements Exception {
  /// Creates the exception.
  const new(this.status, this.message);

  /// HTTP status from the gateway.
  final int status;

  /// Gateway error text.
  final String message;

  @override
  String toString() => 'BilibiliGatewayException($status): $message';
}

/// What [BilibiliGatewayClient.interact] can do to a video.
enum BiliInteractAction {
  /// Like (`on`) or unlike.
  like('like'),

  /// Give one coin.
  coin('coin'),

  /// Triple: like, coin and favourite in one go.
  triple('triple'),

  /// Favourite (`on`) or unfavourite.
  favorite('favorite'),

  /// Add to (`on`) or remove from watch later.
  watchLater('watch_later');

  new(this.wireName);

  /// The gateway's action name.
  final String wireName;
}

/// Dart client for the rust-core Bilibili gateway (`/api/bili/*`).
///
/// The core owns the Bilibili session (QR sign-in cookies on device), WBI
/// signing and the DASH playback proxy; this client only speaks to the
/// loopback gateway. Browsing, search, detail, comments and danmaku work
/// signed out; interactions, favourites and watch later need sign-in.
final class BilibiliGatewayClient {
  /// Creates a client; transport defaults to dart:io.
  new({required this._endpoint, BilibiliTransport? transport}) : _transport = transport ?? _ioTransport;

  final BilibiliEndpointProvider _endpoint;
  final BilibiliTransport _transport;

  /// Home partitions and ranking categories.
  Future<({List<BiliPartition> home, List<BiliPartition> rank})> partitions() async {
    final json = await _get('/api/bili/partitions');
    return (home: _partitions(json['home']), rank: _partitions(json['rank']));
  }

  /// Recommended feed; [idx] is the fresh index (1, 2, 3… per refresh).
  Future<List<BiliVideo>> recommend({int idx = 1}) async {
    final json = await _get('/api/bili/recommend', {'idx': '${idx < 1 ? 1 : idx}'});
    return _videos(json);
  }

  /// One home partition's feed, paged from 1.
  Future<BiliPageResult<BiliVideo>> region(int tid, {int page = 1}) async {
    final json = await _get('/api/bili/region', {'tid': '$tid', 'page': '${page < 1 ? 1 : page}'});
    return BiliPageResult(_videos(json), hasMore: json['hasMore'] == true);
  }

  /// Popular videos, paged from 1.
  Future<BiliPageResult<BiliVideo>> popular({int page = 1}) async {
    final json = await _get('/api/bili/popular', {'page': '${page < 1 ? 1 : page}'});
    return BiliPageResult(_videos(json), hasMore: json['hasMore'] == true);
  }

  /// Ranking board for category [rid] (0 is the whole site).
  Future<List<BiliVideo>> ranking({int rid = 0}) async {
    final json = await _get('/api/bili/ranking', {'rid': '$rid'});
    return _videos(json);
  }

  /// Keyword search, paged from 1.
  Future<BiliPageResult<BiliVideo>> search(String query, {int page = 1}) async {
    final json = await _get('/api/bili/search', {'q': query, 'page': '${page < 1 ? 1 : page}'});
    return BiliPageResult(_videos(json), hasMore: json['hasMore'] == true);
  }

  /// Hot-search words.
  Future<List<BiliHotWord>> hot() async {
    final json = await _get('/api/bili/hot');
    return [
      for (final word in _items(json['items']))
        if (word is Map<String, Object?> && (word['keyword']?.toString().isNotEmpty ?? false))
          BiliHotWord.fromJson(word),
    ];
  }

  /// Video detail with parts, season, related videos and relation.
  Future<BiliDetail> detail(String bvid) async {
    final json = await _get('/api/bili/detail', {'bvid': bvid});
    final raw = json['video'];
    if (raw is! Map<String, Object?>) throw const BilibiliGatewayException(502, 'video missing');
    final season = json['season'];
    final relation = json['relation'];
    return BiliDetail(
      video: BiliVideo.fromJson(raw),
      parts: [
        for (final part in _items(json['pages']))
          if (part is Map<String, Object?>) BiliPart.fromJson(part),
      ],
      season: season is Map<String, Object?> ? BiliSeason.fromJson(season) : null,
      related: [
        for (final video in _items(json['related']))
          if (video is Map<String, Object?> && (video['bvid']?.toString().isNotEmpty ?? false))
            BiliVideo.fromJson(video),
      ],
      relation: relation is Map<String, Object?> ? BiliRelation.fromJson(relation) : const BiliRelation(),
    );
  }

  /// Resolves one part ([cid] of [bvid]) to a loopback proxy URL at
  /// quality [qn] (0 lets the core pick).
  Future<BiliPlayResult> play(String bvid, int cid, {int qn = 0}) async {
    final json = await _post('/api/bili/play', {'bvid': bvid, 'cid': cid, 'qn': qn});
    final proxy = json['proxyUrl'];
    if (proxy is! String || proxy.isEmpty) throw const BilibiliGatewayException(502, 'proxyUrl missing');
    return BiliPlayResult(
      routeId: json['routeId']?.toString() ?? '',
      proxyUrl: proxy,
      quality: (json['quality'] as num?)?.toInt() ?? 0,
      qualityLabel: json['qualityLabel']?.toString() ?? '',
      acceptQualities: [
        for (final quality in _items(json['acceptQualities']))
          if (quality is Map<String, Object?>) BiliQualityOption.fromJson(quality),
      ],
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
    );
  }

  /// Releases a playback route from [play]; best-effort.
  Future<void> releaseStream(String routeId) async {
    if (routeId.isEmpty) return;
    await _post('/api/stream/release', {'routeId': routeId});
  }

  /// Danmaku for one part; [durationMs] sizes the segment fetch.
  Future<List<BiliDanmaku>> danmaku(int cid, {int durationMs = 0}) async {
    final json = await _get('/api/bili/danmaku', {'cid': '$cid', 'durationMs': '$durationMs'});
    return [
      for (final line in _items(json['items']))
        if (line is Map<String, Object?>) BiliDanmaku.fromJson(line),
    ];
  }

  /// Comments for archive [aid]; [offset] continues a previous page
  /// (empty starts), [sort] 3 is hot, 2 is newest.
  Future<({List<BiliComment> items, String nextOffset, bool hasMore, int total, bool guestLimited})> comments(
    int aid, {
    String offset = '',
    int sort = 3,
  }) async {
    final json = await _get('/api/bili/comments', {
      'aid': '$aid',
      if (offset.isNotEmpty) 'offset': offset,
      'sort': '$sort',
    });
    return (
      items: _comments(json),
      nextOffset: json['nextOffset']?.toString() ?? '',
      hasMore: json['hasMore'] == true,
      total: (json['total'] as num?)?.toInt() ?? 0,
      guestLimited: json['guestLimited'] == true,
    );
  }

  /// Replies under comment [rpid] of archive [aid], paged from 1.
  Future<({List<BiliComment> items, bool hasMore, int total})> replies(int aid, int rpid, {int page = 1}) async {
    final json = await _get('/api/bili/replies', {'aid': '$aid', 'rpid': '$rpid', 'page': '${page < 1 ? 1 : page}'});
    return (items: _comments(json), hasMore: json['hasMore'] == true, total: (json['total'] as num?)?.toInt() ?? 0);
  }

  /// Whether the core holds a Bilibili session, and whose.
  Future<BiliAuthStatus> authStatus() async {
    final json = await _get('/api/bili/auth/status');
    final account = json['account'];
    return BiliAuthStatus(
      loggedIn: json['loggedIn'] == true,
      account: account is Map<String, Object?> ? BiliAccount.fromJson(account) : const BiliAccount(),
    );
  }

  /// A fresh QR sign-in code.
  Future<BiliQrCode> qrGenerate() async {
    final json = await _post('/api/bili/auth/qr', const {});
    final key = json['key']?.toString() ?? '';
    final png = json['qrPngBase64']?.toString() ?? '';
    if (key.isEmpty || png.isEmpty) throw const BilibiliGatewayException(502, 'qr code missing');
    return BiliQrCode(url: json['url']?.toString() ?? '', key: key, qrPngBase64: png);
  }

  /// Polls a QR sign-in [key]; on `success` the core stores the session.
  Future<BiliQrPoll> qrPoll(String key) async {
    final json = await _get('/api/bili/auth/poll', {'key': key});
    final account = json['account'];
    return BiliQrPoll(
      status: json['status']?.toString() ?? 'waiting',
      message: json['message']?.toString() ?? '',
      account: account is Map<String, Object?> ? BiliAccount.fromJson(account) : const BiliAccount(),
    );
  }

  /// Signs out: the core drops the stored session.
  Future<void> logout() async {
    await _post('/api/bili/auth/logout', const {});
  }

  /// Likes, coins, triples, favourites or watch-laters [bvid] ([aid] is
  /// needed for favourite/watch-later removal); returns the new relation.
  Future<BiliRelation> interact(BiliInteractAction action, String bvid, {int aid = 0, bool on = true}) async {
    final json = await _post('/api/bili/interact', {'action': action.wireName, 'bvid': bvid, 'aid': aid, 'like': on});
    final relation = json['relation'];
    return relation is Map<String, Object?> ? BiliRelation.fromJson(relation) : const BiliRelation();
  }

  /// One UP's uploads, newest first, paged from 1.
  Future<BiliPageResult<BiliVideo>> upVideos(int mid, {int page = 1}) async {
    final json = await _get('/api/bili/up', {'mid': '$mid', 'page': '${page < 1 ? 1 : page}'});
    return BiliPageResult(_videos(json), hasMore: json['hasMore'] == true);
  }

  /// The account's default favourites folder, paged from 1. Signed out,
  /// the gateway answers with an error.
  Future<BiliPageResult<BiliVideo>> favorites({int page = 1}) async {
    final json = await _get('/api/bili/favorites', {'page': '${page < 1 ? 1 : page}'});
    return BiliPageResult(_videos(json), hasMore: json['hasMore'] == true);
  }

  /// The account's watch-later list. Signed out, the gateway answers
  /// with an error.
  Future<List<BiliVideo>> watchLater() async {
    final json = await _get('/api/bili/watchlater');
    return _videos(json);
  }

  /// The gateway image-proxy request for a cover/avatar URL: the core
  /// fetches it with the headers the CDN requires.
  Future<({Uri uri, Map<String, String> headers})> imageRequest(String url) async {
    final endpoint = await _endpoint();
    return (
      uri: endpoint.base.replace(path: '/api/image', queryParameters: {'src': 'bili', 'url': url}),
      headers: {'X-Core-Token': endpoint.token},
    );
  }

  List<BiliPartition> _partitions(Object? value) => [
    for (final partition in _items(value))
      if (partition is Map<String, Object?>) BiliPartition.fromJson(partition),
  ];

  List<BiliVideo> _videos(Map<String, Object?> json) => [
    for (final video in _items(json['items']))
      if (video is Map<String, Object?> && (video['bvid']?.toString().isNotEmpty ?? false)) BiliVideo.fromJson(video),
  ];

  List<BiliComment> _comments(Map<String, Object?> json) => [
    for (final comment in _items(json['items']))
      if (comment is Map<String, Object?>) BiliComment.fromJson(comment),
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
      throw BilibiliGatewayException(result.status, 'gateway returned non-JSON');
    }
    final json = decoded is Map<String, Object?> ? decoded : const <String, Object?>{};
    if (result.status < 200 || result.status >= 300) {
      throw BilibiliGatewayException(result.status, json['error']?.toString() ?? 'gateway error');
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
