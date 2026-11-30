import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/dates.dart';
import '../../../core/utils/stamps.dart';
import '../../notifications/reminder_request.dart';
import '../../notifications/scheduler/notification_scheduler.dart';
import '../../projects/data/project_repository.dart';
import '../../projects/domain/project_service.dart';
import '../../projects/domain/sessions.dart';
import '../../projects/models/time_block.dart';
import '../models/focus_session.dart';
import 'focus_events.dart';
import 'focus_rules.dart';

/// The one "Block done" notification. Outside both the habit reminder
/// range `[0, 2^30)` and the Projects range `[2^30, 2^31)`, so neither
/// controller ever cancels it as stale.
const kFocusNotificationId = -0x464F43; // "FOC"

/// Payload prefix of the focus notification (`focus:<sessionId>`); a tap
/// handler routes it to `/focus`.
const kFocusPayloadPrefix = 'focus:';

/// Copy of the "Block done" notification.
const kFocusDoneTitle = 'Block done';
String focusDoneBody(String label) => '$label is done. Take a breath.';

/// The focus timer (docs/FOCUS.md). Mirrors `ProjectService`: every
/// mutation goes through it, events fire after the write, unknown ids /
/// wrong states throw [StateError], invalid input [ArgumentError].
///
/// * State is timestamps in the `focus_sessions` box (through the projects
///   repository, so it syncs like the other projects records).
/// * One active (running or paused) session per account:
///   [start] throws [FocusSessionActiveException] while one exists. If sync
///   ever brings two, [active] is the newest.
/// * One local notification at `plannedEnd` while running; cancelled on
///   pause, finish and abandon, rescheduled on resume.
/// * [finish] marks the session attended through
///   [ProjectService.setSessionAttended] (which grants the XP) when
///   [FocusAttendedRule] is met.
class FocusService {
  final ProjectService projects;
  final NotificationScheduler scheduler;
  final DateTime Function() _now;
  final String Function() _newId;

  final _events = StreamController<FocusEvent>.broadcast();
  StreamSubscription<Object?>? _remote;
  Future<void> _notificationQueue = Future.value();
  bool _started = false;
  bool _permissionAsked = false;

  FocusService({
    required this.projects,
    required this.scheduler,
    DateTime Function()? now,
    String Function()? idGenerator,
  }) : _now = now ?? DateTime.now,
       _newId = idGenerator ?? const Uuid().v4;

  ProjectRepository get _repository => projects.repository;

  /// Every change (after persistence), local and synced.
  Stream<FocusEvent> get events => _events.stream;

  /// The running or paused session (`null` when none). Sessions of a
  /// deleted time block are ignored.
  FocusSession? get active {
    FocusSession? best;
    for (final s in _repository.getAllFocusSessionRecords()) {
      if (!s.isActive || projects.data.timeBlock(s.timeBlockId) == null) {
        continue;
      }
      if (best == null || s.startedAt.isAfter(best.startedAt)) best = s;
    }
    return best;
  }

  /// Emits [active] now and after every event.
  Stream<FocusSession?> watchActive() async* {
    yield active;
    yield* events.map((_) => active);
  }

  /// A session by id (`null` when unknown or deleted).
  FocusSession? session(String id) {
    final s = _repository.getFocusSessionRecord(id);
    return s == null || s.isDeleted ? null : s;
  }

  /// The (not deleted) sessions run on one block session, oldest first.
  List<FocusSession> sessionsFor(String timeBlockId, DateTime date) {
    final d = dateOnly(date);
    return [
      for (final s in _repository.getAllFocusSessionRecords())
        if (!s.isDeleted && s.timeBlockId == timeBlockId && s.date == d) s,
    ]..sort((a, b) => a.startedAt.compareTo(b.startedAt));
  }

  /// Whether any focus session was run on that block session (the
  /// missed-block rule uses this).
  bool hasFocusSession(String timeBlockId, DateTime date) =>
      sessionsFor(timeBlockId, date).isNotEmpty;

  /// The planned length of [block]'s sessions.
  static Duration blockLength(TimeBlock block) => Duration(
    minutes: block.endTime.minutesOfDay - block.startTime.minutesOfDay,
  );

  /// Label shown for a block: its label, else its project's name.
  String labelOf(String timeBlockId) {
    final b = projects.data.timeBlock(timeBlockId);
    if (b == null) return 'Focus';
    final label = b.label?.trim();
    if (label != null && label.isNotEmpty) return label;
    return projects.data.project(b.projectId)?.name ?? 'Focus';
  }

  // Lifecycle ----------------------------------------------------------------

  /// Starts listening to synced changes and brings the notification and a
  /// due session up to date (idempotent). Called by the notifications
  /// bootstrap when the focus timer flag is on.
  Future<void> init() async {
    if (_started) return;
    _started = true;
    _remote = projects.remoteChanges
        .where((e) => e.kind == ProjectEntityKind.focusSession)
        .listen((e) {
          _events.add(FocusEvent(FocusEventType.synced, e.focusSession!));
          _syncNotification();
        });
    await scheduler.initialize();
    await refresh();
  }

  /// Finishes the active session if its planned end has passed (the app
  /// was closed or killed meanwhile), then re-syncs the notification. Call
  /// on app resume and from the timer screen's tick. Returns the event
  /// when it finished one.
  Future<FocusEvent?> refresh() async {
    final s = active;
    FocusEvent? done;
    if (s != null && s.isDueAt(_now())) {
      done = await _finish(s, reachedEnd: true);
    } else {
      await _syncNotification();
    }
    return done;
  }

  Future<void> dispose() async {
    await _remote?.cancel();
    await _events.close();
  }

  // Mutations ----------------------------------------------------------------

  /// Starts a session on [timeBlockId]'s session of [date] (today or a past
  /// day with a session of that block), now, for [duration] (default: the
  /// block's length). Throws [FocusSessionActiveException] while another
  /// session is active, [StateError] for an unknown block, and
  /// [ArgumentError] for a future date, a day without a session of the
  /// block, or a non-positive duration.
  Future<FocusSession> start({
    required String timeBlockId,
    required DateTime date,
    Duration? duration,
  }) async {
    final current = active;
    if (current != null) throw FocusSessionActiveException(current);
    final block =
        projects.data.timeBlock(timeBlockId) ??
        (throw StateError('Unknown time block: $timeBlockId'));
    final d = dateOnly(date);
    final now = _now();
    if (d.isAfter(dateOnly(now))) {
      throw ArgumentError.value(date, 'date', 'cannot focus on a future day');
    }
    if (!hasSessionOn(block, date: d)) {
      throw ArgumentError.value(
        date,
        'date',
        'no session of $timeBlockId that day',
      );
    }
    final length = duration ?? blockLength(block);
    if (length <= Duration.zero) {
      throw ArgumentError.value(duration, 'duration', 'must be positive');
    }
    final s = FocusSession(
      id: _newId(),
      timeBlockId: timeBlockId,
      date: d,
      startedAt: now,
      plannedEnd: now.add(length),
      createdAt: now,
      updatedAt: nextStamp(now),
    );
    await _save(s);
    _events.add(FocusEvent(FocusEventType.started, s));
    await _askPermissionOnce();
    await _syncNotification();
    return s;
  }

  /// Pauses the running session (the countdown freezes, the notification
  /// is cancelled). Throws [StateError] when nothing is running.
  Future<FocusSession> pause() async {
    final s = _activeOrThrow();
    if (s.isPaused) throw StateError('Already paused: ${s.id}');
    final now = _now();
    final p = s.copyWith(
      pausedAt: () => _min(now, s.plannedEnd),
      updatedAt: nextStamp(now, s.updatedAt),
    );
    await _save(p);
    _events.add(FocusEvent(FocusEventType.paused, p));
    await _syncNotification();
    return p;
  }

  /// Resumes the paused session: [FocusSession.plannedEnd] moves back by
  /// the pause, which is added to `pausedSeconds`. Throws [StateError]
  /// when nothing is paused.
  Future<FocusSession> resume() async {
    final s = _activeOrThrow();
    if (!s.isPaused) throw StateError('Not paused: ${s.id}');
    final now = _now();
    final r = _unpaused(
      s,
      now,
    ).copyWith(updatedAt: nextStamp(now, s.updatedAt));
    await _save(r);
    _events.add(FocusEvent(FocusEventType.resumed, r));
    await _syncNotification();
    return r;
  }

  /// Finishes the active session now (or at its planned end if that has
  /// passed). Marks the session attended when [FocusAttendedRule] is met.
  /// Throws [StateError] when nothing is active.
  Future<FocusEvent> finish() async {
    final s = _activeOrThrow();
    return _finish(s, reachedEnd: s.isDueAt(_now()));
  }

  /// Stops the active session without finishing (never marks attended).
  /// Throws [StateError] when nothing is active.
  Future<FocusSession> abandon() async {
    final s = _activeOrThrow();
    final now = _now();
    final a = _ended(s, now, FocusOutcome.abandoned);
    await _save(a);
    _events.add(FocusEvent(FocusEventType.abandoned, a));
    await _syncNotification();
    return a;
  }

  // Helpers ------------------------------------------------------------------

  Future<FocusEvent> _finish(FocusSession s, {required bool reachedEnd}) async {
    final now = _now();
    final f = _ended(s, now, FocusOutcome.finished);
    final attended = FocusAttendedRule.isMet(
      focused: f.focusedAt(now),
      planned: f.plannedLength,
    );
    await _save(f);
    if (attended) {
      try {
        await projects.setSessionAttended(f.timeBlockId, f.date, true);
      } on Object catch (e) {
        // The block was deleted or changed meanwhile: keep the session.
        debugPrint('Focus: could not mark ${f.timeBlockId} attended: $e');
      }
    }
    final event = FocusEvent(
      FocusEventType.finished,
      f,
      attended: attended,
      reachedEnd: reachedEnd,
    );
    _events.add(event);
    await _syncNotification();
    return event;
  }

  /// [s] ended at [now] (capped at its planned end), a pause folded into
  /// `pausedSeconds`.
  FocusSession _ended(FocusSession s, DateTime now, FocusOutcome outcome) {
    final base = _unpaused(s, now);
    return base.copyWith(
      endedAt: () => _min(now, base.plannedEnd),
      outcome: () => outcome,
      updatedAt: nextStamp(now, s.updatedAt),
    );
  }

  /// [s] with its current pause (if any) ended at [now].
  static FocusSession _unpaused(FocusSession s, DateTime now) {
    final p = s.pausedAt;
    if (p == null) return s;
    final pause = now.toUtc().difference(p);
    final add = pause.isNegative ? Duration.zero : pause;
    return s.copyWith(
      pausedAt: () => null,
      pausedSeconds: s.pausedSeconds + add.inSeconds,
      plannedEnd: s.plannedEnd.add(Duration(seconds: add.inSeconds)),
    );
  }

  FocusSession _activeOrThrow() =>
      active ?? (throw StateError('No active focus session'));

  Future<void> _save(FocusSession s) =>
      _repository.save(ProjectRecords(focusSessions: [s]));

  Future<void> _askPermissionOnce() async {
    if (_permissionAsked) return;
    _permissionAsked = true;
    try {
      await scheduler.requestPermission();
    } on Object catch (e) {
      debugPrint('Focus: permission request failed: $e');
    }
  }

  /// Schedules "Block done" for the running session, else cancels it.
  /// Serialised so fast taps cannot reorder schedule / cancel.
  Future<void> _syncNotification() {
    return _notificationQueue = _notificationQueue.then((_) async {
      try {
        final s = active;
        if (s == null || !s.isRunning) {
          await scheduler.cancel(const [kFocusNotificationId]);
          return;
        }
        await scheduler.schedule([
          ReminderRequest(
            id: kFocusNotificationId,
            habitId: '$kFocusPayloadPrefix${s.id}',
            slot: 0,
            title: kFocusDoneTitle,
            body: focusDoneBody(labelOf(s.timeBlockId)),
            repeat: ReminderRepeat.once,
            firstFire: focusNotificationTime(s.plannedEnd),
          ),
        ]);
      } on Object catch (e) {
        debugPrint('Focus: notification update failed: $e');
      }
    });
  }

  static DateTime _min(DateTime a, DateTime b) =>
      a.toUtc().isBefore(b.toUtc()) ? a.toUtc() : b.toUtc();
}
