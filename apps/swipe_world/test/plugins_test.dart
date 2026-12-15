import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/desktop/desktop_window.dart';
import 'package:swipe_world/app/desktop/startup_entry.dart';
import 'package:swipe_world/app/desktop/title_bar.dart';
import 'package:swipe_world/app/network.dart';
import 'package:swipe_world/features/account/bilibili_web_login.dart';
import 'package:swipe_world/features/backup/tv_sync.dart';
import 'package:swipe_world/features/settings/data_tools.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/shared/images.dart';
import 'package:swipe_world/shared/in_app_web.dart';
import 'package:swipe_world/shared/rooms/room_feed.dart';
import 'package:swipe_world/shared/rooms/room_texts.dart';

import 'shared/fake_qr_camera.dart';
import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('clearing the image cache empties the disk through the cache manager and renews the keys', () async {
    final previous = ImageCacheTools.clearDisk;
    addTearDown(() => ImageCacheTools.clearDisk = previous);
    var emptied = 0;
    ImageCacheTools.clearDisk = () async => emptied++;
    final epoch = imageCacheEpoch.value;

    await ImageCacheTools.clear();
    expect(emptied, 1);
    expect(imageCacheEpoch.value, epoch + 1, reason: 'covers on screen load again');

    await ImageCacheTools.refreshInBackground();
    expect(emptied, 2);
    expect(imageCacheEpoch.value, epoch + 1, reason: 'the timed refresh leaves the covers on screen');
  });

  testWidgets('covers are refreshed on the chosen interval while the setting is on', (tester) async {
    final store = (await tester.runAsync(() => LiveStore.memory(cipher: FakeCipher())))!;
    addTearDown(() => tester.runAsync(store.close));
    var runs = 0;
    final timer = CoverRefreshTimer(store.settings, refresh: () async => runs++)..start();
    addTearDown(timer.dispose);
    await tester.pump();
    expect(timer.active, isFalse, reason: 'off by default (3.x)');

    await tester.runAsync(() async {
      await store.settings.setAll({Settings.autoRefreshThumbnails: true, Settings.thumbnailRefreshInterval: 5});
    });
    await tester.pump();
    expect(timer.active, isTrue);
    await tester.pump(const Duration(minutes: 5));
    expect(runs, 1);
    await tester.pump(const Duration(minutes: 5));
    expect(runs, 2);

    await tester.runAsync(() => store.settings.set(Settings.autoRefreshThumbnails, false));
    await tester.pump();
    expect(timer.active, isFalse);
    await tester.pump(const Duration(minutes: 10));
    expect(runs, 2);
  });

  test('the network kind: offline, mobile data only, anything else', () {
    expect(networkKindOf(const []), NetworkKind.none);
    expect(networkKindOf(const [ConnectivityResult.none]), NetworkKind.none);
    expect(networkKindOf(const [ConnectivityResult.mobile]), NetworkKind.mobile);
    expect(networkKindOf(const [ConnectivityResult.mobile, ConnectivityResult.wifi]), NetworkKind.other);
    expect(networkKindOf(const [ConnectivityResult.ethernet]), NetworkKind.other);
    expect(networkKindOf(const [ConnectivityResult.vpn]), NetworkKind.other);
  });

  test('a list refresh checks the network first: offline asks nothing, mobile data shows the notice', () async {
    currentStrings = await loadStrings();
    var asked = 0;
    var kind = NetworkKind.none;
    final feed = RoomFeed(
      platform: 'fake',
      source: _OnePage(() => asked++),
      visible: (_) => true,
      precheck: () => MobileDataNotice.precheck(() async => kind),
    );
    addTearDown(feed.dispose);
    MobileDataNotice.onMobileData.value = false;

    await feed.refresh(count: 1);
    expect(asked, 0);
    expect(feed.error, isA<Offline>());
    expect(describeLoadError(feed.error), '当前无网络连接，请检查网络设置');

    kind = NetworkKind.mobile;
    await feed.refresh(count: 1);
    expect(asked, 1);
    expect(feed.rooms, hasLength(1));
    expect(MobileDataNotice.onMobileData.value, isTrue);

    kind = NetworkKind.other;
    await feed.refresh(count: 1);
    expect(MobileDataNotice.onMobileData.value, isFalse);
  });

  testWidgets("the TV dialog reads the TV's QR code when there is a scanner (mobile_scanner)", (tester) async {
    currentStrings = await tester.runAsync(loadStrings);
    addTearDown(FakeQrCamera.uninstall);
    String? origin;
    Future<void> pump() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) =>
                TextButton(onPressed: () async => origin = await askTvAddress(context), child: const Text('open')),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    FakeQrCamera.uninstall();
    await pump();
    expect(find.byKey(const ValueKey('backup-tv-scan')), findsNothing, reason: 'no scanner on desktops');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    FakeQrCamera.install();
    await pump();
    await tester.tap(find.byKey(const ValueKey('backup-tv-scan')));
    await tester.pumpAndSettle();
    FakeQrCamera.last!.read('http://192.168.1.5:8080/');
    await tester.pumpAndSettle();
    expect(origin, contains('192.168.1.5:8080'));
  });

  test('Windows: the remembered place and the start-up entry', () {
    expect(parseWindowPosition(formatWindowPosition(const Offset(-1919.6, 40.2))), const Offset(-1920, 40));
    expect(parseWindowPosition(null), isNull);
    expect(parseWindowPosition('12'), isNull);
    expect(parseWindowPosition('a,b'), isNull);

    const exe = r'C:\Apps\SwipeWorld v4\swipe_world.exe';
    expect(startupValueName, isNot('SwipeWorld'), reason: "3.x's entry is never touched");
    expect(commandTargets(startupCommand(exe), exe), isTrue);
    expect(
      commandTargets(
        '"c:/apps/swipeworld v4/SWIPE_WORLD.exe" --hidden',
        exe.replaceAll('SwipeWorld v4', 'swipeworld v4'),
      ),
      isTrue,
    );
    expect(commandTargets(r'"D:\Soft\SwipeWorld\swipe_world.exe"', exe), isFalse);
    expect(commandTargets(null, exe), isFalse);
  });

  test('X02.1: Linux start-up is an XDG autostart entry, written and removed', () async {
    final dir = Directory.systemTemp.createTempSync('autostart');
    addTearDown(() => dir.deleteSync(recursive: true));
    final autostart = Directory('${dir.path}/autostart');
    const exe = '/opt/SwipeWorld/swipe_world';
    expect(await applyStartupEntry(enabled: true, executable: exe, autostartDirectory: autostart), isTrue);
    final entry = File('${autostart.path}/$linuxAutostartFile').readAsStringSync();
    expect(entry, contains('[Desktop Entry]'));
    expect(entry, contains('Exec="$exe"'));
    expect(await applyStartupEntry(enabled: false, executable: exe, autostartDirectory: autostart), isTrue);
    expect(File('${autostart.path}/$linuxAutostartFile').existsSync(), isFalse);
    expect(linuxAutostartDirectory(environment: {'HOME': '/home/a'}).path, '/home/a/.config/autostart');
    expect(linuxAutostartDirectory(environment: {'HOME': '/home/a', 'XDG_CONFIG_HOME': '/cfg'}).path, '/cfg/autostart');
  });

  testWidgets('Windows: the title bar sits above the app and hides in full screen', (tester) async {
    currentStrings = await tester.runAsync(loadStrings);
    var closes = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => DesktopFrame(enabled: true, child: child!),
        home: const Scaffold(body: Text('page')),
      ),
    );
    expect(find.byType(DesktopTitleBar), findsOneWidget);
    expect(find.text('刷界'), findsOneWidget);
    expect(find.text('page'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => Column(
          children: [
            DesktopTitleBar(onClose: () async => closes++),
            Expanded(child: child!),
          ],
        ),
        home: const Scaffold(body: Text('page')),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('title-bar-close')));
    await tester.pump();
    expect(closes, 1, reason: 'close follows the close setting through the shell');

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => DesktopFrame(enabled: true, child: child!),
        home: const Scaffold(body: Text('page')),
      ),
    );
    await DesktopWindow.setFullScreen(on: true);
    await tester.pump();
    expect(find.byType(DesktopTitleBar), findsNothing);
    await DesktopWindow.setFullScreen(on: false);
    await tester.pump();
    expect(find.byType(DesktopTitleBar), findsOneWidget);
  });

  test('in-app web: web pages only; the Bilibili login lands on the main site with its cookies', () {
    expect(InAppWeb.available, isFalse, reason: 'tests and Linux use the system browser');
    expect(isWebPage(Uri.parse('https://www.douyin.com/search?keyword=a')), isTrue);
    expect(isWebPage(Uri.parse('bilibili://live/1')), isFalse);
    expect(isWebPage(Uri.parse('javascript:alert(1)')), isFalse);
    expect(isBilibiliHome(Uri.parse('https://www.bilibili.com/')), isTrue);
    expect(isBilibiliHome(Uri.parse('https://m.bilibili.com/index.html')), isTrue);
    expect(isBilibiliHome(bilibiliPassportLogin), isFalse);
    expect(
      cookieHeader([(name: 'SESSDATA', value: 'a'), (name: 'bili_jct', value: 'b'), (name: 'SESSDATA', value: 'c')]),
      'SESSDATA=a; bili_jct=b',
    );
  });
}

/// One room in one chunk.
final class _OnePage implements RoomSource {
  new(this._asked);

  final void Function() _asked;

  @override
  Future<RoomChunk> next(CancelToken cancel) async {
    _asked();
    return RoomChunk([LiveRoom(platform: 'fake', roomId: '1')], hasMore: false);
  }

  @override
  RoomSource restart() => this;
}
