import 'package:meta/meta.dart';
import 'package:vod_dongpian/src/flex.dart';

/// One catalog card (movie, series, anime, variety, short drama).
@immutable
final class DongpianCard {
  /// Creates a card.
  const new({
    required this.id,
    required this.title,
    this.workId = '',
    this.contentKind = '',
    this.year = 0,
    this.area = '',
    this.language = '',
    this.genres = const [],
    this.actors = const [],
    this.directors = const [],
    this.posterUrl = '',
    this.backdropUrl = '',
    this.remarks = '',
    this.description = '',
    this.heatValue = 0,
    this.score = '',
    this.playable = true,
  });

  /// Parses one wire card object.
  factory fromJson(Map<String, Object?> json) {
    var heat = flexDouble(json['heat_value']);
    if (heat == 0) heat = flexDouble(json['heat_score']);
    final availability = flexMap(json['availability']);
    final playable = switch ((json['playable'], availability, json['has_playback'])) {
      (final bool value, _, _) => value,
      (_, final Map<String, Object?> avail, _) when avail['playable'] is bool =>
        flexBool(avail['playable']) && !flexBool(avail['disabled']),
      (_, final Map<String, Object?> avail, _) when flexBool(avail['disabled']) => false,
      (_, _, final bool value) => value,
      _ => true,
    };
    return DongpianCard(
      id: firstNonEmpty([
        flexStr(json['variant_id']),
        flexStr(json['selected_variant_id']),
        flexStr(json['default_variant_id']),
        flexStr(json['id']),
      ]),
      workId: flexStr(json['work_id']),
      title: flexStr(json['title']),
      contentKind: flexStr(json['content_kind']),
      year: flexInt(json['year']),
      area: flexStr(json['area']),
      language: flexStr(json['language']),
      genres: cleanStrings(json['genres']),
      actors: cleanStrings(json['actors']),
      directors: cleanStrings(json['directors']),
      posterUrl: flexStr(json['poster_url']),
      backdropUrl: firstNonEmpty([flexStr(json['backdrop_url']), flexStr(json['carousel_url'])]),
      remarks: firstNonEmpty([flexStr(json['remarks']), flexStr(json['episode_progress_text'])]),
      description: firstNonEmpty([flexStr(json['description']), flexStr(json['summary'])]),
      heatValue: heat,
      score: firstNonEmpty([_flexScore(json['score']), _flexScore(json['douban_score']), _flexScore(json['rating'])]),
      playable: playable,
    );
  }

  static String _flexScore(Object? value) {
    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty || trimmed == '0' || trimmed == '0.0' ? '' : trimmed;
    }
    if (value is num && value > 0) return value.toDouble().toStringAsFixed(1);
    return '';
  }

  /// Variant id; detail/episodes are keyed by it.
  final String id;

  /// Work id grouping variants.
  final String workId;

  /// Title.
  final String title;

  /// Content kind (movie, series, anime, variety, short_drama, ...).
  final String contentKind;

  /// Year, 0 when unknown.
  final int year;

  /// Area.
  final String area;

  /// Language.
  final String language;

  /// Genres.
  final List<String> genres;

  /// Actors.
  final List<String> actors;

  /// Directors.
  final List<String> directors;

  /// Poster URL.
  final String posterUrl;

  /// Backdrop/carousel URL.
  final String backdropUrl;

  /// Remarks / episode progress text.
  final String remarks;

  /// Description.
  final String description;

  /// Heat value.
  final double heatValue;

  /// Score as text, empty when unrated.
  final String score;

  /// Whether playback is available.
  final bool playable;
}

/// One shelf of the home feed.
@immutable
final class DongpianFeedSection {
  /// Creates a section.
  const new({required this.id, required this.title, this.type = '', this.subtitle = '', this.cards = const []});

  /// Section id.
  final String id;

  /// Section type.
  final String type;

  /// Shelf title.
  final String title;

  /// Shelf subtitle.
  final String subtitle;

  /// Cards on the shelf.
  final List<DongpianCard> cards;
}

/// The home recommendation feed.
@immutable
final class DongpianHomeFeed {
  /// Creates a feed.
  const new({required this.sections, this.nextCursor = '', this.hasMore = false});

  /// Shelves.
  final List<DongpianFeedSection> sections;

  /// Cursor for the next feed page.
  final String nextCursor;

  /// Whether more feed pages exist.
  final bool hasMore;
}

/// One page of catalog browse/search results.
@immutable
final class DongpianBrowsePage {
  /// Creates a page.
  const new({required this.cards, required this.page, this.hasMore = false});

  /// Cards on this page.
  final List<DongpianCard> cards;

  /// Page number (1-based).
  final int page;

  /// Whether more pages exist.
  final bool hasMore;
}

/// One search suggestion.
@immutable
final class DongpianSuggestion {
  /// Creates a suggestion.
  const new({required this.label, this.subtitle = '', this.variantId = '', this.playable = false});

  /// Suggestion label.
  final String label;

  /// Subtitle.
  final String subtitle;

  /// Variant the suggestion opens, when direct.
  final String variantId;

  /// Whether it plays directly.
  final bool playable;
}

/// A direct playback entry attached to a short-drama card.
@immutable
final class DongpianPlaybackEntry {
  /// Creates an entry.
  const new({
    this.episodeId = '',
    this.token = '',
    this.displayName = '',
    this.episodeNumber = 0,
    this.providerId = '',
    this.playFrom = '',
    this.resolveRequired = false,
  });

  /// Episode id.
  final String episodeId;

  /// Episode token for resolve.
  final String token;

  /// Display name.
  final String displayName;

  /// Episode number.
  final int episodeNumber;

  /// Provider id.
  final String providerId;

  /// Play-from flag.
  final String playFrom;

  /// Whether the token must go through resolve.
  final bool resolveRequired;
}

/// One short-drama feed item.
@immutable
final class DongpianShortDramaItem {
  /// Creates an item.
  const new({required this.card, required this.playbackEntry});

  /// The card.
  final DongpianCard card;

  /// Its playback entry.
  final DongpianPlaybackEntry playbackEntry;
}

/// The short-drama feed.
@immutable
final class DongpianShortDramaFeed {
  /// Creates a feed.
  const new({required this.items, this.nextCursor = '', this.hasMore = false});

  /// Items.
  final List<DongpianShortDramaItem> items;

  /// Cursor for the next page.
  final String nextCursor;

  /// Whether more pages exist.
  final bool hasMore;
}

/// One day of the watch calendar.
@immutable
final class DongpianCalendarDay {
  /// Creates a day.
  const new({required this.day, required this.label, this.cards = const []});

  /// Day key (weekday label or date).
  final String day;

  /// Display label.
  final String label;

  /// Cards updating that day.
  final List<DongpianCard> cards;
}

/// A season/variant sibling of a work.
@immutable
final class DongpianSeasonVariant {
  /// Creates a variant.
  const new({required this.id, required this.title, this.season = '', this.remarks = ''});

  /// Variant id.
  final String id;

  /// Title.
  final String title;

  /// Season label.
  final String season;

  /// Remarks (episode progress or year).
  final String remarks;
}

/// Work detail for one variant.
@immutable
final class DongpianWorkDetail {
  /// Creates a detail.
  const new({
    required this.card,
    this.description = '',
    this.currentEpisodeCount = 0,
    this.totalEpisodeCount = 0,
    this.episodeProgressText = '',
    this.variants = const [],
  });

  /// The variant's card.
  final DongpianCard card;

  /// Full description.
  final String description;

  /// Episodes available now.
  final int currentEpisodeCount;

  /// Total episodes when known.
  final int totalEpisodeCount;

  /// Episode progress wording.
  final String episodeProgressText;

  /// Sibling seasons/variants.
  final List<DongpianSeasonVariant> variants;
}

/// One episode of a variant.
@immutable
final class DongpianEpisode {
  /// Creates an episode.
  const new({
    required this.id,
    required this.number,
    required this.title,
    required this.token,
    this.track = '',
    this.key = '',
    this.playbackCount = 0,
  });

  /// Episode id.
  final String id;

  /// Episode number.
  final int number;

  /// Track label.
  final String track;

  /// Episode key.
  final String key;

  /// Episode title.
  final String title;

  /// Episode token for resolve.
  final String token;

  /// Playback count.
  final int playbackCount;
}

/// One batch of episodes.
@immutable
final class DongpianEpisodePage {
  /// Creates a page.
  const new({
    required this.episodes,
    required this.offset,
    required this.limit,
    required this.totalCount,
    this.hasMore = false,
  });

  /// Episodes in this batch.
  final List<DongpianEpisode> episodes;

  /// Batch offset.
  final int offset;

  /// Batch limit.
  final int limit;

  /// Total episode count.
  final int totalCount;

  /// Whether more batches exist.
  final bool hasMore;
}

/// One playback line option for an episode.
@immutable
final class DongpianLineOption {
  /// Creates a line option.
  const new({
    required this.id,
    required this.providerId,
    required this.label,
    required this.url,
    required this.urlKind,
    this.resolveRequired = false,
    this.preferenceWeight = 0,
    this.quality = '',
  });

  /// Parses one wire line option.
  factory fromJson(Map<String, Object?> json) {
    final url = flexStr(json['url']);
    var kind = flexStr(json['url_kind']);
    final resolveRequired =
        flexBool(json['resolve_required']) || url.startsWith('resolve://') || kind == 'resolve_ticket';
    if (kind.isEmpty) {
      kind = url.startsWith('resolve://')
          ? 'resolve_ticket'
          : url.toLowerCase().contains('.m3u8')
          ? 'm3u8'
          : 'mp4';
    }
    final label = flexStr(json['label']);
    var quality = flexStr(json['quality']);
    if (quality.isEmpty) {
      final upper = label.toUpperCase();
      quality = upper.contains('4K')
          ? '4K'
          : upper.contains('1080')
          ? '1080P'
          : upper.contains('720')
          ? '720P'
          : label.contains('高清')
          ? 'HD'
          : '';
    }
    return DongpianLineOption(
      id: flexStr(json['id']),
      providerId: flexStr(json['provider_id']),
      label: label,
      url: url,
      urlKind: kind,
      resolveRequired: resolveRequired,
      preferenceWeight: flexInt(json['preference_weight']),
      quality: quality,
    );
  }

  /// Line id.
  final String id;

  /// Provider id.
  final String providerId;

  /// Display label.
  final String label;

  /// Stream URL, or a `resolve://` ticket when [resolveRequired].
  final String url;

  /// URL kind (m3u8, mp4, resolve_ticket, ...).
  final String urlKind;

  /// Whether [url] is a ticket for resolve-line.
  final bool resolveRequired;

  /// Server preference weight; higher sorts first.
  final int preferenceWeight;

  /// Quality label (4K, 1080P, 720P, HD).
  final String quality;
}

/// Resolved line options for one episode.
@immutable
final class DongpianEpisodeResolve {
  /// Creates a resolve result.
  const new({
    required this.episodeId,
    required this.episodeToken,
    required this.lines,
    this.displayName = '',
    this.episodeNumber = 0,
    this.prevEpisodeToken = '',
    this.nextEpisodeToken = '',
  });

  /// Episode id.
  final String episodeId;

  /// Episode token.
  final String episodeToken;

  /// Display name.
  final String displayName;

  /// Episode number.
  final int episodeNumber;

  /// Previous episode token.
  final String prevEpisodeToken;

  /// Next episode token.
  final String nextEpisodeToken;

  /// Line options, best first.
  final List<DongpianLineOption> lines;
}

/// A playable stream picked from an episode's lines.
@immutable
final class DongpianResolvedStream {
  /// Creates a resolved stream.
  const new({
    required this.streamUrl,
    required this.urlKind,
    this.providerId = '',
    this.label = '',
    this.headers = const {},
    this.episodeId = '',
    this.episodeToken = '',
    this.displayName = '',
    this.nextEpisodeToken = '',
    this.lines = const [],
  });

  /// Playable stream URL.
  final String streamUrl;

  /// URL kind (m3u8 or mp4).
  final String urlKind;

  /// Provider the stream came from.
  final String providerId;

  /// Line label.
  final String label;

  /// Headers the stream requires, when known.
  final Map<String, String> headers;

  /// Episode id.
  final String episodeId;

  /// Episode token.
  final String episodeToken;

  /// Display name.
  final String displayName;

  /// Next episode token.
  final String nextEpisodeToken;

  /// All line options, for manual switching.
  final List<DongpianLineOption> lines;
}

/// Session state.
@immutable
final class DongpianAuthInfo {
  /// Creates auth info.
  const new({
    required this.signedIn,
    this.isGuest = false,
    this.userId = '',
    this.nickname = '',
    this.quotaUsed = 0,
    this.quotaMax = 0,
  });

  /// Whether a real (imported) account session is active.
  final bool signedIn;

  /// Whether the session is an auto-created guest.
  final bool isGuest;

  /// User id.
  final String userId;

  /// Nickname.
  final String nickname;

  /// Quota used.
  final int quotaUsed;

  /// Quota limit.
  final int quotaMax;
}
