import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/providers.dart';
import 'notification_taps.dart';
import 'notifications_controller.dart';
import 'scheduler/mobile_notification_scheduler.dart';
import 'scheduler/notification_scheduler.dart';
import 'scheduler/web_notification_scheduler.dart';

/// Picks the scheduler for the current platform. Mobile taps go to [taps].
NotificationScheduler createPlatformScheduler({NotificationTapHub? taps}) {
  if (kIsWeb) return WebNotificationScheduler();
  return switch (defaultTargetPlatform) {
    TargetPlatform.android ||
    TargetPlatform.iOS => MobileNotificationScheduler(onTap: taps?.add),
    _ => const NoopNotificationScheduler(),
  };
}

/// Platform scheduler; override with `FakeNotificationScheduler` in tests.
final notificationSchedulerProvider = Provider<NotificationScheduler>(
  (ref) => createPlatformScheduler(taps: ref.watch(notificationTapsProvider)),
);

/// Notification taps from the platform scheduler, routed by
/// `NotificationsBootstrap` through `notificationTapLocation`.
final notificationTapsProvider = Provider<NotificationTapHub>(
  (ref) => NotificationTapHub(),
);

/// Android's exact-alarm permission: `true` / `false`, or `null` where it
/// does not apply (iOS, web, tests with a fake scheduler). Invalidate it to
/// re-check (Settings does on resume).
final exactAlarmsAllowedProvider = FutureProvider<bool?>((ref) async {
  final scheduler = ref.watch(notificationSchedulerProvider);
  if (scheduler is! ExactAlarmAccess) return null;
  return (scheduler as ExactAlarmAccess).canScheduleExactAlarms();
});

/// The reminder controller. Not started until [NotificationsController.start]
/// is called (see `NotificationsBootstrap`).
final notificationsControllerProvider = Provider<NotificationsController>((
  ref,
) {
  final service = ref.watch(habitServiceProvider);
  final controller = NotificationsController(
    scheduler: ref.watch(notificationSchedulerProvider),
    habits: service.repository.getHabits,
    // Local edits and habits changed by sync (only those are rescheduled).
    changes: _merge(service.habitChanges, service.remoteHabitChanges),
    now: ref.watch(clockProvider),
  );
  ref.onDispose(controller.dispose);
  return controller;
});

Stream<T> _merge<T>(Stream<T> a, Stream<T> b) {
  late StreamController<T> controller;
  final subs = <StreamSubscription<T>>[];
  controller = StreamController<T>(
    onListen: () {
      for (final s in [a, b]) {
        subs.add(s.listen(controller.add, onError: controller.addError));
      }
    },
    onCancel: () async {
      for (final s in subs) {
        await s.cancel();
      }
    },
  );
  return controller.stream;
}
