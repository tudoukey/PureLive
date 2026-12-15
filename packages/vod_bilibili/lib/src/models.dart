import 'package:meta/meta.dart';

/// One page of gateway results.
@immutable
final class BiliPageResult<T> {
  /// Creates a page.
  const new(this.items, {this.hasMore = false});

  /// The items.
  final List<T> items;

  /// Whether more pages exist.
  final bool hasMore;
}

/// A home partition or ranking category.
@immutable
final class BiliPartition {
  /// Creates a partition.
  const new({required this.id, required this.name});

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => BiliPartition(id: _int(json['id']), name: _str(json['name']));

  /// Partition id (`tid` for home partitions, `rid` for ranking).
  final int id;

  /// Display name as the platform words it.
  final String name;
}

/// A Bilibili video (one row of recommend/region/popular/ranking/search,
/// an UP's uploads, favourites or watch later; the detail payload's video).
@immutable
final class BiliVideo {
  /// Creates a video.
  const new({
    required this.bvid,
    required this.title,
    this.aid = 0,
    this.cid = 0,
    this.cover = '',
    this.durationMs = 0,
    this.pubDate = 0,
    this.pubText = '',
    this.author = '',
    this.authorMid = 0,
    this.avatar = '',
    this.view = 0,
    this.danmaku = 0,
    this.reply = 0,
    this.like = 0,
    this.coin = 0,
    this.favorite = 0,
    this.share = 0,
    this.desc = '',
    this.tname = '',
    this.rcmdReason = '',
  });

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => BiliVideo(
    aid: _int(json['aid']),
    bvid: _str(json['bvid']),
    cid: _int(json['cid']),
    title: _str(json['title']),
    cover: _str(json['cover']),
    durationMs: _int(json['durationMs']),
    pubDate: _int(json['pubDate']),
    pubText: _str(json['pubText']),
    author: _str(json['author']),
    authorMid: _int(json['authorMid']),
    avatar: _str(json['avatar']),
    view: _int(json['view']),
    danmaku: _int(json['danmaku']),
    reply: _int(json['reply']),
    like: _int(json['like']),
    coin: _int(json['coin']),
    favorite: _int(json['favorite']),
    share: _int(json['share']),
    desc: _str(json['desc']),
    tname: _str(json['tname']),
    rcmdReason: _str(json['rcmdReason']),
  );

  /// Numeric archive id.
  final int aid;

  /// BV id, the gateway's video key.
  final String bvid;

  /// First part's cid when the gateway knows it, else 0.
  final int cid;

  /// Title.
  final String title;

  /// Cover image URL (fetch through the gateway image proxy).
  final String cover;

  /// Duration in milliseconds.
  final int durationMs;

  /// Publish time, epoch milliseconds.
  final int pubDate;

  /// Publish wording as the platform shows it, when sent.
  final String pubText;

  /// UP name.
  final String author;

  /// UP mid.
  final int authorMid;

  /// UP avatar URL.
  final String avatar;

  /// Play count.
  final int view;

  /// Danmaku count.
  final int danmaku;

  /// Comment count.
  final int reply;

  /// Like count.
  final int like;

  /// Coin count.
  final int coin;

  /// Favourite count.
  final int favorite;

  /// Share count.
  final int share;

  /// Description.
  final String desc;

  /// Partition name.
  final String tname;

  /// Recommendation reason, when the feed sent one.
  final String rcmdReason;
}

/// One part (分P) of a multi-part video.
@immutable
final class BiliPart {
  /// Creates a part.
  const new({required this.cid, required this.index, this.part = '', this.durationMs = 0});

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => BiliPart(
    cid: _int(json['cid']),
    index: _int(json['index']),
    part: _str(json['part']),
    durationMs: _int(json['durationMs']),
  );

  /// Part cid, the playback key.
  final int cid;

  /// 1-based part number.
  final int index;

  /// Part title.
  final String part;

  /// Duration in milliseconds.
  final int durationMs;
}

/// One episode of a UGC season (合集).
@immutable
final class BiliSeasonEpisode {
  /// Creates an episode.
  const new({
    required this.bvid,
    required this.title,
    this.aid = 0,
    this.cid = 0,
    this.cover = '',
    this.durationMs = 0,
  });

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => BiliSeasonEpisode(
    aid: _int(json['aid']),
    bvid: _str(json['bvid']),
    cid: _int(json['cid']),
    title: _str(json['title']),
    cover: _str(json['cover']),
    durationMs: _int(json['durationMs']),
  );

  /// Numeric archive id.
  final int aid;

  /// BV id.
  final String bvid;

  /// Episode cid.
  final int cid;

  /// Episode title.
  final String title;

  /// Cover image URL.
  final String cover;

  /// Duration in milliseconds.
  final int durationMs;
}

/// A UGC season (合集) the video belongs to.
@immutable
final class BiliSeason {
  /// Creates a season.
  const new({required this.id, required this.title, this.episodes = const []});

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => BiliSeason(
    id: _int(json['id']),
    title: _str(json['title']),
    episodes: [
      for (final ep in _items(json['episodes']))
        if (ep is Map<String, Object?> && _str(ep['bvid']).isNotEmpty) BiliSeasonEpisode.fromJson(ep),
    ],
  );

  /// Season id.
  final int id;

  /// Season title.
  final String title;

  /// Episodes in order.
  final List<BiliSeasonEpisode> episodes;
}

/// The signed-in account's relation to one video.
@immutable
final class BiliRelation {
  /// Creates a relation.
  const new({this.liked = false, this.coins = 0, this.favorited = false, this.watchLater});

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => BiliRelation(
    liked: json['liked'] == true,
    coins: _int(json['coins']),
    favorited: json['favorited'] == true,
    watchLater: json['watchLater'] is bool ? json['watchLater']! as bool : null,
  );

  /// Whether the account liked the video.
  final bool liked;

  /// Coins the account gave (0, 1 or 2).
  final int coins;

  /// Whether the video is in a favourites folder.
  final bool favorited;

  /// Whether the video is in watch later; null when unknown (signed out).
  final bool? watchLater;
}

/// Video detail: the video, its parts, its season, related videos and the
/// account's relation.
@immutable
final class BiliDetail {
  /// Creates a detail.
  const new({
    required this.video,
    this.parts = const [],
    this.season,
    this.related = const [],
    this.relation = const BiliRelation(),
  });

  /// The video.
  final BiliVideo video;

  /// Parts (分P); a single-part video has one.
  final List<BiliPart> parts;

  /// The UGC season, when the video belongs to one.
  final BiliSeason? season;

  /// Related videos.
  final List<BiliVideo> related;

  /// The account's relation (all off when signed out).
  final BiliRelation relation;
}

/// One selectable playback quality.
@immutable
final class BiliQualityOption {
  /// Creates an option.
  const new({required this.qn, required this.label, this.needLogin = false, this.needVip = false});

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => BiliQualityOption(
    qn: _int(json['qn']),
    label: _str(json['label']),
    needLogin: json['needLogin'] == true,
    needVip: json['needVip'] == true,
  );

  /// Quality number (qn).
  final int qn;

  /// Display label as the platform words it.
  final String label;

  /// Whether picking it needs a signed-in account.
  final bool needLogin;

  /// Whether picking it needs a VIP account.
  final bool needVip;
}

/// A resolved playback: a loopback proxy URL the player opens directly.
/// DASH audio/video muxing happens inside the core.
@immutable
final class BiliPlayResult {
  /// Creates a result.
  const new({
    required this.routeId,
    required this.proxyUrl,
    this.quality = 0,
    this.qualityLabel = '',
    this.acceptQualities = const [],
    this.durationMs = 0,
  });

  /// Stream route id; release it when playback ends.
  final String routeId;

  /// Loopback proxy URL.
  final String proxyUrl;

  /// Quality number actually resolved.
  final int quality;

  /// Its display label.
  final String qualityLabel;

  /// Qualities on offer for this video.
  final List<BiliQualityOption> acceptQualities;

  /// Duration in milliseconds.
  final int durationMs;
}

/// One danmaku line.
@immutable
final class BiliDanmaku {
  /// Creates a line.
  const new({required this.atMs, required this.text, this.id = '', this.mode = 1, this.color = 0xFFFFFF});

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => BiliDanmaku(
    id: _str(json['id']),
    atMs: _int(json['atMs']),
    mode: _int(json['mode']),
    color: _int(json['color']),
    text: _str(json['text']),
  );

  /// Danmaku id.
  final String id;

  /// Position in the video, milliseconds.
  final int atMs;

  /// Mode (1 scrolling, 4 bottom, 5 top).
  final int mode;

  /// RGB colour.
  final int color;

  /// Text.
  final String text;
}

/// One comment (or reply).
@immutable
final class BiliComment {
  /// Creates a comment.
  const new({
    required this.rpid,
    required this.text,
    this.id = '',
    this.mid = 0,
    this.author = '',
    this.avatar = '',
    this.level = 0,
    this.vip = false,
    this.pinned = false,
    this.replyTo = '',
    this.place = '',
    this.likes = 0,
    this.liked = false,
    this.replies = 0,
    this.createdAt = 0,
    this.pics = const [],
  });

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => BiliComment(
    id: _str(json['id']),
    rpid: _int(json['rpid']),
    mid: _int(json['mid']),
    author: _str(json['author']),
    avatar: _str(json['avatar']),
    level: _int(json['level']),
    vip: json['vip'] == true,
    pinned: json['pinned'] == true,
    replyTo: _str(json['replyTo']),
    text: _str(json['text']),
    place: _str(json['place']),
    likes: _int(json['likes']),
    liked: json['liked'] == true,
    replies: _int(json['replies']),
    createdAt: _int(json['createdAt']),
    pics: _strList(json['pics']),
  );

  /// Comment id as text.
  final String id;

  /// Comment id; the replies key.
  final int rpid;

  /// Author mid.
  final int mid;

  /// Author name.
  final String author;

  /// Author avatar URL.
  final String avatar;

  /// Author level.
  final int level;

  /// Whether the author is VIP.
  final bool vip;

  /// Whether the comment is pinned.
  final bool pinned;

  /// Who a reply addresses, when sent.
  final String replyTo;

  /// Comment text.
  final String text;

  /// IP location wording, when sent.
  final String place;

  /// Like count.
  final int likes;

  /// Whether the account liked it.
  final bool liked;

  /// Reply count.
  final int replies;

  /// Creation time, epoch milliseconds.
  final int createdAt;

  /// Attached picture URLs.
  final List<String> pics;
}

/// One hot-search word.
@immutable
final class BiliHotWord {
  /// Creates a word.
  const new({required this.keyword, required this.showName});

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) =>
      BiliHotWord(keyword: _str(json['keyword']), showName: _str(json['showName']));

  /// The search keyword.
  final String keyword;

  /// Display wording.
  final String showName;
}

/// The signed-in Bilibili account.
@immutable
final class BiliAccount {
  /// Creates an account.
  const new({
    this.mid = 0,
    this.name = '',
    this.avatar = '',
    this.level = 0,
    this.vipType = 0,
    this.vipLabel = '',
    this.coins = 0,
  });

  /// Parses the gateway DTO.
  factory fromJson(Map<String, Object?> json) => BiliAccount(
    mid: _int(json['mid']),
    name: _str(json['name']),
    avatar: _str(json['avatar']),
    level: _int(json['level']),
    vipType: _int(json['vipType']),
    vipLabel: _str(json['vipLabel']),
    coins: (json['coins'] as num?)?.toDouble() ?? 0,
  );

  /// Account mid.
  final int mid;

  /// Account name.
  final String name;

  /// Avatar URL.
  final String avatar;

  /// Level.
  final int level;

  /// VIP type (0 none).
  final int vipType;

  /// VIP label wording.
  final String vipLabel;

  /// Coin balance.
  final double coins;
}

/// Sign-in state of the gateway's Bilibili session.
@immutable
final class BiliAuthStatus {
  /// Creates a status.
  const new({required this.loggedIn, this.account = const BiliAccount()});

  /// Whether a session is stored.
  final bool loggedIn;

  /// The account (empty fields when signed out).
  final BiliAccount account;
}

/// A QR sign-in code to show and poll.
@immutable
final class BiliQrCode {
  /// Creates a code.
  const new({required this.url, required this.key, required this.qrPngBase64});

  /// The login URL the QR encodes.
  final String url;

  /// Poll key.
  final String key;

  /// PNG image of the QR code, base64.
  final String qrPngBase64;
}

/// One QR sign-in poll: `waiting`, `scanned`, `expired` or `success`.
@immutable
final class BiliQrPoll {
  /// Creates a poll result.
  const new({required this.status, this.message = '', this.account = const BiliAccount()});

  /// Poll status.
  final String status;

  /// Wording from the platform.
  final String message;

  /// The account on `success`.
  final BiliAccount account;
}

String _str(Object? value) => value?.toString() ?? '';

int _int(Object? value) => (value as num?)?.toInt() ?? int.tryParse(_str(value)) ?? 0;

List<Object?> _items(Object? value) => value is List<Object?> ? value : const [];

List<String> _strList(Object? value) => [
  for (final item in _items(value))
    if (item != null) item.toString(),
];
