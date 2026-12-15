import 'package:meta/meta.dart';

/// One page of gateway results.
@immutable
final class HgPage<T> {
  /// Creates a page.
  const new(this.items, {this.cursor, this.hasMore = false});

  /// The items.
  final List<T> items;

  /// Cursor for the next page, when the gateway sent one.
  final String? cursor;

  /// Whether more pages exist.
  final bool hasMore;
}

/// A Hongguo short-drama series (one row of discover/search/rank).
@immutable
final class HgSeries {
  /// Creates a series.
  const new({
    required this.id,
    required this.title,
    this.coverUrl = '',
    this.abstract = '',
    this.score = '',
    this.category = '',
    this.statusText = '',
    this.displayStatus = '',
    this.episodeCount = 0,
    this.finished = false,
    this.actors = const [],
    this.tags = const [],
  });

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => HgSeries(
    id: _str(json['id']),
    title: _str(json['title']),
    coverUrl: _str(json['coverUrl']),
    abstract: _str(json['abstract']),
    score: _str(json['score']),
    category: _str(json['category']),
    statusText: _str(json['statusText']),
    displayStatus: _str(json['displayStatus']),
    episodeCount: _int(json['episodeCount']),
    finished: json['finished'] == true,
    actors: _strList(json['actors']),
    tags: _strList(json['tags']),
  );

  /// Series id.
  final String id;

  /// Title.
  final String title;

  /// Cover image URL (fetch through the gateway image proxy).
  final String coverUrl;

  /// Synopsis.
  final String abstract;

  /// Score text as the platform shows it.
  final String score;

  /// Category text.
  final String category;

  /// Raw status text.
  final String statusText;

  /// Display status (episode count / finished wording).
  final String displayStatus;

  /// Number of episodes.
  final int episodeCount;

  /// Whether the series is complete.
  final bool finished;

  /// Lead actors.
  final List<String> actors;

  /// Tags.
  final List<String> tags;

  /// JSON for the local follow/progress payload.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'coverUrl': coverUrl,
    'abstract': abstract,
    'score': score,
    'category': category,
    'statusText': statusText,
    'displayStatus': displayStatus,
    'episodeCount': episodeCount,
    'finished': finished,
    'actors': actors,
    'tags': tags,
  };
}

/// One episode of a series.
@immutable
final class HgEpisode {
  /// Creates an episode.
  const new({required this.id, required this.index, this.title = '', this.durationMs = 0, this.coverUrl = ''});

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => HgEpisode(
    id: _str(json['id']),
    index: _int(json['index']),
    title: _str(json['title']),
    durationMs: _int(json['durationMs']),
    coverUrl: _str(json['coverUrl']),
  );

  /// Episode id (the playback key).
  final String id;

  /// 1-based episode number as the gateway reports it.
  final int index;

  /// Episode title.
  final String title;

  /// Duration in milliseconds.
  final int durationMs;

  /// Episode cover URL.
  final String coverUrl;
}

/// Series detail: the series, its episodes and recommendations.
@immutable
final class HgSeriesDetail {
  /// Creates a detail.
  const new({required this.series, required this.episodes, this.recommends = const []});

  /// The series.
  final HgSeries series;

  /// Episodes in order.
  final List<HgEpisode> episodes;

  /// Recommended series.
  final List<HgSeries> recommends;
}

/// A resolved playback: a loopback proxy URL the player can open directly.
/// CENC decryption and DASH muxing happen inside the bridge; the URL is
/// released with `HongguoGatewayClient.releaseStream` when done.
@immutable
final class HgPlayback {
  /// Creates a playback.
  const new({
    required this.routeId,
    required this.proxyUrl,
    this.durationMs = 0,
    this.quality = '',
    this.qualities = const [],
    this.encrypted = false,
  });

  /// Stream route id for release.
  final String routeId;

  /// Loopback proxy URL for the player.
  final String proxyUrl;

  /// Duration in milliseconds.
  final int durationMs;

  /// Quality actually chosen.
  final String quality;

  /// Qualities on offer.
  final List<String> qualities;

  /// Whether the source was CENC-protected (decrypted by the bridge).
  final bool encrypted;
}

/// One rank board entry.
@immutable
final class HgRankItem {
  /// Creates a rank item.
  const new({
    required this.position,
    required this.seriesId,
    required this.title,
    this.coverUrl = '',
    this.score = '',
    this.actor = '',
    this.intro = '',
    this.episodeCount = 0,
  });

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => HgRankItem(
    position: _int(json['position']),
    seriesId: _str(json['seriesId']),
    title: _str(json['title']),
    coverUrl: _str(json['coverUrl']),
    score: _str(json['score']),
    actor: _str(json['actor']),
    intro: _str(json['intro']),
    episodeCount: _int(json['episodeCount']),
  );

  /// Rank position.
  final int position;

  /// Series id.
  final String seriesId;

  /// Title.
  final String title;

  /// Cover image URL.
  final String coverUrl;

  /// Score text.
  final String score;

  /// Lead actor text.
  final String actor;

  /// Intro text.
  final String intro;

  /// Number of episodes.
  final int episodeCount;
}

/// A rank content group (e.g. short drama) with its boards.
@immutable
final class HgRankContent {
  /// Creates a rank content.
  const new({required this.id, required this.name, this.selected = false, this.boards = const []});

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => HgRankContent(
    id: _str(json['id']),
    name: _str(json['name']),
    selected: json['selected'] == true,
    boards: [
      for (final b in _list(json['boards']))
        if (b is Map<String, Object?>)
          HgRankBoard(id: _str(b['id']), name: _str(b['name']), selected: b['selected'] == true),
    ],
  );

  /// Content id.
  final String id;

  /// Content name.
  final String name;

  /// Whether the gateway selected it.
  final bool selected;

  /// Boards under this content.
  final List<HgRankBoard> boards;
}

/// One rank board.
@immutable
final class HgRankBoard {
  /// Creates a rank board.
  const new({required this.id, required this.name, this.selected = false});

  /// Board id.
  final String id;

  /// Board name.
  final String name;

  /// Whether the gateway selected it.
  final bool selected;
}

/// Hot-search guesses and boards for the search page.
@immutable
final class HgHotSearch {
  /// Creates a hot search.
  const new({this.guesses = const [], this.boards = const []});

  /// Guessed keywords.
  final List<String> guesses;

  /// Hot boards.
  final List<HgHotBoard> boards;
}

/// One hot-search board.
@immutable
final class HgHotBoard {
  /// Creates a hot board.
  const new({required this.name, this.items = const []});

  /// Board name.
  final String name;

  /// Hot words.
  final List<HgHotWord> items;
}

/// One hot word.
@immutable
final class HgHotWord {
  /// Creates a hot word.
  const new({required this.word, this.seriesId = '', this.score = ''});

  /// The word.
  final String word;

  /// Series it points at, when any.
  final String seriesId;

  /// Heat score text.
  final String score;
}

/// One comment.
@immutable
final class HgComment {
  /// Creates a comment.
  const new({
    required this.id,
    required this.author,
    required this.text,
    this.avatar = '',
    this.likes = 0,
    this.replies = 0,
    this.score = '',
    this.replyTo = '',
    this.createdAtMs = 0,
  });

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => HgComment(
    id: _str(json['id']),
    author: _str(json['author']),
    text: _str(json['text']),
    avatar: _str(json['avatar']),
    likes: _int(json['likes']),
    replies: _int(json['replies']),
    score: _str(json['score']),
    replyTo: _str(json['replyTo']),
    createdAtMs: _int(json['createdAt']),
  );

  /// Comment id.
  final String id;

  /// Author name.
  final String author;

  /// Comment text.
  final String text;

  /// Avatar URL.
  final String avatar;

  /// Like count.
  final int likes;

  /// Reply count.
  final int replies;

  /// Score text (rating comments).
  final String score;

  /// Who this replies to.
  final String replyTo;

  /// Creation time, epoch milliseconds.
  final int createdAtMs;
}

/// One danmaku line.
@immutable
final class HgDanmaku {
  /// Creates a danmaku.
  const new({required this.id, required this.atMs, required this.text});

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) =>
      HgDanmaku(id: _str(json['id']), atMs: _int(json['atMs']), text: _str(json['text']));

  /// Danmaku id.
  final String id;

  /// Playback position in milliseconds.
  final int atMs;

  /// Text.
  final String text;
}

String _str(Object? value) => value?.toString() ?? '';

int _int(Object? value) => switch (value) {
  final int v => v,
  final num v => v.toInt(),
  final String v => int.tryParse(v) ?? 0,
  _ => 0,
};

List<Object?> _list(Object? value) => value is List<Object?> ? value : const [];

List<String> _strList(Object? value) => [
  for (final v in _list(value))
    if (v != null) v.toString(),
];
