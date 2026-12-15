import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_vod/live_vod.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/app/video_catalog.dart';

/// Whether the TikTok/YouTube on-demand pages ship on this platform
/// (stage 4 is Android only; other platforms hide the entries).
bool get overseasVodSupported => Platform.isAndroid;

/// Anonymous TikTok client: official-page guest operation plus the app
/// transport, both on the per-site proxy route for `tiktok`. Null when
/// no guest browser is available on this platform.
final Provider<TikTokVodClient?> tiktokVodProvider = Provider((ref) {
  final guest = ref.watch(publicGuestOperationProvider);
  if (guest == null) return null;
  return TikTokVodClient(http: ref.watch(appServicesProvider).http, guest: guest);
});

/// Anonymous YouTube client on the app transport (per-site proxy route
/// for `youtube`).
final Provider<YouTubeVodClient> youtubeVodProvider = Provider(
  (ref) => YouTubeVodClient(ref.watch(appServicesProvider).http),
);
