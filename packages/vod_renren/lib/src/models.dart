import 'package:meta/meta.dart';
import 'package:vod_renren/src/flex.dart';
import 'package:vod_renren/src/protocol.dart';

/// One page of list results.
@immutable
final class RenrenPage<T> {
  /// Creates a page.
  const new({required this.items, this.page = 1, this.total = 0, this.hasMore = false, this.nextCursor = ''});

  /// The items.
  final List<T> items;

  /// Page number (1-based) when the endpoint pages by number.
  final int page;

  /// Total count when the endpoint reports one, else 0.
  final int total;

  /// Whether more pages exist.
  final bool hasMore;

  /// Cursor for the next page (search), empty when none.
  final String nextCursor;
}

/// A top-level home navigation channel.
@immutable
final class RenrenChannel {
  /// Creates a channel.
  const new({required this.id, required this.name, required this.position, this.target = ''});

  /// Channel id.
  final String id;

  /// Display name.
  final String name;

  /// Home-page position key to fetch this channel with.
  final String position;

  /// Raw target from the API, empty for the index channel.
  final String target;
}

/// A hero carousel item on a home channel page.
@immutable
final class RenrenBanner {
  /// Creates a banner.
  const new({required this.id, required this.dramaId, required this.title, this.subtitle = '', this.coverUrl = ''});

  /// Banner id.
  final String id;

  /// Drama the banner opens, empty when it opens something else.
  final String dramaId;

  /// Title.
  final String title;

  /// Subtitle.
  final String subtitle;

  /// Cover image URL.
  final String coverUrl;
}

/// A curated shelf on a home channel page.
@immutable
final class RenrenSection {
  /// Creates a section.
  const new({required this.id, required this.name, required this.items});

  /// Section id.
  final String id;

  /// Shelf name.
  final String name;

  /// Dramas on the shelf.
  final List<RenrenDrama> items;
}

/// A channel's endless 猜你喜欢 shelf; its dramas come from the recommend
/// flow, not from the home page itself.
@immutable
final class RenrenInfoFlow {
  /// Creates a flow handle.
  const new({required this.componentId, required this.name, this.playlet = false});

  /// Component id the recommend flow is keyed by.
  final String componentId;

  /// Shelf name.
  final String name;

  /// Whether this is the short-drama (PLAYLET) flow.
  final bool playlet;
}

/// One batch of a [RenrenInfoFlow].
@immutable
final class RenrenFlowPage {
  /// Creates a flow page.
  const new({required this.items, required this.next, required this.hasMore});

  /// Dramas in this batch.
  final List<RenrenDrama> items;

  /// Position to ask for next.
  final int next;

  /// Whether more batches exist.
  final bool hasMore;
}

/// One page of a home channel feed.
@immutable
final class RenrenHomePage {
  /// Creates a home page.
  const new({required this.banners, required this.sections, required this.page, required this.hasMore, this.flow});

  /// Hero carousel items.
  final List<RenrenBanner> banners;

  /// Curated shelves.
  final List<RenrenSection> sections;

  /// The 猜你喜欢 flow closing this page, when present.
  final RenrenInfoFlow? flow;

  /// Page number (1-based).
  final int page;

  /// Whether more home pages exist.
  final bool hasMore;
}

/// One series, movie, anime, documentary, variety show or short drama.
@immutable
final class RenrenDrama {
  /// Creates a drama.
  const new({
    required this.id,
    required this.title,
    this.enName = '',
    this.subtitle = '',
    this.coverUrl = '',
    this.dramaType = '',
    this.area = '',
    this.year = '',
    this.score = '',
    this.statusText = '',
    this.serialStatus = '',
    this.plotType = '',
    this.feeMode = '',
    this.cornerMark = '',
    this.brief = '',
    this.actors = '',
    this.director = '',
    this.episodeTotal = 0,
    this.tags = const [],
  });

  /// Parses one raw drama object (home/search/filter/rank/favorites rows).
  factory fromJson(Map<String, Object?> json) {
    final plotTypeList = cleanStrings(json['plotTypeList']);
    final tags = switch ((
      cleanStrings(json['specialTagList']),
      cleanStrings(json['specialLabelList']),
      cleanStrings(json['specificTagList']),
      cleanStrings(json['normalTagList']),
    )) {
      (final List<String> a, _, _, _) when a.isNotEmpty => a,
      (_, final List<String> b, _, _) when b.isNotEmpty => b,
      (_, _, final List<String> c, _) when c.isNotEmpty => c,
      (_, _, _, final List<String> d) => d,
    };
    final episodeTotal = flexInt(json['episodeTotal']);
    return RenrenDrama(
      id: firstNonEmpty([flexStr(json['dramaId']), flexStr(json['id'])]),
      title: stripHtml(flexStr(json['title'])),
      enName: flexStr(json['enName']),
      subtitle: stripHtml(
        firstNonEmpty([flexStr(json['subtitle']), flexStr(json['subTitle']), flexStr(json['shortDesc'])]),
      ),
      coverUrl: normalizeRenrenImageUrl(
        firstNonEmpty([
          flexStr(json['coverUrl']),
          flexStr(json['cover']),
          flexStr(json['verticalUrl']),
          flexStr(json['cover3Url']),
        ]),
      ),
      dramaType: flexStr(json['dramaType']),
      area: flexStr(json['area']),
      year: flexStr(json['year']),
      score: flexStr(json['score']),
      statusText: flexStr(json['playStatus']),
      serialStatus: flexStr(json['serialStatus']),
      plotType: firstNonEmpty([flexStr(json['plotType']), plotTypeList.join('/')]),
      feeMode: flexStr(json['feeMode']),
      cornerMark: flexStr(json['cornerMark']),
      brief: stripHtml(firstNonEmpty([flexStr(json['brief']), flexStr(json['description'])])),
      actors: flexStr(json['actor']),
      director: flexStr(json['director']),
      episodeTotal: episodeTotal != 0 ? episodeTotal : flexInt(json['episodeCount']),
      tags: tags,
    );
  }

  /// Drama id.
  final String id;

  /// Title.
  final String title;

  /// English/original name.
  final String enName;

  /// Subtitle or short description line.
  final String subtitle;

  /// Cover image URL.
  final String coverUrl;

  /// TV, MOVIE, PLAYLET, COMIC, VARIETY or DOCUMENTARY.
  final String dramaType;

  /// Region.
  final String area;

  /// Year as text.
  final String year;

  /// Score as text ("9.3"), empty when unrated.
  final String score;

  /// Play status wording (已完结·全8集).
  final String statusText;

  /// Serial status code (END, ...).
  final String serialStatus;

  /// Plot types (动作/惊悚).
  final String plotType;

  /// Fee mode (free, vip, ...).
  final String feeMode;

  /// Corner badge (4K, ...).
  final String cornerMark;

  /// Synopsis, HTML stripped.
  final String brief;

  /// Actors line (search rows).
  final String actors;

  /// Director line (search rows).
  final String director;

  /// Episode count when known.
  final int episodeTotal;

  /// Special tags.
  final List<String> tags;

  /// Short Chinese label for [dramaType].
  String get dramaTypeLabel => switch (dramaType) {
    'TV' => '电视剧',
    'MOVIE' => '电影',
    'PLAYLET' => '短剧',
    'COMIC' => '动漫',
    'VARIETY' => '综艺',
    'DOCUMENTARY' => '纪录片',
    _ => dramaType,
  };
}

/// One selectable value inside a filter row.
@immutable
final class RenrenFilterOption {
  /// Creates an option.
  const new({required this.name, required this.value});

  /// Display name.
  final String name;

  /// Value sent back in a filter search.
  final String value;
}

/// One filter dimension (dramaType, area, year, plotType, sort, ...).
@immutable
final class RenrenFilterRow {
  /// Creates a row.
  const new({required this.type, required this.name, required this.options});

  /// Dimension key sent in a filter search.
  final String type;

  /// Display name.
  final String name;

  /// Selectable values.
  final List<RenrenFilterOption> options;
}

/// Active filter selections for a filter search.
@immutable
final class RenrenFilterQuery {
  /// Creates a query.
  const new({
    this.dramaType = '',
    this.area = '',
    this.year = '',
    this.plotType = '',
    this.sort = '',
    this.contentLabel = '',
    this.page = 1,
    this.rows = 30,
  });

  /// Drama type value.
  final String dramaType;

  /// Area value.
  final String area;

  /// Year value.
  final String year;

  /// Plot type value.
  final String plotType;

  /// Sort value; empty means hot.
  final String sort;

  /// Content label value.
  final String contentLabel;

  /// Page (1-based).
  final int page;

  /// Rows per page.
  final int rows;
}

/// One leaderboard tab inside a [RenrenRankContainer].
@immutable
final class RenrenRankBoard {
  /// Creates a board.
  const new({required this.id, required this.name, this.type = '', this.rules = ''});

  /// Board id for rank list requests.
  final int id;

  /// Board name.
  final String name;

  /// Board type code.
  final String type;

  /// Ranking rules wording.
  final String rules;
}

/// Related leaderboards grouped together (热播榜 and its tabs).
@immutable
final class RenrenRankContainer {
  /// Creates a container.
  const new({required this.id, required this.name, required this.boards});

  /// Container id.
  final int id;

  /// Container name.
  final String name;

  /// Boards inside.
  final List<RenrenRankBoard> boards;
}

/// One trending search entry.
@immutable
final class RenrenHotSearchItem {
  /// Creates an entry.
  const new({
    required this.dramaId,
    required this.title,
    this.coverUrl = '',
    this.score = '',
    this.cornerMark = '',
    this.year = '',
    this.tags = const [],
    this.heat = '',
  });

  /// Drama id.
  final String dramaId;

  /// Title.
  final String title;

  /// Cover image URL.
  final String coverUrl;

  /// Score as text.
  final String score;

  /// Corner badge.
  final String cornerMark;

  /// Year as text.
  final String year;

  /// Special tags.
  final List<String> tags;

  /// Heat/sort value as text.
  final String heat;
}

/// One playable episode of a drama.
@immutable
final class RenrenEpisode {
  /// Creates an episode.
  const new({
    required this.id,
    required this.sid,
    required this.episodeNo,
    this.title = '',
    this.text = '',
    this.feeMode = '',
  });

  /// Episode id.
  final String id;

  /// Episode sid, the key playback resolution takes.
  final String sid;

  /// Episode number (1-based).
  final int episodeNo;

  /// Episode title.
  final String title;

  /// Episode label text.
  final String text;

  /// Fee mode (free, vip, ...).
  final String feeMode;
}

/// A sibling season of the same show.
@immutable
final class RenrenSeason {
  /// Creates a season link.
  const new({required this.dramaId, required this.label, required this.title, this.coverUrl = '', this.dramaType = ''});

  /// The season's own drama id.
  final String dramaId;

  /// Short season label (第一季, 前传).
  final String label;

  /// Full drama title of that season.
  final String title;

  /// Cover image URL.
  final String coverUrl;

  /// Drama type code.
  final String dramaType;
}

/// One stream quality tier and its access flags.
@immutable
final class RenrenQualityOption {
  /// Creates an option.
  const new({
    required this.code,
    required this.label,
    this.canPlay = false,
    this.canShowLogin = false,
    this.canShowVip = false,
    this.initial = false,
  });

  /// Parses one raw quality item.
  factory fromJson(Map<String, Object?> json) => RenrenQualityOption(
    code: flexStr(json['qualityCode']),
    label: flexStr(json['qualityDescription']),
    canPlay: flexBool(json['canPlay']),
    canShowLogin: flexBool(json['canShowLogin']),
    canShowVip: flexBool(json['canShowVip']),
    initial: flexBool(json['initialQuality']),
  );

  /// Quality code (SD, HD, AI_OD, AI4K).
  final String code;

  /// Display label (标清, 高清, 原画, AI 4K).
  final String label;

  /// Whether this tier plays for the current session.
  final bool canPlay;

  /// Whether the tier is gated behind login.
  final bool canShowLogin;

  /// Whether the tier is gated behind VIP.
  final bool canShowVip;

  /// Whether this is the default tier.
  final bool initial;
}

/// A preview clip offered when a drama is restricted on web.
@immutable
final class RenrenTrailer {
  /// Creates a trailer.
  const new({
    required this.id,
    required this.title,
    required this.url,
    this.coverUrl = '',
    this.duration = Duration.zero,
  });

  /// Trailer id.
  final String id;

  /// Title.
  final String title;

  /// Playable URL (decrypted when the API encrypts it).
  final String url;

  /// Cover image URL.
  final String coverUrl;

  /// Duration.
  final Duration duration;
}

/// A resolved playable stream for one episode.
@immutable
final class RenrenPlayback {
  /// Creates a playback.
  const new({
    required this.dramaId,
    required this.episodeSid,
    required this.url,
    this.quality = '',
    this.qualityDesc = '',
    this.duration = Duration.zero,
    this.startingLength = Duration.zero,
    this.openingLength = Duration.zero,
    this.aspectRatio = 0,
    this.headers = const {},
    this.qualities = const [],
    this.fiveMinutePreview = false,
    this.playRestricted = 0,
    this.rawMeat = false,
    this.cookedMeat = false,
    this.expiresAt,
  });

  /// Drama id.
  final String dramaId;

  /// Episode sid this stream belongs to.
  final String episodeSid;

  /// Quality code of this stream.
  final String quality;

  /// Quality label.
  final String qualityDesc;

  /// Decrypted stream URL (MP4/HLS on the media CDN).
  final String url;

  /// Stream duration.
  final Duration duration;

  /// Baked-in pre-roll ad length at the start of the MP4.
  final Duration startingLength;

  /// Opening credits length.
  final Duration openingLength;

  /// Aspect ratio when reported.
  final double aspectRatio;

  /// Headers the media CDN requires.
  final Map<String, String> headers;

  /// Quality tiers offered for this episode.
  final List<RenrenQualityOption> qualities;

  /// Whether this is the guest five-minute preview.
  final bool fiveMinutePreview;

  /// Web playback restriction code from the detail payload.
  final int playRestricted;

  /// Whether a raw (无字幕) variant exists.
  final bool rawMeat;

  /// Whether a cooked (熟肉) variant exists.
  final bool cookedMeat;

  /// When [url] expires, from its auth_key or a 3-hour estimate.
  final DateTime? expiresAt;
}

/// Drama metadata, episodes and the initial stream from the drama page.
@immutable
final class RenrenDramaDetail {
  /// Creates a detail.
  const new({
    required this.drama,
    required this.episodes,
    this.intro = '',
    this.seasons = const [],
    this.trailers = const [],
    this.initialPlay,
    this.authorityRestricted = 0,
    this.commentRestricted = false,
    this.favorite = false,
    this.likeCount = 0,
  });

  /// The drama itself.
  final RenrenDrama drama;

  /// Full synopsis when fetched alongside; the page payload leaves it
  /// empty and the intro endpoint fills it.
  final String intro;

  /// Episode list in order.
  final List<RenrenEpisode> episodes;

  /// Sibling seasons (from the secondary endpoint).
  final List<RenrenSeason> seasons;

  /// Preview trailers.
  final List<RenrenTrailer> trailers;

  /// Initial episode stream when the page carries one.
  final RenrenPlayback? initialPlay;

  /// Web authority restriction code.
  final int authorityRestricted;

  /// Whether comments are restricted.
  final bool commentRestricted;

  /// Whether the signed-in user favorited this drama (secondary data).
  final bool favorite;

  /// Like count (secondary data).
  final int likeCount;
}

/// A drama discussion post or reply.
@immutable
final class RenrenComment {
  /// Creates a comment.
  const new({
    required this.id,
    required this.content,
    this.authorId = '',
    this.author = '',
    this.avatar = '',
    this.createdAt,
    this.likes = 0,
    this.replyCount = 0,
    this.liked = false,
    this.replies = const [],
  });

  /// Parses one raw comment object.
  factory fromJson(Map<String, Object?> json) {
    final author = flexMap(json['author']);
    final ts = flexInt(json['createTime']);
    return RenrenComment(
      id: flexStr(json['id']),
      authorId: firstNonEmpty([flexStr(author?['id']), flexStr(json['authorId'])]),
      author: firstNonEmpty([flexStr(author?['nickName']), flexStr(json['authorName'])]),
      avatar: normalizeRenrenImageUrl(flexStr(author?['headImgUrl'])),
      content: flexStr(json['content']),
      createdAt: ts <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(ts >= 1000000000000 ? ts : ts * 1000),
      likes: flexInt(json['likeCount']),
      replyCount: flexInt(json['replyCount']),
      liked: flexBool(json['liked']),
      replies: [
        for (final reply in flexList(json['replies']))
          if (flexMap(reply) case final Map<String, Object?> map) RenrenComment.fromJson(map),
      ],
    );
  }

  /// Comment id.
  final String id;

  /// Author user id.
  final String authorId;

  /// Author nickname.
  final String author;

  /// Author avatar URL.
  final String avatar;

  /// Comment text.
  final String content;

  /// Creation time when reported.
  final DateTime? createdAt;

  /// Like count.
  final int likes;

  /// Reply count.
  final int replyCount;

  /// Whether the signed-in user liked it.
  final bool liked;

  /// Inline replies when the payload embeds them.
  final List<RenrenComment> replies;
}

/// The signed-in account state.
@immutable
final class RenrenAccount {
  /// Creates an account.
  const new({
    this.id = '',
    this.nickname = '',
    this.avatar = '',
    this.mobile = '',
    this.level = 0,
    this.isVip = false,
    this.vipEndAt,
    this.token = '',
  });

  /// User id.
  final String id;

  /// Nickname.
  final String nickname;

  /// Avatar URL.
  final String avatar;

  /// Mobile number when reported.
  final String mobile;

  /// Account level.
  final int level;

  /// Whether VIP is active.
  final bool isVip;

  /// VIP expiry when reported.
  final DateTime? vipEndAt;

  /// Session token; persist it to restore the session later.
  final String token;
}

/// QR login polling state.
enum RenrenQrStatus {
  /// Not scanned/confirmed yet.
  waiting,

  /// Login completed; the account is stored on the client.
  success,

  /// The QR code expired; start a new one.
  expired,
}

/// A fresh QR login session: render [content] as a QR code for the app.
@immutable
final class RenrenQrSession {
  /// Creates a session.
  const new({required this.mark, required this.content});

  /// Poll key.
  final String mark;

  /// String to encode into the QR image.
  final String content;
}

/// One QR login poll result.
@immutable
final class RenrenQrPoll {
  /// Creates a poll result.
  const new({required this.status, this.account = const RenrenAccount(), this.message = ''});

  /// Polling state.
  final RenrenQrStatus status;

  /// Account on success.
  final RenrenAccount account;

  /// Server message.
  final String message;
}

/// One synced watch-history entry.
@immutable
final class RenrenHistoryItem {
  /// Creates an entry.
  const new({
    required this.dramaId,
    this.episodeSid = '',
    this.episodeNo = 0,
    this.title = '',
    this.coverUrl = '',
    this.dramaType = '',
    this.quality = '',
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.finished = false,
    this.updatedAt,
  });

  /// Drama id.
  final String dramaId;

  /// Episode sid last watched.
  final String episodeSid;

  /// Episode number last watched.
  final int episodeNo;

  /// Drama title.
  final String title;

  /// Cover image URL.
  final String coverUrl;

  /// Drama type code.
  final String dramaType;

  /// Quality code last used.
  final String quality;

  /// Resume position.
  final Duration position;

  /// Episode duration.
  final Duration duration;

  /// Whether the episode counts as finished.
  final bool finished;

  /// Last update time.
  final DateTime? updatedAt;
}
