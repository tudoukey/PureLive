import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:swipe_world/shared/danmaku/connection_health.dart';
import 'package:swipe_world/shared/danmaku/managed_connection.dart';

/// The app proxy settings as live_net's [ProxyPolicy] (3.x
/// `buildProxyDirective` over `enableAppProxy`, `appProxyHost`,
/// `appProxyPort`). Read at every request and handshake, so a change needs
/// no new client (3.x rebuilt dio).
final class SettingsProxyPolicy implements ProxyPolicy {
  /// Creates the policy over [settings].
  new(this.settings);

  /// The settings.
  final SettingsStore settings;

  @override
  ProxyRoute routeFor(String site, Uri url) => proxyRouteFrom(
    enabled: settings.get(Settings.enableAppProxy),
    host: settings.get(Settings.appProxyHost),
    port: settings.get(Settings.appProxyPort),
  );
}

/// The playback proxy settings as live_net's [ProxyPolicy] (3.x
/// `PlaybackProxyPolicy` over `enableProxy`, `proxyHost`, `proxyPort`; F.0a):
/// the route of the live room's video streams (mpv's `http-proxy`, the
/// playback relay's upstream requests). Separate from the app proxy
/// ([SettingsProxyPolicy]) as in 3.x: switched off, streams go direct even
/// when the app proxy is on. Recording keeps the app proxy (3.x routed its
/// relays through `enableAppProxy`). Read at every request.
final class PlaybackProxyPolicy implements ProxyPolicy {
  /// Creates the policy over [settings].
  new(this.settings);

  /// The settings.
  final SettingsStore settings;

  @override
  ProxyRoute routeFor(String site, Uri url) => proxyRouteFrom(
    enabled: settings.get(Settings.enableProxy),
    host: settings.get(Settings.proxyHost),
    port: settings.get(Settings.proxyPort),
  );
}

/// The sealed cookies as live_net's [CookieVault] (M9: `cookieFor` and
/// `cookieChanges` of the secret store).
final class StoreCookieVault implements CookieVault {
  /// Creates the vault over [secrets].
  new(this.secrets);

  /// The secrets.
  final SecretStore secrets;

  @override
  String? cookieFor(String site) => secrets.cookieFor(site);

  @override
  Stream<String> get changes => secrets.cookieChanges;
}

/// The video codecs the player decodes, as stream lines name them (UPGRADES
/// 8-8, E06.2 c4): the app's libmpv carries FFmpeg's H.264 and HEVC
/// decoders and dav1d for AV1, and falls back to software when the
/// hardware cannot (`hwdec-software-fallback`), so all three play. Twitch
/// asks usher for HEVC and AV1 only within this set when "优先 H.264" is
/// off; a build whose engine lacks one names the others here.
const Set<String> engineVideoCodecs = {'avc', 'hevc', 'av1'};

/// What the platform adapters share.
final class PlatformDeps {
  /// Creates the dependencies.
  new({
    required this.http,
    required this.proxy,
    required this.cookies,
    required this.store,
    this.twitchFallbacks = const [],
    this.videoCodecs = _engineVideoCodecs,
  });

  static Set<String> _engineVideoCodecs() => engineVideoCodecs;

  /// The HTTP client of every adapter (per-platform proxy routes inside).
  final LiveHttp http;

  /// The proxy rules (sockets of the danmaku controls).
  final ProxyPolicy proxy;

  /// The user's cookies.
  final CookieVault cookies;

  /// Storage (settings read at each request).
  final LiveStore store;

  /// Extra GraphQL transports of Twitch (Android's system TLS, then the
  /// headless WebView).
  final List<LiveHttp> twitchFallbacks;

  /// The video codecs the player decodes ([engineVideoCodecs]), read at
  /// every Twitch stream request.
  final Set<String> Function() videoCodecs;
}

/// The live platforms, each built on first use and then kept
/// (M3 `SiteRegistry`).
SiteRegistry buildSiteRegistry(PlatformDeps deps) {
  final http = deps.http;
  final cookies = deps.cookies;
  final settings = deps.store.settings;
  // The sites take a two-way switch (H.264 or HEVC): on exactly when the
  // setting asks for H.264 itself. 自动, H.265, AV1, VP9 and VP8 turn it
  // off, so Bilibili (`codec=0,1,2`) offers every codec
  // and the player orders them.
  bool preferH264() => settings.get(Settings.preferredVideoCodec) == VideoCodecs.h264;
  return SiteRegistry({
    SiteIds.bilibili: () => BilibiliSite(
      http,
      cookies: cookies,
      storedUid: () => settings.get(Settings.bilibiliUid),
      preferRaw: () => settings.get(Settings.bilibiliPreferRaw),
      additionalCodecs: () => !preferH264(),
    ),
    SiteIds.douyin: () => DouyinSite(http, cookies: cookies, preferH264: preferH264),
    SiteIds.twitch: () => TwitchSite(
      http,
      cookies: cookies,
      gqlFallbacks: deps.twitchFallbacks,
      languages: () => settings.get(Settings.twitchLanguages),
      preferH264: preferH264,
      codecs: deps.videoCodecs,
      preferredCodec: () => settings.get(Settings.preferredVideoCodec),
    ),
    SiteIds.missevan: () => MissevanSite(http),
    SiteIds.youtube: () => YouTubeSite(http),
  });
}

/// The danmaku connections (M5 "登记方式" of every platform).
///
/// Every kept platform is registered.
DanmakuRegistry buildDanmakuRegistry(PlatformDeps deps, SiteRegistry sites) {
  final http = deps.http;
  final proxy = deps.proxy;
  final settings = deps.store.settings;
  final generic = danmakuHandshake();
  // Only the platforms on dart:io's handshake take the plain one (Q03.1).
  SocketConnector? connector(String site) => genericDanmakuHandshakeSites.contains(site) ? generic : null;
  final hub = DanmakuConnectionHub();
  final registry = DanmakuRegistry(
    {
      SiteIds.bilibili: () => BilibiliDanmakuConnection(proxy: proxy, connector: connector(SiteIds.bilibili)),
      // The room's DouyinDanmakuArgs carry `refresh` (B-5), set by DouyinSite.
      SiteIds.douyin: () => DouyinDanmakuConnection(http: http, proxy: proxy, connector: connector(SiteIds.douyin)),
      SiteIds.twitch: () => TwitchDanmakuConnection(proxy: proxy, connector: connector(SiteIds.twitch)),
      SiteIds.missevan: () =>
          MissevanDanmakuConnection(http: http, proxy: proxy, connector: connector(SiteIds.missevan)),
      // B-13: "显示全部聊天" is read at every connect (C01.6: a change reconnects).
      SiteIds.youtube: () =>
          YouTubeDanmakuConnection(http: http, allChatOf: () => settings.get(Settings.youtubeShowAllChat)),
    },
    decorate: (platform, factory) =>
        ManagedDanmakuConnection(platform: platform, factory: factory, settings: settings, hub: hub),
  );
  attachDanmakuConnectionHub(registry, hub);
  return registry;
}

/// UPGRADES B-2: send the danmaku handshake's User-Agent without dart:io's
/// `Dart/<version> (dart:io)` prefix. Off until verified on an Android
/// phone (3.x saw a custom direct client stall the handshake there); build
/// with `--dart-define=SWIPE_WORLD_PLAIN_WS_UA=true` to try it.
const bool plainDanmakuUserAgent = bool.fromEnvironment('SWIPE_WORLD_PLAIN_WS_UA');

/// The platforms whose danmaku sockets shake hands through dart:io and so
/// take [danmakuHandshake]. Not here: YouTube (no WebSocket of ours to
/// shake).
const Set<String> genericDanmakuHandshakeSites = {SiteIds.bilibili, SiteIds.douyin, SiteIds.twitch, SiteIds.missevan};

/// The handshake of the danmaku sockets that use dart:io: null (the
/// default) unless [plainDanmakuUserAgent] is on; only for
/// [genericDanmakuHandshakeSites].
SocketConnector? danmakuHandshake({bool plain = plainDanmakuUserAgent}) => plain
    ? (endpoint, {required headers, required protocols, required route, required connectTimeout}) => connectIoSocket(
        endpoint,
        headers: headers,
        protocols: protocols,
        route: route,
        connectTimeout: connectTimeout,
        plainUserAgent: true,
      )
    : null;

/// Moves 3.x's per-broadcast follows to the streamer (M9
/// `IdentityMigration`; UPGRADES 17-1, 23-1, Douyin room_id → web_rid):
/// YouTube resolves the streamer, Douyin re-reads the room by its long
/// room id. A failure keeps the room as it is and is retried on the next
/// start.
RoomIdentityResolver identityResolver(SiteRegistry sites) => (room) async {
  LiveRoom moved(String roomId, String link) => LiveRoom(platform: room.platform, roomId: roomId, link: link);
  switch (room.platform) {
    case SiteIds.youtube:
      final id = await (sites.of(SiteIds.youtube) as YouTubeSite).resolveRoomId(room.roomId);
      return moved(id, YouTubeApi.roomLink(id));
    case SiteIds.douyin:
      return await (sites.of(SiteIds.douyin) as DouyinSite).getRoomDetailForRefresh(roomId: room.roomId);
  }
  return null;
};
