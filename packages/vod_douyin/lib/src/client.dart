import 'dart:convert';
import 'dart:io';

import 'package:vod_douyin/src/models.dart';

/// Where the local rust-core gateway listens and how to authenticate.
typedef DouyinEndpoint = ({Uri base, String token});

/// Supplies the running gateway endpoint, starting the core if needed.
typedef DouyinEndpointProvider = Future<DouyinEndpoint> Function();

/// One HTTP exchange with the gateway; injectable for tests.
typedef DouyinTransport = Future<({int status, String body})> Function(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
);

/// A gateway failure: [status] is the HTTP status, [message] the gateway's
/// `error` field when it sent one.
final class DouyinGatewayException implements Exception {
  /// Creates the exception.
  const new(this.status, this.message);

  /// HTTP status from the gateway.
  final int status;

  /// Gateway error text.
  final String message;

  /// The call needs a signed-in Douyin account.
  bool get needsLogin => status == 401;

  @override
  String toString() => 'DouyinGatewayException($status): $message';
}

/// Dart client for the rust-core Douyin gateway (`/api/dy/*`).
///
/// Feed, picks, search, author and comments work anonymously (the core
/// registers an anonymous ttwid itself). Following/friends and the account
/// lists need cookies injected through [saveCookies]. The core has no
/// write APIs: liking, collecting and watch-later are read-only lists.
final class DouyinGatewayClient {
  /// Creates a client; transport defaults to dart:io.
  new({required this._endpoint, DouyinTransport? transport}) : _transport = transport ?? _ioTransport;

  final DouyinEndpointProvider _endpoint;
  final DouyinTransport _transport;

  /// Recommended feed; each call advances the gateway's refresh index.
  Future<List<DyVideo>> feed() async => _videos(await _get('/api/dy/feed'));

  /// Picks (精选) for category [tab]; [page] continues, [reset] restarts.
  Future<({List<DyTab> tabs, List<DyVideo> items})> picks({int tab = 0, int? page, bool reset = false}) async {
    final json = await _get('/api/dy/picks', {
      'tab': '$tab',
      if (page != null) 'page': '$page',
      if (reset) 'reset': '1',
    });
    return (
      tabs: [
        for (final t in _items(json['tabs']))
          if (t is Map<String, Object?>) DyTab.fromJson(t),
      ],
      items: _videos(json),
    );
  }

  /// Following or friends feed; needs login.
  Future<DyPage<DyVideo>> social({required String section, String cursor = '0'}) async {
    final json = await _get('/api/dy/social', {'section': section, 'cursor': cursor});
    return DyPage(_videos(json), cursor: json['cursor']?.toString(), hasMore: json['hasMore'] == true);
  }

  /// Keyword search.
  Future<DyPage<DyVideo>> search(String query, {bool reset = false, String? cursor, String? searchId}) async {
    final json = await _get('/api/dy/search', {
      'q': query,
      if (reset) 'reset': '1',
      'cursor': ?cursor,
      'searchId': ?searchId,
    });
    return DyPage(_videos(json), cursor: json['cursor']?.toString(), hasMore: json['hasMore'] == true);
  }

  /// One video by aweme id.
  Future<DyVideo> video(String id) async {
    final json = await _get('/api/dy/video', {'id': id});
    final video = json['video'];
    if (video is! Map<String, Object?>) throw const DouyinGatewayException(502, 'video missing');
    return DyVideo.fromJson(video);
  }

  /// Exchanges a CDN play URL for the gateway's loopback proxy URL, which
  /// forwards the referer/UA the CDN requires and supports Range.
  Future<String> playProxyUrl(String url) async {
    final json = await _post('/api/dy/play', {'url': url});
    final proxy = json['proxyUrl'];
    if (proxy is! String || proxy.isEmpty) throw const DouyinGatewayException(502, 'proxyUrl missing');
    return proxy;
  }

  /// Comments of a video; the gateway keeps the cursor per video, so pass
  /// [reset] for the first page and omit it to continue.
  Future<DyPage<DyComment>> comments(String id, {bool reset = false}) async {
    final json = await _get('/api/dy/comments', {'id': id, if (reset) 'reset': '1'});
    return DyPage(
      [
        for (final c in _items(json['items']))
          if (c is Map<String, Object?>) DyComment.fromJson(c),
      ],
      hasMore: json['hasMore'] == true,
      guestLimited: json['guestLimited'] == true,
    );
  }

  /// Replies under one comment.
  Future<DyPage<DyComment>> replies(String id, String commentId, {bool reset = false, String? cursor}) async {
    final json = await _get('/api/dy/replies', {
      'id': id,
      'cid': commentId,
      if (reset) 'reset': '1',
      'cursor': ?cursor,
    });
    return DyPage(
      [
        for (final c in _items(json['items']))
          if (c is Map<String, Object?>) DyComment.fromJson(c),
      ],
      cursor: json['cursor']?.toString(),
      hasMore: json['hasMore'] == true,
      guestLimited: json['guestLimited'] == true,
    );
  }

  /// Author profile by sec_uid.
  Future<DyUser> user(String secUid) async {
    final json = await _get('/api/dy/user', {'secUid': secUid});
    final user = json['user'];
    if (user is! Map<String, Object?>) throw const DouyinGatewayException(502, 'user missing');
    return DyUser.fromJson(user);
  }

  /// Author works, or with [own] an account list: [section] is one of
  /// `liked`, `collected`, `history`, `later` (all need login).
  Future<DyPage<DyVideo>> userPosts(String secUid, {String? cursor, bool own = false, String section = ''}) async {
    final json = await _get('/api/dy/user/posts', {
      'sec_uid': secUid,
      'cursor': ?cursor,
      if (own) 'own': 'true',
      if (section.isNotEmpty) 'section': section,
    });
    return DyPage(_videos(json), cursor: json['cursor']?.toString(), hasMore: json['hasMore'] == true);
  }

  /// The signed-in profile, or null when no account cookies are stored.
  Future<DyUser?> self() async {
    final json = await _get('/api/dy/self');
    if (json['loggedIn'] != true) return null;
    final user = json['user'];
    return user is Map<String, Object?> ? DyUser.fromJson(user) : null;
  }

  /// Injects a `k=v; k=v` cookie string from the official login page.
  /// Cookies stay inside the core's files dir; Dart never persists them.
  Future<DyUser?> saveCookies(String cookieString) async {
    final json = await _post('/api/dy/cookies', {'cookieString': cookieString});
    final user = json['user'];
    return json['loggedIn'] == true && user is Map<String, Object?> ? DyUser.fromJson(user) : null;
  }

  List<DyVideo> _videos(Map<String, Object?> json) => [
    for (final v in _items(json['items']))
      if (v is Map<String, Object?> && (v['id']?.toString().isNotEmpty ?? false)) DyVideo.fromJson(v),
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
      throw DouyinGatewayException(result.status, 'gateway returned non-JSON');
    }
    final json = decoded is Map<String, Object?> ? decoded : const <String, Object?>{};
    if (result.status < 200 || result.status >= 300) {
      throw DouyinGatewayException(result.status, json['error']?.toString() ?? 'gateway error');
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
