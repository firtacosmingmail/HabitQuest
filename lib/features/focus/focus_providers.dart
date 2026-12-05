/// Riverpod providers for the focus timer (docs/FOCUS.md).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/providers.dart';
import '../notifications/notifications_providers.dart';
import '../projects/projects_providers.dart';
import 'domain/focus_events.dart';
import 'domain/focus_service.dart';
import 'models/focus_session.dart';

/// The single [FocusService]; use it for every focus mutation.
final focusServiceProvider = Provider<FocusService>((ref) {
  final service = FocusService(
    projects: ref.watch(projectServiceProvider),
    scheduler: ref.watch(notificationSchedulerProvider),
    now: ref.watch(clockProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// The running or paused session (`null` when none).
final activeFocusSessionProvider = StreamProvider<FocusSession?>(
  (ref) => ref.watch(focusServiceProvider).watchActive(),
);

/// Every focus event (local and synced).
final focusEventsProvider = StreamProvider<FocusEvent>(
  (ref) => ref.watch(focusServiceProvider).events,
);
