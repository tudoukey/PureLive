import 'dart:async';
import 'dart:convert';

import 'package:live_core/src/live_area.dart';
import 'package:live_core/src/live_room.dart';
import 'package:live_core/src/live_site.dart';
import 'package:live_core/src/sites.dart';
import 'package:live_core/src/sites/douyin/douyin_api.dart';
import 'package:live_net/live_net.dart';

/// Some platforms publish recommendations/regions rather than a content
/// taxonomy. Their navigation caption must describe a list, not a genre.
bool roomAreaIsBrowseList(LiveRoom room) => false;

/// A complete, shape-checked target available without loading a catalog.
/// Incomplete legacy ids (notably Twitch slugs) need resolution.
LiveArea? knownRoomAreaReference(LiveRoom room) {
  final given = room.areaReference;
  if (given != null && _validReference(given)) return given;
  final id = room.areaId;
  if (id == null) return null;
  final name = room.area?.trim() ?? '';
  LiveArea target({String type = '', String? key}) =>
      LiveArea(platform: room.platform, areaId: key ?? id, areaType: type, areaName: name);
  switch (room.platform) {
    case SiteIds.bilibili:
      return _positive.hasMatch(id) ? target() : null;
    case SiteIds.missevan:
      return _positive.hasMatch(id) ? target(type: 'catalog_id') : null;
    case SiteIds.douyin:
      final normalized = DouyinApi.normalizePartitionId(id);
      return normalized == null ? null : target(key: normalized);
    default:
      return null;
  }
}

bool _validReference(LiveArea area) {
  if (area.platform.isEmpty || area.areaId.isEmpty) return false;
  switch (area.platform) {
    case SiteIds.twitch:
      return _positive.hasMatch(area.areaId) && _slug.hasMatch(area.shortName);
    case SiteIds.douyin:
      return DouyinApi.normalizePartitionId(area.areaId) != null;
    case SiteIds.missevan:
      return const {'catalog_id', 'tag_id', 'type'}.contains(area.areaType) && _digits.hasMatch(area.areaId);
    default:
      return true;
  }
}

/// Resolves metadata to a canonical catalog target. Fresh detail is consulted
/// before using a display-name fallback, so an invalidated old name is not a
/// routing claim. The entire operation is bounded and cancellation suppresses
/// late results; it never writes a follow or changes playback.
Future<LiveArea?> resolveRoomAreaReference({
  required LiveSite site,
  required LiveRoom room,
  CancelToken? cancel,
  Duration timeout = const Duration(seconds: 12),
}) async {
  void check() {
    if (cancel?.isCancelled ?? false) throw TransportFailure(site.id, TransportReason.cancelled);
  }

  if (room.platform != site.id) return null;
  Future<LiveArea?> work() async {
    check();
    final direct = knownRoomAreaReference(room);
    if (direct != null) return direct;
    List<LiveArea>? catalog;
    Future<List<LiveArea>> areas() async {
      if (catalog != null) return catalog!;
      final values = await site.getCategories(1, 100);
      check();
      return catalog = [for (final group in values.take(100)) ...group.children.take(2000)].take(4000).toList();
    }

    if (room.areaId != null) {
      final values = await areas();
      final existing = _match(values, room, byName: false);
      if (existing != null) return existing;
    }
    check();
    final fresh = site is LiveSiteSelectedRoomResolver
        ? await (site as LiveSiteSelectedRoomResolver).getSelectedRoomDetail(room, refresh: true)
        : await site.getRoomDetail(roomId: room.roomId);
    check();
    if (!fresh.hasSameIdentity(room) ||
        room.broadcastId != null && fresh.broadcastId != null && room.broadcastId != fresh.broadcastId) {
      return null;
    }
    final current = knownRoomAreaReference(fresh);
    if (current != null) return current;
    return _match(await areas(), fresh, byName: false) ?? _match(await areas(), fresh, byName: true);
  }

  return await Future.any<LiveArea?>([
    work(),
    if (cancel != null)
      cancel.whenCancelled.then<LiveArea?>((_) => throw TransportFailure(site.id, TransportReason.cancelled)),
  ]).timeout(timeout);
}

LiveArea? _match(List<LiveArea> catalog, LiveRoom room, {required bool byName}) {
  final raw = room.areaId;
  final name = room.area?.trim().toLowerCase() ?? '';
  final candidates = <String, LiveArea>{};
  for (final area in catalog) {
    if (area.platform != room.platform || !_validReference(area)) continue;
    final matches = byName
        ? name.isNotEmpty && (area.areaName.trim().toLowerCase() == name || area.shortName.trim().toLowerCase() == name)
        : raw != null && (room.platform == SiteIds.twitch ? area.shortName == raw : area.areaId == raw);
    if (!matches) continue;
    // Tag parents do not change a Twitch game's identity. Missevan's
    // namespaces really are distinct and must not collapse.
    final type = room.platform == SiteIds.missevan ? area.areaType : '';
    candidates[jsonEncode([area.platform, type, area.areaId, area.shortName])] = area;
  }
  return candidates.length == 1 ? candidates.values.single : null;
}

final RegExp _positive = RegExp(r'^[1-9][0-9]{0,23}$');
final RegExp _digits = RegExp(r'^[0-9]{1,24}$');
final RegExp _slug = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,127}$');
