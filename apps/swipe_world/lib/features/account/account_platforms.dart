import 'package:live_core/live_core.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/routes/route_path.dart';
import 'package:swipe_world/shared/rooms/room_texts.dart';

/// How the page can tell what a stored cookie is worth.
enum AccountCheckKind {
  /// Asks the platform who is signed in (Bilibili, Douyin).
  online,

  /// Twitch's chat login (`auth-token` and `login`).
  twitch,

  /// Nothing to check: the cookie is stored as it is.
  none,
}

/// One platform of the account page (3.x had one cookie page per platform).
final class AccountPlatform {
  /// Creates the entry.
  const new({
    required this.id,
    required this.website,
    this.route,
    this.check = AccountCheckKind.none,
    this.overseas = false,
    this.hintKey,
    this.tipKey,
  });

  /// Platform id (`SiteIds`).
  final String id;

  /// The cookie page's route; null for a platform 3.x had no page for
  /// (opened as `RoutePath.kSettingsAccount` with the id as argument).
  final String? route;

  /// How the stored cookie is checked.
  final AccountCheckKind check;

  /// Listed under the overseas platforms.
  final bool overseas;

  /// The platform's own input hint; null uses the generic one.
  final String? hintKey;

  /// The platform's own instructions; null uses the generic ones.
  final String? tipKey;

  /// Where the user signs in on the web.
  final Uri website;

  /// The platform's name ([platformName]).
  String get name => platformName(id);

  /// The input hint.
  String get hint => hintKey == null ? i18n('cookie_hint', args: {'name': name}) : i18n(hintKey!);

  /// The instructions above the input.
  String get tip => tipKey == null ? i18n('cookie_tip', args: {'name': name}) : i18n(tipKey!);
}

/// The platforms with an account entry, in the page's order.
///
/// The cookie is read by these adapters (M12 `buildSiteRegistry`). Platforms
/// whose adapters take no cookie have no entry.
final List<AccountPlatform> accountPlatforms = [
  AccountPlatform(
    id: SiteIds.bilibili,
    route: RoutePath.kBiliBiliWebLogin,
    check: AccountCheckKind.online,
    hintKey: 'account_bilibili_cookie_hint',
    tipKey: 'account_bilibili_cookie_tip',
    website: Uri.https('passport.bilibili.com', '/login'),
  ),
  AccountPlatform(
    id: SiteIds.douyin,
    route: RoutePath.kDouyinCookie,
    check: AccountCheckKind.online,
    website: Uri.https('live.douyin.com', '/'),
  ),
  AccountPlatform(
    id: SiteIds.twitch,
    route: RoutePath.kTwitchCookie,
    check: AccountCheckKind.twitch,
    overseas: true,
    hintKey: 'twitch_cookie_hint',
    tipKey: 'twitch_cookie_tip',
    website: Uri.https('www.twitch.tv', '/'),
  ),
];

/// The entry of platform [id], or null.
AccountPlatform? accountPlatformOf(String id) {
  final key = id.trim().toLowerCase();
  for (final platform in accountPlatforms) {
    if (platform.id == key) return platform;
  }
  return null;
}

/// The platform whose cookie page [path] is.
AccountPlatform? accountPlatformForRoute(String path) {
  for (final platform in accountPlatforms) {
    if (platform.route == path) return platform;
  }
  return null;
}
