import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/config/feature_flags.dart';
import 'package:habit_quest/data/models/habit.dart';
import 'package:habit_quest/data/models/habit_schedule.dart';
import 'package:habit_quest/data/repositories/in_memory_habit_repository.dart';
import 'package:habit_quest/domain/providers.dart';
import 'package:habit_quest/features/goal_habits/goal_habits_providers.dart';
import 'package:habit_quest/features/habits/habit_form_screen.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/models/goal.dart';
import 'package:habit_quest/features/projects/projects_providers.dart';
import 'package:habit_quest/features/projects/ui/new_goal_wizard_screen.dart';

import '../../helpers/test_app.dart';
import '../projects/helpers.dart';

/// Wednesday 18 Nov 2026, 09:00.
DateTime clock() => DateTime(2026, 11, 18, 9);

Finder key(String k) => find.byKey(ValueKey(k));

Habit habit(String id, String name, {String? goalId, bool archived = false}) =>
    Habit(
      id: id,
      name: name,
      emoji: '🎯',
      colorValue: 0xFF4361EE,
      schedule: const DailySchedule(),
      createdAt: DateTime(2026, 11, 1, 8),
      startDate: DateTime(2026, 11, 1),
      archived: archived,
      goalId: goalId,
    );

void main() {
  Future<ProviderContainer> pump(
    WidgetTester tester, {
    required String at,
    FeatureFlags flags = FeatureFlags.all,
    List<Habit> habits = const [],
  }) async {
    tester.view.physicalSize = const Size(412, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = InMemoryHabitRepository();
    for (final h in habits) {
      await repo.saveHabit(h);
    }
    return pumpHabitQuestApp(
      tester,
      repository: repo,
      projectRepository: InMemoryProjectRepository(
        seed: ProjectRecords(
          projects: [project('p1', name: 'Content business')],
          goals: [
            goal('g1', title: '5 videos', deadline: DateTime(2026, 12, 31)),
            goal('g2', title: 'Launch shop', deadline: DateTime(2026, 12, 31)),
          ],
        ),
      ),
      clock: clock,
      initialLocation: at,
      overrides: [featureFlagsProvider.overrideWithValue(flags)],
    );
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  group('goal editor', () {
    testWidgets('flag on: "Habits for this goal" replaces consistent actions', (
      tester,
    ) async {
      await pump(
        tester,
        at: '/projects/p1/goals/g1',
        habits: [
          habit('h1', 'Film one clip', goalId: 'g1'),
          habit('h2', 'Old idea', goalId: 'g1', archived: true),
          habit('h3', 'Other goal habit', goalId: 'g2'),
          habit('h4', 'Water'),
        ],
      );
      expect(key('goal-habits-section'), findsOneWidget);
      expect(find.text('Habits for this goal'), findsOneWidget);
      expect(find.text('Consistent actions'), findsNothing);
      expect(key('goal-habit-h1'), findsOneWidget);
      expect(key('goal-habit-h2'), findsOneWidget); // archived, still shown
      expect(find.textContaining('Archived'), findsOneWidget);
      expect(key('goal-habit-h3'), findsNothing);
      expect(key('goal-habit-h4'), findsNothing);
    });

    testWidgets('flag off: the consistent actions stay', (tester) async {
      await pump(
        tester,
        at: '/projects/p1/goals/g1',
        flags: FeatureFlags.off,
        habits: [habit('h1', 'Film one clip', goalId: 'g1')],
      );
      expect(key('goal-habits-section'), findsNothing);
      expect(find.text('Consistent actions'), findsOneWidget);
    });

    testWidgets('"Add a habit" opens the habit form with the goal pre-filled', (
      tester,
    ) async {
      final c = await pump(tester, at: '/projects/p1/goals/g1');
      await tap(tester, key('add-goal-habit'));
      expect(find.byType(HabitFormScreen), findsOneWidget);
      expect(find.text('5 videos · Content business'), findsOneWidget);
      await tester.enterText(key('habit-name'), 'Edit a short');
      await tap(tester, key('save-habit'));
      final saved = c.read(habitRepositoryProvider).getHabits().single;
      expect(saved.name, 'Edit a short');
      expect(saved.goalId, 'g1');
      expect(saved.schedule, const DailySchedule());
      // Back on the editor, the new habit is listed.
      expect(key('goal-habit-${saved.id}'), findsOneWidget);
    });

    testWidgets('a habit can be unlinked from its goal in the form', (
      tester,
    ) async {
      final c = await pump(
        tester,
        at: '/habits/h1/edit',
        habits: [habit('h1', 'Film one clip', goalId: 'g1')],
      );
      await tap(tester, key('habit-goal'));
      await tester.tap(find.text('Not linked to a goal').last);
      await tester.pumpAndSettle();
      await tap(tester, key('save-habit'));
      expect(c.read(habitRepositoryProvider).getHabit('h1')!.goalId, isNull);
    });

    testWidgets('deleting the goal archives its habits, never deletes them', (
      tester,
    ) async {
      final c = await pump(
        tester,
        at: '/projects/p1',
        habits: [
          habit('h1', 'Film one clip', goalId: 'g1'),
          habit('h4', 'Water'),
        ],
      );
      c.read(goalHabitsArchiverProvider).start(c.read(projectChangesProvider));
      await c.read(projectServiceProvider).deleteGoal('g1');
      await tester.pumpAndSettle();
      await c.read(goalHabitsArchiverProvider).idle;
      final repo = c.read(habitRepositoryProvider);
      expect(repo.getHabit('h1')!.archived, isTrue);
      expect(repo.getHabit('h1')!.isDeleted, isFalse);
      expect(repo.getHabit('h4')!.archived, isFalse);
    });

    testWidgets('finishing the goal archives its habits', (tester) async {
      final c = await pump(
        tester,
        at: '/projects/p1',
        habits: [
          habit('h1', 'Film one clip', goalId: 'g1'),
          habit('h3', 'Other goal habit', goalId: 'g2'),
        ],
      );
      c.read(goalHabitsArchiverProvider).start(c.read(projectChangesProvider));
      await c.read(projectServiceProvider).setGoalStatus('g1', GoalStatus.done);
      await tester.pumpAndSettle();
      await c.read(goalHabitsArchiverProvider).idle;
      final repo = c.read(habitRepositoryProvider);
      expect(repo.getHabit('h1')!.archived, isTrue);
      expect(repo.getHabit('h3')!.archived, isFalse);
    });
  });

  group('new-goal wizard', () {
    testWidgets('flag on: step 4 adds habits with the habit form; they are '
        'created linked to the new goal', (tester) async {
      final c = await pump(tester, at: '/projects/p1');
      await tap(tester, key('new-goal-fab'));
      expect(find.byType(NewGoalWizardScreen), findsOneWidget);
      await tester.enterText(key('wizard-title'), '10 videos');
      await tester.pumpAndSettle();
      await tap(tester, key('wizard-next'));
      await tap(tester, key('wizard-deadline-1w'));
      await tap(tester, key('wizard-next'));
      await tap(tester, key('wizard-next')); // skip the plan
      expect(find.text('Habits for this goal'), findsWidgets);

      await tap(tester, key('wizard-add-habit'));
      expect(find.byType(HabitFormScreen), findsOneWidget);
      expect(find.text('Habit for this goal'), findsOneWidget);
      expect(key('habit-goal-fixed'), findsOneWidget);
      expect(find.text('10 videos'), findsOneWidget);
      await tester.enterText(key('habit-name'), 'Script a video');
      await tap(tester, key('save-habit'));
      expect(find.byType(NewGoalWizardScreen), findsOneWidget);
      expect(key('wizard-habit-0'), findsOneWidget);
      // Nothing saved before "Create goal".
      expect(c.read(habitRepositoryProvider).getHabits(), isEmpty);
      expect(find.textContaining('1 habit'), findsOneWidget);

      await tap(tester, key('wizard-finish')); // Create goal
      final g = c
          .read(projectServiceProvider)
          .data
          .goals
          .singleWhere((g) => g.title == '10 videos');
      final h = c.read(habitRepositoryProvider).getHabits().single;
      expect(h.name, 'Script a video');
      expect(h.goalId, g.id);
      expect(
        c.read(projectServiceProvider).data.consistentActionsOf(g.id),
        isEmpty,
      );
    });

    testWidgets('flag off: step 4 is still consistent actions', (tester) async {
      await pump(tester, at: '/projects/p1', flags: FeatureFlags.off);
      await tap(tester, key('new-goal-fab'));
      await tester.enterText(key('wizard-title'), '10 videos');
      await tester.pumpAndSettle();
      await tap(tester, key('wizard-next'));
      await tap(tester, key('wizard-deadline-1w'));
      await tap(tester, key('wizard-next'));
      await tap(tester, key('wizard-next'));
      expect(key('wizard-add-habit'), findsNothing);
      expect(key('wizard-action-new'), findsOneWidget);
    });
  });

  group('habits tab', () {
    testWidgets('flag on: grouped by goal, unlinked habits last and visible', (
      tester,
    ) async {
      await pump(
        tester,
        at: '/habits',
        habits: [
          habit('h1', 'Film one clip', goalId: 'g1'),
          habit('h4', 'Water'),
          habit('h5', 'Orphan', goalId: 'gone'),
        ],
      );
      expect(key('habit-group-g1'), findsOneWidget);
      expect(key('habit-group-none'), findsOneWidget);
      expect(find.text('Not linked to a goal'), findsOneWidget);
      expect(find.text('Water'), findsOneWidget);
      expect(find.text('Orphan'), findsOneWidget);
      final g1 = tester.getTopLeft(key('habit-group-g1')).dy;
      final none = tester.getTopLeft(key('habit-group-none')).dy;
      expect(g1, lessThan(none));
      expect(tester.getTopLeft(find.text('Water')).dy, greaterThan(none));
    });

    testWidgets('no linked habits: the list looks as before (no groups)', (
      tester,
    ) async {
      await pump(tester, at: '/habits', habits: [habit('h4', 'Water')]);
      expect(key('habit-group-none'), findsNothing);
      expect(find.text('Water'), findsOneWidget);
    });

    testWidgets('flag off: no groups, every habit shown', (tester) async {
      await pump(
        tester,
        at: '/habits',
        flags: FeatureFlags.off,
        habits: [
          habit('h1', 'Film one clip', goalId: 'g1'),
          habit('h4', 'Water'),
        ],
      );
      expect(key('habit-group-g1'), findsNothing);
      expect(find.text('Film one clip'), findsOneWidget);
      expect(find.text('Water'), findsOneWidget);
    });
  });
}
