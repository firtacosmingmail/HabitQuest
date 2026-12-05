import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/data/sync/string_store.dart';
import 'package:habit_quest/features/focus/data/focus_local_store.dart';
import 'package:habit_quest/features/focus/domain/focus_phases.dart';
import 'package:habit_quest/features/focus/models/focus_session.dart';

import 'focus_test_helpers.dart';

const pomodoro = FocusPlan(workMinutes: 50, breakMinutes: 10);

Duration m(int minutes) => Duration(minutes: minutes);

/// (kind, cycle, start min, end min) of each phase.
List<(String, int, int, int)> shape(List<FocusPhase> phases) => [
  for (final p in phases)
    (p.kind.jsonName, p.cycle, p.start.inMinutes, p.end.inMinutes),
];

/// A running session started at [start] for [length] (no pauses).
FocusSession running(DateTime start, Duration length) => FocusSession(
  id: 'f1',
  timeBlockId: 'b1',
  date: start,
  startedAt: start,
  plannedEnd: start.add(length),
  createdAt: start,
  updatedAt: start,
);

void main() {
  group('focusPhases', () {
    test('cycles of work then break, starting with work', () {
      expect(shape(focusPhases(pomodoro, m(180))), [
        ('work', 1, 0, 50),
        ('break', 1, 50, 60),
        ('work', 2, 60, 110),
        ('break', 2, 110, 120),
        ('work', 3, 120, 170),
        ('break', 3, 170, 180),
      ]);
    });

    test('the last phase is cut at the block end', () {
      // A work phase cut short.
      expect(shape(focusPhases(pomodoro, m(90))), [
        ('work', 1, 0, 50),
        ('break', 1, 50, 60),
        ('work', 2, 60, 90),
      ]);
      // A break cut short.
      expect(shape(focusPhases(pomodoro, m(55))), [
        ('work', 1, 0, 50),
        ('break', 1, 50, 55),
      ]);
      // Exactly one work phase: no empty break after it.
      expect(shape(focusPhases(pomodoro, m(50))), [('work', 1, 0, 50)]);
      // Shorter than one work phase.
      expect(shape(focusPhases(pomodoro, m(30))), [('work', 1, 0, 30)]);
    });

    test('break 0: one work phase, the plain timer', () {
      const plain = FocusPlan(workMinutes: 50, breakMinutes: 0);
      expect(shape(focusPhases(plain, m(180))), [('work', 1, 0, 180)]);
      expect(shape(focusPhases(FocusPlan.plain, m(60))), [('work', 1, 0, 60)]);
    });

    test('zero or negative length: no phases', () {
      expect(focusPhases(pomodoro, Duration.zero), isEmpty);
      expect(focusPhases(pomodoro, m(-5)), isEmpty);
    });

    test('a skipped break ends at the skip and later phases move earlier', () {
      final plan = pomodoro.withSkip(53 * 60);
      expect(shape(focusPhases(plan, m(180))), [
        ('work', 1, 0, 50),
        ('break', 1, 50, 53),
        ('work', 2, 53, 103),
        ('break', 2, 103, 113),
        ('work', 3, 113, 163),
        ('break', 3, 163, 173),
        ('work', 4, 173, 180),
      ]);
    });

    test('a skip at the very start of a break drops it', () {
      final plan = pomodoro.withSkip(50 * 60);
      expect(shape(focusPhases(plan, m(120))), [
        ('work', 1, 0, 50),
        ('work', 2, 50, 100),
        ('break', 2, 100, 110),
        ('work', 3, 110, 120),
      ]);
    });

    test('a skip inside a work phase is ignored', () {
      expect(
        focusPhases(pomodoro.withSkip(20 * 60), m(120)),
        focusPhases(pomodoro, m(120)),
      );
    });
  });

  group('focusPhaseAt (fake clock)', () {
    final start = DateTime(2026, 1, 5, 10);

    test('the phase, the time left in it, the next one and the cycle', () {
      final clock = FakeClock(start);
      final s = running(start, m(180));
      var st = focusPhaseAt(s, pomodoro, clock())!;
      expect(st.phase.isWork, isTrue);
      expect((st.phase.cycle, st.cycles), (1, 3));
      expect(st.phaseRemaining, m(50));
      expect(st.next!.isBreak, isTrue);

      clock.advance(m(55));
      st = focusPhaseAt(s, pomodoro, clock())!;
      expect(st.phase.isBreak, isTrue);
      expect(st.phaseRemaining, m(5));
      expect(focusWallTime(s, st.phase.end), DateTime(2026, 1, 5, 11).toUtc());

      clock.advance(m(65)); // 120 min in: work 3 starts.
      st = focusPhaseAt(s, pomodoro, clock())!;
      expect((st.phase.kind, st.phase.cycle), (FocusPhaseKind.work, 3));

      clock.advance(m(59)); // In the last break.
      st = focusPhaseAt(s, pomodoro, clock())!;
      expect(st.phase.isBreak, isTrue);
      expect(st.next, isNull);
    });

    test('past the block end: the last phase with nothing left', () {
      final s = running(start, m(90));
      final st = focusPhaseAt(s, pomodoro, start.add(m(200)))!;
      expect(st.index, st.phases.length - 1);
      expect(st.phaseRemaining, Duration.zero);
    });

    test('a pause freezes the phase; after resume it is shifted by the '
        'pause', () {
      // Paused at 45 min for 20 min, then resumed (plannedEnd + 20 min).
      final s0 = running(start, m(120));
      final paused = s0.copyWith(pausedAt: () => start.add(m(45)));
      for (final t in [m(45), m(50), m(64)]) {
        final st = focusPhaseAt(paused, pomodoro, start.add(t))!;
        expect(st.phase.isWork, isTrue);
        expect(st.phaseRemaining, m(5), reason: 'at +$t');
      }
      final resumed = paused.copyWith(
        pausedAt: () => null,
        pausedSeconds: 20 * 60,
        plannedEnd: s0.plannedEnd.add(m(20)),
      );
      // 65 min after the start = 45 focused: still work, 5 left.
      var st = focusPhaseAt(resumed, pomodoro, start.add(m(65)))!;
      expect(st.phase.isWork, isTrue);
      expect(st.phaseRemaining, m(5));
      expect(focusWallTime(resumed, st.phase.end), start.add(m(70)).toUtc());
      // 72 min after the start = 52 focused: the break.
      st = focusPhaseAt(resumed, pomodoro, start.add(m(72)))!;
      expect(st.phase.isBreak, isTrue);
      expect(st.phaseRemaining, m(8));
    });

    test('break 0: a single work phase, hasPhases false', () {
      final s = running(start, m(60));
      final st = focusPhaseAt(
        s,
        const FocusPlan(workMinutes: 50, breakMinutes: 0),
        start.add(m(55)),
      )!;
      expect(st.hasPhases, isFalse);
      expect(st.phase.isWork, isTrue);
      expect(st.phaseRemaining, m(5));
      expect(st.cycles, 1);
    });
  });

  group('FocusTimerSettings', () {
    test('defaults 50 / 10', () {
      expect(FocusTimerSettings.defaults.workMinutes, 50);
      expect(FocusTimerSettings.defaults.breakMinutes, 10);
      expect(FocusTimerSettings.defaults.hasBreaks, isTrue);
    });

    test('values are clamped to work 10–120 and break 0–30', () {
      final s = FocusTimerSettings.fromJson({
        'workMinutes': 500,
        'breakMinutes': -3,
      });
      expect((s.workMinutes, s.breakMinutes), (120, 0));
      expect(
        FocusTimerSettings.defaults.copyWith(workMinutes: 5).workMinutes,
        10,
      );
      expect(
        FocusTimerSettings.defaults.copyWith(breakMinutes: 45).breakMinutes,
        30,
      );
    });

    test('plan JSON round-trips', () {
      final plan = pomodoro.withSkip(3000).withSkip(100);
      expect(plan.skippedBreaks, [100, 3000]);
      expect(FocusPlan.fromJson(plan.toJson()), plan);
    });
  });

  group('FocusLocalStore', () {
    test(
      'settings persist; malformed data falls back to the defaults',
      () async {
        final raw = MemoryStringStore();
        final store = FocusLocalStore(raw);
        expect(store.settings, FocusTimerSettings.defaults);
        final changes = <FocusTimerSettings>[];
        store.changes.listen(changes.add);
        await store.updateSettings(
          const FocusTimerSettings(workMinutes: 25, breakMinutes: 5),
        );
        expect(FocusLocalStore(raw).settings.workMinutes, 25);
        await Future<void>.delayed(Duration.zero);
        expect(changes, hasLength(1));
        expect(
          FocusLocalStore(MemoryStringStore({'settings': '{oops'})).settings,
          FocusTimerSettings.defaults,
        );
      },
    );

    test('plans are kept per session and pruned', () async {
      final store = FocusLocalStore(MemoryStringStore());
      await store.putPlan('a', pomodoro);
      await store.putPlan('b', pomodoro.withSkip(10));
      expect(store.plan('a'), pomodoro);
      await store.prunePlans(keep: {'b'});
      expect(store.plan('a'), isNull);
      expect(store.plan('b'), isNotNull);
      await store.prunePlans();
      expect(store.plan('b'), isNull);
    });
  });
}
