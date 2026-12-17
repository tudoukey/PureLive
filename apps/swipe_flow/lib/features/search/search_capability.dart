import 'package:live_core/live_core.dart';
import 'package:swipe_flow/i18n/i18n.dart';

/// What a platform's search can find (3.x `NativeSearchCoverage`).
enum SearchCoverage {
  /// Keywords find rooms that are live now.
  liveOnly,

  /// Keywords find live rooms and some offline ones.
  liveAndOffline,

  /// Only an exact room id or live link.
  roomLookup,

  /// Exact ids and links, otherwise a nickname filter over the platform's
  /// current showcase.
  showcaseSnapshot,

  /// No search in the app; the platform's web search only.
  webOnly,

  /// No search at all.
  unavailable,
}

/// One platform's search abilities (3.x `LiveSearchCapability`).
final class SearchCapability {
  /// Creates the abilities.
  const new({required this.coverage, required this.paged, this.webSearch = false, this.anchors = false, this.noteKey});

  /// What keywords find.
  final SearchCoverage coverage;

  /// Whether a keyword can have more than one page (the adapter can still
  /// refuse per keyword through `LiveSearchPaginationPolicy`).
  final bool paged;

  /// Whether the platform's web search can be opened ([webSearchUrl]).
  final bool webSearch;

  /// Whether the adapter searches streamers (`LiveSite.searchAnchors`).
  final bool anchors;

  /// The text key of a platform-specific explanation, replacing the one of
  /// [coverage].
  final String? noteKey;

  /// Whether the app can search the platform itself.
  bool get native => coverage != SearchCoverage.webOnly && coverage != SearchCoverage.unavailable;

  /// Whether results can include offline rooms.
  bool get mayIncludeOffline => coverage == SearchCoverage.liveAndOffline || coverage == SearchCoverage.roomLookup;
}

/// The abilities of every platform (3.x `LiveSearchCapabilities`), checked
/// against the adapters of M4/M4.U:
///
/// - YouTube searches keywords with the live filter and pages (23-2); exact
///   references (links, `@handle`, channel ids) find offline channels.
/// - Anchor search is offered where the adapter implements it.
abstract final class SearchCapabilities {
  static const Map<String, SearchCapability> _byPlatform = {
    SiteIds.bilibili: SearchCapability(
      coverage: SearchCoverage.liveAndOffline,
      paged: true,
      webSearch: true,
      anchors: true,
    ),
    SiteIds.douyin: SearchCapability(
      coverage: SearchCoverage.liveOnly,
      paged: true,
      webSearch: true,
      anchors: true,
      noteKey: 'search_scope_douyin',
    ),
    SiteIds.twitch: SearchCapability(coverage: SearchCoverage.liveAndOffline, paged: true, webSearch: true),
    SiteIds.missevan: SearchCapability(coverage: SearchCoverage.liveAndOffline, paged: true),
    SiteIds.youtube: SearchCapability(coverage: SearchCoverage.liveOnly, paged: true, noteKey: 'search_scope_youtube'),
  };

  static const SearchCapability _unknown = SearchCapability(coverage: SearchCoverage.unavailable, paged: false);

  /// The abilities of [platform] (case ignored); unknown platforms cannot be
  /// searched.
  static SearchCapability of(String platform) => _byPlatform[platform.trim().toLowerCase()] ?? _unknown;
}

/// The platform's web search address for [keyword] (3.x `buildSearchUrl`),
/// or null when the platform has none.
Uri? webSearchUrl(String platform, String keyword) {
  final q = Uri.encodeComponent(keyword.trim());
  final url = switch (platform) {
    SiteIds.bilibili => 'https://search.bilibili.com/live?keyword=$q',
    SiteIds.douyin => 'https://www.douyin.com/search/$q?type=live',
    SiteIds.twitch => 'https://www.twitch.tv/search?term=$q',
    _ => null,
  };
  return url == null || q.isEmpty ? null : Uri.parse(url);
}

/// The words explaining what [capability] finds on [siteName].
String searchCoverageText(SearchCapability capability, String siteName) {
  final key =
      capability.noteKey ??
      switch (capability.coverage) {
        SearchCoverage.liveOnly => 'search_scope_live_only',
        SearchCoverage.liveAndOffline => 'search_scope_live_and_offline',
        SearchCoverage.roomLookup => 'search_scope_room_lookup',
        SearchCoverage.showcaseSnapshot => 'search_scope_showcase',
        SearchCoverage.webOnly || SearchCoverage.unavailable => 'search_scope_unavailable',
      };
  return i18n(key, args: {'site': siteName});
}

/// What [capability] finds, without the platform's name: one line of the
/// scope panel (docs/A-界面设计/A09-浏览界面/A09.7-搜索 c6), such as "只能搜到正在直播的房间".
String searchCoverageShortText(SearchCapability capability) {
  final note = capability.noteKey;
  if (note != null) return i18n('${note}_short');
  return i18n(switch (capability.coverage) {
    SearchCoverage.liveOnly => 'search_scope_short_live_only',
    SearchCoverage.liveAndOffline => 'search_scope_short_live_and_offline',
    SearchCoverage.roomLookup => 'search_scope_short_room_lookup',
    SearchCoverage.showcaseSnapshot => 'search_scope_short_showcase',
    SearchCoverage.webOnly || SearchCoverage.unavailable => 'search_scope_short_unavailable',
  });
}
