import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:swipe_world/app/services.dart';
import 'package:vod_douyin/vod_douyin.dart';

/// Whether the Douyin short-video core ships on this platform (Android
/// arm64 in stage 1; other platforms hide the entry).
bool get douyinFeedSupported => DouyinCore.isSupported;

/// The gateway client, starting the native core on first use. Cookies and
/// history live under the app data root, inside the core's own files.
final Provider<DouyinGatewayClient> douyinGatewayProvider = Provider((ref) {
  final dataRoot = ref.watch(appServicesProvider).dataRoot;
  return DouyinGatewayClient(
    endpoint: () async {
      final files = Directory('${dataRoot.path}/douyin_core');
      final cache = Directory('${dataRoot.path}/douyin_cache');
      await files.create(recursive: true);
      await cache.create(recursive: true);
      return await DouyinCore.start(filesDir: files.path, cacheDir: cache.path);
    },
  );
});
