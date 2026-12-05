import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/feature_flags.dart';
import '../../core/router/app_router.dart';
import '../auth/auth_providers.dart';
import '../focus/focus_providers.dart';
import '../projects/notifications/project_notifications_providers.dart';
import 'notification_taps.dart';
import 'notifications_providers.dart';

/// Starts reminder syncing once the app is up and resyncs on resume (which
/// also tops up every-N-days one-shot reminders). Also runs the Projects
/// notifications: started after the habit reminders (same scheduler),
/// re-planned on resume (the rolling window) and on sign-in / sign-out.
/// With `FeatureFlags.focusTimer`, also starts the `FocusService` and routes
/// notification taps (`notificationTapLocation`, the one place that reads
/// payloads: "Start focus", a session start, the lead reminder, "Block
/// done"). Wraps the app in
/// `main.dart`; tests that pump `HabitQuestApp` directly skip it.
class NotificationsBootstrap extends ConsumerStatefulWidget {
  final Widget child;

  const NotificationsBootstrap({super.key, required this.child});

  @override
  ConsumerState<NotificationsBootstrap> createState() =>
      _NotificationsBootstrapState();
}

class _NotificationsBootstrapState
    extends ConsumerState<NotificationsBootstrap> {
  AppLifecycleListener? _lifecycle;
  NotificationTapHub? _taps;

  @override
  void initState() {
    super.initState();
    final controller = ref.read(notificationsControllerProvider);
    final projects = ref.read(projectNotificationsControllerProvider);
    // The focus timer (behind its flag): finishes a session that ran out
    // while the app was closed and keeps its "Block done" notification.
    final focus = ref.read(featureFlagsProvider).focusTimer
        ? ref.read(focusServiceProvider)
        : null;
    final focusTimer = ref.read(featureFlagsProvider).focusTimer;
    if (focusTimer) {
      // Set before the scheduler's init, which reports the launching tap.
      final taps = ref.read(notificationTapsProvider);
      _taps = taps;
      taps.listen((tap) {
        final location = notificationTapLocation(tap, focusTimer: true);
        if (location != null) ref.read(routerProvider).go(location);
      });
    }
    // Sequential: the scheduler's one-time init runs in the first start.
    controller
        .start()
        .then((_) => projects.start())
        .then((_) => focus?.init());
    _lifecycle = AppLifecycleListener(
      onResume: () {
        controller.resync();
        projects.resync();
        focus?.refresh();
      },
    );
    ref.listenManual<bool>(
      authControllerProvider.select((s) => s is SignedIn),
      (previous, next) {
        if (previous != null && previous != next) projects.resync();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _taps?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
