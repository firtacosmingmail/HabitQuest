import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/data/sync/change_recorder.dart';
import 'package:habit_quest/features/focus/domain/focus_events.dart';
import 'package:habit_quest/features/focus/domain/focus_phases.dart';
import 'package:habit_quest/features/focus/domain/focus_service.dart';
import 'package:habit_quest/features/focus/models/focus_session.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/domain/project_events.dart';
import 'package:habit_quest/features/projects/domain/project_service.dart';

import 'focus_test_helpers.dart';

class _Recorder implements ChangeRecorder {
  final changes = <(SyncEntityType, String)>[];
  @override
  Future<void> recordChange(SyncEntityType type, String id) async =>
      changes.add((type, id));
}

void main() {
  late FocusHarness h;
  late List<FocusEvent> events;
  late List<SessionAttendanceEvent> attendance;

  setUp(() {
    h = FocusHarness();
    events = [];
    attendance = [];
    h.focus.events.listen(events.add);
    h.projects.attendanceEvents.listen(attendance.add);
  });

  Duration min(int m) => Duration(minutes: m);

  test('start: one running session, planned for the block length, with the '
      'Block done notification at plannedEnd', () async {
    final s = await h.focus.start(timeBlockId: 'b1', date: focusMonday);
    expect(s.id, 'f1');
    expect(s.startedAt, focusMonday.toUtc());
    expect(s.plannedEnd, focusMonday.add(const Duration(hours: 1)).toUtc());
    expect(h.focus.active, s);
    expect(h.repo.getFocusSessionRecord('f1'), s);
    await pumpEventQueue();
    expect(events.single.type, FocusEventType.started);

    final n = h.scheduler.pending[kFocusNotificationId]!;
    expect(n.title, 'Block done');
    expect(n.body, contains('Writing'));
    expect(n.habitId, 'focus:f1');
    expect(n.firstFire, DateTime(2026, 1, 5, 11));
    expect(h.scheduler.permissionRequests, 1);
  });

  test('a custom duration (e.g. a 10-minute session)', () async {
    final s = await h.focus.start(
      timeBlockId: 'b1',
      date: focusMonday,
      duration: min(10),
    );
    expect(s.plannedLength, min(10));
  });

  test('the label falls back to the project name', () async {
    await h.focus.start(timeBlockId: 'b2', date: focusMonday);
    expect(h.focus.labelOf('b2'), 'Thesis');
    expect(h.scheduler.pending[kFocusNotificationId]!.body, contains('Thesis'));
  });

  test('only one active session per account', () async {
    await h.focus.start(timeBlockId: 'b1', date: focusMonday);
    expect(
      () => h.focus.start(timeBlockId: 'b2', date: focusMonday),
      throwsA(isA<FocusSessionActiveException>()),
    );
  });

  test('refuses unknown blocks, future days, days without a session and '
      'non-positive durations', () async {
    expect(
      () => h.focus.start(timeBlockId: 'nope', date: focusMonday),
      throwsStateError,
    );
    expect(
      () => h.focus.start(
        timeBlockId: 'b1',
        date: focusMonday.add(const Duration(days: 1)),
      ),
      throwsArgumentError,
    );
    // Sunday 4 Jan: no session of a weekday block.
    expect(
      () => h.focus.start(timeBlockId: 'b1', date: DateTime(2026, 1, 4)),
      throwsArgumentError,
    );
    expect(
      () => h.focus.start(
        timeBlockId: 'b1',
        date: focusMonday,
        duration: Duration.zero,
      ),
      throwsArgumentError,
    );
    expect(h.focus.active, isNull);
  });

  test('pause cancels the notification; resume moves plannedEnd by the pause '
      'and reschedules it', () async {
    await h.focus.start(timeBlockId: 'b1', date: focusMonday);
    h.clock.advance(min(20));
    final p = await h.focus.pause();
    expect(p.isPaused, isTrue);
    expect(h.scheduler.pending, isEmpty);
    expect(() => h.focus.pause(), throwsStateError);

    h.clock.advance(min(15));
    expect(p.remainingAt(h.clock.now), min(40));
    final r = await h.focus.resume();
    expect(r.isRunning, isTrue);
    expect(r.pausedSeconds, 15 * 60);
    expect(r.plannedEnd, DateTime(2026, 1, 5, 11, 15).toUtc());
    expect(r.remainingAt(h.clock.now), min(40));
    expect(
      h.scheduler.pending[kFocusNotificationId]!.firstFire,
      DateTime(2026, 1, 5, 11, 15),
    );
    expect(() => h.focus.resume(), throwsStateError);
    await pumpEventQueue();
    expect(events.map((e) => e.type), [
      FocusEventType.started,
      FocusEventType.paused,
      FocusEventType.resumed,
    ]);
  });

  test('finish after half the block (and ≥ 10 min) marks it attended through '
      'ProjectService', () async {
    await h.focus.start(timeBlockId: 'b1', date: focusMonday);
    h.clock.advance(min(30));
    final e = await h.focus.finish();
    expect(e.attended, isTrue);
    expect(e.reachedEnd, isFalse);
    expect(e.session.outcome, FocusOutcome.finished);
    expect(e.session.endedAt, focusMonday.add(min(30)).toUtc());
    expect(h.focus.active, isNull);
    expect(h.projects.isAttended('b1', focusMonday), isTrue);
    await pumpEventQueue();
    expect(attendance.single.attended, isTrue);
    expect(h.scheduler.pending, isEmpty);
    expect(() => h.focus.finish(), throwsStateError);
  });

  test(
    'finishing early (under half) saves it without marking attended',
    () async {
      await h.focus.start(timeBlockId: 'b1', date: focusMonday);
      h.clock.advance(min(29));
      final e = await h.focus.finish();
      expect(e.attended, isFalse);
      expect(h.projects.isAttended('b1', focusMonday), isFalse);
      expect(h.focus.sessionsFor('b1', focusMonday).single.isEnded, isTrue);
      expect(h.focus.hasFocusSession('b1', focusMonday), isTrue);
    },
  );

  test('pauses do not count as focus time', () async {
    await h.focus.start(timeBlockId: 'b1', date: focusMonday);
    h.clock.advance(min(20));
    await h.focus.pause();
    h.clock.advance(min(30));
    // Finishing while paused folds the pause in: 20 min focused.
    final e = await h.focus.finish();
    expect(e.session.focusedAt(h.clock.now), min(20));
    expect(e.session.pausedAt, isNull);
    expect(e.attended, isFalse);
  });

  test('abandon never marks attended and cancels the notification', () async {
    await h.focus.start(timeBlockId: 'b1', date: focusMonday);
    h.clock.advance(min(50));
    final a = await h.focus.abandon();
    expect(a.outcome, FocusOutcome.abandoned);
    expect(h.projects.isAttended('b1', focusMonday), isFalse);
    expect(h.scheduler.pending, isEmpty);
    expect(h.focus.active, isNull);
  });

  test('survives the app being killed: a new service on the same storage '
      'finishes a due session at its planned end', () async {
    await h.focus.start(timeBlockId: 'b1', date: focusMonday);
    // App killed; reopened at 11:20.
    h.clock.advance(const Duration(hours: 1, minutes: 20));
    final reopened = FocusService(
      projects: ProjectService(h.repo, now: h.clock.call),
      scheduler: h.scheduler,
      now: h.clock.call,
    );
    expect(reopened.active!.isDueAt(h.clock.now), isTrue);
    await reopened.init();
    final s = h.repo.getFocusSessionRecord('f1')!;
    expect(s.outcome, FocusOutcome.finished);
    expect(s.endedAt, DateTime(2026, 1, 5, 11).toUtc());
    expect(reopened.active, isNull);
    expect(h.repo.getData().isAttended('b1', focusMonday), isTrue);
    expect(h.scheduler.pending, isEmpty);
  });

  test('init reschedules the notification of a running session', () async {
    await h.focus.start(timeBlockId: 'b1', date: focusMonday);
    h.scheduler.pending.clear();
    h.clock.advance(min(5));
    await h.focus.init();
    expect(h.scheduler.pending.keys, [kFocusNotificationId]);
  });

  test('the notification id is outside the habit and Projects ranges', () {
    expect(kFocusNotificationId, isNegative);
  });

  test('writes are queued for sync as focusSession', () async {
    final recorder = _Recorder();
    final repo = InMemoryProjectRepository(
      seed: focusSeed(),
      recorder: recorder,
    );
    final clock = FakeClock(focusMonday);
    final focus = FocusService(
      projects: ProjectService(repo, now: clock.call),
      scheduler: h.scheduler,
      now: clock.call,
      idGenerator: () => 'x',
    );
    await focus.start(timeBlockId: 'b1', date: focusMonday);
    expect(recorder.changes, [(SyncEntityType.focusSession, 'x')]);
  });

  test('a session of a deleted block is not active', () async {
    await h.focus.start(timeBlockId: 'b1', date: focusMonday);
    await h.projects.deleteTimeBlock('b1');
    expect(h.focus.active, isNull);
    await h.focus.start(timeBlockId: 'b2', date: focusMonday);
  });

  test('synced sessions are announced as FocusEventType.synced', () async {
    await h.focus.init();
    final remote = FocusSession(
      id: 'r1',
      timeBlockId: 'b1',
      date: focusMonday,
      startedAt: focusMonday,
      plannedEnd: focusMonday.add(const Duration(hours: 1)),
      createdAt: focusMonday,
      updatedAt: focusMonday,
    );
    await h.projects.applyRemote(ProjectRecords(focusSessions: [remote]));
    await pumpEventQueue();
    expect(events.single.type, FocusEventType.synced);
    expect(h.focus.active, remote);
    expect(h.scheduler.pending.keys, [kFocusNotificationId]);
  });

  test('a local wipe removes the session and its notification', () async {
    await h.focus.init();
    await h.focus.start(timeBlockId: 'b1', date: focusMonday);
    final wiped = <ProjectChangeEvent>[];
    h.projects.remoteChanges.listen(wiped.add);
    await h.projects.clearLocalData();
    await pumpEventQueue();
    expect(h.focus.active, isNull);
    expect(h.scheduler.pending, isEmpty);
  });

  group('work and break phases', () {
    const s25 = FocusTimerSettings(workMinutes: 25, breakMinutes: 5);
    late FocusHarness p;
    late List<FocusEvent> pEvents;

    setUp(() {
      // b1 is 10:00–11:00: work 25, break 5, work 25, break 5.
      p = FocusHarness(settings: s25);
      pEvents = [];
      p.focus.events.listen(pEvents.add);
    });

    List<(String, DateTime)> phaseNotifications() {
      final list = [
        for (final id in kFocusPhaseNotificationIds)
          if (p.scheduler.pending[id] case final r?) (r.title, r.firstFire),
      ];
      return list;
    }

    test('start writes the plan into the synced session (not the local '
        'store) and schedules every phase change plus Block done', () async {
      final s = await p.focus.start(timeBlockId: 'b1', date: focusMonday);
      expect((s.workMinutes, s.breakMinutes), (25, 5));
      expect(s.skippedBreaks, isEmpty);
      expect(p.repo.getFocusSessionRecord(s.id), s);
      expect(p.focus.planOf(s), FocusPlan.of(s25));
      expect(p.local.plan(s.id), isNull); // focus_local is no longer written
      expect(phaseNotifications(), [
        ('Break time — 5 min', DateTime(2026, 1, 5, 10, 25)),
        ('Back to work', DateTime(2026, 1, 5, 10, 30)),
        ('Break time — 5 min', DateTime(2026, 1, 5, 10, 55)),
      ]);
      final back = p.scheduler.pending[kFocusPhaseNotificationIdBase - 1]!;
      expect(back.body, 'Writing · cycle 2 of 2.');
      expect(back.habitId, 'focus:${s.id}');
      final last = p.scheduler.pending[kFocusPhaseNotificationIdBase - 2]!;
      expect(last.body, contains('Writing ends at 11:00'));
      expect(p.scheduler.pending, contains(kFocusNotificationId));
    });

    test('a settings change mid-session does not shift it', () async {
      final s = await p.focus.start(timeBlockId: 'b1', date: focusMonday);
      await p.local.updateSettings(
        const FocusTimerSettings(workMinutes: 10, breakMinutes: 30),
      );
      p.clock.advance(const Duration(minutes: 27));
      final st = p.focus.phaseOf(s)!;
      expect(st.phase.isBreak, isTrue);
      expect(st.phaseRemaining, const Duration(minutes: 3));
    });

    test('pause cancels the phase notifications, resume reschedules them '
        'shifted by the pause', () async {
      await p.focus.start(timeBlockId: 'b1', date: focusMonday);
      p.clock.advance(const Duration(minutes: 10));
      await p.focus.pause();
      expect(p.scheduler.pending, isEmpty);
      p.clock.advance(const Duration(minutes: 7));
      await p.focus.resume();
      expect(phaseNotifications().first, (
        'Break time — 5 min',
        DateTime(2026, 1, 5, 10, 32),
      ));
    });

    test('only phase changes still ahead are scheduled', () async {
      await p.focus.start(timeBlockId: 'b1', date: focusMonday);
      p.clock.advance(const Duration(minutes: 40));
      await p.focus.refresh();
      expect(phaseNotifications(), [
        ('Break time — 5 min', DateTime(2026, 1, 5, 10, 55)),
      ]);
      // The stale ids were cancelled.
      expect(
        p.scheduler.pending.keys.where((id) => id < kFocusNotificationId),
        [kFocusPhaseNotificationIdBase],
      );
    });

    test('skipBreak: work starts now, later phases move, the block end '
        'does not', () async {
      final s = await p.focus.start(timeBlockId: 'b1', date: focusMonday);
      await expectLater(p.focus.skipBreak(), throwsStateError);
      p.clock.advance(const Duration(minutes: 26));
      final k = await p.focus.skipBreak();
      await pumpEventQueue();
      expect(pEvents.last.type, FocusEventType.breakSkipped);
      expect(pEvents.last.session, k);
      // The skip is on the synced session, with a newer updatedAt (LWW).
      expect(k.skippedBreaks, [26 * 60]);
      expect(k.updatedAt.isAfter(s.updatedAt), isTrue);
      expect(p.focus.active, k);
      expect(p.local.plan(s.id), isNull);
      final st = p.focus.phaseOf(k)!;
      expect(st.phase.isWork, isTrue);
      expect((st.phase.cycle, st.cycles), (2, 3));
      expect(p.focus.active!.plannedEnd, s.plannedEnd);
      expect(phaseNotifications().first, (
        'Break time — 5 min',
        DateTime(2026, 1, 5, 10, 51),
      ));
    });

    test('finish and abandon drop the plan and every notification', () async {
      final s = await p.focus.start(timeBlockId: 'b1', date: focusMonday);
      await p.focus.abandon();
      expect(p.local.plan(s.id), isNull);
      expect(p.scheduler.pending, isEmpty);
      p.clock.advance(const Duration(minutes: 1));
      final s2 = await p.focus.start(timeBlockId: 'b1', date: focusMonday);
      p.clock.advance(const Duration(minutes: 35));
      final done = await p.focus.finish();
      expect(p.local.plan(s2.id), isNull);
      expect(p.scheduler.pending, isEmpty);
      // Attended rule unchanged: 35 min of 60, breaks included.
      expect(done.attended, isTrue);
    });

    /// A session as written before the plan was synced (or by an older
    /// app): no workMinutes / breakMinutes / skippedBreaks.
    Future<FocusSession> legacySession() async {
      final s = FocusSessionFixture.running(
        const Duration(hours: 1),
      ).copyWith(updatedAt: focusMonday.add(const Duration(seconds: 1)));
      await p.repo.save(ProjectRecords(focusSessions: [s]));
      return s;
    }

    test('a session without a synced or a local plan (older app) is a '
        'plain timer', () async {
      final s = await legacySession();
      expect(s.hasPlan, isFalse);
      expect(p.focus.planOf(s), FocusPlan.plain);
      expect(p.focus.phaseOf(s)!.hasPhases, isFalse);
    });

    test('a session from before the plan was synced falls back to its '
        'local plan', () async {
      final s = await legacySession();
      await p.local.putPlan(s.id, FocusPlan.of(s25));
      expect(p.focus.planOf(s), FocusPlan.of(s25));
      p.clock.advance(const Duration(minutes: 26));
      expect(p.focus.phaseOf(s)!.phase.isBreak, isTrue);
    });

    test('the synced plan wins over a local one', () async {
      final s = await legacySession();
      await p.local.putPlan(s.id, FocusPlan.of(s25));
      final synced = const FocusPlan(workMinutes: 50, breakMinutes: 10)
          .applyTo(s);
      expect(p.focus.planOf(synced).workMinutes, 50);
    });

    test('Skip break on a legacy session moves its local plan onto the '
        'synced session', () async {
      final s = await legacySession();
      await p.local.putPlan(s.id, FocusPlan.of(s25));
      p.clock.advance(const Duration(minutes: 27));
      final k = await p.focus.skipBreak();
      expect((k.workMinutes, k.breakMinutes), (25, 5));
      expect(k.skippedBreaks, [27 * 60]);
      expect(p.repo.getFocusSessionRecord(s.id), k);
      // Refreshing prunes nothing while it runs; the synced plan is used.
      await p.focus.refresh();
      expect(p.focus.planOf(k).skippedBreaks, [27 * 60]);
    });

    test('at most kFocusPhaseNotificationCap phase notifications', () async {
      // 10 / 5 over 120 min: 15 phase changes.
      final r = focusPhaseRequests(
        FocusSessionFixture.running(const Duration(minutes: 120)),
        const FocusPlan(workMinutes: 10, breakMinutes: 5),
        now: focusMonday,
        label: 'Writing',
      );
      expect(r, hasLength(kFocusPhaseNotificationCap));
      expect(r.map((x) => x.id), kFocusPhaseNotificationIds);
      expect(r.first.firstFire, DateTime(2026, 1, 5, 10, 10));
    });
  });
}

abstract final class FocusSessionFixture {
  static FocusSession running(Duration length) => FocusSession(
    id: 'x',
    timeBlockId: 'b1',
    date: focusMonday,
    startedAt: focusMonday,
    plannedEnd: focusMonday.add(length),
    createdAt: focusMonday,
    updatedAt: focusMonday,
  );
}
