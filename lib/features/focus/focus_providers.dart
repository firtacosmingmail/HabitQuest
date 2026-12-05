/// Riverpod providers for the focus timer (docs/FOCUS.md).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/sync/string_store.dart';
import '../../domain/providers.dart';
import '../notifications/notifications_providers.dart';
import '../projects/projects_providers.dart';
import 'data/focus_local_store.dart';
import 'domain/focus_events.dart';
import 'domain/focus_phases.dart';
import 'domain/focus_service.dart';
import 'models/focus_session.dart';

/// Device-local focus state (work / break settings, the active session's
/// phase plan). `main.dart` overrides it with a hive-backed store; tests
/// get an in-memory one (defaults 50 / 10).
final focusLocalStoreProvider = Provider<FocusLocalStore>((ref) {
  final store = FocusLocalStore(MemoryStringStore());
  ref.onDispose(store.dispose);
  return store;
});

/// The work / break lengths, for Settings.
final focusTimerSettingsProvider =
    NotifierProvider<FocusTimerSettingsNotifier, FocusTimerSettings>(
      FocusTimerSettingsNotifier.new,
    );

class FocusTimerSettingsNotifier extends Notifier<FocusTimerSettings> {
  @override
  FocusTimerSettings build() => ref.watch(focusLocalStoreProvider).settings;

  /// Saves [next]. Used by the NEXT session; a running one keeps the
  /// lengths it started with.
  Future<void> set(FocusTimerSettings next) async {
    state = next;
    await ref.read(focusLocalStoreProvider).updateSettings(next);
  }
}

/// The single [FocusService]; use it for every focus mutation.
final focusServiceProvider = Provider<FocusService>((ref) {
  final service = FocusService(
    projects: ref.watch(projectServiceProvider),
    scheduler: ref.watch(notificationSchedulerProvider),
    local: ref.watch(focusLocalStoreProvider),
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
