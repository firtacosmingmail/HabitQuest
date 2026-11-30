import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/data/repositories/in_memory_habit_repository.dart';
import 'package:habit_quest/features/focus/ui/focus_screen.dart';
import 'package:habit_quest/features/game/game_providers.dart';
import 'package:habit_quest/features/habits/habits_screen.dart';
import 'package:habit_quest/features/notifications/notifications_providers.dart';
import 'package:habit_quest/features/notifications/scheduler/fake_notification_scheduler.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/models/goal.dart';
import 'package:habit_quest/features/projects/models/plan_task.dart';
import 'package:habit_quest/features/projects/ui/goal_editor_screen.dart';
import 'package:habit_quest/features/today/today_screen.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_app.dart';
import '../projects/helpers.dart';

/// Wednesday 18 Nov 2026, 09:00.
DateTime clock() => DateTime(2026, 11, 18, 9);

Finder key(String k) => find.byKey(ValueKey(k));

/// p1 "Content": active goal g1 "Videos" with plan task k1 due today and
/// block a1 on Wednesdays 10:00–12:00 (from today, so nothing was missed);
/// p3 "Garden": goal g3 already done.
InMemoryProjectRepository seededRepo() => InMemoryProjectRepository(
  seed: ProjectRecords(
    projects: [project('p1', name: 'Content'), project('p3', name: 'Garden')],
    goals: [
      goal('g1', title: 'Videos', deadline: d(2026, 12, 31)),
      goal(
        'g3',
        projectId: 'p3',
        title: 'Lawn',
        deadline: d(2026, 12, 31),
        status: GoalStatus.done,
      ),
    ],
    planTasks: [
      PlanTask(
        id: 'k1',
        goalId: 'g1',
        title: 'Write script 1',
        deliveryDate: d(2026, 11, 18),
        createdAt: createdOn(2026, 11, 1),
      ),
    ],
    timeBlocks: [
      weekly(
        'a1',
        label: 'Record',
        days: {3},
        start: '10:00',
        end: '12:00',
        startDate: d(2026, 11, 18),
      ),
    ],
  ),
);

InMemoryHabitRepository habits() => InMemoryHabitRepository(
  habits: [
    habit(id: 'free', name: 'Stretch'),
    habit(id: 'video', name: 'Edit 10 min').copyWith(goalId: () => 'g1'),
    habit(id: 'lawn', name: 'Mow').copyWith(goalId: () => 'g3'),
  ],
);

void main() {
  Future<ProviderContainer> pump(
    WidgetTester tester, {
    InMemoryProjectRepository? projects,
  }) {
    tester.view.physicalSize = const Size(420, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return pumpHabitQuestApp(
      tester,
      repository: habits(),
      projectRepository: projects ?? seededRepo(),
      clock: clock,
      initialLocation: '/today',
      overrides: [
        notificationSchedulerProvider.overrideWithValue(
          FakeNotificationScheduler(),
        ),
      ],
    );
  }

  testWidgets('next block with Start focus, tasks due, habits of the active '
      'goal then "Not linked to a goal"', (tester) async {
    await pump(tester);
    expect(find.byType(TodayScreen), findsOneWidget);
    expect(find.text('Good morning ☀️'), findsOneWidget);

    // Next block.
    expect(key('today-next-block-a1|2026-11-18'), findsOneWidget);
    expect(find.text('Record · Content'), findsOneWidget);
    expect(key('start-focus-a1|2026-11-18'), findsOneWidget);

    // Task due today.
    expect(key('today-task-k1'), findsOneWidget);
    expect(find.text('Write script 1'), findsOneWidget);

    // Habits: the active goal's group, then the unlinked one; the finished
    // goal's habit is left to All habits.
    expect(key('today-habit-group-g1'), findsOneWidget);
    expect(key('today-habit-group-none'), findsOneWidget);
    expect(find.text('Not linked to a goal'), findsOneWidget);
    expect(
      tester.getTopLeft(key('today-habit-group-g1')).dy,
      lessThan(tester.getTopLeft(key('today-habit-group-none')).dy),
    );
    expect(key('habit-card-video'), findsOneWidget);
    expect(key('habit-card-free'), findsOneWidget);
    expect(key('habit-card-lawn'), findsNothing);
    expect(find.text('0/2 done'), findsOneWidget);

    // No game UI.
    expect(find.textContaining('XP'), findsNothing);
    expect(find.textContaining('Level'), findsNothing);
  });

  testWidgets('Start focus opens the focus timer on that block', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(key('start-focus-a1|2026-11-18'));
    await tester.pumpAndSettle();
    expect(find.byType(FocusScreen), findsOneWidget);
  });

  testWidgets('ticking a task off and checking a habit in', (tester) async {
    await pump(tester);
    await tester.tap(key('today-task-done-k1'));
    await tester.pumpAndSettle();
    expect(key('today-task-k1'), findsNothing);

    await tester.tap(key('checkin-video'));
    await tester.pumpAndSettle();
    expect(find.text('1/2 done'), findsOneWidget);
  });

  testWidgets('a task opens its goal; All habits lists every habit', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Write script 1'));
    await tester.pumpAndSettle();
    expect(find.byType(GoalEditorScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.ensureVisible(key('today-all-habits'));
    await tester.tap(key('today-all-habits'));
    await tester.pumpAndSettle();
    expect(find.byType(HabitsScreen), findsOneWidget);
    expect(key('habit-card-lawn'), findsOneWidget);
  });

  testWidgets('nothing planned: a way to plan a block', (tester) async {
    await pump(tester, projects: InMemoryProjectRepository());
    expect(key('today-no-block'), findsOneWidget);
    expect(find.text('No goal yet'), findsOneWidget);
    // Without goals every habit is unlinked: one plain list, no group label.
    expect(key('today-habit-group-none'), findsNothing);
    expect(key('habit-card-free'), findsOneWidget);
  });

  testWidgets('the game engine still runs behind Today', (tester) async {
    final c = await pump(tester);
    await tester.tap(key('checkin-free'));
    await tester.pumpAndSettle();
    expect(c.read(gameProfileProvider).xp, greaterThan(0));
  });
}
