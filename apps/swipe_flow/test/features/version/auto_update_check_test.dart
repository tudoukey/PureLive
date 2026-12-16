import 'package:flutter_test/flutter_test.dart';
import 'package:live_store/live_store.dart';
import 'package:swipe_flow/features/version/update_prompt.dart';

void main() {
  group('autoUpdateCheckDue', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);

    test('the switch off never checks', () {
      expect(autoUpdateCheckDue(enabled: false, lastCheckAt: 0, now: now), isFalse);
      expect(
        autoUpdateCheckDue(
          enabled: false,
          lastCheckAt: now.subtract(const Duration(days: 30)).millisecondsSinceEpoch,
          now: now,
        ),
        isFalse,
      );
    });

    test('never checked is due', () {
      expect(autoUpdateCheckDue(enabled: true, lastCheckAt: 0, now: now), isTrue);
    });

    test('inside the interval is not due, at the interval is due', () {
      final justInside = now.subtract(autoUpdateCheckInterval - const Duration(seconds: 1));
      final exactly = now.subtract(autoUpdateCheckInterval);
      expect(autoUpdateCheckDue(enabled: true, lastCheckAt: justInside.millisecondsSinceEpoch, now: now), isFalse);
      expect(autoUpdateCheckDue(enabled: true, lastCheckAt: exactly.millisecondsSinceEpoch, now: now), isTrue);
    });

    test('start-up is always due, even right after a check', () {
      // Regression: a check that found no update used to lock out the
      // launch after a release published minutes later.
      final justChecked = now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch;
      expect(autoUpdateCheckDue(enabled: true, lastCheckAt: justChecked, now: now), isFalse);
      expect(autoUpdateCheckDue(enabled: true, lastCheckAt: justChecked, now: now, startup: true), isTrue);
      expect(autoUpdateCheckDue(enabled: false, lastCheckAt: 0, now: now, startup: true), isFalse);
    });

    test('the foreground budget is 30 minutes, not hours', () {
      expect(autoUpdateCheckInterval, const Duration(minutes: 30));
    });

    test('a clock that moved backwards counts as due', () {
      final future = now.add(const Duration(hours: 1));
      expect(autoUpdateCheckDue(enabled: true, lastCheckAt: future.millisecondsSinceEpoch, now: now), isTrue);
    });
  });

  test('the automatic-check settings keep their defaults', () {
    expect(Settings.enableAutoCheckUpdate.defaultValue, isTrue);
    expect(Settings.lastAutoUpdateCheckAt.defaultValue, 0);
    expect(Settings.lastAutoUpdateCheckAt.scope, SettingScope.internal);
  });
}
