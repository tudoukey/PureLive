import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_media/live_media.dart';
import 'package:live_net/live_net.dart';
import 'package:live_net/testing.dart';
import 'package:live_store/live_store.dart';
import 'package:swipe_world/app/platforms.dart';
import 'package:swipe_world/platform/native_http.dart';
import 'package:swipe_world/shared/danmaku/managed_connection.dart';

import 'support.dart';

// Production registries add the app policy; the native factory still has
// exactly the original protocol/configuration and is checked below.
DanmakuConnection _originalConnection(DanmakuRegistry registry, String platform) {
  final connection = registry.connectionFor(platform);
  if (connection is EmptyDanmakuConnection) return connection;
  expect(connection, isA<ManagedDanmakuConnection>());
  addTearDown(connection.close);
  final original = (connection as ManagedDanmakuConnection).factory();
  addTearDown(original.close);
  return original;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every kept platform is registered, adapters are kept', () async {
    final services = await testServices();
    addTearDown(services.close);
    expect(services.sites.ids, SiteIds.supported);
    expect(identical(services.sites.of('BiliBili '), services.sites.of(SiteIds.bilibili)), isTrue);
  });

  test('E06.2 c4: Twitch asks usher for the codecs the player decodes (UPGRADES 8-8)', () async {
    final services = await testServices();
    addTearDown(services.close);
    await services.store.settings.set(Settings.preferredVideoCodec, 'h265');
    const twitch = '../../fixtures/twitch';
    final recorded = ReplaySample.load('$twitch/S06-usher-live');
    final usher = ReplaySample(
      method: 'GET',
      url: TwitchApi.usherUrl('zarbex', (value: '', signature: ''), Random(0), preferH264: false),
      status: recorded.status,
      headers: recorded.headers,
      bytes: recorded.bytes,
    );
    Future<String> asked(PlatformDeps Function(LiveHttp http) deps) async {
      final http = ReplayHttp(
        [ReplaySample.load('$twitch/S06-pat-live'), usher],
        ignoredQuery: const {'p', 'play_session_id', 'sig', 'token'},
      );
      final site = buildSiteRegistry(deps(http)).of(SiteIds.twitch);
      try {
        await site.getPlayQualities(
          detail: LiveRoom(platform: SiteIds.twitch, roomId: 'zarbex', liveStatus: LiveStatus.live),
        );
      } on Object {
        // The replay answers one codec list; the request is what counts.
      }
      return http.requests
          .lastWhere((request) => request.url.host == 'usher.ttvnw.net')
          .url
          .queryParameters['supported_codecs']!;
    }

    expect(engineVideoCodecs, {'avc', 'hevc', 'av1'}, reason: "libmpv's FFmpeg with dav1d decodes all three");
    expect(
      await asked(
        (http) => PlatformDeps(http: http, proxy: services.proxy, cookies: services.cookies, store: services.store),
      ),
      'h265,av1,h264',
    );
    // The adapter gets the app's set: an engine without HEVC and AV1 asks for H.264 only.
    expect(
      await asked(
        (http) => PlatformDeps(
          http: http,
          proxy: services.proxy,
          cookies: services.cookies,
          store: services.store,
          videoCodecs: () => {'avc'},
        ),
      ),
      'h264',
    );
  });

  test('danmaku: every kept platform has a connection', () async {
    final services = await testServices();
    addTearDown(services.close);
    final danmaku = services.danmaku;
    expect(danmaku.platforms, SiteIds.supported);
    expect(_originalConnection(danmaku, SiteIds.bilibili), isA<BilibiliDanmakuConnection>());
    expect(_originalConnection(danmaku, SiteIds.twitch), isA<TwitchDanmakuConnection>());
    expect(_originalConnection(danmaku, SiteIds.missevan), isA<MissevanDanmakuConnection>());
    expect(_originalConnection(danmaku, SiteIds.youtube), isA<YouTubeDanmakuConnection>());
  });

  test('the proxy follows the app proxy settings at every request', () async {
    final services = await testServices();
    addTearDown(services.close);
    final settings = services.store.settings;
    final url = Uri.parse('https://example.com');
    expect(services.proxy.routeFor('twitch', url), const DirectRoute());
    await settings.set(Settings.appProxyHost, '127.0.0.1');
    await settings.set(Settings.appProxyPort, 7890);
    expect(services.proxy.routeFor('twitch', url), const DirectRoute(), reason: 'switch still off');
    await settings.set(Settings.enableAppProxy, true);
    expect(services.proxy.routeFor('twitch', url), const HttpProxyRoute('127.0.0.1', 7890));
  });

  test("the live room's streams take the playback proxy, never the app proxy (3.x, F.0a)", () async {
    final services = await testServices();
    addTearDown(services.close);
    final settings = services.store.settings;
    final streams = services.mediaOpener.proxy;
    final url = Uri.parse('https://cdn.example.com/live.flv');
    expect(streams, isA<PlaybackProxyPolicy>());
    await settings.setAll({Settings.enableAppProxy: true, Settings.appProxyHost: '127.0.0.1'});
    expect(streams.routeFor('twitch', url), const DirectRoute(), reason: 'playback proxy off: direct (3.x)');
    expect(engineProxyUrl(streams, 'twitch', url), '');
    await settings.setAll({Settings.enableProxy: true, Settings.proxyHost: '10.0.0.2', Settings.proxyPort: 1080});
    expect(streams.routeFor('twitch', url), const HttpProxyRoute('10.0.0.2', 1080));
    expect(engineProxyUrl(streams, 'twitch', url), 'http://10.0.0.2:1080');
    expect(engineProxyUrl(streams, 'twitch', url, private: true), '', reason: 'loopback inputs are never proxied');
    await settings.set(Settings.enableAppProxy, false);
    expect(streams.routeFor('douyin', url), const HttpProxyRoute('10.0.0.2', 1080));
    expect(services.proxy.routeFor('douyin', url), const DirectRoute(), reason: 'the app proxy stays its own');
  });

  test('cookies come from the sealed store and report changes', () async {
    final services = await testServices();
    addTearDown(services.close);
    final changes = services.cookies.changes.first;
    await services.store.secrets.setCookie('douyin', 'sessionid=1');
    expect(await changes, 'douyin');
    expect(services.cookies.cookieFor('douyin'), 'sessionid=1');
  });

  test('the identity move leaves other platforms alone', () async {
    final services = await testServices();
    addTearDown(services.close);
    final resolve = identityResolver(services.sites);
    expect(await resolve(LiveRoom(platform: 'missevan', roomId: '1')), isNull);
  });

  group('Android native HTTP', () {
    const channel = MethodChannel('test/native_http');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('only allowed https hosts go through the channel', () async {
      final http = AndroidNativeHttp(proxy: const FixedProxyPolicy(), channel: channel);
      expect(AndroidNativeHttp.allows(Uri.parse('https://gql.twitch.tv/gql')), isTrue);
      expect(AndroidNativeHttp.allows(Uri.parse('http://gql.twitch.tv/gql')), isFalse);
      expect(AndroidNativeHttp.allows(Uri.parse('https://www.twitch.tv/xqc')), isFalse);
      expect(AndroidNativeHttp.allows(Uri.parse('https://gql.twitch.tv.evil.test/gql')), isFalse);
      await expectLater(
        http.send(LiveRequest(site: 'twitch', url: Uri.parse('https://example.com/api'))),
        throwsA(isA<TransportFailure>()),
      );
    });

    test('sends method, headers, body and proxy, and reads the answer', () async {
      MethodCall? seen;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seen = call;
        return {
          'status': 200,
          'headers': {
            'Content-Type': ['application/json'],
          },
          'body': Uint8List.fromList('[{"data":{}}]'.codeUnits),
        };
      });
      final http = AndroidNativeHttp(
        proxy: const FixedProxyPolicy(global: HttpProxyRoute('10.0.0.2', 7897)),
        channel: channel,
      );
      final response = await http.send(
        LiveRequest(
          site: 'twitch',
          url: Uri.parse('https://gql.twitch.tv/gql'),
          method: 'POST',
          headers: const {'client-id': 'x'},
          body: '[]'.codeUnits,
        ),
      );
      expect(response.status, 200);
      expect(response.text, '[{"data":{}}]');
      expect(response.headers['content-type'], ['application/json']);
      final args = seen!.arguments as Map<Object?, Object?>;
      expect(args['method'], 'POST');
      expect(args['proxyHost'], '10.0.0.2');
      expect(args['proxyPort'], 7897);
      expect(args['headers'], {'client-id': 'x'});
    });

    test('a platform error is a transport failure', () async {
      messenger.setMockMethodCallHandler(channel, (call) async => throw PlatformException(code: 'failed'));
      final http = AndroidNativeHttp(proxy: const FixedProxyPolicy(), channel: channel);
      await expectLater(
        http.send(LiveRequest(site: 'twitch', url: Uri.parse('https://gql.twitch.tv/gql'))),
        throwsA(isA<TransportFailure>().having((error) => error.reason, 'reason', TransportReason.connect)),
      );
    });
  });

  group('the plain danmaku handshake (UPGRADES B-2, Q03.1)', () {
    test('off by default; on, a connector for the dart:io sockets', () {
      expect(danmakuHandshake(), isNull);
      expect(danmakuHandshake(plain: true), isNotNull);
    });

    test('the four dart:io sockets take the generic handshake; YouTube does not', () {
      expect(genericDanmakuHandshakeSites, {SiteIds.bilibili, SiteIds.douyin, SiteIds.twitch, SiteIds.missevan});
      for (final site in [SiteIds.youtube]) {
        expect(genericDanmakuHandshakeSites, isNot(contains(site)), reason: site);
      }
    });
  });
}
