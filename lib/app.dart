import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/game/game_providers.dart';
import 'features/notifications/in_app_reminder.dart';
import 'features/quotes/quotes_providers.dart';

/// Root widget. Expects a [ProviderScope] above it that overrides
/// `habitRepositoryProvider`.
class HabitQuestApp extends ConsumerWidget {
  const HabitQuestApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The game layer is hidden (no levels, titles, confetti or Quest tab),
    // but the engine still starts at launch so it hears every check-in and
    // keeps the synced XP ledger up to date.
    ref.watch(gameEngineProvider);
    // Keep the signed-in user id eagerly up to date: a sign-in can land
    // directly on a screen that reads it (Saved quotes), which must not
    // recompute it, and invalidate the quote providers, in the middle of
    // its own build.
    ref.listen(quotesUserIdProvider, (_, _) {});
    return MaterialApp.router(
      title: 'Perseveo',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      routerConfig: ref.watch(routerProvider),
      scaffoldMessengerKey: appScaffoldMessengerKey,
      // Status bar icons that contrast with the theme on screens without an
      // app bar too (the app bars follow AppBarTheme.systemOverlayStyle).
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.statusBarStyle(Theme.of(context).brightness),
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}
