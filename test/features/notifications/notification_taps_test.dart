import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/app.dart';
import 'package:habit_quest/core/config/feature_flags.dart';
import 'package:habit_quest/core/router/app_router.dart';
import 'package:habit_quest/core/router/app_routes.dart';
import 'package:habit_quest/features/notifications/notification_taps.dart';
import 'package:habit_quest/features/notifications/notifications_bootstrap.dart';
import 'package:habit_quest/features/notifications/notifications_providers.dart';
import 'package:habit_quest/features/notifications/scheduler/fake_notification_scheduler.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/widgets_bridge/widget_links.dart';

import '../../helpers/test_app.dart';
import '../focus/focus_test_helpers.dart';

String? at(String? payload, {String? action, bool focusTimer = true}) =>
    notificationTapLocation(
      NotificationTap(payload: payload, actionId: action),
      focusTimer: focusTimer,
    );

void main() {
  group('notificationTapLocation', () {
    test('a session start (tap or Start focus) starts focus on that block '
        'and date', () {
      final payload = sessionStartPayload('p1', 'b1', DateTime(2026, 1, 5));
      expect(payload, 'project:p1|b1|2026-01-05');
      final expected = AppRoutes.focusStart('b1', '2026-01-05');
      expect(expected, '/focus/start?block=b1&date=2026-01-05');
      expect(at(payload), expected);
      expect(at(payload, action: kStartFocusActionId), expected);
    });

    test('the lead and the other Projects notifications open the project', () {
      expect(at('project:p1'), AppRoutes.projectDetails('p1'));
      expect(
        at('project:p1', action: kStartFocusActionId),
        AppRoutes.projectDetails('p1'),
      );
      // A malformed session part falls back to the project.
      expect(at('project:p1|b1|2026-02-30'), AppRoutes.projectDetails('p1'));
      expect(at('project:p1||2026-01-05'), AppRoutes.projectDetails('p1'));
      expect(at('project:'), isNull);
    });

    test('"Block done" opens /focus', () {
      expect(at('focus:s1'), AppRoutes.focus);
    });

    test('habit reminders and empty payloads keep today\'s behaviour', () {
      expect(at('habit-123'), isNull);
      expect(at(''), isNull);
      expect(at(null), isNull);
    });

    test('flag off: no navigation at all', () {
      for (final p in ['project:p1|b1|2026-01-05', 'project:p1', 'focus:s1']) {
        expect(at(p, focusTimer: false), isNull);
      }
    });
  });

  group('NotificationTapHub', () {
    test('keeps the launching tap until a listener is set', () {
      final hub = NotificationTapHub();
      const launch = NotificationTap(payload: 'focus:s1');
      hub.add(launch);
      final got = <NotificationTap>[];
      hub.listen(got.add);
      expect(got, [launch]);
      hub.add(const NotificationTap(payload: 'project:p1'));
      expect(got, hasLength(2));
      hub.cancel();
      hub.add(const NotificationTap(payload: 'project:p2'));
      expect(got, hasLength(2));
    });
  });

  group('perseveo://focus links', () {
    String? loc(String link) => widgetDeepLinkLocation(Uri.parse(link));

    test('start with a block and date', () {
      expect(
        loc('perseveo://focus/start?block=b1&date=2026-01-05'),
        AppRoutes.focusStart('b1', '2026-01-05'),
      );
      expect(
        loc('perseveo://focus/start?block=b1'),
        AppRoutes.focusStart('b1'),
      );
      expect(
        loc('perseveo://focus/start?block=b1&date=2026-02-30'),
        AppRoutes.focusStart('b1'),
      );
    });

    test('anything else under focus opens /focus', () {
      expect(loc('perseveo://focus'), AppRoutes.focus);
      expect(loc('perseveo://focus/start'), AppRoutes.focus);
    });
  });

  group('NotificationsBootstrap routes taps', () {
    Future<(ProviderContainer, NotificationTapHub)> pump(
      WidgetTester tester,
      FeatureFlags flags,
    ) async {
      final clock = FakeClock(focusMonday);
      final container = await pumpHabitQuestApp(
        tester,
        projectRepository: InMemoryProjectRepository(seed: focusSeed()),
        clock: clock.call,
        overrides: [
          featureFlagsProvider.overrideWithValue(flags),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
        ],
      );
      final hub = container.read(notificationTapsProvider);
      // A tap that launched the app arrives before the bootstrap listens.
      hub.add(
        NotificationTap(
          payload: sessionStartPayload('p1', 'b1', DateTime(2026, 1, 5)),
          actionId: kStartFocusActionId,
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const NotificationsBootstrap(child: HabitQuestApp()),
        ),
      );
      await tester.pumpAndSettle();
      return (container, hub);
    }

    testWidgets('Start focus opens /focus/start for that block and date', (
      tester,
    ) async {
      final (c, hub) = await pump(tester, FeatureFlags.all);
      final router = c.read(routerProvider);
      expect(router.state.uri.path, AppRoutes.focusStartPath);
      expect(router.state.uri.queryParameters, {
        'block': 'b1',
        'date': '2026-01-05',
      });
      expect(find.byKey(const ValueKey('focus-label')), findsOneWidget);

      hub.add(const NotificationTap(payload: 'project:p1'));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, AppRoutes.projectDetails('p1'));
    });

    testWidgets('flag off: taps change nothing', (tester) async {
      final (c, _) = await pump(tester, FeatureFlags.off);
      expect(c.read(routerProvider).state.uri.path, AppRoutes.habits);
    });
  });
}
