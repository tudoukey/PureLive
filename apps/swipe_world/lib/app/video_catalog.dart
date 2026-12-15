import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_vod/live_vod.dart';
import 'package:swipe_world/app/douyin_gateway.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/shared/rooms/archive/archive_progress.dart';

/// Anonymous ordinary-video adapters, independent of account-only TV lists.
final Provider<Map<String, VideoCatalogSource>> videoCatalogSourcesProvider = Provider((ref) {
  final http = ref.watch(appServicesProvider).http;
  return {
    'bilibili': BilibiliVideoCatalog(http),
    'youtube': YouTubeVideoCatalog(http),
    // Douyin runs on the local rust-core gateway (Android arm64, stage 1);
    // platforms without the core do not register the source at all.
    if (douyinFeedSupported) 'douyin': DouyinVideoCatalog(client: () => ref.read(douyinGatewayProvider)),
  };
});

/// Selected-video resolvers share their catalog's official contract.
final Provider<Map<String, PublicVideoSource>> publicVideoSourcesProvider = Provider(
  (ref) => {
    for (final entry in ref.watch(videoCatalogSourcesProvider).entries)
      if (entry.value is PublicVideoSource) entry.key: entry.value as PublicVideoSource,
  },
);

/// Per-platform opaque public identities, without page tokens or media sources.
final Provider<Map<String, ArchiveProgress>> publicVideoProgressProvider = Provider((ref) {
  final meta = ref.watch(storeProvider).meta;
  return {
    for (final site in ref.watch(publicVideoSourcesProvider).keys)
      site: ArchiveProgress(
        read: () => meta.get('public-video-progress-$site-v1'),
        write: (value) => meta.set('public-video-progress-$site-v1', value),
        idPattern: r'^[A-Za-z0-9_-]{1,128}:[1-9][0-9]{0,5}$',
      ),
  };
});
