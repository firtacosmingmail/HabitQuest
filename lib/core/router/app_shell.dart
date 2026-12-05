import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../domain/providers.dart';
import '../../features/projects/ui/missed_block_sheet.dart';
import '../../features/onboarding/onboarding_providers.dart';
import 'app_routes.dart';

/// Bottom-navigation shell for the Today / Week / Goals tabs.
///
/// App-wide overlays can be added around the [navigationShell] here.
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
    // the missed-block sheet on each open and each return to the
    // foreground (FeatureFlags.missedBlock).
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
    _offerMissedBlocks();
  }

  GoRouter? _router;

  /// Set while missed sessions wait for the tabs to be on top again (the
  /// app came back on /focus or a wizard pushed over the tabs).
  bool _offerWhenOnTop = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (!identical(router, _router)) {
      _router?.routerDelegate.removeListener(_onRouteChanged);
      _router = router?..routerDelegate.addListener(_onRouteChanged);
    }
  }

  void _onRouteChanged() {
    if (_offerWhenOnTop) _offerMissedBlocks();
  }

  /// After the current frame, so the route stack has settled (a resume
  /// can come with a notification tap that opens /focus).
  void _offerMissedBlocks() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final done = await offerMissedBlocks(context, ref);
      _offerWhenOnTop = !done;
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_onRouteChanged);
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
            key: ValueKey('tab-today'),
            icon: Icon(Icons.wb_sunny_outlined),
            selectedIcon: Icon(Icons.wb_sunny_rounded),
            label: 'Today',
          ),
          NavigationDestination(
            key: ValueKey('tab-week'),
            icon: Icon(Icons.view_week_outlined),
            selectedIcon: Icon(Icons.view_week_rounded),
            label: 'Week',
          ),
          NavigationDestination(
            key: ValueKey('tab-goals'),
            icon: Icon(Icons.flag_outlined),
            selectedIcon: Icon(Icons.flag_rounded),
            label: 'Goals',
          ),
        ],
      ),
    );
  }
}
