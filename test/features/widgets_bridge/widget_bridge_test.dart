import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/config/feature_flags.dart';
import 'package:habit_quest/core/router/app_routes.dart';
import 'package:habit_quest/features/focus/focus_providers.dart';
import 'package:habit_quest/features/notifications/notifications_providers.dart';
import 'package:habit_quest/features/notifications/scheduler/fake_notification_scheduler.dart';
import 'package:habit_quest/data/remote/fake_auth_api.dart';
import 'package:habit_quest/core/utils/dates.dart';
import 'package:habit_quest/data/remote/fake_quotes_api.dart';
import 'package:habit_quest/data/repositories/in_memory_habit_repository.dart';
import 'package:habit_quest/domain/providers.dart';
import 'package:habit_quest/features/auth/auth_providers.dart';
import 'package:habit_quest/features/auth/session_store.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/models/clock_time.dart';
import 'package:habit_quest/features/projects/models/goal.dart';
import 'package:habit_quest/features/projects/models/time_block.dart';
import 'package:habit_quest/features/projects/projects_providers.dart';
import 'package:habit_quest/features/quotes/quotes_providers.dart';
import 'package:habit_quest/features/widgets_bridge/widget_bridge.dart';
import 'package:habit_quest/features/widgets_bridge/widget_constants.dart';
import 'package:habit_quest/features/widgets_bridge/widget_links.dart';
import 'package:habit_quest/features/widgets_bridge/widget_snapshot.dart';
import 'package:habit_quest/features/widgets_bridge/widget_store.dart';
import 'package:habit_quest/features/widgets_bridge/widget_toggle_queue.dart';
import 'package:habit_quest/features/widgets_bridge/work_split_snapshot.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../focus/focus_test_helpers.dart';
import '../projects/helpers.dart' show goal, project;

Future<void> settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  var now = DateTime(2026, 10, 17, 9);
  late MemoryWidgetStore store;
  late InMemoryHabitRepository repo;
  late InMemoryProjectRepository projectRepo;

  setUp(() {
    now = DateTime(2026, 10, 17, 9);
    store = MemoryWidgetStore();
    projectRepo = InMemoryProjectRepository();
    repo = InMemoryHabitRepository(
      habits: [
        habit(id: 'a', name: 'Walk'),
        habit(id: 'b'),
      ],
    );
  });

  ProviderContainer container({bool signedIn = true}) {
    final c = ProviderContainer(
      overrides: [
        if (signedIn)
          ...signedInOverrides()
        else ...[
          authApiProvider.overrideWithValue(FakeAuthApi()),
          sessionStoreProvider.overrideWithValue(InMemorySessionStore()),
        ],
        habitRepositoryProvider.overrideWithValue(repo),
        clockProvider.overrideWithValue(() => now),
        quotesApiProvider.overrideWithValue(FakeQuotesApi(now: () => now)),
        widgetStoreProvider.overrideWithValue(store),
        projectRepositoryProvider.overrideWithValue(projectRepo),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  WorkSplitSnapshot? storedWorkSplit() => WorkSplitSnapshot.tryDecode(
    store.data[WidgetConstants.workSplitSnapshotKey],
  );

  WidgetSnapshot stored() =>
      WidgetSnapshot.tryDecode(store.data[WidgetConstants.snapshotKey])!;

  Future<WidgetBridge> started(ProviderContainer c) async {
    final bridge = c.read(widgetBridgeProvider)!;
    // Let auth and the habit streams load before the first write.
    c.listen(dueTodayProvider, (_, _) {});
    c.listen(completionsProvider, (_, _) {});
    c.listen(projectsDataProvider, (_, _) {});
    await settle();
    await bridge.start();
    await settle();
    return bridge;
  }

  test(
    'writes today\'s due habits on start and refreshes the widgets',
    () async {
      final c = container();
      await started(c);
      final s = stored();
      expect(s.state, WidgetSnapshotState.ok);
      expect(s.date, '2026-10-17');
      expect(s.habits.map((h) => (h.id, h.done)), [('a', false), ('b', false)]);
      expect(store.refreshCount, greaterThan(0));
    },
  );

  test('Today habits widget: the habits of the active goals and the '
      'unlinked ones, like the Today tab', () async {
    projectRepo = InMemoryProjectRepository(
      seed: ProjectRecords(
        projects: [project('p1')],
        goals: [
          goal('g1', deadline: d(2026, 12, 31)),
          goal('g2', deadline: d(2026, 12, 31), status: GoalStatus.done),
        ],
      ),
    );
    repo = InMemoryHabitRepository(
      habits: [
        habit(id: 'a', name: 'Walk'),
        habit(id: 'b').copyWith(goalId: () => 'g1'),
        habit(id: 'c').copyWith(goalId: () => 'g2'),
      ],
    );
    final c = container();
    await started(c);
    expect(stored().habits.map((h) => h.id), ['a', 'b']);
  });

  test('rewrites the snapshot on a CompletionEvent', () async {
    final c = container();
    final bridge = await started(c);
    final before = store.refreshCount;
    await c.read(habitServiceProvider).toggleCompletion('a', d(2026, 10, 17));
    await settle();
    await bridge.writeNow();
    expect(stored().habits.first.done, isTrue);
    expect(store.refreshCount, greaterThan(before));
  });

  test('applies the queued widget check-offs on start', () async {
    store.data[WidgetConstants.toggleQueueKey] = jsonEncode([
      PendingToggle(
        id: 'x',
        habitId: 'b',
        date: '2026-10-17',
        done: true,
        at: now,
      ).toJson(),
    ]);
    final c = container();
    await started(c);
    expect(
      c.read(habitServiceProvider).isCompleted('b', d(2026, 10, 17)),
      isTrue,
    );
    expect(store.data[WidgetConstants.toggleQueueKey], isNull);
    expect(stored().habits.last.done, isTrue);
  });

  test(
    'signed out: "Open Perseveo" for habits, but the quote of the day',
    () async {
      final c = container(signedIn: false);
      await started(c);
      await c.read(todayQuoteProvider.future);
      await settle();
      final s = stored();
      expect(s.state, WidgetSnapshotState.signedOut);
      expect(s.habits, isEmpty);
      final quote = c.read(todayQuoteProvider).value!;
      expect(s.quote!.text, quote.quote.text);
      expect(s.quote!.day, dateKey(quote.date));
    },
  );

  test('no habits: writes the noHabits state', () async {
    repo = InMemoryHabitRepository();
    final c = container();
    await started(c);
    expect(stored().state, WidgetSnapshotState.noHabits);
  });

  test('midnight rolls the snapshot over to the new day', () async {
    final c = container();
    await c.read(habitServiceProvider).toggleCompletion('a', d(2026, 10, 17));
    final bridge = await started(c);
    expect(stored().habits.first.done, isTrue);
    now = DateTime(2026, 10, 18, 0, 0, 2);
    bridge.onMidnight();
    await settle();
    await bridge.writeNow();
    expect(stored().date, '2026-10-18');
    expect(stored().habits.first.done, isFalse);
  });

  test('the snapshot carries the quote day and the coming days', () async {
    final c = container();
    c.listen(todayQuoteProvider, (_, _) {});
    final bridge = await started(c);
    await c.read(todayQuoteProvider.future);
    await settle();
    await bridge.writeNow();
    final s = stored();
    expect(s.quote, isNotNull);
    expect(s.quote!.day, '2026-10-17');
    expect(s.upcoming.first.date, '2026-10-18');
    expect(s.upcoming.first.habits.map((h) => h.id), ['a', 'b']);
  });

  test('a background refresh while the app is alive (timer missed in '
      'sleep) rolls over and loads the new day\'s quote', () async {
    final c = container();
    c.listen(todayQuoteProvider, (_, _) {});
    final bridge = await started(c);
    await c.read(todayQuoteProvider.future);
    await settle();
    await bridge.writeNow();
    expect(stored().quote!.day, '2026-10-17');

    // The device slept through midnight: no onMidnight() call.
    now = DateTime(2026, 10, 18, 3);
    await bridge.refreshFromBackground();
    await settle();
    await bridge.writeNow();
    expect(stored().date, '2026-10-18');
    expect(stored().quote!.day, '2026-10-18');
  });

  test('a toggle link that opened the app checks the habit once', () async {
    final c = container();
    await started(c);
    final handler = c.read(widgetLinkHandlerProvider);
    expect(await handler.toggle('a'), isTrue);
    expect(await handler.toggle('a'), isNull); // duplicate delivery
    expect(await handler.toggle('missing'), isNull);
    expect(
      c.read(habitServiceProvider).isCompleted('a', d(2026, 10, 17)),
      isTrue,
    );
  });

  group('widget links', () {
    test('toggleHabitId reads only check-off URIs', () {
      expect(toggleHabitId(Uri.parse(WidgetConstants.toggleUri('a b'))), 'a b');
      expect(toggleHabitId(Uri.parse('perseveo://widget/toggle')), isNull);
      expect(toggleHabitId(Uri.parse(WidgetConstants.quotesUri)), isNull);
      expect(
        toggleHabitId(Uri.parse('https://x.y/widget/toggle?habitId=a')),
        isNull,
      );
    });

    test('widgetDeepLinkLocation maps widget URIs to routes', () {
      // The retired Daily quote widget: Today, like "open".
      expect(
        widgetDeepLinkLocation(Uri.parse(WidgetConstants.quotesUri)),
        AppRoutes.today,
      );
      expect(
        widgetDeepLinkLocation(Uri.parse('perseveo://quotes/saved')),
        AppRoutes.today,
      );
      expect(
        widgetDeepLinkLocation(Uri.parse(WidgetConstants.openUri)),
        AppRoutes.today,
      );
      expect(
        widgetDeepLinkLocation(Uri.parse(WidgetConstants.toggleUri('a'))),
        AppRoutes.today,
      );
      expect(widgetDeepLinkLocation(Uri.parse('/habits')), isNull);
      expect(
        widgetDeepLinkLocation(Uri.parse('perseveo://auth-callback')),
        isNull,
      );
    });
  });

  group('work split snapshot', () {
    test('written on start with the work split widget refreshed', () async {
      final c = container();
      await started(c);
      final s = storedWorkSplit()!;
      expect(s.state, WorkSplitState.ok);
      expect(s.today, '2026-10-17');
      expect(s.days, isEmpty);
      expect(store.workSplitRefreshCount, greaterThan(0));
    });

    test(
      'rewritten when a time block, a goal or a session mark changes',
      () async {
        final c = container();
        final bridge = await started(c);
        final service = c.read(projectServiceProvider);
        final p = await service.createProject(name: 'Book');
        final b = await service.createTimeBlock(
          projectId: p.id,
          label: 'Draft',
          startTime: const ClockTime(9, 0),
          endTime: const ClockTime(10, 0),
          recurrence: WeeklyRecurrence({DateTime.saturday}),
        );
        await settle();
        await bridge.writeNow();
        var day = storedWorkSplit()!.days['2026-10-17']!;
        expect(day.sessions.single.label, 'Draft');
        expect(day.sessions.single.attended, isFalse);

        final before = store.workSplitRefreshCount;
        await service.setSessionAttended(b.id, d(2026, 10, 17), true);
        await settle();
        await bridge.writeNow();
        day = storedWorkSplit()!.days['2026-10-17']!;
        expect(day.sessions.single.attended, isTrue);
        expect(store.workSplitRefreshCount, greaterThan(before));

        await service.createGoal(
          projectId: p.id,
          title: 'Ship',
          deadline: d(2026, 10, 20),
        );
        await settle();
        await bridge.writeNow();
        expect(
          storedWorkSplit()!.days['2026-10-20']!.deadlines.single.title,
          'Ship',
        );
      },
    );

    test('unchanged content is not rewritten', () async {
      final c = container();
      final bridge = await started(c);
      final before = store.workSplitRefreshCount;
      await bridge.writeNow();
      expect(store.workSplitRefreshCount, before);
    });

    test('signed out: the signedOut state', () async {
      final c = container(signedIn: false);
      await started(c);
      expect(storedWorkSplit()!.state, WorkSplitState.signedOut);
    });

    test('midnight moves today (and the week) on', () async {
      now = DateTime(2026, 10, 18, 23, 59); // Sunday
      final c = container();
      final bridge = await started(c);
      expect(storedWorkSplit()!.weekStart, '2026-10-12');
      now = DateTime(2026, 10, 19, 0, 0, 2);
      bridge.onMidnight();
      await settle();
      await bridge.writeNow();
      expect(storedWorkSplit()!.today, '2026-10-19');
      expect(storedWorkSplit()!.weekStart, '2026-10-19');
    });

    test('written when only the bridge is listened to (as the bootstrap '
        'does): the projects stream is not paused', () async {
      final c = container();
      // No screen watches the projects (or habits) providers here, like
      // the app on the Habits tab. The bridge's own ref.listen must be
      // active, which needs the bridge provider itself to be listened to.
      final sub = c.listen(widgetBridgeProvider, (_, _) {});
      addTearDown(sub.close);
      final bridge = sub.read()!;
      await settle();
      await bridge.start();
      await settle();
      final service = c.read(projectServiceProvider);
      final p = await service.createProject(name: 'Book');
      await service.createTimeBlock(
        projectId: p.id,
        label: 'Draft',
        startTime: const ClockTime(9, 0),
        endTime: const ClockTime(10, 0),
        recurrence: WeeklyRecurrence({DateTime.saturday}),
      );
      await settle();
      final s = storedWorkSplit();
      expect(s, isNotNull);
      expect(s!.state, WorkSplitState.ok);
      expect(s.days['2026-10-17']!.sessions.single.label, 'Draft');
    });
  });

  group('focus widget', () {
    ProviderContainer focusContainer(FeatureFlags flags) {
      projectRepo = InMemoryProjectRepository(seed: focusSeed());
      final c = ProviderContainer(
        overrides: [
          ...signedInOverrides(),
          habitRepositoryProvider.overrideWithValue(repo),
          clockProvider.overrideWithValue(() => now),
          quotesApiProvider.overrideWithValue(FakeQuotesApi(now: () => now)),
          widgetStoreProvider.overrideWithValue(store),
          projectRepositoryProvider.overrideWithValue(projectRepo),
          featureFlagsProvider.overrideWithValue(flags),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('flag off: the focus object is disabled (no next block)', () async {
      now = focusMonday;
      final c = focusContainer(FeatureFlags.off);
      await started(c);
      final f = stored().focus!;
      expect(f.enabled, isFalse);
      expect(f.next, isEmpty);
      expect(store.focusRefreshCount, greaterThan(0));
    });

    test('flag on: the next block, then the session on every FocusEvent; '
        'only the Focus widget is refreshed', () async {
      now = focusMonday; // Mon 5 Jan 2026 10:00, inside b1 (10:00–11:00)
      final c = focusContainer(FeatureFlags.all);
      await started(c);
      expect(stored().focus!.session, isNull);
      expect(stored().focus!.next.first.timeBlockId, 'b1');

      final habitRefreshes = store.refreshCount;
      final focusRefreshes = store.focusRefreshCount;
      final service = c.read(focusServiceProvider);
      await service.start(timeBlockId: 'b1', date: DateTime(2026, 1, 5));
      await settle();
      var f = stored().focus!;
      expect(f.session!.timeBlockId, 'b1');
      expect(f.session!.paused, isFalse);
      expect(f.next.first.timeBlockId, 'b2');
      expect(store.focusRefreshCount, focusRefreshes + 1);
      expect(store.refreshCount, habitRefreshes);

      now = now.add(const Duration(minutes: 5));
      await service.pause();
      await settle();
      f = stored().focus!;
      expect(f.session!.paused, isTrue);
      expect(f.session!.remainingSeconds, 55 * 60);
      expect(store.focusRefreshCount, focusRefreshes + 2);

      await service.abandon();
      await settle();
      expect(stored().focus!.session, isNull);
      expect(store.focusRefreshCount, focusRefreshes + 3);
      expect(store.refreshCount, habitRefreshes);
    });
  });
}
