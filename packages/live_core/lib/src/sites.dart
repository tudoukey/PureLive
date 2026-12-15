import 'package:live_core/src/live_site.dart';

/// Platform ids, in the order 3.x listed its platforms (`Sites`).
abstract final class SiteIds {
  /// Bilibili.
  static const String bilibili = 'bilibili';

  /// Douyin.
  static const String douyin = 'douyin';

  /// Twitch.
  static const String twitch = 'twitch';

  /// Missevan.
  static const String missevan = 'missevan';

  /// YouTube Live.
  static const String youtube = 'youtube';

  /// The search page's "all platforms" entry; not a platform.
  static const String all = 'all';

  /// Supported platforms, in display order.
  static const List<String> supported = [bilibili, douyin, twitch, missevan, youtube];

  /// Voice platforms (A07.20): the stream's video track is a placeholder
  /// (Missevan's 16 × 16 picture), so the room shows its cover instead.
  static const Set<String> voiceLive = {missevan};

  /// Platforms retired in 3.2.8 (hard to maintain, niche or unusable) and
  /// the platforms removed after that. Stored follows, history and links
  /// for them stay readable and are shown as retired instead of failing
  /// as unknown.
  static const Set<String> retired = {
    'cc',
    'inke',
    'jdlive',
    'kugoulive',
    'looklive',
    'sixroom',
    'weibo',
    'xiaohongshu',
    'baidulive',
    'kick',
    'soop',
    'chzzk',
    'bigo',
    'liveme',
    'pandalive',
    '17live',
    'showroom',
    'niconico',
    'twitcasting',
    'fc2live',
    'picarto',
    'kilakila',
    'steambroadcast',
    'douyu',
    'huya',
    'yy',
    'kuaishou',
    'acfun',
    'tiktok',
    'iptv',
    'huajiao',
    'openrec',
    'ttinglive',
    'popkontv',
    'shopeelive',
    'vkvideolive',
    'nimotv',
    'dailymotion',
    'rumble',
    'goodgame',
    'taobaolive',
  };

  /// Web hosts of the retired platforms, so a shared link is answered with
  /// "retired" instead of being ignored as unrecognised text.
  static const Set<String> retiredHosts = {
    'huajiao.com',
    'openrec.tv',
    'flextv.co.kr',
    'ttinglive.com',
    'popkontv.com',
    'goodgame.ru',
    'vkvideo.ru',
    'vkplay.live',
    'dailymotion.com',
    'dai.ly',
    'rumble.com',
    'nimo.tv',
    'shopee.co.id',
    'taobao.com',
    'm.tb.cn',
  };

  /// Platforms whose room id is a user name that the platform itself matches
  /// without regard to case, so room identity ignores case there
  /// (`LiveRoom.identityKeyFor`; docs/E-直播平台/E05-平台框架和模型/E05.2-模型扩展/record.md). The room id
  /// keeps the spelling it was stored with; only comparisons fold it.
  ///
  /// - Twitch: the login name. Logins are lower case; the adapter requests
  ///   the lower-case form of any spelling (M4.8).
  ///
  /// Not included: numeric ids (case does not apply) and YouTube video and
  /// channel ids (case-sensitive).
  static const Set<String> caseInsensitiveRoomIds = {twitch};

  /// Whether rooms of [platform] are identified without regard to the room
  /// id's case (see [caseInsensitiveRoomIds]).
  static bool ignoresRoomIdCase(String platform) => caseInsensitiveRoomIds.contains(platform.trim().toLowerCase());

  static final Set<String> _supported = supported.toSet();

  /// Whether [id] is a supported platform (case and spaces ignored).
  static bool isSupported(String id) => _supported.contains(id.trim().toLowerCase());

  /// Whether [id] is a retired platform.
  static bool isRetired(String id) => retired.contains(id.trim().toLowerCase());

  /// Whether [text] contains a link to a retired platform.
  static bool isRetiredLink(String text) {
    for (final match in RegExp(r'https?://[^\s]+', caseSensitive: false).allMatches(text)) {
      final host = Uri.tryParse(match.group(0)!)?.host.toLowerCase() ?? '';
      if (retiredHosts.any((root) => host == root || host.endsWith('.$root'))) return true;
    }
    return false;
  }
}

/// One adapter per platform, created on first use and then kept.
///
/// 3.x built all adapters on every read of `Sites.supportSites` and a
/// fresh adapter on every `Sites.of`, which threw away per-platform session
/// caches on each lookup.
final class SiteRegistry {
  /// A registry that builds adapters with [factories], keyed by platform id.
  /// Only supported ids are listed; the order is [SiteIds.supported].
  new(Map<String, LiveSite Function()> factories) : _factories = Map.unmodifiable(factories);

  final Map<String, LiveSite Function()> _factories;
  final Map<String, LiveSite> _sites = {};

  /// Platform ids with an adapter, in display order.
  List<String> get ids => [
    for (final id in SiteIds.supported)
      if (_factories.containsKey(id)) id,
  ];

  /// Every adapter, in display order.
  List<LiveSite> get sites => [for (final id in ids) of(id)];

  /// The adapter of [id] (case and spaces ignored); throws [ArgumentError]
  /// for a platform without one.
  LiveSite of(String id) => maybeOf(id) ?? (throw ArgumentError.value(id, 'id', 'Unsupported live site'));

  /// The adapter of [id], or null.
  LiveSite? maybeOf(String id) {
    final key = id.trim().toLowerCase();
    final existing = _sites[key];
    if (existing != null) return existing;
    final factory = _factories[key];
    if (factory == null) return null;
    return _sites[key] = factory();
  }

  /// The platforms of the user's platform list [saved] (the "hot areas"
  /// setting) that have an adapter, in the saved order without duplicates.
  List<String> availableIds(Iterable<String> saved) {
    final seen = <String>{};
    return [
      for (final raw in saved)
        if (raw.trim().toLowerCase() case final id when seen.add(id) && _factories.containsKey(id)) id,
    ];
  }
}
