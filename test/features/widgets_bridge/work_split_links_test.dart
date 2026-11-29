import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/router/app_router.dart';
import 'package:habit_quest/core/router/app_routes.dart';
import 'package:habit_quest/features/calendar/calendar_screen.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/ui/project_details_screen.dart';
import 'package:habit_quest/features/projects/ui/projects_screen.dart';
import 'package:habit_quest/features/projects/ui/work_split_view.dart';
import 'package:habit_quest/features/widgets_bridge/widget_constants.dart';
import 'package:habit_quest/features/widgets_bridge/widget_links.dart';

import '../../helpers/test_app.dart';
import '../projects/helpers.dart';
import 'widget_deep_link_test.dart' show openPlatformLink;

String? loc(String link) => widgetDeepLinkLocation(Uri.parse(link));

void main() {
  group('URI builders', () {
    test('work split and project links', () {
      expect(WidgetConstants.workSplitUri('2026-11-29'),
          'perseveo://calendar/work-split?date=2026-11-29');
      expect(WidgetConstants.projectUri('6f1c-1'), 'perseveo://projects/6f1c-1');
    });
  });

  group('widgetDeepLinkLocation', () {
    test('calendar work split with a date', () {
      expect(loc('perseveo://calendar/work-split?date=2026-12-09'),
          '/calendar?view=workSplit&date=2026-12-09');
      expect(loc(WidgetConstants.workSplitUri('2027-01-01')),
          AppRoutes.calendarWorkSplit('2027-01-01'));
    });

    test('calendar work split without or with a bad date: today', () {
      expect(loc('perseveo://calendar/work-split'), '/calendar?view=workSplit');
      for (final bad in ['2026-02-30', '2026-1-5', 'tomorrow', '']) {
        expect(loc('perseveo://calendar/work-split?date=$bad'),
            '/calendar?view=workSplit',
            reason: bad);
      }
    });

    test('project link', () {
      expect(loc('perseveo://projects/abc-123'), '/projects/abc-123');
      expect(loc(WidgetConstants.projectUri('abc-123')), '/projects/abc-123');
      expect(loc('perseveo://projects'), AppRoutes.projects);
      expect(loc('perseveo://projects/'), AppRoutes.projects);
    });

    test('in-app locations are not widget links', () {
      expect(loc('/calendar?view=workSplit&date=2026-12-09'), isNull);
      expect(loc('/projects/abc'), isNull);
      expect(loc('https://example.com/projects/abc'), isNull);
    });

    test('parseWidgetDate is strict', () {
      expect(parseWidgetDate('2026-11-29'), DateTime(2026, 11, 29));
      expect(parseWidgetDate('2026-13-01'), isNull);
      expect(parseWidgetDate(null), isNull);
    });
  });

  group('in the app', () {
    testWidgets('the work split link opens the Calendar on the Work split '
        'week of the date', (tester) async {
      final c = await pumpHabitQuestApp(
        tester,
        clock: () => DateTime(2026, 11, 29, 9),
      );
      final router = c.read(routerProvider);
      await openPlatformLink(
          tester, WidgetConstants.workSplitUri('2026-12-09'));
      expect(find.byType(CalendarScreen), findsOneWidget);
      expect(find.byType(WorkSplitView), findsOneWidget);
      expect(router.state.uri.path, AppRoutes.calendar);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('work-split-week-title')))
            .data,
        weekLabel(DateTime(2026, 12, 7)),
      );

      // Another day: the screen follows the new link.
      await openPlatformLink(
          tester, WidgetConstants.workSplitUri('2026-11-24'));
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('work-split-week-title')))
            .data,
        weekLabel(DateTime(2026, 11, 23)),
      );
    });

    testWidgets('the project link opens the project above the Projects list',
        (tester) async {
      final c = await pumpHabitQuestApp(
        tester,
        clock: () => DateTime(2026, 11, 29, 9),
        projectRepository: InMemoryProjectRepository(
          seed: ProjectRecords(projects: [project('p1', name: 'Book')]),
        ),
      );
      final router = c.read(routerProvider);
      await openPlatformLink(tester, WidgetConstants.projectUri('p1'));
      expect(find.byType(ProjectDetailsScreen), findsOneWidget);
      expect(router.state.uri.path, '/projects/p1');
      expect(router.canPop(), isTrue);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ProjectsScreen), findsOneWidget);
    });
  });
}
