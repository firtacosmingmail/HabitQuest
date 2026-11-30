import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/config/feature_flags.dart';
import 'package:habit_quest/core/router/app_router.dart';
import 'package:habit_quest/data/sync/string_store.dart';
import 'package:habit_quest/domain/providers.dart';
import 'package:habit_quest/features/focus/focus_providers.dart';
import 'package:habit_quest/features/notifications/notifications_providers.dart';
import 'package:habit_quest/features/notifications/scheduler/fake_notification_scheduler.dart';
import 'package:habit_quest/features/projects/data/missed_block_prompt_store.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/domain/sessions.dart';
import 'package:habit_quest/features/projects/models/session.dart';
import 'package:habit_quest/features/projects/models/session_override.dart';
import 'package:habit_quest/features/projects/projects_providers.dart';
import 'package:habit_quest/features/projects/ui/missed_block_sheet.dart';

import '../../helpers/test_app.dart';
import '../focus/focus_test_helpers.dart';

/// focusSeed(): project p1 'Thesis', block b1 'Writing' weekdays
/// 10:00–11:00 and b2 weekdays 14:00–14:30. The clock is Tuesday 6 Jan
/// 2026, 11:40, so Monday's sessions and Tuesday's b1 have slipped by.
void main() {
  final mon = DateTime(2026, 1, 5);
  final tue = DateTime(2026, 1, 6);
  late FakeClock clock;
  late InMemoryProjectRepository repo;
  late FakeNotificationScheduler scheduler;

  setUp(() {
    clock = FakeClock(DateTime(2026, 1, 6, 11, 40));
    repo = InMemoryProjectRepository(seed: focusSeed());
    scheduler = FakeNotificationScheduler();
  });

  Finder key(String k) => find.byKey(ValueKey(k));

  Session sessionOf(String block, DateTime day) => sessionsInRange(
    repo.getData(),
    from: day,
    to: day,
  ).firstWhere((s) => s.timeBlockId == block);

  /// Opens the sheet from a plain screen; returns the container and a
  /// getter for the sheet's result.
  Future<(ProviderContainer, MissedBlockChoice? Function())> pumpSheet(
    WidgetTester tester, {
    Session? session,
    FeatureFlags flags = FeatureFlags.all,
  }) async {
    final container = ProviderContainer(
      overrides: [
        projectRepositoryProvider.overrideWithValue(repo),
        clockProvider.overrideWithValue(clock.call),
        featureFlagsProvider.overrideWithValue(flags),
        notificationSchedulerProvider.overrideWithValue(scheduler),
      ],
    );
    addTearDown(container.dispose);
    MissedBlockChoice? result;
    final s = session ?? sessionOf('b1', mon);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await showMissedBlockSheet(context, session: s),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return (container, () => result);
  }

  /// Every text on screen, lower-cased.
  String allText(WidgetTester tester) => [
    for (final t in tester.widgetList<Text>(find.byType(Text)))
      t.data ?? t.textSpan?.toPlainText() ?? '',
  ].join(' | ').toLowerCase();

  testWidgets('shows the block, three free slots and the three ways out, '
      'with no "missed", "failed" or streak wording', (tester) async {
    await pumpSheet(tester);
    expect(key('missed-block-sheet'), findsOneWidget);
    expect(find.text('Writing'), findsOneWidget);
    expect(find.text('Mon 5 Jan · 10:00–11:00'), findsOneWidget);
    expect(find.text('Today · 12:00–13:00'), findsOneWidget);
    expect(find.text('Tomorrow · 08:00–09:00'), findsOneWidget);
    expect(find.text('Thu 8 Jan · 08:00–09:00'), findsOneWidget);
    expect(key('missed-block-shrink'), findsOneWidget);
    expect(key('missed-block-let-go'), findsOneWidget);
    final text = allText(tester);
    for (final word in ['missed', 'miss ', 'fail', 'streak']) {
      expect(text, isNot(contains(word)), reason: word);
    }
  });

  testWidgets('Move: the block moves to the chosen slot', (tester) async {
    final (_, result) = await pumpSheet(tester);
    await tester.tap(find.text('Today · 12:00–13:00'));
    await tester.pumpAndSettle();
    expect(key('missed-block-sheet'), findsNothing);
    expect(result(), MissedBlockChoice.moved);
    final o = repo.getSessionOverrideRecord('b1', mon)!;
    expect(o.kind, SessionOverrideKind.moved);
    expect(
      (o.newDate, '${o.startTime}', '${o.endTime}'),
      (tue, '12:00', '13:00'),
    );
    // It shows in its new place, and no longer on Monday.
    final moved = sessionsInRange(
      repo.getData(),
      from: tue,
      to: tue,
    ).where((s) => s.moved).single;
    expect(moved.start, DateTime(2026, 1, 6, 12));
    expect(
      sessionsInRange(
        repo.getData(),
        from: mon,
        to: mon,
      ).where((s) => s.timeBlockId == 'b1'),
      isEmpty,
    );
  });

  testWidgets('Shrink: a 10-minute focus session starts now', (tester) async {
    final (c, result) = await pumpSheet(tester);
    await tester.tap(key('missed-block-shrink'));
    await tester.pumpAndSettle();
    expect(result(), MissedBlockChoice.shrunk);
    final f = c.read(focusServiceProvider).active!;
    expect(f.timeBlockId, 'b1');
    expect(f.date, mon);
    expect(f.startedAt, clock.now.toUtc());
    expect(f.plannedEnd.difference(f.startedAt), const Duration(minutes: 10));
    expect(repo.getSessionOverrideRecord('b1', mon)!.isShrunk, isTrue);
  });

  testWidgets('Let it go: the block disappears', (tester) async {
    final (_, result) = await pumpSheet(tester);
    await tester.tap(key('missed-block-let-go'));
    await tester.pumpAndSettle();
    expect(result(), MissedBlockChoice.skipped);
    expect(repo.getSessionOverrideRecord('b1', mon)!.isSkipped, isTrue);
    expect(
      sessionsInRange(
        repo.getData(),
        from: mon,
        to: mon,
      ).where((s) => s.timeBlockId == 'b1'),
      isEmpty,
    );
    expect(scheduler.pending, isEmpty);
  });

  testWidgets('no free time left this week: Move says so', (tester) async {
    clock.now = DateTime(2026, 1, 11, 21, 30); // Sunday night
    await pumpSheet(tester, session: sessionOf('b1', DateTime(2026, 1, 9)));
    expect(key('missed-block-no-slots'), findsOneWidget);
    expect(find.textContaining('· '), findsOneWidget); // only the header
  });

  testWidgets('Shrink while a focus session runs: a calm note, nothing '
      'written', (tester) async {
    final (c, result) = await pumpSheet(tester);
    await c.read(focusServiceProvider).start(timeBlockId: 'b1', date: tue);
    await tester.tap(key('missed-block-shrink'));
    await tester.pumpAndSettle();
    expect(key('missed-block-sheet'), findsOneWidget);
    expect(find.text('A focus session is already running.'), findsOneWidget);
    expect(result(), isNull);
    expect(repo.getAllSessionOverrideRecords(), isEmpty);
  });

  testWidgets('without the focus timer there is no Shrink', (tester) async {
    await pumpSheet(tester, flags: const FeatureFlags(missedBlock: true));
    expect(key('missed-block-shrink'), findsNothing);
    expect(key('missed-block-let-go'), findsOneWidget);
  });

  group('in the app', () {
    Future<ProviderContainer> pumpApp(
      WidgetTester tester, {
      FeatureFlags flags = FeatureFlags.all,
      String location = '/projects',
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

    testWidgets('on app open: offered once per session, oldest first', (
      tester,
    ) async {
      final c = await pumpApp(tester);
      await tester.pumpAndSettle();
      expect(key('missed-block-sheet'), findsOneWidget);
      expect(find.text('Mon 5 Jan · 10:00–11:00'), findsOneWidget);

      await tester.tap(key('missed-block-let-go'));
      await tester.pumpAndSettle();
      // Next: Monday's b2 (no label → the project name).
      expect(find.text('Mon 5 Jan · 14:00–14:30'), findsOneWidget);
      // Closing without a choice moves on too…
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.text('Tue 6 Jan · 10:00–11:00'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(key('missed-block-sheet'), findsNothing);

      // …and none of them comes back on the next open.
      final store = c.read(missedBlockPromptStoreProvider);
      expect(
        [
          'b1|2026-01-05',
          'b2|2026-01-05',
          'b1|2026-01-06',
        ].every(store.wasOffered),
        isTrue,
      );
      expect(repo.getSessionOverrideRecord('b2', mon), isNull);
    });

    /// Everything that slipped by before 11:40 was already offered.
    MissedBlockPromptStore offeredStore() => MissedBlockPromptStore(
      MemoryStringStore({
        for (final k in ['b1|2026-01-05', 'b2|2026-01-05', 'b1|2026-01-06'])
          k: '1',
      }),
    );

    Future<void> backgroundAndResume(WidgetTester tester) async {
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
    }

    testWidgets('back to the foreground: a newly slipped session is offered, '
        'once', (tester) async {
      final store = offeredStore();
      await pumpHabitQuestApp(
        tester,
        initialLocation: '/today',
        projectRepository: repo,
        clock: clock.call,
        overrides: [
          featureFlagsProvider.overrideWithValue(FeatureFlags.all),
          notificationSchedulerProvider.overrideWithValue(scheduler),
          missedBlockPromptStoreProvider.overrideWithValue(store),
        ],
      );
      expect(key('missed-block-sheet'), findsNothing);

      clock.now = DateTime(2026, 1, 6, 14, 45); // b2 (14:00–14:30) slipped
      await backgroundAndResume(tester);
      expect(key('missed-block-sheet'), findsOneWidget);
      expect(
        find.descendant(
          of: key('missed-block-sheet'),
          matching: find.text('Tue 6 Jan · 14:00–14:30'),
        ),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(key('missed-block-sheet'), findsNothing);

      await backgroundAndResume(tester);
      expect(key('missed-block-sheet'), findsNothing);
    });

    testWidgets('back to the foreground on /focus: not offered over it, '
        'but once back in the tabs', (tester) async {
      final store = offeredStore();
      final c = await pumpHabitQuestApp(
        tester,
        initialLocation: '/today',
        projectRepository: repo,
        clock: clock.call,
        overrides: [
          featureFlagsProvider.overrideWithValue(FeatureFlags.all),
          notificationSchedulerProvider.overrideWithValue(scheduler),
          missedBlockPromptStoreProvider.overrideWithValue(store),
        ],
      );
      final router = c.read(routerProvider);
      router.push('/focus');
      await tester.pumpAndSettle();

      clock.now = DateTime(2026, 1, 6, 14, 45);
      await backgroundAndResume(tester);
      expect(key('missed-block-sheet'), findsNothing);
      expect(store.wasOffered('b2|2026-01-06'), isFalse);

      // Back in the tabs: offered then, once.
      router.pop();
      await tester.pumpAndSettle();
      expect(key('missed-block-sheet'), findsOneWidget);
      expect(store.wasOffered('b2|2026-01-06'), isTrue);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await backgroundAndResume(tester);
      expect(key('missed-block-sheet'), findsNothing);
    });

    testWidgets('flag off: nothing is offered', (tester) async {
      await pumpApp(tester, flags: const FeatureFlags(focusTimer: true));
      await tester.pumpAndSettle();
      expect(key('missed-block-sheet'), findsNothing);
    });

    testWidgets('reachable from the session in the week view', (tester) async {
      // Everything already offered on open, so only the week view path.
      final store = MissedBlockPromptStore(
        MemoryStringStore({
          for (final k in ['b1|2026-01-05', 'b2|2026-01-05', 'b1|2026-01-06'])
            k: '1',
        }),
      );
      await pumpHabitQuestApp(
        tester,
        initialLocation: '/calendar',
        projectRepository: repo,
        clock: clock.call,
        overrides: [
          featureFlagsProvider.overrideWithValue(FeatureFlags.all),
          notificationSchedulerProvider.overrideWithValue(scheduler),
          missedBlockPromptStoreProvider.overrideWithValue(store),
        ],
      );
      await tester.pumpAndSettle();
      expect(key('missed-block-sheet'), findsNothing);
      await tester.tap(key('calendar-mode-work-split'));
      await tester.pumpAndSettle();

      // A future session: no "Plans changed?".
      final later = key('session-block-b2|2026-01-06');
      await tester.ensureVisible(later);
      await tester.pumpAndSettle();
      await tester.tap(later);
      await tester.pumpAndSettle();
      expect(key('session-sheet-plans-changed'), findsNothing);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      final block = key('session-block-b1|2026-01-05');
      await tester.ensureVisible(block);
      await tester.pumpAndSettle();
      await tester.tap(block);
      await tester.pumpAndSettle();
      await tester.tap(key('session-sheet-plans-changed'));
      await tester.pumpAndSettle();
      expect(key('missed-block-sheet'), findsOneWidget);
      await tester.tap(find.text('Tomorrow · 08:00–09:00'));
      await tester.pumpAndSettle();
      // The moved block shows in its new place (same identity key).
      expect(key('session-block-b1|2026-01-05'), findsOneWidget);
      expect(
        repo.getSessionOverrideRecord('b1', mon)!.newDate,
        DateTime(2026, 1, 7),
      );
    });
  });
}
