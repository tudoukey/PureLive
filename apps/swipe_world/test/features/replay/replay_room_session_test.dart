import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_vod/live_vod.dart';
import 'package:swipe_world/features/live_play/logic/background_playback.dart';
import 'package:swipe_world/features/live_play/logic/reconnect_watch.dart';
import 'package:swipe_world/features/live_play/logic/room_controller.dart';
import 'package:swipe_world/features/live_play/logic/room_orientation.dart';
import 'package:swipe_world/features/live_play/logic/room_runtime.dart';
import 'package:swipe_world/shared/rooms/archive/archive_progress.dart';
import 'package:swipe_world/shared/rooms/archive/archive_recording.dart';
import 'package:swipe_world/shared/rooms/archive/bilibili_archive_controller.dart';

import '../../support.dart';
import '../live_play/live_play_support.dart';
import 'replay_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LiveStore store;
  late FakeEngine engine;
  late PlaybackSession session;
  late FakeSite site;
  late FakeDanmaku danmaku;
  late FakeBiliReplay source;
  late LiveRoomController controller;
  String? saved;
  ArchiveSelection choice() => ArchiveSelection(
    recording: const ArchiveRecording(archive, title: 'Replay', cover: '', date: null, duration: Duration(hours: 2)),
    room: liveRoom(),
  );
  setUpAll(loadStrings);
  setUp(() async {
    saved = null;
    store = await LiveStore.memory(cipher: FakeCipher());
    engine = FakeEngine();
    session = fakeSession(engine);
    site = FakeSite(liveRoom())..siteId = SiteIds.bilibili;
    danmaku = FakeDanmaku();
    source = FakeBiliReplay();
    final progress = ArchiveProgress(read: () async => saved, write: (v) async => saved = v);
    controller = LiveRoomController(
      room: site.room,
      site: site,
      session: session,
      danmaku: danmaku,
      danmakuSupported: true,
      store: store,
      archiveFactory: (r) =>
          BilibiliArchiveController(source: source, session: session, progress: progress, ownsSession: false),
    );
  });
  tearDown(() async {
    if (!controller.isDisposed) controller.dispose();
    await controller.archiveRetirement;
    await session.dispose();
    await store.close();
  });

  test('replay uses the live session and excludes late live messages and refresh', () async {
    await controller.start();
    final details = site.detailCalls;
    await controller.playArchive(choice());
    expect(controller.session, same(session));
    expect(engine.opens, hasLength(2));
    expect(engine.opens.first.onDemand, isFalse);
    expect(engine.opens.last.onDemand, isTrue);
    danmaku.chat('late live message');
    await pumpEventQueue();
    expect(controller.chat.lines.any((l) => l.text.contains('late live message')), isFalse);
    await controller.refreshDetail();
    expect(site.detailCalls, details);
    expect(engine.disposed, isFalse);
  });

  test('rate and pause survive quality selection, and returning live restores normal speed', () async {
    await controller.start();
    await controller.playArchive(choice());
    expect(await controller.archive!.setRate(2), isTrue);
    engine.emit(const EnginePosition(Duration(seconds: 42)));
    await pumpEventQueue();
    await session.pause();
    await controller.selectQuality(1);
    expect(session.state.status, PlaybackStatus.paused);
    expect(engine.rates.last, 2);
    await controller.leaveArchive();
    expect(controller.isArchive, isFalse);
    expect(engine.rates.last, 1);
    expect(engine.opens.last.onDemand, isFalse);
    expect(engine.disposed, isFalse);
  });

  test('disposing during late archive resolution never opens its decoder', () async {
    await controller.start();
    final pending = source.pending = Completer();
    final enter = controller.playArchive(choice());
    await pumpEventQueue();
    controller.dispose();
    await session.dispose();
    pending.complete(archive);
    await enter;
    await controller.archiveRetirement;
    expect(engine.opens, hasLength(1));
  });

  test('an unverified other creator never inherits the invoking room identity', () async {
    await controller.start();
    const other = VodArchive(
      bvid: 'BV100000003',
      title: 'Other replay',
      owner: VodOwner(mid: 456, name: 'Other creator'),
    );
    await controller.playArchive(
      const ArchiveSelection(
        recording: ArchiveRecording(other, title: 'Other replay', cover: '', date: null, duration: Duration.zero),
      ),
    );
    expect(controller.room.nick, 'Other creator');
    expect(controller.room.roomId, 'archive-BV100000003');
    expect(controller.room.effectiveLiveStatus, LiveStatus.replay);
    expect(controller.canReturnToLive, isTrue);
    await controller.leaveArchive();
    expect(controller.room.roomId, site.room.roomId);
    expect(controller.room.nick, site.room.nick);
  });

  test('runtime disposal callers wait for the same delayed native retirement', () async {
    await controller.start();
    await controller.playArchive(choice());
    final native = Completer<void>();
    engine.onDispose = () => native.future;
    final runtime = RoomRuntime(
      controller: controller,
      session: session,
      reconnect: ReconnectWatch(session.states),
      background: RoomBackgroundPolicy(controller: controller, settings: store.settings),
      orientation: RoomOrientationChoice(settings: store.settings, room: controller.room),
    );
    final first = runtime.dispose();
    final second = runtime.dispose();
    expect(second, same(first));
    var complete = false;
    unawaited(runtime.retirement.then((_) => complete = true));
    await pumpEventQueue();
    expect(complete, isFalse);
    native.complete();
    await first;
    await runtime.retirement;
    expect(complete, isTrue);
  });
}
