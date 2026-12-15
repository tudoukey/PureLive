import 'dart:async';
import 'dart:developer';

import 'package:flutter/widgets.dart';
import 'package:live_core/live_core.dart';
import 'package:swipe_world/i18n/i18n.dart';
import 'package:swipe_world/platform/share_channel.dart';
import 'package:swipe_world/routes/route_path.dart';
import 'package:swipe_world/shared/rooms/room_prompt.dart';
import 'package:swipe_world/shared/rooms/share_code.dart';

/// How a payload was handled.
enum ShareOutcome {
  /// A page or room opened, or the share code was offered.
  opened,

  /// A room link that could not be opened.
  notFound,

  /// Nothing usable.
  unsupported,
}

/// What other apps share with SwipeWorld and what the launcher shortcuts and
/// notifications open (3.x `SharedMediaIntake` with `SharedLiveLinkOpener`;
/// M12.5 → F.0a, docs/A-界面设计/A14-系统界面/A14.1-系统界面), one payload at a time, in 3.x's
/// order:
///
/// 1. a shortcut's or notification's page or room opens; only the pages of
///    [openableRoutes] (the launcher's and the recording notification's),
///    since any app can send the intent; the "录制已停止" reminder's task
///    goes to the recording centre as its arguments (F02 c2);
/// 2. a share code asks "打开分享的直播间" (U.3d's dialog, as 3.x);
/// 3. a platform link or share text opens its room: "正在打开分享的直播间…"
///    first (U.14 c11; short links take a request), a retired platform and
///    a link that does not resolve say so (3.x);
/// 4. anything else: "分享的内容里没有能打开的直播间链接", or for files
///    "不支持的文件格式" (U.14 c10).
///
/// The copies of shared files are deleted afterwards.
final class ShareIntake {
  /// Creates the intake.
  new({
    required this.links,
    required this.navigator,
    required this.openRoom,
    required this.openRoute,
    required this.notify,
    Future<RoomPromptChoice> Function(BuildContext context, LiveRoom room)? prompt,
    this.release = releaseSharedFile,
  }) : prompt = prompt ?? ((context, room) => showRoomPrompt(context, room: room, shared: true));

  /// The pages an outside intent may open: the launcher shortcuts' "搜索直播"
  /// and "录制中心" (U.14 c15; the recording notification opens the latter).
  /// The open intent is exported with the launcher activity, so another app
  /// could name any route; the rest are ignored.
  static const Set<String> openableRoutes = {RoutePath.kSearch, RoutePath.kRecordPage};

  /// Finds rooms in shared text.
  final LinkParser links;

  /// The navigator's context once pages show (a share can start the app),
  /// or null when it does not come.
  final Future<BuildContext?> Function() navigator;

  /// Opens a room.
  final Future<void> Function(LiveRoom room) openRoom;

  /// Opens a page with its arguments (null for most).
  final Future<void> Function(String route, Object? arguments) openRoute;

  /// Shows a message.
  final void Function(String message) notify;

  /// Asks about a shared code's room.
  final Future<RoomPromptChoice> Function(BuildContext context, LiveRoom room) prompt;

  /// Deletes a shared file's copy.
  final Future<void> Function(String path) release;

  Future<void> _queue = Future.value();

  /// Handles [payload] after the ones before it.
  Future<ShareOutcome> ingest(SharedPayload payload) {
    final run = _queue.then((_) => _ingest(payload));
    _queue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<ShareOutcome> _ingest(SharedPayload payload) async {
    try {
      final route = payload.route;
      final shortcut = payload.room;
      if (route != null && !openableRoutes.contains(route)) {
        log('Ignored an outside request for $route', name: 'ShareIntake');
        return ShareOutcome.unsupported;
      }
      if (route != null || shortcut != null) {
        final context = await navigator();
        if (context == null) return ShareOutcome.notFound;
        if (route != null) {
          // The recording centre takes the task to show (RecorderPage).
          final arguments = route == RoutePath.kRecordPage ? payload.task : null;
          unawaited(openRoute(route, arguments).catchError((Object _) {}));
        } else {
          final room = _roomOf(shortcut!);
          if (room == null) return ShareOutcome.unsupported;
          unawaited(openRoom(room).catchError((Object _) {}));
        }
        return ShareOutcome.opened;
      }

      final text = payload.text?.trim() ?? '';
      final code = text.isEmpty ? null : decodeRoomShareCode(text);
      if (code != null) {
        final context = await navigator();
        if (context == null || !context.mounted) return ShareOutcome.notFound;
        if (await prompt(context, code) == RoomPromptChoice.enter) {
          unawaited(openRoom(code).catchError((Object _) {}));
        }
        return ShareOutcome.opened;
      }

      if (text.isNotEmpty && (SiteIds.isRetiredLink(text) || links.containsSupportedLink(text))) {
        return await _openLink(text);
      }
      notify(i18n(payload.files.isNotEmpty ? 'unsupported_file_format' : 'share_intake_no_room'));
      return ShareOutcome.unsupported;
    } on Object catch (error, stack) {
      log('Share intake failed', name: 'ShareIntake', error: error, stackTrace: stack);
      notify(i18n('share_intake_no_room'));
      return ShareOutcome.unsupported;
    } finally {
      for (final path in payload.files) {
        try {
          await release(path);
        } on Object catch (error) {
          log('Shared file not released: $error', name: 'ShareIntake');
        }
      }
    }
  }

  static LiveRoom? _roomOf(Map<String, String> fields) {
    final platform = fields['platform']?.trim() ?? '';
    final roomId = fields['roomId']?.trim() ?? '';
    if (platform.isEmpty || roomId.isEmpty) return null;
    return LiveRoom(platform: platform, roomId: roomId, title: fields['title'] ?? '', nick: fields['nick'] ?? '');
  }

  /// 3.x `SharedLiveLinkOpener.open`, with "正在打开分享的直播间…" first.
  Future<ShareOutcome> _openLink(String text) async {
    final context = await navigator();
    if (context == null) return ShareOutcome.notFound;
    notify(i18n('share_intake_opening'));
    RoomLink? found;
    try {
      found = await links.parse(text);
    } on Object catch (error) {
      log('Shared link not resolved: $error', name: 'ShareIntake');
    }
    if (found == null || found.roomId.trim().isEmpty || !SiteIds.isSupported(found.platform)) {
      notify(i18n(SiteIds.isRetiredLink(text) ? 'platform_retired' : 'toolbox_parse_failed'));
      return ShareOutcome.notFound;
    }
    // The room route ends when the room closes; the queue does not wait.
    unawaited(openRoom(LiveRoom(platform: found.platform, roomId: found.roomId)).catchError((Object _) {}));
    return ShareOutcome.opened;
  }
}
