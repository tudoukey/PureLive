import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:swipe_world/app/services.dart';
import 'package:swipe_world/shared/danmaku/chat_list_settings.dart';
import 'package:swipe_world/tv/settings/tv_settings_style.dart';
import 'package:swipe_world/tv/widgets/tv_dialogs.dart';

import 'qa_capture.dart';
import 'support.dart';

void main() {
  testWidgets('the room settings toggle persists the existing fullscreen SC preference', (tester) async {
    await prepareQaFonts(tester);
    final services = (await tester.runAsync(testServices))!;
    await tester.runAsync(loadStrings);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: MaterialApp(
          theme: const LiveTheme().light,
          home: const Scaffold(body: SingleChildScrollView(child: ChatListSettings())),
        ),
      ),
    );
    final toggle = find.byKey(const ValueKey('danmaku-switch-fullscreenSuperChat'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pump();
    expect(services.store.settings.get(Settings.showFullscreenSuperChat), isFalse);
    await tester.pump(const Duration(seconds: 1));
    await captureQaFrame(tester, 'sc-setting-off');
    await tester.tap(toggle);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pump();
    expect(services.store.settings.get(Settings.showFullscreenSuperChat), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(services.close);
  });

  testWidgets('TV option presenter preserves the platform leading image', (tester) async {
    await tester.runAsync(loadStrings);
    await tester.pumpWidget(
      MaterialApp(
        theme: const LiveTheme().dark,
        home: Scaffold(
          body: TvSettingsStyle(
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppOptionDialog<String>(
                  context: context,
                  title: 'Platform',
                  selected: 'sample',
                  options: const [
                    AppDialogOption(
                      value: 'sample',
                      label: 'Sample',
                      leading: SizedBox(key: ValueKey('platform-logo-proof'), width: 24, height: 24),
                    ),
                  ],
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(TvOptionRow), findsOneWidget);
    expect(find.byKey(const ValueKey('platform-logo-proof')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
