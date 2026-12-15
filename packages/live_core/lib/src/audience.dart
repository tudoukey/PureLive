import 'package:meta/meta.dart';

/// What a room's audience number means. Stored by name in room JSON.
enum AudienceMetricType {
  /// Platform popularity or heat; not a head count.
  popularity,

  /// Concurrent viewers.
  onlineViewers,

  /// Cumulative viewers of the current session.
  totalViewers,

  /// Followers of the streamer.
  followers,

  /// Not known.
  unknown,
}

/// Where a platform exposes its concurrent-viewer count.
enum AudienceOnlineAvailability {
  /// Nowhere.
  unsupported,

  /// Only in the room (detail or realtime messages).
  roomRealtime,

  /// Already in room lists.
  roomList,
}

/// Which audience metrics a platform has (3.x's per-platform table; the
/// comments record why each value is what it is).
@immutable
final class AudiencePlatformCapability {
  /// Creates a capability.
  const new({required this.hasPopularity, required this.hasTotalViewers, required this.onlineAvailability});

  /// A platform without known metrics.
  static const AudiencePlatformCapability unknown = AudiencePlatformCapability(
    hasPopularity: false,
    hasTotalViewers: false,
    onlineAvailability: AudienceOnlineAvailability.unsupported,
  );

  /// Whether the platform has a popularity or heat value.
  final bool hasPopularity;

  /// Whether the platform has a cumulative viewer value.
  final bool hasTotalViewers;

  /// Where the concurrent-viewer count is available.
  final AudienceOnlineAvailability onlineAvailability;

  /// Whether the platform has a concurrent-viewer count at all.
  bool get supportsConcurrentOnline => onlineAvailability != AudienceOnlineAvailability.unsupported;

  /// Whether room lists already carry the concurrent-viewer count.
  bool get onlineAvailableInRoomLists => onlineAvailability == AudienceOnlineAvailability.roomList;

  /// The capability of [platform] (case-insensitive), or [unknown].
  static AudiencePlatformCapability of(String? platform) =>
      audienceCapabilities[platform?.trim().toLowerCase()] ?? unknown;
}

/// Audience metrics per platform id.
const Map<String, AudiencePlatformCapability> audienceCapabilities = {
  // Bilibili's room `online` field and operation-3 heartbeat are popularity;
  // WATCHED_CHANGE is cumulative. Neither is a concurrent head count.
  'bilibili': AudiencePlatformCapability(
    hasPopularity: true,
    hasTotalViewers: true,
    onlineAvailability: AudienceOnlineAvailability.unsupported,
  ),
  'douyin': AudiencePlatformCapability(
    hasPopularity: false,
    hasTotalViewers: true,
    onlineAvailability: AudienceOnlineAvailability.roomList,
  ),
  // Twitch GraphQL exposes viewersCount as the concurrent viewer count in
  // directory, search and room metadata responses.
  'twitch': AudiencePlatformCapability(
    hasPopularity: false,
    hasTotalViewers: false,
    onlineAvailability: AudienceOnlineAvailability.roomList,
  ),
  // The watch page exposes a dedicated concurrent-view renderer while a
  // broadcast is live. Historical viewCount is deliberately not reused. The
  // live chat's `next` answer carries the same renderer; the danmaku
  // connection reports it once as it joins (M5.19).
  'youtube': AudiencePlatformCapability(
    hasPopularity: false,
    hasTotalViewers: false,
    onlineAvailability: AudienceOnlineAvailability.roomRealtime,
  ),
  // Missevan's lists and room detail carry the heat `score` and an `online`
  // that is always 0; the listeners in the room come only with the chat's
  // `room/statistics` (M5.12), about every two minutes.
  'missevan': AudiencePlatformCapability(
    hasPopularity: true,
    hasTotalViewers: false,
    onlineAvailability: AudienceOnlineAvailability.roomRealtime,
  ),
};

/// A sortable audience key for rooms whose platforms use different scales.
///
/// In concurrent-viewer mode an explicit concurrent value ranks ahead of a
/// pending one, and a pending supported room ahead of a heat or cumulative
/// fallback, so a multi-million popularity score never outranks a real
/// audience of a few thousand people.
@immutable
final class AudienceRankKey {
  /// Creates a key.
  const new({required this.metricPriority, required this.value});

  /// Higher ranks first: 3 explicit concurrent, 2 pending concurrent, 1 a
  /// native value, 0 nothing.
  final int metricPriority;

  /// The number within the tier.
  final int value;
}

/// The number in an audience text: `5.6万` 56000, `1.2亿`, `18.3k`, `1.5M`,
/// `2.4千`, `534，739`; 0 when there is none.
int parseAudienceNumber(String? value) {
  final text = value?.trim().toLowerCase() ?? '';
  if (text.isEmpty) return 0;
  final normalized = text.replaceAll(',', '').replaceAll('，', '');
  final match = RegExp(r'([0-9]+(?:\.[0-9]+)?)\s*(亿|万|千|[kwm])?').firstMatch(normalized);
  final number = double.tryParse(match?.group(1) ?? '') ?? 0;
  final multiplier = switch (match?.group(2)) {
    '亿' => 100000000,
    '万' || 'w' => 10000,
    '千' || 'k' => 1000,
    'm' => 1000000,
    _ => 1,
  };
  return (number * multiplier).round();
}

/// Whether [value] is a measured, positive audience number.
bool hasAudienceValue(String? value) {
  final text = value?.trim() ?? '';
  return text.isNotEmpty && text != 'null' && parseAudienceNumber(text) > 0;
}

/// Whether [value] carries any digit, zero included (an explicit count).
bool hasExplicitAudienceValue(String? value) {
  final text = value?.trim() ?? '';
  return text.isNotEmpty && text != 'null' && RegExp('[0-9]').hasMatch(text);
}
