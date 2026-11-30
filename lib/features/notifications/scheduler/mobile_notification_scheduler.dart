import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../notification_taps.dart';
import '../reminder_request.dart';
import 'notification_scheduler.dart';

/// Android / iOS reminders via flutter_local_notifications.
///
/// * Daily / weekly reminders use `matchDateTimeComponents` so the OS repeats
///   them; one-shots (every-N-days) are plain zoned schedules.
/// * Android: inexact (`inexactAllowWhileIdle`) unless the user granted the
///   exact-alarm permission (`SCHEDULE_EXACT_ALARM`, "Alarms & reminders",
///   re-checked on every [schedule]); an exact-alarm failure falls back to
///   inexact. Settings asks for it (see [ExactAlarmAccess]) for the session
///   start and lead reminders.
/// * A request with `category == kStartFocusCategory` shows the "Start
///   focus" action (an `AndroidNotificationAction`, the iOS
///   `DarwinNotificationCategory` registered at init).
/// * Taps and action taps (also the one that launched the app) go to
///   [onTap] (`NotificationTapHub`), routed by `notificationTapLocation`.
class MobileNotificationScheduler
    implements NotificationScheduler, ExactAlarmAccess {
  static const channelId = 'habit_reminders';
  static const channelName = 'Habit reminders';
  static const channelDescription = 'Reminders to check in on your habits';
  static const androidIcon = 'ic_stat_habit_quest';

  final FlutterLocalNotificationsPlugin _plugin;
  final void Function(NotificationTap tap)? onTap;
  bool _initialized = false;
  bool _exactAllowed = false;

  MobileNotificationScheduler({
    FlutterLocalNotificationsPlugin? plugin,
    this.onTap,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const _androidDetails = AndroidNotificationDetails(
    channelId,
    channelName,
    channelDescription: channelDescription,
    importance: Importance.high,
    priority: Priority.high,
    icon: androidIcon,
    category: AndroidNotificationCategory.reminder,
  );

  /// A session start reminder with the "Start focus" action. The action
  /// opens the app (`showsUserInterface`), which then routes the tap.
  static const _startFocusDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.high,
      priority: Priority.high,
      icon: androidIcon,
      category: AndroidNotificationCategory.reminder,
      actions: [
        AndroidNotificationAction(
          kStartFocusActionId,
          kStartFocusActionTitle,
          showsUserInterface: true,
        ),
      ],
    ),
    iOS: DarwinNotificationDetails(categoryIdentifier: kStartFocusCategory),
  );

  /// iOS categories, registered once at init.
  static final _darwinCategories = [
    DarwinNotificationCategory(
      kStartFocusCategory,
      actions: [
        DarwinNotificationAction.plain(
          kStartFocusActionId,
          kStartFocusActionTitle,
          options: {DarwinNotificationActionOption.foreground},
        ),
      ],
    ),
  ];

  static NotificationDetails _detailsFor(ReminderRequest r) =>
      r.category == kStartFocusCategory ? _startFocusDetails : _details;

  static const _details = NotificationDetails(
    android: _androidDetails,
    iOS: DarwinNotificationDetails(),
  );

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    await _initTimeZone();
    try {
      await _plugin.initialize(
        settings: InitializationSettings(
          android: const AndroidInitializationSettings(androidIcon),
          // Permission is requested explicitly (see requestPermission) only
          // once a habit with a reminder exists.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
            notificationCategories: _darwinCategories,
          ),
        ),
        onDidReceiveNotificationResponse: _onResponse,
      );
      _exactAllowed = await _android?.canScheduleExactNotifications() ?? false;
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final response = launch?.notificationResponse;
      if ((launch?.didNotificationLaunchApp ?? false) && response != null) {
        _onResponse(response);
      }
    } catch (e) {
      debugPrint('Notifications: plugin init failed: $e');
    }
  }

  Future<void> _initTimeZone() async {
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (e) {
      // Unknown identifier / plugin unavailable: pick any zone whose current
      // offset matches the device so reminders still fire at the right time.
      debugPrint('Notifications: local time zone lookup failed: $e');
      final offset = DateTime.now().timeZoneOffset;
      final match = tz.timeZoneDatabase.locations.values.where(
        (l) => l.currentTimeZone.offset == offset,
      );
      if (match.isNotEmpty) tz.setLocalLocation(match.first);
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      final android = _android;
      if (android != null) {
        final granted = await android.requestNotificationsPermission() ?? true;
        _exactAllowed = await android.canScheduleExactNotifications() ?? false;
        return granted;
      }
      final ios = _ios;
      if (ios != null) {
        return await ios.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
      }
    } catch (e) {
      debugPrint('Notifications: permission request failed: $e');
    }
    return false;
  }

  void _onResponse(NotificationResponse response) {
    onTap?.call(
      NotificationTap(payload: response.payload, actionId: response.actionId),
    );
  }

  @override
  Future<bool?> canScheduleExactAlarms() async {
    final android = _android;
    if (android == null) return null;
    try {
      return _exactAllowed =
          await android.canScheduleExactNotifications() ?? false;
    } catch (e) {
      debugPrint('Notifications: exact-alarm check failed: $e');
      return null;
    }
  }

  @override
  Future<void> requestExactAlarms() async {
    try {
      await _android?.requestExactAlarmsPermission();
    } catch (e) {
      debugPrint('Notifications: exact-alarm request failed: $e');
    }
  }

  @override
  Future<void> schedule(List<ReminderRequest> requests) async {
    // The user may have changed "Alarms & reminders" since the last time.
    if (requests.isNotEmpty) await canScheduleExactAlarms();
    for (final r in requests) {
      final mode = _exactAllowed
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;
      try {
        await _zonedSchedule(r, mode);
      } on PlatformException catch (e) {
        if (mode == AndroidScheduleMode.exactAllowWhileIdle) {
          // Permission revoked since we checked: fall back to inexact.
          _exactAllowed = false;
          await _tryZonedSchedule(r, AndroidScheduleMode.inexactAllowWhileIdle);
        } else {
          debugPrint('Notifications: scheduling #${r.id} failed: $e');
        }
      } catch (e) {
        debugPrint('Notifications: scheduling #${r.id} failed: $e');
      }
    }
  }

  Future<void> _tryZonedSchedule(
    ReminderRequest r,
    AndroidScheduleMode mode,
  ) async {
    try {
      await _zonedSchedule(r, mode);
    } catch (e) {
      debugPrint('Notifications: scheduling #${r.id} failed: $e');
    }
  }

  Future<void> _zonedSchedule(ReminderRequest r, AndroidScheduleMode mode) {
    final f = r.firstFire;
    return _plugin.zonedSchedule(
      id: r.id,
      scheduledDate: tz.TZDateTime(
        tz.local,
        f.year,
        f.month,
        f.day,
        f.hour,
        f.minute,
        // Kept: a focus session's end has seconds (focusNotificationTime);
        // habit and block reminders are on whole minutes anyway.
        f.second,
      ),
      notificationDetails: _detailsFor(r),
      androidScheduleMode: mode,
      title: r.title,
      body: r.body,
      payload: r.habitId,
      matchDateTimeComponents: switch (r.repeat) {
        ReminderRepeat.daily => DateTimeComponents.time,
        ReminderRepeat.weekly => DateTimeComponents.dayOfWeekAndTime,
        ReminderRepeat.once => null,
      },
    );
  }

  @override
  Future<void> cancel(Iterable<int> ids) async {
    for (final id in ids) {
      try {
        await _plugin.cancel(id: id);
      } catch (e) {
        debugPrint('Notifications: cancel #$id failed: $e');
      }
    }
  }

  @override
  Future<Set<int>> pendingIds() async {
    try {
      final pending = await _plugin.pendingNotificationRequests();
      return pending.map((p) => p.id).toSet();
    } catch (e) {
      debugPrint('Notifications: pending lookup failed: $e');
      return const {};
    }
  }

  @override
  void dispose() {}
}
