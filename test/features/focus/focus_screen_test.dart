import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/config/feature_flags.dart';
import 'package:habit_quest/core/router/app_router.dart';
import 'package:habit_quest/features/focus/domain/focus_phases.dart';
import 'package:habit_quest/features/focus/domain/focus_service.dart';
import 'package:habit_quest/features/focus/focus_providers.dart';
import 'package:habit_quest/features/focus/models/focus_session.dart';
import 'package:habit_quest/features/notifications/notifications_providers.dart';
import 'package:habit_quest/features/notifications/scheduler/fake_notification_scheduler.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/projects_providers.dart';

import '../../helpers/test_app.dart';
import 'focus_test_helpers.dart';

void main() {
  late FakeClock clock;
  late FakeNotificationScheduler scheduler;
  late InMemoryProjectRepository repo;

  setUp(() {
    clock = FakeClock(focusMonday);
    scheduler = FakeNotificationScheduler();
    repo = InMemoryProjectRepository(seed: focusSeed());
  });

  Future<ProviderContainer> pump(
    WidgetTester tester,
    String location, {
    FeatureFlags flags = FeatureFlags.all,
    FocusTimerSettings settings = plainTimer,
  }) => pumpHabitQuestApp(
    tester,
    initialLocation: location,
    projectRepository: repo,
    clock: clock.call,
    overrides: [
      featureFlagsProvider.overrideWithValue(flags),
      notificationSchedulerProvider.overrideWithValue(scheduler),
      focusLocalStoreProvider.overrideWithValue(focusLocalStore(settings)),
    ],
  );

  String text(Key key) =>
      (find.byKey(key).evaluate().single.widget as Text).data!;

  Future<void> tickAfter(WidgetTester tester, Duration d) async {
    clock.advance(d);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  const remaining = ValueKey('focus-remaining');
  const status = ValueKey('focus-status');

  testWidgets('behind the flag: a calm placeholder when off', (tester) async {
    await pump(tester, '/focus', flags: FeatureFlags.off);
    expect(find.byKey(const ValueKey('focus-unavailable')), findsOneWidget);
    expect(repo.getAllFocusSessionRecords(), isEmpty);
  });

  testWidgets('/focus with nothing running shows an empty state', (
    tester,
  ) async {
    await pump(tester, '/focus');
    expect(find.byKey(const ValueKey('focus-empty')), findsOneWidget);
  });

  testWidgets('/focus/start starts the block: label, countdown, pause and '
      'resume', (tester) async {
    final c = await pump(tester, '/focus/start?block=b1&date=2026-01-05');
    await tester.pumpAndSettle();
    expect(text(const ValueKey('focus-label')), 'Writing');
    expect(text(remaining), '1:00:00');
    expect(text(status), 'Until 11:00');
    expect(
      find.text('Counts as attended after 30 min of focus.'),
      findsOneWidget,
    );
    expect(scheduler.pending.keys, [kFocusNotificationId]);

    await tickAfter(tester, const Duration(minutes: 10));
    expect(text(remaining), '50:00');

    await tester.tap(find.byKey(const ValueKey('focus-pause')));
    await tester.pumpAndSettle();
    expect(text(status), 'Paused');
    expect(scheduler.pending, isEmpty);

    await tickAfter(tester, const Duration(minutes: 5));
    expect(text(remaining), '50:00');

    await tester.tap(find.byKey(const ValueKey('focus-resume')));
    await tester.pumpAndSettle();
    expect(text(status), 'Until 11:05');
    expect(c.read(focusServiceProvider).active!.isRunning, isTrue);
    expect(scheduler.pending.keys, [kFocusNotificationId]);
  });

  testWidgets('started mid-minute: "Until" and the Block done notification '
      'agree (same minute, seconds kept)', (tester) async {
    clock.now = focusMonday.add(const Duration(seconds: 20));
    await pump(tester, '/focus/start?block=b1&date=2026-01-05');
    await tester.pumpAndSettle();
    final end = clock.now.add(const Duration(hours: 1));
    expect(end.second, 20);
    final fire = scheduler.pending[kFocusNotificationId]!.firstFire;
    expect(fire, end);
    String two(int v) => v.toString().padLeft(2, '0');
    expect(text(status), 'Until ${two(fire.hour)}:${two(fire.minute)}');
  });

  testWidgets('finish early after half the block marks it attended', (
    tester,
  ) async {
    final c = await pump(tester, '/focus/start?block=b1&date=2026-01-05');
    await tester.pumpAndSettle();
    await tickAfter(tester, const Duration(minutes: 35));
    expect(find.text('Finishing now counts as attended.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('focus-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Nicely done'), findsOneWidget);
    expect(find.text('35 min on Writing. Marked as attended.'), findsOneWidget);
    expect(
      c.read(projectServiceProvider).isAttended('b1', focusMonday),
      isTrue,
    );
    expect(scheduler.pending, isEmpty);
  });

  testWidgets('finish early under half: saved, not attended, calm copy', (
    tester,
  ) async {
    final c = await pump(tester, '/focus/start?block=b1&date=2026-01-05');
    await tester.pumpAndSettle();
    await tickAfter(tester, const Duration(minutes: 12));
    await tester.tap(find.byKey(const ValueKey('focus-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    expect(
      c.read(projectServiceProvider).isAttended('b1', focusMonday),
      isFalse,
    );
  });

  testWidgets('stop without counting it abandons the session', (tester) async {
    await pump(tester, '/focus/start?block=b1&date=2026-01-05');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('focus-stop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('focus-ended-abandoned')), findsOneWidget);
    expect(
      repo
          .getFocusSessionRecord(repo.getAllFocusSessionRecords().single.id)!
          .outcome,
      FocusOutcome.abandoned,
    );
  });

  testWidgets('reaching the planned end finishes the block on the next tick', (
    tester,
  ) async {
    await pump(tester, '/focus/start?block=b1&date=2026-01-05');
    await tester.pumpAndSettle();
    await tickAfter(tester, const Duration(hours: 1, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Block done'), findsOneWidget);
    expect(repo.getData().isAttended('b1', focusMonday), isTrue);
  });

  testWidgets('a second /focus/start while another block runs keeps the '
      'running one', (tester) async {
    final c = await pump(tester, '/focus/start?block=b1&date=2026-01-05');
    await tester.pumpAndSettle();
    c.read(routerProvider).go('/focus/start?block=b2&date=2026-01-05');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('focus-note')), findsOneWidget);
    expect(text(const ValueKey('focus-label')), 'Writing');
    expect(repo.getAllFocusSessionRecords(), hasLength(1));
  });

  group('project screen', () {
    testWidgets("'Start focus' on today's sessions opens the timer", (
      tester,
    ) async {
      await pump(tester, '/projects/p1');
      final start = find.byKey(const ValueKey('start-focus-b1|2026-01-05'));
      await tester.scrollUntilVisible(
        start,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      // Only today's sessions get the button.
      expect(
        find.byKey(const ValueKey('start-focus-b1|2026-01-06')),
        findsNothing,
      );
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(text(const ValueKey('focus-label')), 'Writing');
      expect(text(remaining), '1:00:00');
    });

    testWidgets('no button when the flag is off', (tester) async {
      await pump(tester, '/projects/p1', flags: FeatureFlags.off);
      expect(find.textContaining('Start focus'), findsNothing);
    });
  });

  group('work and break phases', () {
    const phase = ValueKey('focus-phase');
    const cycle = ValueKey('focus-cycle');
    const skip = ValueKey('focus-skip-break');
    const s25 = FocusTimerSettings(workMinutes: 25, breakMinutes: 5);

    String rich(Key key) => (find.byKey(key).evaluate().single.widget as Text)
        .textSpan!
        .toPlainText();

    testWidgets('shows the phase, its countdown, the cycle and the block '
        'time left; notifications for every phase change', (tester) async {
      await pump(
        tester,
        '/focus/start?block=b1&date=2026-01-05',
        settings: s25,
      );
      await tester.pumpAndSettle();
      // 60 min at 25/5: work 25, break 5, work 25, break 5 (cut at the end).
      expect(text(phase), 'Work');
      expect(text(cycle), 'Cycle 1 of 2');
      expect(text(remaining), '25:00');
      expect(text(status), 'Until 10:25');
      expect(
        rich(const ValueKey('focus-block-left')),
        '1:00:00 left in the block',
      );
      expect(find.byKey(skip), findsNothing);
      expect(scheduler.pending.keys.toSet(), {
        kFocusNotificationId,
        ...kFocusPhaseNotificationIds.take(3),
      });
      final breakTime = scheduler.pending[kFocusPhaseNotificationIdBase]!;
      expect(breakTime.title, 'Break time — 5 min');
      expect(breakTime.firstFire, DateTime(2026, 1, 5, 10, 25));
      expect(
        scheduler.pending[kFocusPhaseNotificationIdBase - 1]!.title,
        'Back to work',
      );

      await tickAfter(tester, const Duration(minutes: 26));
      expect(text(phase), 'Break');
      expect(text(remaining), '04:00');
      expect(text(status), 'Until 10:30');
      expect(find.byKey(skip), findsOneWidget);
    });

    testWidgets('pause freezes the phase; resume moves it', (tester) async {
      await pump(
        tester,
        '/focus/start?block=b1&date=2026-01-05',
        settings: s25,
      );
      await tester.pumpAndSettle();
      await tickAfter(tester, const Duration(minutes: 20));
      await tester.tap(find.byKey(const ValueKey('focus-pause')));
      await tester.pumpAndSettle();
      expect(scheduler.pending, isEmpty);
      await tickAfter(tester, const Duration(minutes: 10));
      expect(text(phase), 'Work');
      expect(text(remaining), '05:00');
      await tester.tap(find.byKey(const ValueKey('focus-resume')));
      await tester.pumpAndSettle();
      expect(text(status), 'Until 10:35');
      expect(
        scheduler.pending[kFocusPhaseNotificationIdBase]!.firstFire,
        DateTime(2026, 1, 5, 10, 35),
      );
    });

    testWidgets('Skip break starts the next work phase at once', (
      tester,
    ) async {
      await pump(
        tester,
        '/focus/start?block=b1&date=2026-01-05',
        settings: s25,
      );
      await tester.pumpAndSettle();
      await tickAfter(tester, const Duration(minutes: 26));
      await tester.tap(find.byKey(skip));
      await tester.pumpAndSettle();
      // Work 26–51, break 51–56, work 56–60.
      expect(text(phase), 'Work');
      expect(text(cycle), 'Cycle 2 of 3');
      expect(text(remaining), '25:00');
      expect(text(status), 'Until 10:51');
      expect(
        rich(const ValueKey('focus-block-left')),
        '34:00 left in the block',
      );
      expect(
        scheduler.pending[kFocusPhaseNotificationIdBase]!.firstFire,
        DateTime(2026, 1, 5, 10, 51),
      );
    });

    testWidgets('a running session keeps its lengths when Settings change', (
      tester,
    ) async {
      final c = await pump(
        tester,
        '/focus/start?block=b1&date=2026-01-05',
        settings: s25,
      );
      await tester.pumpAndSettle();
      await c
          .read(focusTimerSettingsProvider.notifier)
          .set(const FocusTimerSettings(workMinutes: 10, breakMinutes: 30));
      await tickAfter(tester, const Duration(seconds: 1));
      expect(text(cycle), 'Cycle 1 of 2');
      expect(text(status), 'Until 10:25');
    });

    testWidgets('break 0: the plain timer, no phase line', (tester) async {
      await pump(tester, '/focus/start?block=b1&date=2026-01-05');
      await tester.pumpAndSettle();
      expect(find.byKey(phase), findsNothing);
      expect(find.byKey(const ValueKey('focus-block-left')), findsNothing);
      expect(text(remaining), '1:00:00');
    });
  });
}
