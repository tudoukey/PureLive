import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_vod/live_vod.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/app/video_catalog.dart';
import 'package:swipe_world/features/live_play/logic/room_runtime.dart';
import 'package:swipe_world/shared/rooms/archive/archive_progress.dart';
import 'package:swipe_world/shared/rooms/archive/archive_recording.dart';
import 'package:swipe_world/shared/rooms/archive/bilibili_archive_controller.dart';
import 'package:swipe_world/shared/rooms/archive/part_archive_controller.dart';
import 'package:swipe_world/shared/rooms/archive_playback.dart';

/// The Bilibili video-on-demand plumbing (M14.0 `live_vod`): the app's HTTP
/// client (same proxy and rate rules as the live platform, site id
/// `bilibili`) and the live login cookie, so signing in once serves live
/// rooms and videos alike.
final Provider<BilibiliVodClient> vodClientProvider = Provider((ref) {
  final services = ref.watch(appServicesProvider);
  return BilibiliVodClient(services.http, cookies: services.cookies);
});

/// Video (UGC) endpoints: catalogs, detail, streams, comments, spaces,
/// favourites, history, search.
final Provider<BilibiliUgcApi> vodUgcProvider = Provider((ref) => BilibiliUgcApi(ref.watch(vodClientProvider)));

/// PGC endpoints: anime and film index, seasons, episode streams, followed
/// seasons.
final Provider<BilibiliPgcApi> vodPgcProvider = Provider((ref) => BilibiliPgcApi(ref.watch(vodClientProvider)));

/// Official broadcast replay collections, sharing the local Bilibili account.
final Provider<BilibiliReplaySource> bilibiliReplayProvider = Provider(
  (ref) => BilibiliReplayApi(ref.watch(vodClientProvider)),
);

/// Public room identity lookup also works when a creator is offline.
final Provider<ReplayIdentityApi> replayIdentityProvider = Provider((ref) {
  final services = ref.watch(appServicesProvider);
  return ReplayIdentityApi(services.http, cookies: services.cookies);
});

/// Per-part positions; no signed URLs, cookies or names enter the progress store.
final Provider<ArchiveProgress> bilibiliReplayProgressProvider = Provider((ref) {
  final meta = ref.watch(storeProvider).meta;
  return ArchiveProgress(
    read: () => meta.get('bilibili-replay-progress-v1'),
    write: (value) => meta.set('bilibili-replay-progress-v1', value),
    idPattern: r'^BV[0-9A-Za-z]{10}:[1-9][0-9]{0,18}$',
  );
});

/// Stops an existing floating decoder before a standalone catalog starts another.
final beforeArchivePlaybackProvider = Provider<Future<void> Function()>((ref) => FloatingRoom.instance.close);

/// Captures app-owned services before the creating page can enter a mini window.
ArchivePlaybackController Function(ArchiveRecording) roomArchiveFactory(
  WidgetRef ref,
  PlaybackSession session, {
  double? firstVolume,
}) {
  final bili = ref.read(bilibiliReplayProvider);
  final biliProgress = ref.read(bilibiliReplayProgressProvider);
  final publicSources = ref.read(publicVideoSourcesProvider);
  final publicProgress = ref.read(publicVideoProgressProvider);
  var initial = firstVolume;
  return (recording) {
    final volume = initial ?? session.state.volume;
    initial = null;
    return switch (recording.video) {
      final PublicWebVideo video when publicSources.containsKey(video.site) && publicProgress.containsKey(video.site) =>
        PartArchiveController<PublicVideoPart, PublicVideoQuality>(
          site: video.site,
          recordingId: video.id,
          loadParts: (id, {cancel}) {
            final source = publicSources[video.site];
            if (source == null || id != video.id) {
              throw StreamUnavailable(video.site, 'Public video backend unavailable');
            }
            return source.detail(video, cancel: cancel);
          },
          qualitiesOf: (part) => part.qualities,
          lineFor: (q) => LivePlayLine(q.url, format: q.format, headers: q.headers, codec: q.codec),
          sourcesFor: (q) => [
            for (final url in [q.url, ...q.backups])
              LineSource(LivePlayLine(url, format: q.format, headers: q.headers, codec: q.codec)),
          ],
          session: session,
          progress: publicProgress[video.site]!,
          initialVolume: volume,
          ownsSession: false,
        ),
      VodArchive() => BilibiliArchiveController(
        source: bili,
        session: session,
        progress: biliProgress,
        initialVolume: volume,
        ownsSession: false,
      ),
      _ => throw UnsupportedError('Unknown archive metadata type'),
    };
  };
}
