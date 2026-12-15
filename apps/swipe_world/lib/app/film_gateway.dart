import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:swipe_world/app/services.dart';
import 'package:vod_dongpian/vod_dongpian.dart';
import 'package:vod_renren/vod_renren.dart';
import 'package:vod_tvbox/vod_tvbox.dart';

/// Whether the Renren/TVBox/Dongpian film pages ship on this platform
/// (stage 5 is Android only; other platforms hide the entries).
bool get filmVodSupported => Platform.isAndroid;

/// Secret names of the film clients' sessions (sealed on device, never
/// in the marks table or a backup's plain settings).
abstract final class FilmSecrets {
  /// Renren session token.
  static const renrenToken = 'film/renren-token';

  /// Renren stable device id.
  static const renrenDevice = 'film/renren-device';

  /// Dongpian imported `ai_movie_session` cookie.
  static const dongpianCookie = 'film/dongpian-cookie';
}

/// Renren client, restoring the persisted session token and device id.
final Provider<RenrenClient> renrenClientProvider = Provider((ref) {
  final secrets = ref.watch(storeProvider).secrets;
  return RenrenClient(
    token: secrets.read(FilmSecrets.renrenToken) ?? '',
    deviceId: secrets.read(FilmSecrets.renrenDevice) ?? '',
  );
});

/// TVBox client; the subscription source itself is a local mark.
final Provider<TvBoxClient> tvboxClientProvider = Provider((ref) => TvBoxClient());

/// Dongpian client, restoring the imported cookie when one was saved.
final Provider<DongpianClient> dongpianClientProvider = Provider((ref) {
  final secrets = ref.watch(storeProvider).secrets;
  return DongpianClient(cookie: secrets.read(FilmSecrets.dongpianCookie) ?? '');
});
