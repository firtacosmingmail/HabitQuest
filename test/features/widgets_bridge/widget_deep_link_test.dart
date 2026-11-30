// Widget deep links delivered the way the engine does (Android `onNewIntent`,
// iOS `openURL`). The Daily quote widget is retired but may still be on a
// home screen: its `perseveo://quotes` link must stay harmless and open the
// Today tab, never the Quotes screen, and must not be replayed after a
// background / launcher start (the old replay bug on Android 12+).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/router/app_router.dart';
import 'package:habit_quest/core/router/app_routes.dart';
import 'package:habit_quest/features/quotes/quotes_screen.dart';
import 'package:habit_quest/features/today/today_screen.dart';
import 'package:habit_quest/features/widgets_bridge/widget_constants.dart';

import '../../helpers/test_app.dart';

/// Delivers [link] the way the engine does for a platform deep link
/// (Android `onNewIntent`, iOS `openURL`).
Future<void> openPlatformLink(WidgetTester tester, String link) async {
  final message = SystemChannels.navigation.codec.encodeMethodCall(
    MethodCall('pushRouteInformation', {'location': link, 'state': null}),
  );
  await tester.binding.defaultBinaryMessenger
      .handlePlatformMessage('flutter/navigation', message, (_) {});
  await tester.pumpAndSettle();
}

/// The app goes to the background and comes back (launcher start that
/// resumes the same activity).
Future<void> backgroundAndResume(WidgetTester tester) async {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the retired quote widget link opens Today; a later launch '
      'stays there', (tester) async {
    final c = await pumpHabitQuestApp(tester, initialLocation: '/week');
    final router = c.read(routerProvider);

    await openPlatformLink(tester, WidgetConstants.quotesUri);
    expect(find.byType(QuotesScreen), findsNothing);
    expect(find.byType(TodayScreen), findsOneWidget);
    expect(router.state.uri.path, AppRoutes.today);

    await backgroundAndResume(tester);
    expect(find.byType(QuotesScreen), findsNothing);
    expect(router.state.uri.path, AppRoutes.today);
  });

  testWidgets('cold start from the retired quote widget lands on Today',
      (tester) async {
    final c = await pumpHabitQuestApp(
      tester,
      initialLocation: WidgetConstants.quotesUri,
    );
    final router = c.read(routerProvider);
    expect(find.byType(TodayScreen), findsOneWidget);
    expect(router.state.uri.path, AppRoutes.today);
    expect(router.canPop(), isFalse);
  });

  testWidgets('"Open Perseveo" lands on Today', (tester) async {
    final c = await pumpHabitQuestApp(tester, initialLocation: '/projects');
    await openPlatformLink(tester, WidgetConstants.openUri);
    expect(c.read(routerProvider).state.uri.path, AppRoutes.today);
    expect(find.byType(TodayScreen), findsOneWidget);
  });
}
