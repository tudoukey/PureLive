import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:live_vod/src/catalog/youtube.dart';
import 'package:meta/meta.dart';

/// One YouTube video card (home, search, channel, related).
@immutable
final class YtVideo {
  /// Creates a video card.
  const new({
    required this.id,
    required this.title,
    this.cover = '',
    this.author = '',
    this.authorId = '',
    this.duration = Duration.zero,
    this.viewText = '',
    this.publishedText = '',
    this.isShort = false,
  });

  /// Video id (11 chars).
  final String id;

  /// Title.
  final String title;

  /// Cover image URL.
  final String cover;

  /// Channel name.
  final String author;

  /// Channel id (`UC…`), empty when the card did not carry it.
  final String authorId;

  /// Duration; zero for Shorts/unknown.
  final Duration duration;

  /// View wording as the platform shows it (e.g. `1.2M views`).
  final String viewText;

  /// Publish wording as the platform shows it (e.g. `3 days ago`).
  final String publishedText;

  /// Whether the card is a Short.
  final bool isShort;

  /// The identity the shared player resolver takes.
  PublicWebVideo get publicVideo => PublicWebVideo(
    site: SiteIds.youtube,
    id: id,
    title: title,
    cover: cover,
    authorId: authorId,
    author: author,
    duration: duration,
    pageSource: isShort ? 'shorts' : 'videos',
  );
}

/// A YouTube channel header.
@immutable
final class YtChannel {
  /// Creates a channel.
  const new({
    required this.id,
    required this.name,
    this.handle = '',
    this.avatar = '',
    this.subscriberText = '',
    this.description = '',
  });

  /// Channel id.
  final String id;

  /// Channel name.
  final String name;

  /// `@handle` when shown.
  final String handle;

  /// Avatar URL.
  final String avatar;

  /// Subscriber wording as shown.
  final String subscriberText;

  /// Channel description when shown.
  final String description;
}

/// One YouTube comment.
@immutable
final class YtComment {
  /// Creates a comment.
  const new({
    required this.id,
    required this.author,
    required this.text,
    this.avatar = '',
    this.likeText = '',
    this.publishedText = '',
    this.replyCount = 0,
  });

  /// Comment id.
  final String id;

  /// Author handle/name.
  final String author;

  /// Comment text.
  final String text;

  /// Author avatar URL.
  final String avatar;

  /// Like wording as shown.
  final String likeText;

  /// Publish wording as shown.
  final String publishedText;

  /// Reply count when shown.
  final int replyCount;
}

/// A page of results with an opaque continuation for the next page.
@immutable
final class YtPage<T> {
  /// Creates a page.
  const new(this.items, {this.continuation});

  /// Items in platform order.
  final List<T> items;

  /// Token for the next page, null at the end. Never persisted.
  final String? continuation;
}

/// Watch-page detail: metadata, related videos and the comments token.
@immutable
final class YtDetail {
  /// Creates a detail.
  const new({
    required this.video,
    this.description = '',
    this.likeText = '',
    this.related = const [],
    this.commentsContinuation,
  });

  /// The video itself (title/author/views from the watch page).
  final YtVideo video;

  /// Description text.
  final String description;

  /// Like wording as shown.
  final String likeText;

  /// Related videos.
  final List<YtVideo> related;

  /// Token that loads the first comments page, null when comments are off.
  final String? commentsContinuation;
}

/// Anonymous YouTube on-demand client over the official InnerTube web
/// endpoints (`browse`/`search`/`next`), the same transport and per-site
/// proxy route as the live adapter. No account, no API key of our own:
/// the public web-client context the site itself ships. Playback resolves
/// through [YouTubeVideoCatalog.detail] (clear progressive MP4 formats
/// only; sign-in/age/paid refusals surface as [NeedsLogin]).
final class YouTubeVodClient {
  /// Creates a client on the app transport.
  new(this.http);

  /// Injected app transport (proxy policy applies per site).
  final LiveHttp http;
  String? _visitorData;
  late final YouTubeVideoCatalog _catalog = YouTubeVideoCatalog(http);

  Map<String, Object?> get _context => {
    'client': {
      'clientName': 'WEB',
      'clientVersion': '2.20260925.01.00',
      'hl': 'en',
      'gl': 'US',
      'visitorData': ?_visitorData,
    },
  };

  Future<Map<String, dynamic>> _call(String endpoint, Map<String, Object?> body, {CancelToken? cancel}) async {
    if (cancel?.isCancelled ?? false) throw const TransportFailure('youtube', TransportReason.cancelled);
    LiveResponse response;
    try {
      response = await http.send(
        LiveRequest.json(
          site: SiteIds.youtube,
          url: YouTubeApi.apiUrl(endpoint),
          json: {'context': _context, ...body},
          headers: YouTubeApi.apiHeaders,
          cancel: cancel,
        ),
      );
    } on TransportFailure catch (error) {
      throw TransportFailure(SiteIds.youtube, error.reason, 'YouTube request failed');
    }
    if (response.status == 401) throw const NeedsLogin('youtube', 'YouTube requires login');
    if (const {403, 412, 429}.contains(response.status)) {
      throw const RiskControl('youtube', detail: 'YouTube request refused');
    }
    if (response.status == 404) throw const NotFound('youtube', 'YouTube page unavailable');
    if (response.status != 200) throw NetworkFailure('youtube', 'YouTube HTTP ${response.status}');
    if (response.bytes.isEmpty || response.bytes.length > 16777216) {
      throw const ApiChanged('youtube', 'YouTube response bounds');
    }
    Object? decoded;
    try {
      decoded = jsonDecode(response.text);
    } on FormatException {
      throw const ApiChanged('youtube', 'YouTube response shape');
    }
    if (decoded is! Map<String, dynamic>) throw const ApiChanged('youtube', 'YouTube response shape');
    final visitor = jsonString(_map(decoded['responseContext'])['visitorData']);
    if (visitor != null && visitor.isNotEmpty && visitor.length <= 4096) _visitorData = visitor;
    return decoded;
  }

  /// Home feed (`FEwhat_to_watch`), paged by continuation.
  Future<YtPage<YtVideo>> home({String? continuation, CancelToken? cancel}) async {
    final root = await _call(
      'browse',
      continuation == null ? {'browseId': 'FEwhat_to_watch'} : {'continuation': continuation},
      cancel: cancel,
    );
    return parseVideoPage(root);
  }

  /// Keyword search (videos), paged by continuation.
  Future<YtPage<YtVideo>> search(String query, {String? continuation, CancelToken? cancel}) async {
    final q = query.trim();
    if (q.isEmpty) throw const FormatException('Empty YouTube search');
    final root = await _call(
      'search',
      continuation == null ? {'query': q, 'params': 'EgIQAQ=='} : {'continuation': continuation},
      cancel: cancel,
    );
    return parseVideoPage(root);
  }

  /// A channel's videos tab plus its header, paged by continuation.
  Future<({YtChannel channel, YtPage<YtVideo> page})> channel(
    String channelId, {
    String? continuation,
    CancelToken? cancel,
  }) async {
    if (!YouTubeApi.isChannelId(channelId)) throw const FormatException('Invalid YouTube channel');
    final root = await _call(
      'browse',
      continuation == null ? {'browseId': channelId, 'params': 'EgZ2aWRlb3PyBgQKAjoA'} : {'continuation': continuation},
      cancel: cancel,
    );
    return (channel: parseChannel(root, channelId), page: parseVideoPage(root));
  }

  /// Watch detail: metadata, related videos, comments token.
  Future<YtDetail> detail(YtVideo video, {CancelToken? cancel}) async {
    if (!YouTubeApi.isVideoId(video.id)) throw const FormatException('Invalid YouTube video');
    final root = await _call('next', {'videoId': video.id}, cancel: cancel);
    return parseDetail(root, video);
  }

  /// One comments page from a token ([YtDetail.commentsContinuation] first,
  /// then [YtPage.continuation]).
  Future<YtPage<YtComment>> comments(String continuation, {CancelToken? cancel}) async {
    if (continuation.isEmpty || continuation.length > 8192) throw const FormatException('Invalid comments token');
    final root = await _call('next', {'continuation': continuation}, cancel: cancel);
    return parseComments(root);
  }

  /// Playable renditions for [video] (clear progressive MP4, best first).
  Future<List<PublicVideoPart>> playParts(YtVideo video, {CancelToken? cancel}) =>
      _catalog.detail(video.publicVideo, cancel: cancel);

  /// Parses a browse/search response into video cards + continuation.
  static YtPage<YtVideo> parseVideoPage(Map<String, dynamic> root) {
    final items = <YtVideo>[];
    final seen = <String>{};
    for (final video in _videos(root)) {
      if (seen.add(video.id)) items.add(video);
      if (items.length >= 100) break;
    }
    if (items.isEmpty) throw const ApiChanged('youtube', 'No verified videos in the official response');
    return YtPage(List.unmodifiable(items), continuation: _continuation(root));
  }

  /// Parses the channel header of a browse response.
  static YtChannel parseChannel(Map<String, dynamic> root, String channelId) {
    for (final header in _all(root, 'c4TabbedHeaderRenderer')) {
      final name = _text(header['title']);
      if (name.isEmpty) continue;
      return YtChannel(
        id: jsonString(header['channelId']) ?? channelId,
        name: name,
        handle: _text(header['channelHandleText']),
        avatar: _image(header['avatar']),
        subscriberText: _text(header['subscriberCountText']),
      );
    }
    for (final header in _all(root, 'pageHeaderRenderer')) {
      final title = _text(_map(_map(header['pageTitle'])['content'])['content']).ifEmpty(_text(header['pageTitle']));
      final viewModel = _map(header['content']);
      final rows = _all(viewModel, 'metadataRowRenderer').toList();
      final handle = rows.isEmpty ? '' : _text(_map(rows.first['metadataParts'])['text']);
      if (title.isEmpty) continue;
      return YtChannel(
        id: channelId,
        name: title,
        handle: handle.startsWith('@') ? handle : '',
        avatar: _image(header),
      );
    }
    // Continuation pages carry no header; the caller keeps the first one.
    return YtChannel(id: channelId, name: '');
  }

  /// Parses a `next` watch response.
  static YtDetail parseDetail(Map<String, dynamic> root, YtVideo selected) {
    var title = selected.title;
    var author = selected.author;
    var authorId = selected.authorId;
    var viewText = selected.viewText;
    var publishedText = selected.publishedText;
    var description = '';
    var likeText = '';
    for (final primary in _all(root, 'videoPrimaryInfoRenderer')) {
      title = _text(primary['title']).ifEmpty(title);
      viewText = _text(
        _map(primary['viewCount'])['videoViewCountRenderer'] is Map
            ? _map(_map(primary['viewCount'])['videoViewCountRenderer'])['viewCount']
            : null,
      ).ifEmpty(viewText);
      publishedText = _text(primary['dateText']).ifEmpty(publishedText);
      for (final button in _all(primary['videoActions'], 'segmentedLikeDislikeButtonViewModel')) {
        likeText = _text(_map(button['likeButtonViewModel'])['likeCountText']).ifEmpty(likeText);
      }
      for (final toggle in _all(primary['videoActions'], 'toggleButtonRenderer')) {
        likeText = _text(_map(toggle['defaultText'])['accessibility']).ifEmpty(likeText);
      }
    }
    for (final secondary in _all(root, 'videoSecondaryInfoRenderer')) {
      final owner = _map(_map(secondary['owner'])['videoOwnerRenderer']);
      author = _text(owner['title']).ifEmpty(author);
      final endpoint = _map(_map(owner['navigationEndpoint'])['browseEndpoint']);
      final browseId = jsonString(endpoint['browseId']) ?? '';
      if (YouTubeApi.isChannelId(browseId)) authorId = browseId;
      description = _text(_map(secondary['attributedDescription'])['content'])
          .ifEmpty(_text(secondary['description']))
          .ifEmpty(description);
      if (description.isEmpty) {
        final expandable = _map(
          _map(secondary['expandableVideoDescriptionBodyRenderer'])['attributedDescriptionBodyText'],
        );
        description = _text(expandable['content']);
      }
    }
    final related = <YtVideo>[];
    final seen = <String>{selected.id};
    for (final video in _videos(root)) {
      if (seen.add(video.id)) related.add(video);
      if (related.length >= 60) break;
    }
    return YtDetail(
      video: YtVideo(
        id: selected.id,
        title: title,
        cover: selected.cover,
        author: author,
        authorId: authorId,
        duration: selected.duration,
        viewText: viewText,
        publishedText: publishedText,
        isShort: selected.isShort,
      ),
      description: description,
      likeText: likeText,
      related: List.unmodifiable(related),
      commentsContinuation: _commentsToken(root),
    );
  }

  /// Parses a comments continuation response (classic commentRenderer and
  /// the newer commentViewModel + entity payloads).
  static YtPage<YtComment> parseComments(Map<String, dynamic> root) {
    final entities = <String, Map<String, dynamic>>{};
    for (final mutation in _all(root, 'commentEntityPayload')) {
      final key = jsonString(mutation['key']) ?? '';
      if (key.isNotEmpty) entities[key] = mutation;
    }
    final items = <YtComment>[];
    final seen = <String>{};
    for (final row in _all(root, 'commentRenderer')) {
      final comment = _comment(row);
      if (comment != null && seen.add(comment.id)) items.add(comment);
    }
    if (items.isEmpty) {
      for (final row in _all(root, 'commentViewModel')) {
        final comment = _commentViewModel(row, entities);
        if (comment != null && seen.add(comment.id)) items.add(comment);
      }
    }
    return YtPage(List.unmodifiable(items.take(100)), continuation: _continuation(root));
  }

  static YtComment? _comment(Map<String, dynamic> row) {
    final id = jsonString(row['commentId']) ?? '';
    final text = _text(row['contentText']);
    if (id.isEmpty || text.isEmpty) return null;
    return YtComment(
      id: id,
      author: _text(row['authorText']),
      text: text,
      avatar: _image(row['authorThumbnail']),
      likeText: _text(row['voteCount']),
      publishedText: _text(row['publishedTimeText']),
      replyCount: jsonInt(row['replyCount']) ?? 0,
    );
  }

  static YtComment? _commentViewModel(Map<String, dynamic> row, Map<String, Map<String, dynamic>> entities) {
    final key = jsonString(row['commentKey']) ?? jsonString(row['commentId']) ?? '';
    final entity = entities[key];
    if (entity == null) return null;
    final properties = _map(entity['properties']);
    final author = _map(entity['author']);
    final toolbar = _map(entity['toolbar']);
    final id = jsonString(properties['commentId']) ?? key;
    final text = _text(_map(properties['content'])['content']).ifEmpty(_text(properties['content']));
    if (id.isEmpty || text.isEmpty) return null;
    return YtComment(
      id: id,
      author: jsonString(author['displayName']) ?? '',
      text: text,
      avatar: _image(author['avatarThumbnailUrl'] ?? author['avatar']),
      likeText: jsonString(toolbar['likeCountNotliked']) ?? jsonString(toolbar['likeCountLiked']) ?? '',
      publishedText: jsonString(properties['publishedTime']) ?? '',
      replyCount: jsonInt(toolbar['replyCount']) ?? 0,
    );
  }

  static String? _commentsToken(Map<String, dynamic> root) {
    // The comments section is the itemSectionRenderer whose header/section
    // identifier names comments; its continuationItemRenderer loads page 1.
    for (final section in _all(root, 'itemSectionRenderer')) {
      final identifier = jsonString(section['sectionIdentifier']) ?? '';
      final header = _text(_map(_map(section['header'])['commentsHeaderRenderer'])['title']);
      if (!identifier.contains('comment') && header.isEmpty) continue;
      final token = _continuation(section);
      if (token != null) return token;
    }
    for (final panel in _all(root, 'engagementPanelSectionListRenderer')) {
      if (!(jsonString(panel['panelIdentifier']) ?? '').contains('comment')) continue;
      final token = _continuation(panel);
      if (token != null) return token;
    }
    return null;
  }

  static String? _continuation(Object? root) {
    for (final item in _all(root, 'continuationItemRenderer')) {
      final endpoint = _map(item['continuationEndpoint']);
      final command = _map(endpoint['continuationCommand']);
      final token = jsonString(command['token']) ?? '';
      if (token.isNotEmpty && token.length <= 8192) return token;
    }
    return null;
  }

  static Iterable<YtVideo> _videos(Object? root) sync* {
    for (final key in const [
      'videoRenderer',
      'gridVideoRenderer',
      'compactVideoRenderer',
      'videoWithContextRenderer',
      'reelItemRenderer',
      'shortsLockupViewModel',
    ]) {
      // Order matters within one renderer family; families rarely mix in a
      // single list (home/search/channel/related each use one main family,
      // Shorts shelves the last two).
      for (final row in _all(root, key)) {
        final video = _card(row, shorts: key == 'reelItemRenderer' || key == 'shortsLockupViewModel');
        if (video != null) yield video;
      }
    }
  }

  static YtVideo? _card(Map<String, dynamic> row, {required bool shorts}) {
    var id = jsonString(row['videoId']) ?? '';
    if (id.isEmpty && shorts) {
      final command = _map(_map(row['onTap'])['innertubeCommand']);
      final endpoint = _map(command['reelWatchEndpoint']);
      id = jsonString(endpoint['videoId']) ?? '';
      if (id.isEmpty) {
        final entity = jsonString(row['entityId']) ?? '';
        final match = RegExp(r'([A-Za-z0-9_-]{11})$').firstMatch(entity);
        id = match?[1] ?? '';
      }
    }
    if (!YouTubeApi.isVideoId(id)) return null;
    if (row['isLive'] == true || row['upcomingEventData'] != null) return null;
    for (final overlay in _all(row['thumbnailOverlays'], 'thumbnailOverlayTimeStatusRenderer')) {
      if (const {'LIVE', 'UPCOMING'}.contains(overlay['style'])) return null;
    }
    final title = shorts
        ? _text(_map(row['overlayMetadata'])['primaryText']).ifEmpty(_text(row['headline']))
        : _text(row['title']).ifEmpty(_text(_map(row['headline'])['runs']));
    if (title.isEmpty || title.runes.length > 1024) return null;
    final author = _text(row['ownerText'] ?? row['shortBylineText'] ?? row['longBylineText'] ?? row['bylineText']);
    var authorId = '';
    for (final endpoint in _all(
      row['ownerText'] ?? row['shortBylineText'] ?? row['longBylineText'],
      'browseEndpoint',
    )) {
      final browseId = jsonString(endpoint['browseId']) ?? '';
      if (YouTubeApi.isChannelId(browseId)) {
        authorId = browseId;
        break;
      }
    }
    return YtVideo(
      id: id,
      title: title,
      cover: _image(row['thumbnail'] ?? row['thumbnailViewModel']),
      author: author,
      authorId: authorId,
      duration: shorts ? Duration.zero : _duration(_text(row['lengthText'])),
      viewText: _text(row['viewCountText'] ?? row['shortViewCountText']),
      publishedText: _text(row['publishedTimeText']),
      isShort: shorts,
    );
  }
}

Map<String, dynamic> _map(Object? value) => value is Map ? Map<String, dynamic>.from(value) : const {};

String _text(Object? value) {
  if (value is String) return value.trim();
  final map = _map(value);
  if (map['simpleText'] is String) return (map['simpleText'] as String).trim();
  if (map['content'] is String) return (map['content'] as String).trim();
  final runs = map['runs'];
  if (runs is List) return runs.map((run) => jsonString(_map(run)['text']) ?? '').join().trim();
  final accessibility = _map(_map(map['accessibility'])['accessibilityData'])['label'];
  return accessibility is String ? accessibility.trim() : '';
}

Iterable<Map<String, dynamic>> _all(Object? value, String key) sync* {
  final pending = <Object?>[value];
  var remaining = 250000;
  while (pending.isNotEmpty) {
    if (--remaining <= 0) throw const ApiChanged('youtube', 'YouTube traversal bounds');
    final current = pending.removeLast();
    if (current is Map) {
      if (current[key] is Map) yield _map(current[key]);
      pending.addAll(current.values.toList().reversed);
    } else if (current is List) {
      pending.addAll(current.reversed);
    }
  }
}

Duration _duration(String value) {
  if (!RegExp(r'^\d{1,3}:\d{2}(?::\d{2})?$').hasMatch(value)) return Duration.zero;
  var seconds = 0;
  for (final part in value.split(':')) {
    seconds = seconds * 60 + int.parse(part);
  }
  return Duration(seconds: seconds);
}

String _image(Object? value) {
  if (value is String) {
    final uri = Uri.tryParse(value);
    return uri != null && _imageHost(uri) ? value : '';
  }
  final pending = <Object?>[value];
  var remaining = 200;
  var best = '';
  var width = -1;
  while (pending.isNotEmpty && remaining-- > 0) {
    final current = pending.removeLast();
    if (current is Map) {
      final uri = Uri.tryParse(jsonString(current['url']) ?? '');
      final size = jsonInt(current['width']) ?? 0;
      if (uri != null && _imageHost(uri) && size > width) {
        best = uri.toString();
        width = size;
      }
      pending.addAll(current.values);
    } else if (current is List) {
      pending.addAll(current);
    }
  }
  return best;
}

bool _imageHost(Uri uri) =>
    uri.scheme == 'https' &&
    uri.userInfo.isEmpty &&
    uri.port == 443 &&
    (uri.host.endsWith('.ytimg.com') || uri.host.endsWith('.ggpht.com') || uri.host.endsWith('.googleusercontent.com'));

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
