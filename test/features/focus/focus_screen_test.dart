import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/config/feature_flags.dart';
import 'package:habit_quest/core/router/app_router.dart';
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
  }) => pumpHabitQuestApp(
    tester,
    initialLocation: location,
    projectRepository: repo,
    clock: clock.call,
    overrides: [
      featureFlagsProvider.overrideWithValue(flags),
      notificationSchedulerProvider.overrideWithValue(scheduler),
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
}
