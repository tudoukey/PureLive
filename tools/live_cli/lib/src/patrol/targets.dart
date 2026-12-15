import 'package:live_core/live_core.dart';
import 'package:meta/meta.dart';

/// The patrol checks, P1 to P13 (docs/E-直播平台/E07-平台巡检/CHECKS.md).
enum CheckId {
  /// Recommendations, pages 1 and 2.
  p1('P1', '推荐'),

  /// Categories and their areas.
  p2('P2', '分类'),

  /// One area, pages 1 and 2.
  p3('P3', '分区'),

  /// Room search.
  p4('P4', '搜索房间'),

  /// Streamer search.
  p5('P5', '搜索主播'),

  /// Details of three live rooms.
  p6('P6', '在播详情'),

  /// Details of the fixed rooms that are not live.
  p7('P7', '未开播详情'),

  /// A room that does not exist.
  p8('P8', '不存在的房间'),

  /// Qualities of the live rooms.
  p9('P9', '清晰度'),

  /// The lines of the default quality and their first bytes.
  p10('P10', '线路'),

  /// The leases of the lines.
  p11('P11', '租期'),

  /// Room links.
  p12('P12', '链接'),

  /// Danmaku (only with `--danmaku`).
  p13('P13', '弹幕');

  new(this.code, this.title);

  /// `P1`.
  final String code;

  /// Chinese name, as in the report.
  final String title;

  /// `P1 推荐`.
  String get label => '$code $title';

  /// The check with [code] (`P4`, case ignored), or null.
  static CheckId? byCode(String code) {
    final wanted = code.trim().toUpperCase();
    for (final id in values) {
      if (id.code == wanted) return id;
    }
    return null;
  }
}

/// What the room search of a platform covers (`search_capability.dart`).
enum SearchKind {
  /// Live and offline rooms by keyword.
  keyword,

  /// Live rooms only: every result must be live.
  liveOnly,

  /// The platform filters its own recommendations: the keyword is the name
  /// of the first recommended streamer.
  recommendFilter,

  /// Only an exact room id: the keyword is the first recommended room's id.
  roomLookup,

  /// Only an exact channel name: the keyword is [PatrolTarget.keyword].
  channelLookup,
}

/// A fixed room and what the patrol expects of it.
@immutable
final class FixedRoom {
  /// Creates the room.
  const new(this.roomId, {this.note = '', this.anyState = false});

  /// Room id as the adapter takes it.
  final String roomId;

  /// What the room is (`轮播`、`靓号`).
  final String note;

  /// Whether any state passes (a short id that may be live).
  final bool anyState;
}

/// A link and the room it must lead to.
@immutable
final class LinkCase {
  /// Creates the case; [expected] null accepts any room.
  const new(this.url, {this.expected, this.note = ''});

  /// The link.
  final String url;

  /// The room it must lead to, or null for any.
  final String? expected;

  /// What the link is (`别名页`).
  final String note;
}

/// One platform's patrol targets: a row of the object table in CHECKS.md.
@immutable
final class PatrolTarget {
  /// Creates the row.
  const new({
    required this.site,
    required this.name,
    this.overseas = false,
    this.keyword = '',
    this.search = SearchKind.keyword,
    this.anchors = false,
    this.area,
    this.fixedRooms = const [],
    this.missingRoom,
    this.links = const [],
    this.roomLink,
    this.interval = Duration.zero,
    this.unsupported = const {},
    this.skip,
    this.requireArea = false,
    this.checkTimeout,
    this.note = '',
  });

  /// Platform id (`SiteIds`).
  final String site;

  /// Chinese display name.
  final String name;

  /// Whether the platform is reached through `--proxy`.
  final bool overseas;

  /// Search keyword (or channel name for [SearchKind.channelLookup]).
  final String keyword;

  /// What the room search covers.
  final SearchKind search;

  /// Whether the platform offers streamer search.
  final bool anchors;

  /// Area name to page (P3); null takes the first area of the category with
  /// the most areas.
  final String? area;

  /// Rooms for P7 (offline, replay, carousel, special ids).
  final List<FixedRoom> fixedRooms;

  /// A room id that does not exist (P8); null when none is known.
  final String? missingRoom;

  /// Extra links for P12 (aliases, short ids, case).
  final List<LinkCase> links;

  /// A room page for a room id (P12, beside the detail's link); null when
  /// the id has none.
  final String? Function(String roomId)? roomLink;

  /// Pause between checks of this platform (and between its requests).
  final Duration interval;

  /// Checks the platform does not offer, with the reason.
  final Map<CheckId, String> unsupported;

  /// Why the whole platform is not patrolled from a PC, or null.
  final String? skip;

  /// Whether a live room's detail must name its area (P6); the area page's
  /// rooms (P3) are then tried first.
  final bool requireArea;

  /// Limit per check when the platform is slow on purpose (request
  /// interval); null keeps the patrol's 30 seconds.
  final Duration? checkTimeout;

  /// Notes for the report.
  final String note;
}

String _bilibiliRoom(String id) => 'https://live.bilibili.com/$id';
String _douyinRoom(String id) => 'https://live.douyin.com/$id';

const String _noAnchors = '平台不提供搜索主播（search_capability.dart）';
const String _noAreas = '平台没有分区';

/// The 5 platforms of CHECKS.md (3 domestic, 2 overseas), in
/// `SiteIds.supported` order.
final List<PatrolTarget> patrolTargets = List.unmodifiable(<PatrolTarget>[
  const PatrolTarget(
    site: SiteIds.bilibili,
    name: '哔哩哔哩',
    keyword: '英雄联盟',
    anchors: true,
    area: '英雄联盟',
    fixedRooms: [
      FixedRoom('21987615', note: '未开播'),
      FixedRoom('5440', note: '轮播或回放'),
      FixedRoom('6', note: '短号（可能在播）', anyState: true),
    ],
    missingRoom: '999999999',
    links: [LinkCase('https://live.bilibili.com/6', expected: '6', note: '短号')],
    roomLink: _bilibiliRoom,
    note: '游客请求 400 实际给 250（P9、P10 记实际档）',
  ),
  const PatrolTarget(
    site: SiteIds.douyin,
    name: '抖音',
    keyword: '王者荣耀',
    search: SearchKind.liveOnly,
    fixedRooms: [FixedRoom('745964462470', note: '未开播')],
    missingRoom: '999999999999',
    roomLink: _douyinRoom,
    unsupported: {CheckId.p5: _noAnchors},
    requireArea: true,
    note: '用 web_rid 进房；游戏直播间的分区要非空',
  ),
  const PatrolTarget(
    site: SiteIds.twitch,
    name: 'Twitch',
    overseas: true,
    keyword: 'league of legends',
    fixedRooms: [FixedRoom('minecraft', note: '未开播（官方频道，可能在播）', anyState: true)],
    missingRoom: 'zxqvnochannelfixture',
    unsupported: {CheckId.p5: _noAnchors},
    note: '电脑上没有 Android 系统 TLS 后备，GraphQL 被拒时单独标“电脑上被拒”',
  ),
  const PatrolTarget(
    site: SiteIds.missevan,
    name: '猫耳 FM',
    keyword: '电台',
    fixedRooms: [FixedRoom('507069668', note: '未开播', anyState: true)],
    missingRoom: '1',
    unsupported: {CheckId.p5: _noAnchors},
  ),
  const PatrolTarget(
    site: SiteIds.youtube,
    name: 'YouTube',
    overseas: true,
    keyword: 'live',
    search: SearchKind.liveOnly,
    fixedRooms: [FixedRoom('UCX6OQ3DkcsbYNE6H8uQQuVA', note: '频道（通常未开播）', anyState: true)],
    unsupported: {CheckId.p2: _noAreas, CheckId.p3: _noAreas, CheckId.p5: _noAnchors},
    note: '推荐是“直播”频道页（目录分页）',
  ),
]);

/// The domestic platforms (direct), in order.
List<PatrolTarget> get domesticTargets => [
  for (final target in patrolTargets)
    if (!target.overseas) target,
];

/// The overseas platforms (through `--proxy`), in order.
List<PatrolTarget> get overseasTargets => [
  for (final target in patrolTargets)
    if (target.overseas) target,
];

/// The target of [site] (case ignored), or null.
PatrolTarget? targetOf(String site) {
  final id = site.trim().toLowerCase();
  for (final target in patrolTargets) {
    if (target.site == id) return target;
  }
  return null;
}
