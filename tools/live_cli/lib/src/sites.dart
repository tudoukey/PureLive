import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_net/live_net.dart';

/// Builds a platform adapter on [http]; [proxy] is for the sockets some
/// adapters open themselves.
typedef SiteFactory = LiveSite Function(LiveHttp http, ProxyPolicy proxy);

/// Builds a danmaku connection; [site] is the room's adapter.
typedef DanmakuFactory = DanmakuConnection Function(LiveHttp http, ProxyPolicy proxy, LiveSite site);

/// The anonymous adapters of the 5 platforms (3 domestic, 2 overseas), with the app's constructor
/// arguments (`apps/swipe_world/lib/app/platforms.dart`, `buildSiteRegistry`)
/// at their defaults: an empty cookie vault, `preferH264` on, and no Twitch
/// fallbacks (no Android TLS on a PC).
Map<String, SiteFactory> siteFactories({CookieVault? cookies}) {
  final vault = cookies ?? MemoryCookieVault();
  return {
    SiteIds.bilibili: (http, _) => BilibiliSite(http, cookies: vault),
    SiteIds.douyin: (http, _) => DouyinSite(http, cookies: vault),
    SiteIds.twitch: (http, _) => TwitchSite(http, cookies: vault),
    SiteIds.missevan: (http, _) => MissevanSite(http),
    SiteIds.youtube: (http, _) => YouTubeSite(http),
  };
}

/// The danmaku connections of the app's table (`buildDanmakuRegistry`) at
/// their default settings (all 5 platforms).
final Map<String, DanmakuFactory> danmakuFactories = {
  SiteIds.bilibili: (_, proxy, _) => BilibiliDanmakuConnection(proxy: proxy),
  SiteIds.douyin: (http, proxy, _) => DouyinDanmakuConnection(http: http, proxy: proxy),
  SiteIds.twitch: (_, proxy, _) => TwitchDanmakuConnection(proxy: proxy),
  SiteIds.missevan: (http, proxy, _) => MissevanDanmakuConnection(http: http, proxy: proxy),
  SiteIds.youtube: (http, _, _) => YouTubeDanmakuConnection(http: http),
};

/// The proxy rules of a patrol: domestic platforms always direct, overseas
/// ones through [overseasProxy] when given (`FixedProxyPolicy(perSite: …)`).
FixedProxyPolicy patrolProxyPolicy({required Iterable<String> overseas, ProxyRoute? overseasProxy}) => FixedProxyPolicy(
  perSite: {
    if (overseasProxy != null)
      for (final site in overseas) site: overseasProxy,
  },
);

/// `host:port` as a proxy route; throws [FormatException] otherwise.
HttpProxyRoute parseProxy(String value) {
  final text = normalizeProxyHost(value);
  final colon = text.lastIndexOf(':');
  if (colon <= 0 || colon == text.length - 1) throw FormatException('Expected host:port', value);
  var host = text.substring(0, colon);
  if (host.startsWith('[') && host.endsWith(']')) host = host.substring(1, host.length - 1);
  final port = int.tryParse(text.substring(colon + 1));
  if (port == null || !isValidProxyPort(port) || host.isEmpty) throw FormatException('Expected host:port', value);
  return HttpProxyRoute(host, port);
}
