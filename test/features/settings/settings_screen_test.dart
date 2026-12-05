import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/config/feature_flags.dart';
import 'package:habit_quest/data/sync/string_store.dart';
import 'package:habit_quest/features/notifications/notifications_providers.dart';
import 'package:habit_quest/features/notifications/scheduler/fake_notification_scheduler.dart';
import 'package:habit_quest/features/projects/notifications/project_notification_settings.dart';
import 'package:habit_quest/features/projects/notifications/project_notifications_providers.dart';

import '../../helpers/test_app.dart';

void main() {
  Finder key(String k) => find.byKey(ValueKey(k));

  testWidgets('three toggles, default on, stored locally', (tester) async {
    tester.view.physicalSize = const Size(420, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = ProjectNotificationSettingsStore(MemoryStringStore());
    final changes = <ProjectNotificationSettings>[];
    store.changes.listen(changes.add);

    await pumpHabitQuestApp(
      tester,
      initialLocation: '/profile/settings',
      overrides: [
        projectNotificationSettingsStoreProvider.overrideWithValue(store),
      ],
    );

    expect(find.text('Settings'), findsOneWidget);
    for (final k in [
      'settings-work-splits',
      'settings-deadlines',
      'settings-task-deliveries',
    ]) {
      expect(tester.widget<SwitchListTile>(key(k)).value, isTrue);
    }

    await tester.tap(key('settings-deadlines'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(key('settings-deadlines')).value,
      isFalse,
    );
    expect(
      store.value,
      ProjectNotificationSettings.allOn.copyWith(deadlines: false),
    );
    expect(changes, hasLength(1));
  });

  testWidgets('reached from Profile', (tester) async {
    tester.view.physicalSize = const Size(420, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpHabitQuestApp(tester, initialLocation: '/profile');
    await tester.scrollUntilVisible(key('profile-settings'), 200);
    await tester.tap(key('profile-settings'));
    await tester.pumpAndSettle();
    expect(key('settings-work-splits'), findsOneWidget);
  });

  group('focus timer flag', () {
    Future<ProjectNotificationSettingsStore> pump(
      WidgetTester tester, {
      required FeatureFlags flags,
      FakeNotificationScheduler? scheduler,
    }) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = ProjectNotificationSettingsStore(MemoryStringStore());
      await pumpHabitQuestApp(
        tester,
        initialLocation: '/profile/settings',
        overrides: [
          projectNotificationSettingsStoreProvider.overrideWithValue(store),
          featureFlagsProvider.overrideWithValue(flags),
          notificationSchedulerProvider.overrideWithValue(
            scheduler ?? FakeNotificationScheduler(),
          ),
        ],
      );
      return store;
    }

    testWidgets('off: no lead toggle and no exact-alarm row', (tester) async {
      await pump(
        tester,
        flags: FeatureFlags.off,
        scheduler: FakeNotificationScheduler(exactAlarmsAllowed: false),
      );
      expect(key('settings-work-split-leads'), findsNothing);
      expect(key('settings-exact-alarms-warning'), findsNothing);
      expect(key('settings-work-splits'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('on: the lead toggle, default on, saved locally', (
      tester,
    ) async {
      final store = await pump(tester, flags: FeatureFlags.all);
      expect(
        tester.widget<SwitchListTile>(key('settings-work-split-leads')).value,
        isTrue,
      );
      await tester.tap(key('settings-work-split-leads'));
      await tester.pumpAndSettle();
      expect(store.value.workSplitLeads, isFalse);
      expect(store.value.workSplits, isTrue);
      // Exact alarms do not apply (iOS / not Android): no warning.
      expect(key('settings-exact-alarms-warning'), findsNothing);
    });

    testWidgets('Android without "Alarms & reminders": a warning row that '
        'asks for it, gone once granted', (tester) async {
      final scheduler = FakeNotificationScheduler(exactAlarmsAllowed: false)
        ..exactAlarmsAfterRequest = true;
      await pump(tester, flags: FeatureFlags.all, scheduler: scheduler);
      expect(key('settings-exact-alarms-warning'), findsOneWidget);
      await tester.tap(key('settings-exact-alarms-allow'));
      await tester.pumpAndSettle();
      expect(scheduler.exactAlarmRequests, 1);
      expect(key('settings-exact-alarms-warning'), findsNothing);
    });

    testWidgets('no warning when both session reminders are off', (
      tester,
    ) async {
      final store = await pump(
        tester,
        flags: FeatureFlags.all,
        scheduler: FakeNotificationScheduler(exactAlarmsAllowed: false),
      );
      expect(key('settings-exact-alarms-warning'), findsOneWidget);
      await tester.tap(key('settings-work-splits'));
      await tester.pumpAndSettle();
      expect(key('settings-exact-alarms-warning'), findsOneWidget);
      await tester.tap(key('settings-work-split-leads'));
      await tester.pumpAndSettle();
      expect(store.value.workSplits || store.value.workSplitLeads, isFalse);
      expect(key('settings-exact-alarms-warning'), findsNothing);
    });
  });
}
