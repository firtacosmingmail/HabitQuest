import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:habit_quest/core/router/app_router.dart';
import 'package:habit_quest/features/calendar/calendar_screen.dart';
import 'package:habit_quest/features/habit_details/habit_details_screen.dart';
import 'package:habit_quest/features/habits/habit_form_screen.dart';
import 'package:habit_quest/features/habits/habits_screen.dart';
import 'package:habit_quest/features/projects/ui/projects_screen.dart';
import 'package:habit_quest/features/today/today_screen.dart';

import 'helpers/test_app.dart';

String location(ProviderContainer c) =>
    c.read(routerProvider).routerDelegate.currentConfiguration.uri.toString();

void main() {
  testWidgets('shell shows Today, Week and Goals and switches between them',
      (tester) async {
    await pumpHabitQuestApp(tester, initialLocation: '/today');
    expect(find.byType(TodayScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    final bar = find.byType(NavigationBar);
    expect(find.descendant(of: bar, matching: find.text('Today')),
        findsOneWidget);
    expect(find.descendant(of: bar, matching: find.text('Habits')),
        findsNothing);
    expect(find.descendant(of: bar, matching: find.text('Quest')),
        findsNothing);

    await tester.tap(find.byKey(const ValueKey('tab-week')));
    await tester.pumpAndSettle();
    final week = tester.widget<CalendarScreen>(find.byType(CalendarScreen));
    expect(week.initialMode, CalendarMode.workSplit);

    await tester.tap(find.byKey(const ValueKey('tab-goals')));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectsScreen), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tab-today')));
    await tester.pumpAndSettle();
    expect(find.byType(TodayScreen), findsOneWidget);
  });

  testWidgets('All habits is stacked on the Today tab', (tester) async {
    final c = await pumpHabitQuestApp(tester, initialLocation: '/today');
    await tester.tap(find.byKey(const ValueKey('today-all-habits')));
    await tester.pumpAndSettle();
    expect(find.byType(HabitsScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(c.read(routerProvider).canPop(), isTrue);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(TodayScreen), findsOneWidget);
  });

  testWidgets('/week?view=month opens the month grid', (tester) async {
    await pumpHabitQuestApp(tester, initialLocation: '/week?view=month');
    final week = tester.widget<CalendarScreen>(find.byType(CalendarScreen));
    expect(week.initialMode, CalendarMode.month);
  });

  testWidgets('old /calendar, /quest and /quote links redirect',
      (tester) async {
    final c = await pumpHabitQuestApp(
      tester,
      initialLocation: '/calendar?view=workSplit&date=2027-01-05',
    );
    expect(location(c), '/week?view=workSplit&date=2027-01-05');
    expect(find.byType(CalendarScreen), findsOneWidget);

    c.read(routerProvider).go('/quest');
    await tester.pumpAndSettle();
    expect(location(c), '/today');

    c.read(routerProvider).go('/quote');
    await tester.pumpAndSettle();
    expect(location(c), '/today');
  });

  testWidgets('/habits/new opens the create form', (tester) async {
    final c = await pumpHabitQuestApp(tester);
    c.read(routerProvider).push('/habits/new');
    await tester.pumpAndSettle();
    final form = tester.widget<HabitFormScreen>(find.byType(HabitFormScreen));
    expect(form.habitId, isNull);
    expect(find.byType(NavigationBar), findsNothing); // full screen
  });

  testWidgets('/habits/:id and /habits/:id/edit resolve', (tester) async {
    final c = await pumpHabitQuestApp(tester);
    final router = c.read(routerProvider);

    router.push('/habits/abc');
    await tester.pumpAndSettle();
    expect(
      tester.widget<HabitDetailsScreen>(find.byType(HabitDetailsScreen)).habitId,
      'abc',
    );

    router.push('/habits/abc/edit');
    await tester.pumpAndSettle();
    expect(
      tester.widget<HabitFormScreen>(find.byType(HabitFormScreen)).habitId,
      'abc',
    );
  });

  testWidgets('unknown routes show a friendly page that leads home',
      (tester) async {
    final c = await pumpHabitQuestApp(tester, initialLocation: '/nowhere');
    expect(find.byKey(const ValueKey('route-not-found')), findsOneWidget);
    await tester.tap(find.text('Back to Today'));
    await tester.pumpAndSettle();
    expect(location(c), '/today');
    expect(find.byType(TodayScreen), findsOneWidget);
  });

  testWidgets('"/" redirects to /today', (tester) async {
    final c = await pumpHabitQuestApp(tester, initialLocation: '/');
    expect(location(c), '/today');
    expect(find.byType(TodayScreen), findsOneWidget);
    expect(GoRouter.of(tester.element(find.byType(TodayScreen))), isNotNull);
  });
}
