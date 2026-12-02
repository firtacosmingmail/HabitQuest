import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/dates.dart';
import '../../../core/utils/stamps.dart';
import '../../../data/sync/string_store.dart';
import '../../notifications/reminder_request.dart';
import '../../notifications/scheduler/notification_scheduler.dart';
import '../../projects/data/project_repository.dart';
import '../../projects/domain/project_service.dart';
import '../../projects/domain/sessions.dart';
import '../../projects/models/time_block.dart';
import '../data/focus_local_store.dart';
import '../models/focus_session.dart';
import 'focus_events.dart';
import 'focus_phases.dart';
import 'focus_rules.dart';

/// The one "Block done" notification. Outside both the habit reminder
/// range `[0, 2^30)` and the Projects range `[2^30, 2^31)`, so neither
/// controller ever cancels it as stale.
const kFocusNotificationId = -0x464F43; // "FOC"

/// Payload prefix of the focus notification (`focus:<sessionId>`); a tap
/// handler routes it to `/focus`.
const kFocusPayloadPrefix = 'focus:';

/// The phase change notifications ("Break time — 10 min", "Back to work")
/// use the ids `kFocusPhaseNotificationIdBase - i` for
/// `i < kFocusPhaseNotificationCap`, just below [kFocusNotificationId]
/// (outside the habit and Projects ranges too).
const kFocusPhaseNotificationIdBase = kFocusNotificationId - 1;

/// At most this many phase change notifications are pending at once (the
/// nearest ones). iOS keeps 64 pending notifications per app, shared with
/// the habit reminders and the Projects notifications (≤ 32); the rest are
/// scheduled by a later refresh (app resume, /focus tick, any focus event).
const kFocusPhaseNotificationCap = 8;

/// The ids [kFocusPhaseNotificationIdBase] … (cap − 1 below it).
final List<int> kFocusPhaseNotificationIds = [
  for (var i = 0; i < kFocusPhaseNotificationCap; i++)
    kFocusPhaseNotificationIdBase - i,
];

/// Copy of the phase change notifications.
String focusBreakTitle(Duration length) =>
    'Break time — ${focusMinutesCeil(length)} min';
const kFocusBackToWorkTitle = 'Back to work';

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
/// * One local notification at `plannedEnd` while running, plus one at
///   each coming phase change (work / break, [focusPhases]); cancelled on
///   pause, finish and abandon, rescheduled on resume and "Skip break".
/// * The phase plan (work / break lengths of Settings, captured at
///   [start], plus skipped breaks) is written into the synced session
///   ([FocusSession.workMinutes] …) at [start] and on [skipBreak]. Sessions
///   started before that keep theirs in [FocusLocalStore] (read as a
///   fallback, no longer written; pruned once they end).
/// * A synced change to the active session (e.g. "Skip break" on another
///   device) re-emits a `synced` event and reschedules the notifications,
///   so /focus and the widget follow.
/// * [finish] marks the session attended through
///   [ProjectService.setSessionAttended] (which grants the XP) when
///   [FocusAttendedRule] is met.
class FocusService {
  final ProjectService projects;
  final NotificationScheduler scheduler;

  /// Settings, and the phase plans of sessions started before the plan was
  /// synced (device-local, read-only fallback).
  final FocusLocalStore local;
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
    FocusLocalStore? local,
    DateTime Function()? now,
    String Function()? idGenerator,
  }) : local = local ?? FocusLocalStore(MemoryStringStore()),
       _now = now ?? DateTime.now,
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

  /// The phase plan of [s]: the one synced on the session, else (a session
  /// started before the plan was synced) the one this device kept locally,
  /// else [FocusPlan.plain] (one work phase).
  FocusPlan planOf(FocusSession s) =>
      FocusPlan.fromSession(s) ?? local.plan(s.id) ?? FocusPlan.plain;

  /// Where [s] is at [at] (default now): its current phase, the next one,
  /// the cycle. `null` for a zero-length session.
  FocusPhaseState? phaseOf(FocusSession s, [DateTime? at]) =>
      focusPhaseAt(s, planOf(s), at ?? _now());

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
    await local.prunePlans(
      keep: {
        for (final r in _repository.getAllFocusSessionRecords())
          if (r.isActive) r.id,
      },
    );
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
    // The plan (Settings now) is part of the synced session.
    final s = FocusPlan.of(local.settings).applyTo(
      FocusSession(
        id: _newId(),
        timeBlockId: timeBlockId,
        date: d,
        startedAt: now,
        plannedEnd: now.add(length),
        createdAt: now,
        updatedAt: nextStamp(now),
      ),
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

  /// Ends the current break now: the next work phase starts at once and
  /// every later phase moves earlier (the block's end does not move).
  /// Throws [StateError] when nothing is active or it is not on a break.
  Future<FocusSession> skipBreak() async {
    final s = _activeOrThrow();
    final state = phaseOf(s);
    if (state == null || !state.phase.isBreak) {
      throw StateError('Not on a break: ${s.id}');
    }
    // Written into the synced session (a local-only plan of an older
    // session moves onto it), so the other devices shift their phases too.
    final now = _now();
    final k = planOf(s)
        .withSkip(state.focused.inSeconds)
        .applyTo(s)
        .copyWith(updatedAt: nextStamp(now, s.updatedAt));
    await _save(k);
    _events.add(FocusEvent(FocusEventType.breakSkipped, k));
    await _syncNotification();
    return k;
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
    await local.deletePlan(a.id);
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
    await local.deletePlan(f.id);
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

  /// Schedules "Block done" and the coming phase changes for the running
  /// session, else cancels them all. Serialised so fast taps cannot reorder
  /// schedule / cancel.
  Future<void> _syncNotification() {
    return _notificationQueue = _notificationQueue.then((_) async {
      try {
        final s = active;
        if (s == null || !s.isRunning) {
          await scheduler.cancel([
            kFocusNotificationId,
            ...kFocusPhaseNotificationIds,
          ]);
          return;
        }
        final label = labelOf(s.timeBlockId);
        final phases = focusPhaseRequests(
          s,
          planOf(s),
          now: _now(),
          label: label,
        );
        final used = {for (final r in phases) r.id};
        final stale = [
          for (final id in kFocusPhaseNotificationIds)
            if (!used.contains(id)) id,
        ];
        if (stale.isNotEmpty) await scheduler.cancel(stale);
        await scheduler.schedule([
          ReminderRequest(
            id: kFocusNotificationId,
            habitId: '$kFocusPayloadPrefix${s.id}',
            slot: 0,
            title: kFocusDoneTitle,
            body: focusDoneBody(label),
            repeat: ReminderRepeat.once,
            firstFire: focusNotificationTime(s.plannedEnd),
          ),
          ...phases,
        ]);
      } on Object catch (e) {
        debugPrint('Focus: notification update failed: $e');
      }
    });
  }

  static DateTime _min(DateTime a, DateTime b) =>
      a.toUtc().isBefore(b.toUtc()) ? a.toUtc() : b.toUtc();
}

/// The phase change notifications of the running session [s] under [plan]
/// after [now]: one per phase that starts later (the first work phase never
/// gets one), nearest first, at most [kFocusPhaseNotificationCap]. Pure.
List<ReminderRequest> focusPhaseRequests(
  FocusSession s,
  FocusPlan plan, {
  required DateTime now,
  required String label,
}) {
  if (!s.isRunning) return const [];
  final phases = focusPhases(plan, s.plannedLength);
  final out = <ReminderRequest>[];
  for (var i = 1; i < phases.length; i++) {
    if (out.length >= kFocusPhaseNotificationCap) break;
    final p = phases[i];
    final at = focusWallTime(s, p.start);
    if (!at.isAfter(now.toUtc())) continue;
    final end = formatClock(focusNotificationTime(focusWallTime(s, p.end)));
    final last = i == phases.length - 1;
    out.add(
      ReminderRequest(
        id: kFocusPhaseNotificationIdBase - out.length,
        habitId: '$kFocusPayloadPrefix${s.id}',
        slot: i,
        title: p.isBreak ? focusBreakTitle(p.length) : kFocusBackToWorkTitle,
        body: p.isBreak
            ? (last
                  ? 'Step away for a moment. $label ends at $end.'
                  : 'Step away for a moment. Back to work at $end.')
            : '$label · cycle ${p.cycle} of ${phases.last.cycle}.',
        repeat: ReminderRepeat.once,
        firstFire: focusNotificationTime(at),
      ),
    );
  }
  return out;
}
