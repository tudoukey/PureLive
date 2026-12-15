import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/shared/adaptive/adaptive_list_detail.dart';
import 'package:swipe_world/shared/adaptive/glass_app_bar.dart';

import '../../support.dart';

Widget _detail() => Builder(
  builder: (context) => Scaffold(
    appBar: AppBar(leading: adaptiveDetailLeading(context), title: const Text('detail-title')),
    body: const Center(child: Text('detail-body')),
  ),
);

Future<void> _pump(WidgetTester tester, {required double width, required Widget child, double height = 800}) async {
  tester.view
    ..physicalSize = Size(width, height)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: child));
  await tester.pump();
}

void main() {
  test('two-pane breakpoint is 840dp', () {
    expect(AdaptiveBreakpoints.isTwoPane(839), isFalse);
    expect(AdaptiveBreakpoints.isTwoPane(840), isTrue);
    expect(AdaptiveBreakpoints.isTwoPane(1280), isTrue);
  });

  testWidgets('wide: list and detail side by side, close clears the selection', (tester) async {
    var closes = 0;
    await _pump(
      tester,
      width: 1000,
      child: AdaptiveListDetail(
        enabled: true,
        list: const Center(child: Text('list-body')),
        detail: _detail(),
        onCloseDetail: () => closes++,
      ),
    );
    expect(find.text('list-body'), findsOneWidget);
    expect(find.text('detail-body'), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('adaptive-list-pane'))).width, AdaptiveBreakpoints.listWidth);
    expect(
      tester.getSize(find.byKey(const ValueKey('adaptive-detail-pane'))).width,
      1000 - AdaptiveBreakpoints.listWidth - 1,
    );
    await tester.tap(find.byKey(const ValueKey('adaptive-detail-close')));
    expect(closes, 1);
  });

  testWidgets('wide without a selection shows the placeholder pane', (tester) async {
    await _pump(
      tester,
      width: 1000,
      child: const AdaptiveListDetail(
        enabled: true,
        list: Center(child: Text('list-body')),
        detail: null,
        onCloseDetail: _noop,
      ),
    );
    expect(find.text('list-body'), findsOneWidget);
    expect(find.text('adaptive_select_item'), findsOneWidget);
  });

  testWidgets('narrow: list alone, then the detail takes over and back clears it', (tester) async {
    var closes = 0;
    Widget page(Widget? detail) => AdaptiveListDetail(
      enabled: true,
      list: const Center(child: Text('list-body')),
      detail: detail,
      onCloseDetail: () => closes++,
    );
    await _pump(tester, width: 500, child: page(null));
    expect(find.text('list-body'), findsOneWidget);
    expect(find.text('detail-body'), findsNothing);

    await tester.pumpWidget(MaterialApp(home: page(_detail())));
    await tester.pump();
    expect(find.text('list-body'), findsNothing);
    expect(find.text('detail-body'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(closes, 1);
  });

  testWidgets('disabled (non-Android) never shows two panes', (tester) async {
    await _pump(
      tester,
      width: 1280,
      child: const AdaptiveListDetail(
        enabled: false,
        list: Center(child: Text('list-body')),
        detail: null,
        onCloseDetail: _noop,
      ),
    );
    expect(find.text('list-body'), findsOneWidget);
    expect(find.byKey(const ValueKey('adaptive-detail-pane')), findsNothing);
    expect(find.text('adaptive_select_item'), findsNothing);
  });

  testWidgets('feed frame caps and centres a vertical feed only when wide', (tester) async {
    const feed = ColoredBox(color: Colors.black, child: SizedBox.expand());
    await _pump(tester, width: 1280, child: const AdaptiveFeedFrame(enabled: true, child: feed));
    final frame = find.byKey(const ValueKey('adaptive-feed-frame'));
    expect(tester.getSize(frame).width, AdaptiveBreakpoints.feedMaxWidth);
    expect(tester.getCenter(frame).dx, 640);

    await _pump(tester, width: 500, child: const AdaptiveFeedFrame(enabled: true, child: feed));
    expect(find.byKey(const ValueKey('adaptive-feed-frame')), findsNothing);

    await _pump(tester, width: 1280, child: const AdaptiveFeedFrame(enabled: false, child: feed));
    expect(find.byKey(const ValueKey('adaptive-feed-frame')), findsNothing);
  });

  testWidgets('glass app bar blurs and tints; plain bar does not', (tester) async {
    Widget page(bool glass) => Scaffold(
      extendBodyBehindAppBar: glass,
      appBar: GlassAppBar(glass: glass, title: const Text('title')),
      body: GlassAppBarInset(glass: glass, child: const Text('body-text')),
    );
    await _pump(tester, width: 500, child: page(true));
    expect(find.byKey(const ValueKey('glass-app-bar-blur')), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
    final bar = tester.widget<AppBar>(find.byType(AppBar));
    expect(bar.backgroundColor!.a, lessThan(1));
    // The body starts below the bar instead of under it.
    expect(tester.getTopLeft(find.text('body-text')).dy, greaterThanOrEqualTo(kToolbarHeight));

    await _pump(tester, width: 500, child: page(false));
    expect(find.byType(BackdropFilter), findsNothing);
    expect(tester.widget<AppBar>(find.byType(AppBar)).backgroundColor, isNull);
  });

  testWidgets('the vodGlassTopBar setting switches the glass on Android', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));
    Future<bool> read() async {
      late bool value;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                value = vodGlassTopBarEnabled(ref);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pump();
      return value;
    }

    // Default on, like the home liquid glass.
    expect(await read(), isTrue);
    await tester.runAsync(() => services.store.settings.set(Settings.vodGlassTopBar, false));
    expect(await read(), isFalse);
    await tester.runAsync(() => services.store.settings.set(Settings.vodGlassTopBar, true));
    expect(await read(), isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the glass top bar stays off on other platforms', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));
    late bool value;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              value = vodGlassTopBarEnabled(ref);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(value, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}

void _noop() {}
