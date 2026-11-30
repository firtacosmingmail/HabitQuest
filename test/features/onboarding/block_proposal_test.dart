import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/features/onboarding/domain/block_proposal.dart';
import 'package:habit_quest/features/onboarding/domain/onboarding_options.dart';
import 'package:habit_quest/features/onboarding/models/onboarding_draft.dart';
import 'package:habit_quest/features/projects/models/clock_time.dart';
import 'package:habit_quest/features/projects/models/project.dart';
import 'package:habit_quest/features/projects/models/projects_data.dart';
import 'package:habit_quest/features/projects/models/time_block.dart';

void main() {
  final today = DateTime(2026, 12, 1); // Tuesday
  final created = DateTime.utc(2026, 11, 1);
  final work = Project(id: 'p', name: 'Work', createdAt: created);

  TimeBlock block(String id, Set<int> days, ClockTime s, ClockTime e) =>
      TimeBlock(
        id: id,
        projectId: 'p',
        startTime: s,
        endTime: e,
        recurrence: WeeklyRecurrence(days),
        createdAt: created,
      );

  ProjectsData data(List<TimeBlock> blocks) =>
      ProjectsData.fromRecords(projects: [work], timeBlocks: blocks);

  BlockProposal propose(
    Set<int> days,
    PartOfDay part,
    int minutes,
    List<TimeBlock> blocks,
  ) => proposeBlocks(
    weekdays: days,
    part: part,
    minutes: minutes,
    data: data(blocks),
    today: today,
  );

  group('proposeBlocks', () {
    test('free time: one block at the usual start for all days', () {
      final p = propose({1, 3, 5}, PartOfDay.morning, 45, const []);
      expect(p.blocks, [
        const ProposedBlock(
          start: ClockTime(8, 0),
          end: ClockTime(8, 45),
          weekdays: {1, 3, 5},
        ),
      ]);
      expect(p.hasBlockedDays, isFalse);
      expect(p.blockedMessage, isNull);
    });

    test('a clashing day moves to the nearest free start (later first)', () {
      final p = propose({1, 3}, PartOfDay.morning, 30, [
        block('b', {3}, const ClockTime(8, 0), const ClockTime(8, 30)),
      ]);
      expect(p.blocks, [
        const ProposedBlock(
          start: ClockTime(8, 0),
          end: ClockTime(8, 30),
          weekdays: {1},
        ),
        const ProposedBlock(
          start: ClockTime(8, 30),
          end: ClockTime(9, 0),
          weekdays: {3},
          shifted: true,
        ),
      ]);
    });

    test('touching ends do not clash (same rule as the overlap check)', () {
      final p = propose({2}, PartOfDay.evening, 60, [
        block('b', {2}, const ClockTime(18, 0), const ClockTime(19, 0)),
      ]);
      expect(p.blocks.single.start, const ClockTime(19, 0));
      expect(p.blocks.single.shifted, isFalse);
    });

    test('a full part of the day is reported, with what is in the way', () {
      final p = propose({1, 2}, PartOfDay.afternoon, 90, [
        block('b', {2}, const ClockTime(12, 0), const ClockTime(18, 0)),
      ]);
      expect(p.blocks.single.weekdays, {1});
      expect(p.blockedDays.keys, [2]);
      expect(p.blockedMessage, contains('Tue'));
      expect(p.blockedMessage, contains('"Work"'));
    });

    test('blocks that ended before today are ignored', () {
      final old = TimeBlock(
        id: 'old',
        projectId: 'p',
        startTime: const ClockTime(8, 0),
        endTime: const ClockTime(9, 0),
        recurrence: WeeklyRecurrence({1}),
        endDate: DateTime(2026, 11, 30),
        createdAt: created,
      );
      final p = propose({1}, PartOfDay.morning, 45, [old]);
      expect(p.blocks.single.shifted, isFalse);
    });
  });

  test('defaultSessionMinutes: "shorter sessions" means 25', () {
    expect(defaultSessionMinutes(const []), 45);
    expect(defaultSessionMinutes(const ['shorter_blocks']), 25);
    expect(
      const OnboardingDraft(helps: ['shorter_blocks']).sessionMinutes,
      25,
    );
    expect(
      const OnboardingDraft(helps: ['shorter_blocks'], minutes: 60)
          .sessionMinutes,
      60,
    );
  });

  test('starter tasks: three per goal type, generic fallback', () {
    for (final t in goalTypes) {
      expect(starterTasksFor(t.id), hasLength(3), reason: t.id);
    }
    expect(starterTasksFor(null), starterTaskTemplates['other']);
    expect(starterTasksFor('unknown'), starterTaskTemplates['other']);
  });

  test('firstWeekSessions: next 7 days, skips today once started', () {
    const blocks = [
      ProposedBlock(
        start: ClockTime(8, 0),
        end: ClockTime(8, 45),
        weekdays: {2, 4},
      ),
    ];
    final at7 = firstWeekSessions(blocks, DateTime(2026, 12, 1, 7));
    expect([for (final s in at7) s.date], [
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 3),
    ]);
    final at9 = firstWeekSessions(blocks, DateTime(2026, 12, 1, 9));
    expect([for (final s in at9) s.date], [DateTime(2026, 12, 3)]);
  });

  test('OnboardingDraft JSON round trip and lenient parsing', () {
    final d = OnboardingDraft(
      step: 4,
      goalType: 'learning',
      goalTitle: 'Pass the exam',
      deadline: DateTime(2027, 1, 15),
      obstacles: const ['tired'],
      obstacleNote: 'Shifts',
      helps: const ['reminders'],
      weekdays: const {2, 4},
      partOfDay: PartOfDay.evening,
      minutes: 60,
      tasks: const ['a', 'b'],
      tasksGoalType: 'learning',
      tasksEdited: true,
    );
    expect(OnboardingDraft.fromJson(d.toJson()), d);
    final junk = OnboardingDraft.fromJson({
      'step': 99,
      'deadline': 'not a date',
      'weekdays': [0, 3, 'x'],
      'partOfDay': 'night',
    });
    expect(junk.step, OnboardingDraft.lastStep);
    expect(junk.deadline, isNull);
    expect(junk.weekdays, {3});
    expect(junk.partOfDay, isNull);
  });
}
