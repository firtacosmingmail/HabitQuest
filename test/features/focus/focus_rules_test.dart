import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/features/focus/domain/focus_rules.dart';
import 'package:habit_quest/features/focus/models/focus_session.dart';

void main() {
  group('FocusAttendedRule', () {
    const hour = Duration(hours: 1);

    test('needs half the planned length and at least 10 minutes', () {
      expect(
        FocusAttendedRule.isMet(
          focused: const Duration(minutes: 30),
          planned: hour,
        ),
        isTrue,
      );
      expect(
        FocusAttendedRule.isMet(
          focused: const Duration(minutes: 29, seconds: 59),
          planned: hour,
        ),
        isFalse,
      );
      // A 15-minute block: half is 7.5 min, but 10 minutes are needed.
      const short = Duration(minutes: 15);
      expect(
        FocusAttendedRule.isMet(
          focused: const Duration(minutes: 8),
          planned: short,
        ),
        isFalse,
      );
      expect(
        FocusAttendedRule.isMet(
          focused: const Duration(minutes: 10),
          planned: short,
        ),
        isTrue,
      );
      // A 10-minute session (e.g. shrunk) counts only when fully done.
      const ten = Duration(minutes: 10);
      expect(
        FocusAttendedRule.isMet(
          focused: const Duration(minutes: 9),
          planned: ten,
        ),
        isFalse,
      );
      expect(FocusAttendedRule.isMet(focused: ten, planned: ten), isTrue);
    });

    test('needed() is the larger of half and the minimum', () {
      expect(
        FocusAttendedRule.needed(const Duration(hours: 3)),
        const Duration(minutes: 90),
      );
      expect(
        FocusAttendedRule.needed(const Duration(minutes: 15)),
        const Duration(minutes: 10),
      );
    });
  });

  test('focusNotificationTime keeps the seconds (rounds up to the whole '
      'second), so it stays in the minute /focus shows', () {
    expect(
      focusNotificationTime(DateTime(2026, 1, 5, 11)),
      DateTime(2026, 1, 5, 11),
    );
    // The device test: "Until 23:43", posted 23:44:00. Now 23:43:20.
    expect(
      focusNotificationTime(DateTime(2026, 11, 30, 23, 43, 20)),
      DateTime(2026, 11, 30, 23, 43, 20),
    );
    expect(
      focusNotificationTime(DateTime(2026, 1, 5, 10, 59, 1, 400)),
      DateTime(2026, 1, 5, 10, 59, 2),
    );
  });

  test('formatCountdown', () {
    expect(formatCountdown(const Duration(minutes: 59, seconds: 5)), '59:05');
    expect(
      formatCountdown(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
    expect(formatCountdown(const Duration(seconds: -4)), '00:00');
  });

  group('FocusSession', () {
    final start = DateTime(2026, 1, 5, 10);
    FocusSession running() => FocusSession(
      id: 'f1',
      timeBlockId: 'b1',
      date: start,
      startedAt: start,
      plannedEnd: start.add(const Duration(hours: 1)),
      createdAt: start,
      updatedAt: start,
    );

    test('derives remaining and focused time from timestamps', () {
      final s = running();
      final at = start.add(const Duration(minutes: 20));
      expect(s.isRunning, isTrue);
      expect(s.remainingAt(at), const Duration(minutes: 40));
      expect(s.focusedAt(at), const Duration(minutes: 20));
      expect(s.isDueAt(at), isFalse);
      expect(s.isDueAt(start.add(const Duration(hours: 1))), isTrue);
      // Never past the end.
      expect(
        s.focusedAt(start.add(const Duration(hours: 3))),
        const Duration(hours: 1),
      );
    });

    test('a pause freezes the countdown and focused time', () {
      final paused = running().copyWith(
        pausedAt: () => start.add(const Duration(minutes: 20)),
      );
      final later = start.add(const Duration(minutes: 50));
      expect(paused.isPaused, isTrue);
      expect(paused.remainingAt(later), const Duration(minutes: 40));
      expect(paused.focusedAt(later), const Duration(minutes: 20));
      expect(paused.isDueAt(start.add(const Duration(hours: 2))), isFalse);
    });

    test('plannedLength excludes finished pauses', () {
      final resumed = running().copyWith(
        plannedEnd: start.add(const Duration(minutes: 70)),
        pausedSeconds: 600,
      );
      expect(resumed.plannedLength, const Duration(hours: 1));
      expect(
        resumed.focusedAt(start.add(const Duration(minutes: 30))),
        const Duration(minutes: 20),
      );
    });

    test('JSON round trip (contract shape)', () {
      final s = running().copyWith(
        endedAt: () => start.add(const Duration(minutes: 45)),
        outcome: () => FocusOutcome.finished,
        pausedSeconds: 120,
      );
      final json = s.toJson();
      expect(json['date'], '2026-01-05');
      expect(json['outcome'], 'finished');
      expect(json['pausedAt'], isNull);
      expect(
        json.keys,
        containsAll([
          'id',
          'timeBlockId',
          'startedAt',
          'plannedEnd',
          'pausedSeconds',
          'endedAt',
          'createdAt',
          'updatedAt',
          'deletedAt',
        ]),
      );
      expect(FocusSession.fromJson(json), s);
      expect(
        () => FocusSession.fromJson({...json, 'outcome': 'nope'}),
        throwsFormatException,
      );
    });

    test('plan fields: JSON round trip, always sent, null = no plan', () {
      final plain = running();
      expect(plain.hasPlan, isFalse);
      final pj = plain.toJson();
      expect(pj, containsPair('workMinutes', null));
      expect(pj, containsPair('breakMinutes', null));
      expect(pj, containsPair('skippedBreaks', null));
      expect(FocusSession.fromJson(pj), plain);

      final s = running().copyWith(
        workMinutes: 50,
        breakMinutes: 10,
        skippedBreaks: [6600, 3000],
      );
      expect(s.hasPlan, isTrue);
      expect(s.skippedBreaks, [3000, 6600], reason: 'sorted');
      final json = s.toJson();
      expect(json['workMinutes'], 50);
      expect(json['breakMinutes'], 10);
      expect(json['skippedBreaks'], [3000, 6600]);
      expect(FocusSession.fromJson(json), s);
      expect(s == plain, isFalse);
      expect(s.copyWith(skippedBreaks: [3000]) == s, isFalse);
      expect(
        FocusSession.fromJson(json).hashCode,
        s.hashCode,
        reason: 'equal sessions hash alike',
      );
      // break 0 = a plan without breaks.
      final noBreaks = running().copyWith(workMinutes: 25, breakMinutes: 0);
      expect(FocusSession.fromJson(noBreaks.toJson()), noBreaks);
      expect(noBreaks.toJson()['skippedBreaks'], isEmpty);
    });

    test('old JSON without the plan keys (older app / record) reads as no '
        'plan', () {
      final json = running().toJson()
        ..remove('workMinutes')
        ..remove('breakMinutes')
        ..remove('skippedBreaks');
      final s = FocusSession.fromJson(json);
      expect(s.hasPlan, isFalse);
      expect(s.skippedBreaks, isEmpty);
      expect(s, running());
      // Skips never exist without a plan.
      expect(
        FocusSession.fromJson({
          ...json,
          'skippedBreaks': [60],
        }).skippedBreaks,
        isEmpty,
      );
    });
  });
}
