import 'package:live_core/live_core.dart';
import 'package:live_store/src/legacy/legacy_rules.dart';
import 'package:live_store/src/live_store.dart';
import 'package:live_store/src/settings/setting.dart';
import 'package:live_store/src/settings/settings.dart';

/// Values an earlier version's 3.x import parked in `legacy_values`.
/// The import itself is gone; what it already left in this store is still
/// adopted by its owner.
abstract final class LegacyMigration {
  /// Moves the 3.x values kept in `legacy_values` whose key has since become
  /// a registered setting (the recorder's, M8.1) into the settings. A value
  /// the store already has wins; an unreadable one is dropped. Adopted keys
  /// leave `legacy_values`, so this runs once per key. Returns how many
  /// settings were set.
  static Future<int> adoptLegacyValues(LiveStore store) async {
    final adopted = <Setting<Object>, Object>{};
    final done = <String>[];
    for (final key in await store.meta.legacyKeys()) {
      final setting = Settings.byKey(key);
      if (setting == null) continue;
      done.add(key);
      if (store.settings.isSet(setting)) continue;
      final value = setting.decode(await store.meta.legacyValue(key));
      if (value != null) adopted[setting] = setting.normalize(value);
    }
    if (adopted.isNotEmpty) await store.settings.setAll(adopted);
    if (done.isNotEmpty) await store.meta.forgetLegacyValues(done);
    return adopted.length;
  }
}

/// The room a stored [room] is now, under its new identity, or null to keep
/// it as it is (not found, needs login, offline: try again next time).
///
/// The app (M12/M13) implements it with the platform adapters: Douyin
/// `getRoomDetailForRefresh` (web_rid), YouTube `YouTubeSite.resolveRoomId`
/// with `YouTubeApi.roomLink`.
typedef RoomIdentityResolver = Future<LiveRoom?> Function(LiveRoom room);

/// Moves 3.x's per-broadcast follows and history to the streamer
/// ([LegacyRules.needsIdentityMigration]). Run it before any follow refresh:
/// a refresh answers with the new identity, which [LiveRoom.mergeFrom]
/// ignores.
abstract final class IdentityMigration {
  /// Resolves every room that needs it; the stored data (name, groups,
  /// position) moves to the new identity, the stored link and notice are
  /// replaced, and a room that is then followed twice is joined. Returns how
  /// many rooms moved.
  static Future<int> run(LiveStore store, RoomIdentityResolver resolve) async {
    final targets = <String, LiveRoom>{};
    final candidates = [...await store.follows.all(), ...await store.history.all()];
    for (final room in candidates) {
      if (!LegacyRules.needsIdentityMigration(room) || targets.containsKey(room.identityKey)) continue;
      LiveRoom? resolved;
      try {
        resolved = await resolve(room);
      } on Object {
        resolved = null;
      }
      if (resolved == null || resolved.platform != room.platform || resolved.identityKey == room.identityKey) continue;
      targets[room.identityKey] = resolved;
    }
    if (targets.isEmpty) return 0;
    LiveRoom moved(LiveRoom room) {
      final target = targets[room.identityKey];
      if (target == null) return room;
      final rebased = LiveRoom.fromJson({...room.toJson(), 'roomId': target.roomId, 'link': '', 'notice': ''});
      return rebased.mergeFrom(target);
    }

    await store.follows.replaceAll((await store.follows.all()).map(moved));
    await store.history.replaceAll((await store.history.all()).map(moved));
    for (final entry in targets.entries) {
      await store.tags.moveRoom(entry.key, entry.value.identityKey);
    }
    return targets.length;
  }
}
