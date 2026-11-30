/// Notification taps and actions → in-app location. The one place that
/// reads notification payloads (habit, Projects and focus notifications).
library;

import '../../core/router/app_routes.dart';
import '../../core/utils/dates.dart';
import '../focus/domain/focus_service.dart' show kFocusPayloadPrefix;

/// Payload prefix of the Projects notifications (`project:<projectId>`, or
/// `project:<projectId>|<timeBlockId>|<yyyy-MM-dd>` for a session start
/// reminder with the focus timer on).
const kProjectPayloadPrefix = 'project:';

/// Separator of the parts of a session start payload.
const kPayloadSeparator = '|';

/// The "Start focus" action of a session start reminder (Android action id
/// and iOS action identifier).
const kStartFocusActionId = 'start_focus';
const kStartFocusActionTitle = 'Start focus';

/// The iOS notification category that carries [kStartFocusActionId]; also
/// marks a [ReminderRequest] that should show the action on Android.
const kStartFocusCategory = 'session_start';

/// A session start payload: `project:<projectId>|<timeBlockId>|<date>`.
String sessionStartPayload(
  String projectId,
  String timeBlockId,
  DateTime date,
) =>
    '$kProjectPayloadPrefix$projectId$kPayloadSeparator$timeBlockId'
    '$kPayloadSeparator${dateKey(date)}';

/// A tap on a notification (plain tap: [actionId] is `null`), or on one of
/// its actions.
class NotificationTap {
  final String? payload;
  final String? actionId;

  const NotificationTap({this.payload, this.actionId});

  @override
  bool operator ==(Object other) =>
      other is NotificationTap &&
      other.payload == payload &&
      other.actionId == actionId;

  @override
  int get hashCode => Object.hash(payload, actionId);

  @override
  String toString() => 'NotificationTap($payload, action: $actionId)';
}

/// Where a [tap] leads, or `null` to just open the app where it was.
///
/// Behind `FeatureFlags.focusTimer` ([focusTimer]): with the flag off every
/// tap keeps today's behaviour (the app opens, no navigation).
///
/// * `focus:<sessionId>` → `/focus`.
/// * `project:<projectId>|<timeBlockId>|<date>` (a session start reminder),
///   plain tap or "Start focus" → `/focus/start?block=…&date=…`.
/// * `project:<projectId>` (the 15-minute lead reminder and the other
///   Projects notifications) → the project.
/// * Anything else (a habit id) → `null`.
String? notificationTapLocation(
  NotificationTap tap, {
  required bool focusTimer,
}) {
  if (!focusTimer) return null;
  final payload = tap.payload;
  if (payload == null || payload.isEmpty) return null;
  if (payload.startsWith(kFocusPayloadPrefix)) return AppRoutes.focus;
  if (!payload.startsWith(kProjectPayloadPrefix)) return null;
  final parts = payload
      .substring(kProjectPayloadPrefix.length)
      .split(kPayloadSeparator);
  final projectId = parts.first;
  if (parts.length == 3) {
    final blockId = parts[1];
    final date = _strictDate(parts[2]);
    if (blockId.isNotEmpty && date != null) {
      return AppRoutes.focusStart(blockId, dateKey(date));
    }
  }
  if (projectId.isEmpty) return null;
  return AppRoutes.projectDetails(Uri.encodeComponent(projectId));
}

DateTime? _strictDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
  final d = parseDateKey(value);
  return dateKey(d) == value ? d : null;
}

/// Hands the taps from the platform scheduler to whoever routes them
/// (`NotificationsBootstrap`). Taps that arrive before a listener is set
/// (the tap that launched the app) are kept and delivered on [listen].
class NotificationTapHub {
  final List<NotificationTap> _pending = [];
  void Function(NotificationTap)? _listener;

  void add(NotificationTap tap) {
    final listener = _listener;
    if (listener == null) {
      // Bounded: with the focus timer off nobody listens.
      if (_pending.length >= 4) _pending.removeAt(0);
      _pending.add(tap);
    } else {
      listener(tap);
    }
  }

  /// Sets the (single) listener and delivers the taps kept so far.
  void listen(void Function(NotificationTap) listener) {
    _listener = listener;
    final kept = List.of(_pending);
    _pending.clear();
    kept.forEach(listener);
  }

  void cancel() => _listener = null;
}
