import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/features/game/game_providers.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/models/plan_task.dart';
import 'package:habit_quest/features/projects/models/goal.dart';

import '../../helpers/test_app.dart';
import 'helpers.dart';

/// Wednesday 18 Nov 2026, 09:00.
DateTime clock() => DateTime(2026, 11, 18, 9);

Finder key(String k) => find.byKey(ValueKey(k));

/// p1 "Content": goal t1 "5 videos" (in progress, due 30 Nov), plan task
/// k1 (open, due today), project time block a1 Mon–Fri 10:00–13:00.
InMemoryProjectRepository seededRepo() => InMemoryProjectRepository(
  seed: ProjectRecords(
    projects: [project('p1', name: 'Content')],
    goals: [
      goal(
        't1',
        title: '5 videos',
        deadline: DateTime(2026, 11, 30),
        status: GoalStatus.inProgress,
      ),
    ],
    planTasks: [
      PlanTask(
        id: 'k1',
        goalId: 't1',
        title: 'Write script 1',
        deliveryDate: DateTime(2026, 11, 18),
        createdAt: createdOn(2026, 11, 1),
      ),
    ],
    timeBlocks: [weekly('a1', days: monFri, created: createdOn(2026, 11, 1))],
  ),
);

Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration max = const Duration(seconds: 6),
}) async {
  var waited = Duration.zero;
  while (finder.evaluate().isEmpty && waited < max) {
    await tester.pump(const Duration(milliseconds: 100));
    waited += const Duration(milliseconds: 100);
  }
}

/// Scrolls [f] into view, taps it and settles.
Future<void> tapVisible(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Nothing of the hidden game layer is on screen.
void expectNoGameUi() {
  expect(find.textContaining('XP'), findsNothing);
  expect(key('xp-float'), findsNothing);
  expect(key('achievement-toast'), findsNothing);
  expect(find.textContaining('Level'), findsNothing);
}

// The game layer is hidden (implementation plan phase 4, option 1): no XP
// floats, level-ups, confetti or achievement toasts. The engine keeps
// running, so the synced XP ledger still follows every action.
void main() {
  Future<ProviderContainer> pump(
    WidgetTester tester, {
    required String location,
  }) {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return pumpHabitQuestApp(
      tester,
      projectRepository: seededRepo(),
      clock: clock,
      initialLocation: location,
      // No missed-block sheet over the past sessions.
      overrides: [flagsOffOverride],
    );
  }

  testWidgets('project details: attending a session earns 15 XP silently', (
    tester,
  ) async {
    final c = await pump(tester, location: '/projects/p1');
    await tapVisible(tester, key('attend-a1|2026-11-17'));
    expectNoGameUi();
    expect(c.read(gameProfileProvider).xp, 15);

    // Un-attending takes it back.
    await tapVisible(tester, key('attend-a1|2026-11-17'));
    expect(c.read(gameProfileProvider).xp, 0);
  });

  testWidgets('project details: goal done earns 50 XP and the achievements, '
      'with no toast', (tester) async {
    final c = await pump(tester, location: '/projects/p1');
    await tester.tap(key('status-chip-t1'));
    await tester.pumpAndSettle();
    await tapVisible(tester, key('status-option-done').last);
    expectNoGameUi();
    expect(find.text('Bullseye'), findsNothing);
    expect(find.text('Mission Complete'), findsNothing);
    final profile = c.read(gameProfileProvider);
    expect(profile.xp, 50);
    expect(profile.unlockedAchievements, isNotEmpty);
  });

  testWidgets('goal editor: finishing a plan task earns 10 XP silently', (
    tester,
  ) async {
    final c = await pump(tester, location: '/projects/p1/goals/t1');
    await tapVisible(tester, key('plan-task-done-k1'));
    expectNoGameUi();
    expect(c.read(gameProfileProvider).xp, 10);
  });

  testWidgets('Today: ticking off the task due earns 10 XP silently', (
    tester,
  ) async {
    final c = await pump(tester, location: '/today');
    expect(key('today-task-k1'), findsOneWidget);
    await tapVisible(tester, key('today-task-done-k1'));
    expectNoGameUi();
    expect(key('today-task-k1'), findsNothing);
    expect(c.read(gameProfileProvider).xp, 10);
  });

  testWidgets('Week session sheet: attending earns 15 XP silently', (
    tester,
  ) async {
    final c = await pump(tester, location: '/week');
    final block = key('session-block-a1|2026-11-16');
    await tester.ensureVisible(block);
    await tester.pumpAndSettle();
    await tester.tap(block);
    await tester.pumpAndSettle();
    expect(key('session-sheet'), findsOneWidget);

    await tester.tap(key('session-sheet-attend'));
    await tester.pumpAndSettle();
    expectNoGameUi();
    expect(c.read(gameProfileProvider).xp, 15);
  });
}
