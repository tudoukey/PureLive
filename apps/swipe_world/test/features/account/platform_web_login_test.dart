// K01.3: every platform with an account entry signs in on its own page in
// the app (Bilibili has its own pages); the sign-in cookies decide when the
// login is taken.
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:swipe_world/features/account/account_platforms.dart';
import 'package:swipe_world/features/account/platform_web_login.dart';
import 'package:swipe_world/shared/in_app_web.dart';

void main() {
  test('every account platform but Bilibili has an official sign-in page, over https', () {
    for (final platform in accountPlatforms) {
      if (platform.id == SiteIds.bilibili) {
        expect(platformWebLogins.containsKey(platform.id), isFalse, reason: 'its own QR and web pages');
        continue;
      }
      final login = platformWebLogins[platform.id];
      expect(login, isNotNull, reason: platform.id);
      expect(login!.page.scheme, 'https', reason: platform.id);
      expect(login.domains, isNotEmpty, reason: platform.id);
      for (final domain in login.domains) {
        expect(siteDomain(domain.host), siteDomain(login.page.host), reason: '${platform.id}: ${domain.host}');
      }
    }
  });

  test("a sign-in cookie takes the login; a visitor's cookies do not", () {
    expect(platformWebLogins[SiteIds.douyin]!.signedIn(['ttwid', 'sessionid']), isTrue);
    expect(platformWebLogins[SiteIds.douyin]!.signedIn(['ttwid', '__ac_nonce']), isFalse);
    expect(platformWebLogins[SiteIds.twitch]!.signedIn(['unique_id', 'auth-token']), isTrue);
    expect(platformWebLogins[SiteIds.twitch]!.signedIn(['unique_id']), isFalse);
    // The pages whose sign-in opens from their header's "登录".
    expect(
      [
        for (final MapEntry(:key, :value) in platformWebLogins.entries)
          if (value.tapSignIn) key,
      ],
      [SiteIds.douyin],
    );
  });

  test("the cookies of a whole site are cleared, not only the sign-in host's", () {
    expect(siteDomain('live.douyin.com'), 'douyin.com');
    expect(siteDomain('www.twitch.tv'), 'twitch.tv');
    expect(siteDomain('passport.bilibili.com'), 'bilibili.com');
    expect(siteDomain('douyin.com'), 'douyin.com');
  });

  test('without an in-app browser there is no official sign-in (Linux, tests)', () {
    InAppWeb.available = false;
    expect(hasPlatformWebLogin(SiteIds.douyin), isFalse);
    InAppWeb.available = true;
    addTearDown(() => InAppWeb.available = false);
    expect(hasPlatformWebLogin(SiteIds.douyin), isTrue);
    expect(hasPlatformWebLogin(SiteIds.bilibili), isFalse);
    expect(hasPlatformWebLogin(SiteIds.missevan), isFalse);
  });

  test('readWebCookies prefers the first domain and drops deleted or empty cookies', () async {
    final douyin = platformWebLogins[SiteIds.douyin]!;
    final cookies = await readWebCookies(
      douyin.domains,
      readDomain: (url) async => switch (url.host) {
        'live.douyin.com' => [(name: 'sessionid', value: 'fresh'), (name: 'EmptyVal', value: '  ')],
        'www.douyin.com' => [(name: 'sessionid', value: 'stale'), (name: 'ttwid', value: 'deleted')],
        _ => const [],
      },
    );
    expect(cookies, [(name: 'sessionid', value: 'fresh')]);
  });
}
