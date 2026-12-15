import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:read_fanqie/read_fanqie.dart';
import 'package:swipe_world/app/services.dart';

/// Whether the Fanqie novel pages ship on this platform (stage 6 is
/// Android only; other platforms hide the entry).
bool get fanqieSupported => Platform.isAndroid;

/// Secret names of the Fanqie session (sealed on device, never in the
/// shelf table or a backup's plain settings).
abstract final class FanqieSecrets {
  /// Imported account cookie.
  static const cookie = 'read/fanqie-cookie';

  /// Stable device id.
  static const device = 'read/fanqie-device';
}

/// Fanqie client, restoring the imported cookie and the registered
/// device token. A stored cookie the client rejects (allowlist changed)
/// falls back to guest instead of failing the page.
final Provider<FanqieClient> fanqieClientProvider = Provider((ref) {
  final secrets = ref.watch(storeProvider).secrets;
  final deviceId = secrets.read(FanqieSecrets.device) ?? '';
  try {
    return FanqieClient(cookie: secrets.read(FanqieSecrets.cookie) ?? '', deviceId: deviceId);
  } on FormatException {
    return FanqieClient(deviceId: deviceId);
  }
});

/// Seals the client's registered device token back to the secret store
/// (it only exists after the first app-API call), so the next launch
/// reuses the same anonymous device instead of registering a new one.
Future<void> persistFanqieDevice(WidgetRef ref) async {
  final deviceId = ref.read(fanqieClientProvider).deviceId;
  if (deviceId.isEmpty) return;
  final secrets = ref.read(storeProvider).secrets;
  if (secrets.read(FanqieSecrets.device) != deviceId) {
    await secrets.write(FanqieSecrets.device, deviceId);
  }
}
