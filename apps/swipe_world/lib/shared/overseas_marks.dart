import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/i18n/i18n.dart';

/// On-device TikTok/YouTube marks (collect / watch-later). Both clients
/// are anonymous and have no account lists, so marks live in
/// `overseas_local_marks` (schema 7), keyed by platform + item id.
abstract final class OverseasMarks {
  /// Whether [itemId] of [platform] carries mark [kind].
  static Future<bool> isMarked(WidgetRef ref, String kind, String platform, String itemId) async {
    final rows = await _db(ref).rows(
      'SELECT item_id FROM overseas_local_marks WHERE kind = ? AND platform = ? AND item_id = ?',
      [kind, platform, itemId],
    );
    return rows.isNotEmpty;
  }

  /// Toggles mark [kind] on [itemId], storing [payload] (no media URLs);
  /// returns the new state.
  static Future<bool> toggle(
    WidgetRef ref,
    String kind,
    String platform,
    String itemId,
    Map<String, Object?> payload,
  ) async {
    final db = _db(ref);
    final marked = await isMarked(ref, kind, platform, itemId);
    await db.write({StoreTables.overseasLocalMarks}, () async {
      if (marked) {
        await db.run('DELETE FROM overseas_local_marks WHERE kind = ? AND platform = ? AND item_id = ?', [
          kind,
          platform,
          itemId,
        ]);
      } else {
        await db.run(
          'INSERT OR REPLACE INTO overseas_local_marks (kind, platform, item_id, payload, at) VALUES (?, ?, ?, ?, ?)',
          [kind, platform, itemId, jsonEncode(payload), DateTime.now().millisecondsSinceEpoch],
        );
      }
    });
    return !marked;
  }

  static StoreDatabase _db(WidgetRef ref) => ref.read(storeProvider).database;
}

/// A count as TikTok/YouTube words it (1.2K / 3.4M).
String overseasCount(int count) {
  if (count >= 1000000) return '${(count / 1000000).toStringAsFixed(1)}M';
  if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}K';
  return '$count';
}

/// Error text for overseas clients: the platform error's own message when
/// it has one, else the raw error.
String overseasErrorText(Object error) => '$error';

/// Empty/error body with retry, shared by the overseas pages.
class OverseasErrorView extends StatelessWidget {
  /// Creates the view.
  const new({required this.message, required this.onRetry, super.key});

  /// Message shown.
  final String message;

  /// Retry action.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: Text(i18n('retry'))),
        ],
      ),
    ),
  );
}
