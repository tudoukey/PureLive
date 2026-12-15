import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:swipe_world/app/services.dart';
import 'package:vod_hongguo/vod_hongguo.dart';

/// Whether the Hongguo short-drama bridge ships on this platform (Android
/// arm64 in stage 2; other platforms hide the entry).
bool get hongguoSupported => HongguoCore.isSupported;

/// The gateway client, starting the native bridge on first use. The device
/// profile and media cache live under the app data root, inside the
/// bridge's own files.
final Provider<HongguoGatewayClient> hongguoGatewayProvider = Provider((ref) {
  final dataRoot = ref.watch(appServicesProvider).dataRoot;
  return HongguoGatewayClient(
    endpoint: () async {
      final files = Directory('${dataRoot.path}/hongguo_core');
      final cache = Directory('${dataRoot.path}/hongguo_cache');
      await files.create(recursive: true);
      await cache.create(recursive: true);
      return await HongguoCore.start(filesDir: files.path, cacheDir: cache.path);
    },
  );
});
