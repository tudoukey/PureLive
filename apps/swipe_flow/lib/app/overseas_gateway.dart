import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_vod/live_vod.dart';
import 'package:swipe_flow/app/services.dart';

/// Anonymous YouTube client on the app transport (per-site proxy route
/// for `youtube`).
final Provider<YouTubeVodClient> youtubeVodProvider = Provider(
  (ref) => YouTubeVodClient(ref.watch(appServicesProvider).http),
);
