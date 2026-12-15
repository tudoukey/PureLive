import 'package:live_core/live_core.dart';

/// The picture behind a room's stream: the ambient background of a portrait
/// stream, the dimmed cover of audio only and of a recovery. The room's
/// cover comes first; then, with [orAvatar], the streamer's avatar. ''
/// when there is none.
String roomBackdropOf(LiveRoom room, {bool orAvatar = true}) {
  if (room.cover.trim().isNotEmpty || !orAvatar) return room.cover;
  return room.avatar;
}
