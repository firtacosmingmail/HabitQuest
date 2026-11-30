import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/data/models/habit.dart';
import 'package:habit_quest/data/models/habit_schedule.dart';
import 'package:habit_quest/data/remote/remote_models.dart';
import 'package:habit_quest/features/goal_habits/goal_habits.dart';
import 'package:habit_quest/features/projects/models/goal.dart';
import 'package:habit_quest/features/projects/models/projects_data.dart';
import 'package:habit_quest/features/sync/remote_mapping.dart';

import '../projects/helpers.dart';

Habit habit(String id, {String? goalId}) => Habit(
  id: id,
  name: id,
  emoji: '🎯',
  colorValue: 1,
  schedule: const DailySchedule(),
  createdAt: DateTime(2026, 11, 1),
  startDate: DateTime(2026, 11, 1),
  goalId: goalId,
);

void main() {
  final data = ProjectsData.fromRecords(
    projects: [project('p1'), project('p2')],
    goals: [
      goal('g2', projectId: 'p2', title: 'B', deadline: DateTime(2026, 12, 1)),
      goal('g1', title: 'A', deadline: DateTime(2026, 12, 1)),
    ],
  );

  group('groupHabitsByGoal', () {
    test('every habit lands in exactly one group, unlinked last', () {
      final groups = groupHabitsByGoal([
        habit('x'),
        habit('a', goalId: 'g1'),
        habit('b', goalId: 'g2'),
        habit('o', goalId: 'unknown'),
        habit('a2', goalId: 'g1'),
      ], data);
      expect(groups.map((g) => g.title), ['A', 'B', notLinkedGroupTitle]);
      expect(groups[0].habits.map((h) => h.id), ['a', 'a2']);
      expect(groups.last.habits.map((h) => h.id), ['x', 'o']);
      expect(groups.expand((g) => g.habits), hasLength(5));
    });

    test('no habits: no groups; only unlinked: one group', () {
      expect(groupHabitsByGoal(const [], data), isEmpty);
      final only = groupHabitsByGoal([habit('x')], data);
      expect(only.single.isUnlinked, isTrue);
    });
  });

  test('goalEnded: deleted, or newly done', () {
    final g = goal('g1', deadline: DateTime(2026, 12, 1));
    final done = g.copyWith(status: GoalStatus.done);
    expect(goalEnded(done, g), isTrue);
    expect(goalEnded(done, done), isFalse);
    expect(goalEnded(g.copyWith(title: 'x'), g), isFalse);
    expect(
      goalEnded(g.copyWith(deletedAt: () => DateTime.utc(2026)), g),
      isTrue,
    );
  });

  group('sync mapping', () {
    test('goalId travels both ways', () {
      final h = habit('h', goalId: 'g1');
      final r = habitToRemote(h);
      expect(r.toJson()['goalId'], 'g1');
      expect(habitFromRemote(RemoteHabit.fromJson(r.toJson())).goalId, 'g1');
    });

    test('a server reply without goalId (old server) parses as unlinked', () {
      final json = habitToRemote(habit('h')).toJson()..remove('goalId');
      expect(habitFromRemote(RemoteHabit.fromJson(json)).goalId, isNull);
    });
  });
}
