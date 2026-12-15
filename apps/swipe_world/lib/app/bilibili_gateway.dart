import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:swipe_world/app/services.dart';
import 'package:vod_bilibili/vod_bilibili.dart';
import 'package:vod_douyin/vod_douyin.dart';

/// Whether the Bilibili gateway ships on this platform (the rust-core is
/// Android arm64 in stage 3; other platforms hide the entry).
bool get bilibiliSupported => DouyinCore.isSupported;

/// The gateway client, starting the native core on first use. It shares
/// the Douyin feed's core and directories, so both see one gateway and
/// the Bilibili session lives beside the Douyin cookies.
final Provider<BilibiliGatewayClient> bilibiliGatewayProvider = Provider((ref) {
  final dataRoot = ref.watch(appServicesProvider).dataRoot;
  return BilibiliGatewayClient(
    endpoint: () async {
      final files = Directory('${dataRoot.path}/douyin_core');
      final cache = Directory('${dataRoot.path}/douyin_cache');
      await files.create(recursive: true);
      await cache.create(recursive: true);
      return await DouyinCore.start(filesDir: files.path, cacheDir: cache.path);
    },
  );
});
