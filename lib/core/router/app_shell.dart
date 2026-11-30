import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../domain/providers.dart';
import '../../features/projects/ui/missed_block_sheet.dart';
import '../../features/onboarding/onboarding_providers.dart';
import 'app_routes.dart';

/// Bottom-navigation shell for the Habits / Projects / Calendar / Quest tabs.
///
/// App-wide overlays (e.g. game celebrations) can be added around the
/// [navigationShell] here.
class AppShell extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;

  const AppShell({super.key, required this.navigationShell});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Roll "today" over when the app comes back after midnight, and offer
    // the missed-block sheet on each open (FeatureFlags.missedBlock).
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.invalidate(todayProvider);
        _offerMissedBlocks();
      },
    );
    // First run (FeatureFlags.onboarding): an account without projects
    // goes to the onboarding wizard once it has synced.
    ref.listenManual<bool>(onboardingNeededProvider, (_, needed) {
      if (!needed) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(onboardingNeededProvider)) {
          GoRouter.of(context).go(AppRoutes.welcome);
        }
      });
    }, fireImmediately: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerMissedBlocks());
  }

  void _offerMissedBlocks() {
    if (mounted) offerMissedBlocks(context, ref);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _onTap(int index) => widget.navigationShell.goBranch(
    index,
    initialLocation: index == widget.navigationShell.currentIndex,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: widget.navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.navigationShell.currentIndex,
        onDestinationSelected: _onTap,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.check_circle_outline_rounded),
            selectedIcon: Icon(Icons.check_circle_rounded),
            label: 'Habits',
          ),
          NavigationDestination(
            icon: Icon(Icons.rocket_launch_outlined),
            selectedIcon: Icon(Icons.rocket_launch_rounded),
            label: 'Projects',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month_rounded),
            label: 'Calendar',
          ),
          NavigationDestination(
            icon: Icon(Icons.emoji_events_outlined),
            selectedIcon: Icon(Icons.emoji_events_rounded),
            label: 'Quest',
          ),
        ],
      ),
    );
  }
}
