import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/config/feature_flags.dart';
import 'package:habit_quest/core/router/app_router.dart';
import 'package:habit_quest/data/sync/string_store.dart';
import 'package:habit_quest/data/sync/sync_meta.dart';
import 'package:habit_quest/features/notifications/scheduler/fake_notification_scheduler.dart';
import 'package:habit_quest/features/onboarding/data/onboarding_store.dart';
import 'package:habit_quest/features/onboarding/domain/onboarding_options.dart';
import 'package:habit_quest/features/onboarding/models/onboarding_draft.dart';
import 'package:habit_quest/features/onboarding/onboarding_providers.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/models/clock_time.dart';
import 'package:habit_quest/features/projects/models/project.dart';
import 'package:habit_quest/features/projects/models/time_block.dart';
import 'package:habit_quest/features/projects/notifications/project_notification_settings.dart';
import 'package:habit_quest/features/projects/notifications/project_notifications_controller.dart';
import 'package:habit_quest/features/projects/notifications/project_notifications_providers.dart';
import 'package:habit_quest/features/sync/sync_providers.dart';

import '../../helpers/test_app.dart';

/// Tuesday 1 Dec 2026, 07:00.
final _now = DateTime(2026, 12, 1, 7);
DateTime _clock() => _now;

const _onboardingOn = FeatureFlags(onboarding: true, focusTimer: true);

void main() {
  late OnboardingStore store;
  late StringStore raw;
  late FakeNotificationScheduler scheduler;

  setUp(() {
    raw = MemoryStringStore();
    store = OnboardingStore(raw);
    scheduler = FakeNotificationScheduler();
  });

  Future<ProviderContainer> pumpApp(
    WidgetTester tester, {
    String location = '/welcome',
    ProjectRepository? repo,
    FeatureFlags flags = _onboardingOn,
    SyncMeta? meta,
  }) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    return pumpHabitQuestApp(
      tester,
      initialLocation: location,
      projectRepository: repo,
      clock: _clock,
      overrides: [
        featureFlagsProvider.overrideWithValue(flags),
        onboardingStoreProvider.overrideWithValue(store),
        projectNotificationSchedulerProvider.overrideWithValue(scheduler),
        if (meta != null) syncMetaProvider.overrideWithValue(meta),
      ],
    );
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final f = find.byKey(ValueKey(key));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String key, String text) async {
    final f = find.byKey(ValueKey(key));
    await tester.ensureVisible(f);
    await tester.enterText(f, text);
    await tester.pumpAndSettle();
  }

  bool nextEnabled(WidgetTester tester) => tester
      .widget<FilledButton>(find.byKey(const ValueKey('welcome-next')))
      .enabled;

  String location(ProviderContainer c) =>
      c.read(routerProvider).routerDelegate.currentConfiguration.uri.path;

  ProjectRecords workBlock(Set<int> days, ClockTime s, ClockTime e) {
    final created = DateTime.utc(2026, 11, 1);
    return ProjectRecords(
      projects: [Project(id: 'work', name: 'Work', createdAt: created)],
      timeBlocks: [
        TimeBlock(
          id: 'wb',
          projectId: 'work',
          startTime: s,
          endTime: e,
          recurrence: WeeklyRecurrence(days),
          createdAt: created,
        ),
      ],
    );
  }

  testWidgets('the whole flow writes one plan through ProjectService', (
    tester,
  ) async {
    final repo = InMemoryProjectRepository();
    final c = await pumpApp(tester, repo: repo);

    // 1. What to finish.
    expect(find.text('What do you want to finish?'), findsOneWidget);
    expect(nextEnabled(tester), isFalse);
    await tap(tester, 'welcome-type-creative');
    await type(tester, 'welcome-title', 'Finish my novel');
    expect(nextEnabled(tester), isTrue);
    await tap(tester, 'welcome-next');

    // 2. By when.
    expect(find.text('By when?'), findsOneWidget);
    expect(nextEnabled(tester), isFalse);
    await tap(tester, 'welcome-deadline-1m');
    await tap(tester, 'welcome-next');

    // 3. What gets in the way (fixed choices first, free text optional).
    expect(find.text('Skip'), findsOneWidget);
    await tap(tester, 'welcome-obstacle-no_time');
    await type(tester, 'welcome-obstacle-note', 'Evenings with the kids');
    await tap(tester, 'welcome-next');

    // 4. What would help: shorter sessions → 25 minutes by default.
    await tap(tester, 'welcome-help-shorter_blocks');
    await tap(tester, 'welcome-next');

    // 5. Days (Mon/Wed/Fri by default), part of the day, length.
    expect(nextEnabled(tester), isFalse);
    await tap(tester, 'welcome-part-morning');
    expect(find.text('Mon, Wed, Fri 08:00–08:25'), findsOneWidget);
    await tap(tester, 'welcome-next');

    // 6. Starter tasks for a creative goal, editable.
    for (var i = 0; i < 3; i++) {
      expect(
        find.text(starterTaskTemplates['creative']![i]),
        findsOneWidget,
      );
    }
    await type(tester, 'welcome-task-0', 'Write the blurb');
    await tap(tester, 'welcome-task-delete-2');
    await tap(tester, 'welcome-next');

    // 7. First week, reminders, Pro.
    expect(find.byKey(const ValueKey('welcome-week')), findsOneWidget);
    expect(find.text('Write the blurb'), findsOneWidget); // "Start with"
    expect(find.byKey(const ValueKey('welcome-pro')), findsOneWidget);
    await tap(tester, 'welcome-allow-notifications');
    expect(scheduler.permissionRequests, 1);
    expect(store.permissionHandled, isTrue);
    expect(
      find.byKey(const ValueKey('welcome-notifications-on')),
      findsOneWidget,
    );

    await tap(tester, 'welcome-finish');

    final d = repo.getData();
    final p = d.projects.single;
    expect(p.name, 'Finish my novel');
    final g = d.goalsOf(p.id).single;
    expect(g.title, 'Finish my novel');
    expect(g.deadline, DateTime(2027, 1, 1));
    expect(
      [for (final t in d.planTasksOf(g.id)) t.title],
      ['Write the blurb', starterTaskTemplates['creative']![1]],
    );
    final b = d.timeBlocksOf(p.id).single;
    expect(
      (b.startTime, b.endTime, b.recurrence),
      (const ClockTime(8, 0), const ClockTime(8, 25), WeeklyRecurrence({1, 3, 5})),
    );
    final profile = repo.getAllGoalProfileRecords().single;
    expect(profile.goalId, g.id);
    expect(profile.goalType, 'creative');
    expect(profile.obstacles, ['no_time']);
    expect(profile.obstacleNote, 'Evenings with the kids');
    expect(profile.helps, ['shorter_blocks']);

    // Then the project screen; the draft is gone and the account is done.
    expect(location(c), '/projects/${p.id}');
    expect(store.draft('test-user'), isNull);
    expect(store.isDone('test-user'), isTrue);
  });

  testWidgets('leaving mid-wizard loses nothing: it resumes where it was', (
    tester,
  ) async {
    await pumpApp(tester);
    await tap(tester, 'welcome-type-learning');
    await type(tester, 'welcome-title', 'Pass the exam');
    await tap(tester, 'welcome-next');
    await tap(tester, 'welcome-deadline-3m');
    await tap(tester, 'welcome-next');
    await tap(tester, 'welcome-obstacle-tired');

    // Saved after every change.
    final saved = store.draft('test-user')!;
    expect(saved.step, 2);
    expect(saved.goalTitle, 'Pass the exam');
    expect(saved.obstacles, ['tired']);

    // The app is killed and started again on the same storage.
    await tester.pumpWidget(const SizedBox());
    await pumpApp(tester);
    expect(find.text('What usually gets in the way?'), findsOneWidget);
    expect(
      tester
          .widget<FilterChip>(
            find.byKey(const ValueKey('welcome-obstacle-tired')),
          )
          .selected,
      isTrue,
    );
    await tap(tester, 'welcome-back');
    await tap(tester, 'welcome-back');
    expect(find.text('Pass the exam'), findsOneWidget);
  });

  testWidgets('step 5 runs the proposal through the overlap check', (
    tester,
  ) async {
    store.saveDraft(
      'test-user',
      OnboardingDraft(
        step: 4,
        goalTitle: 'Run a 10k',
        deadline: DateTime(2027, 3, 1),
        weekdays: const {1, 2},
      ),
    );
    final repo = InMemoryProjectRepository(
      seed: workBlock({2}, const ClockTime(6, 0), const ClockTime(12, 0)),
    );
    await pumpApp(tester, repo: repo);

    // Tuesday mornings are full: reported, and Next stays off.
    await tap(tester, 'welcome-part-morning');
    expect(find.byKey(const ValueKey('welcome-clash')), findsOneWidget);
    expect(find.textContaining('"Work"'), findsWidgets);
    expect(nextEnabled(tester), isFalse);

    // Evenings are free.
    await tap(tester, 'welcome-part-evening');
    expect(find.byKey(const ValueKey('welcome-clash')), findsNothing);
    expect(find.text('Mon, Tue 19:00–19:45'), findsOneWidget);
    expect(nextEnabled(tester), isTrue);
  });

  testWidgets('a partly busy day is moved, not refused', (tester) async {
    store.saveDraft(
      'test-user',
      OnboardingDraft(
        step: 4,
        goalTitle: 'Run a 10k',
        deadline: DateTime(2027, 3, 1),
        weekdays: const {1, 3},
        partOfDay: PartOfDay.afternoon,
        minutes: 60,
      ),
    );
    final repo = InMemoryProjectRepository(
      seed: workBlock({3}, const ClockTime(14, 0), const ClockTime(15, 0)),
    );
    await pumpApp(tester, repo: repo);
    expect(find.text('Mon 14:00–15:00'), findsOneWidget);
    expect(find.text('Wed 15:00–16:00'), findsOneWidget);
    expect(find.textContaining('Moved a little'), findsOneWidget);
    expect(nextEnabled(tester), isTrue);
  });

  group('first run', () {
    Future<SyncMeta> synced() async {
      final meta = SyncMeta(MemoryStringStore());
      await meta.setLastSyncedAt('test-user', _now);
      return meta;
    }

    testWidgets('an account without projects lands on /welcome once synced', (
      tester,
    ) async {
      final c = await pumpApp(tester, location: '/habits', meta: await synced());
      expect(location(c), '/welcome');
      expect(find.text('What do you want to finish?'), findsOneWidget);

      // "Finish later" goes to the app and keeps the draft.
      await type(tester, 'welcome-title', 'Write a song');
      await tap(tester, 'welcome-close');
      await tap(tester, 'confirm-dialog-ok');
      expect(location(c), '/projects');
      expect(store.draft('test-user')!.goalTitle, 'Write a song');
    });

    testWidgets('existing users with projects never see it', (tester) async {
      final c = await pumpApp(
        tester,
        location: '/habits',
        meta: await synced(),
        repo: InMemoryProjectRepository(
          seed: workBlock({1}, const ClockTime(8, 0), const ClockTime(9, 0)),
        ),
      );
      expect(location(c), '/habits');
    });

    testWidgets('not before the first sync, nor with the flag off', (
      tester,
    ) async {
      var c = await pumpApp(tester, location: '/habits');
      expect(location(c), '/habits');
      await tester.pumpWidget(const SizedBox());
      c = await pumpApp(
        tester,
        location: '/habits',
        meta: await synced(),
        flags: FeatureFlags.off,
      );
      expect(location(c), '/habits');
    });
  });

  testWidgets('"New project" offers the guided setup first', (tester) async {
    final c = await pumpApp(tester, location: '/projects');
    await tap(tester, 'empty-create-project');
    expect(find.byKey(const ValueKey('new-project-guided')), findsOneWidget);
    expect(find.byKey(const ValueKey('new-project-quick')), findsOneWidget);
    await tap(tester, 'new-project-guided');
    expect(find.text('A new project, set up in a few questions.'), findsOneWidget);

    await tap(tester, 'welcome-close');
    await tap(tester, 'confirm-dialog-ok');
    expect(location(c), '/projects');

    // The name-only path still works.
    await tap(tester, 'empty-create-project');
    await tap(tester, 'new-project-quick');
    expect(find.text('Project name'), findsOneWidget);
  });

  test('reminders do not ask again once the wizard asked', () async {
    Future<int> requestsWith({required bool handled}) async {
      final s = FakeNotificationScheduler();
      final repo = InMemoryProjectRepository(
        seed: workBlock({1, 2, 3, 4, 5, 6, 7}, const ClockTime(8, 0),
            const ClockTime(9, 0)),
      );
      final controller = ProjectNotificationsController(
        scheduler: s,
        data: repo.getData,
        settings: () => ProjectNotificationSettings.allOn,
        triggers: const Stream.empty(),
        now: () => _now,
        permissionHandled: () => handled,
      );
      await controller.start();
      await controller.idle;
      expect(s.calls.any((c) => c.startsWith('schedule')), isTrue);
      return s.permissionRequests;
    }

    // Existing users keep the old path: asked when the first reminder exists.
    expect(await requestsWith(handled: false), 1);
    expect(await requestsWith(handled: true), 0);
  });

  test('the store keeps drafts per account', () async {
    await store.saveDraft('a', const OnboardingDraft(goalTitle: 'A'));
    expect(store.draft('a')!.goalTitle, 'A');
    expect(store.draft('b'), isNull);
    await raw.put('draft:b', '{not json');
    expect(store.draft('b'), isNull);
  });
}
