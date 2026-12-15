import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:live_core/live_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/features/replay/replay_catalog_page.dart';
import 'package:swipe_world/routes/app_navigator.dart';
import 'package:swipe_world/routes/app_router.dart';
import 'package:swipe_world/routes/route_args.dart';
import 'package:swipe_world/routes/route_path.dart';
import 'package:swipe_world/shared/rooms/archive_navigation.dart';

import '../../support.dart';

void main() {
  test('registered route preserves presenter identity and local ownership callbacks', () {
    final room = LiveRoom(platform: SiteIds.bilibili, roomId: '998', userId: '123');
    Future<void> before() async {}
    void retire(Future<void> _) {}
    final args = ReplayArchiveArguments(room: room, beforePlay: before, onRetire: retire);
    final page = pageRoutes[RoutePath.kReplayArchives]!(
      RouteArgs(RoutePath.kReplayArchives, arguments: args),
    ) as ReplayCatalogPage;
    expect(page.room, same(room));
    expect(page.beforePlay, same(before));
    expect(page.onRetire, same(retire));
  });

  testWidgets('Back during archive entry waits for the live decoder stop before allowing resume', (tester) async {
    final stopping = Completer<void>();
    var completed = false;
    ReplayArchiveArguments? passed;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () async {
                await openReplayArchives(context, beforePlay: () => stopping.future);
                completed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
        GoRoute(
          path: RoutePath.kReplayArchives,
          builder: (context, state) {
            passed = state.extra! as ReplayArchiveArguments;
            return Scaffold(
              body: TextButton(
                onPressed: () {
                  unawaited(passed!.beforePlay!());
                  context.pop();
                },
                child: const Text('back'),
              ),
            );
          },
        ),
      ],
    );
    AppNavigator.router = router;
    addTearDown(() {
      AppNavigator.router = null;
      router.dispose();
    });
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('back'));
    await tester.pumpAndSettle();
    expect(completed, isFalse, reason: 'route pop alone does not mean the native live stop finished');
    stopping.complete();
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final failCleanup in [false, true]) {
    testWidgets('route completion waits for real native retirement; failure $failCleanup never grants restoration', (
      tester,
    ) async {
      await tester.runAsync(loadStrings);
      final pending = Completer<void>();
      var completed = false;
      bool? safeToResume;
      ReplayArchiveArguments? passed;
      final messages = <String>[];
      final oldToast = AppNavigator.toast;
      AppNavigator.toast = messages.add;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  safeToResume = await openReplayArchives(context);
                  completed = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
          GoRoute(
            path: RoutePath.kReplayArchives,
            builder: (context, state) {
              passed = state.extra! as ReplayArchiveArguments;
              return Scaffold(
                body: TextButton(
                  onPressed: () {
                    passed!.onRetire!(pending.future);
                    context.pop();
                  },
                  child: const Text('back'),
                ),
              );
            },
          ),
        ],
      );
      AppNavigator.router = router;
      addTearDown(() {
        AppNavigator.router = null;
        AppNavigator.toast = oldToast;
        router.dispose();
      });
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(passed, isNotNull);
      await tester.tap(find.text('back'));
      await tester.pumpAndSettle();
      expect(completed, isFalse);
      if (failCleanup) {
        pending.completeError(StateError('synthetic native cleanup failure'));
      } else {
        pending.complete();
      }
      await tester.pumpAndSettle();
      expect(completed, isTrue);
      expect(safeToResume, !failCleanup);
      expect(messages.length, failCleanup ? 1 : 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
