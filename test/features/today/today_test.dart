import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/features/projects/models/goal.dart';
import 'package:habit_quest/features/projects/models/plan_task.dart';
import 'package:habit_quest/features/projects/models/projects_data.dart';
import 'package:habit_quest/features/projects/models/session_mark.dart';
import 'package:habit_quest/features/projects/models/time_block.dart';
import 'package:habit_quest/features/today/today.dart';

import '../../helpers/fixtures.dart';
import '../projects/helpers.dart';

PlanTask task(
  String id, {
  String goalId = 'g1',
  DateTime? due,
  bool done = false,
  int position = 0,
}) => PlanTask(
  id: id,
  goalId: goalId,
  title: 'Task $id',
  deliveryDate: due,
  done: done,
  position: position,
  createdAt: createdOn(2026, 11, 1),
);

void main() {
  // Wednesday 18 Nov 2026.
  final today = d(2026, 11, 18);

  ProjectsData data({
    List<TimeBlock> blocks = const [],
    List<PlanTask> tasks = const [],
    List<SessionMark> marks = const [],
  }) => ProjectsData.fromRecords(
    projects: [
      project('p1', name: 'Content'),
      project('p2', name: 'Old', archived: true),
      project('p3', name: 'Garden'),
    ],
    goals: [
      goal('g1', title: 'Videos', deadline: d(2026, 12, 31)),
      goal('g2', projectId: 'p2', title: 'Archived', deadline: d(2026, 12, 31)),
      goal(
        'g3',
        projectId: 'p3',
        title: 'Finished',
        deadline: d(2026, 12, 31),
        status: GoalStatus.done,
      ),
    ],
    planTasks: tasks,
    timeBlocks: blocks,
    sessionMarks: marks,
  );

  group('nextBlockSession', () {
    final blocks = [
      weekly('a1', days: {3}, start: '10:00', end: '12:00'),
      weekly('a2', projectId: 'p3', days: {4}, start: '09:00', end: '10:00'),
      // Archived project: never next.
      weekly('a3', projectId: 'p2', days: {3}, start: '08:00', end: '09:00'),
    ];

    test('the block of today still ahead or in progress', () {
      final s = nextBlockSession(
        data(blocks: blocks),
        now: DateTime(2026, 11, 18, 11),
      )!;
      expect(s.timeBlockId, 'a1');
      expect(s.date, today);
    });

    test('after today\'s block ended: the next day\'s', () {
      final s = nextBlockSession(
        data(blocks: blocks),
        now: DateTime(2026, 11, 18, 12, 30),
      )!;
      expect(s.timeBlockId, 'a2');
      expect(s.date, d(2026, 11, 19));
    });

    test('skips attended sessions and the ones already focused on', () {
      final marked = data(
        blocks: blocks,
        marks: [
          SessionMark(
            timeBlockId: 'a1',
            date: today,
            attended: true,
            updatedAt: DateTime.utc(2026, 11, 18),
          ),
        ],
      );
      expect(
        nextBlockSession(marked, now: DateTime(2026, 11, 18, 9))!.timeBlockId,
        'a2',
      );
      expect(
        nextBlockSession(
          data(blocks: blocks),
          now: DateTime(2026, 11, 18, 9),
          hasFocusSession: (id, date) => id == 'a1' && date == today,
        )!.timeBlockId,
        'a2',
      );
    });

    test('none planned: null', () {
      expect(nextBlockSession(data(), now: DateTime(2026, 11, 18, 9)), isNull);
    });
  });

  group('tasksDueToday', () {
    test('open tasks of active goals due today or overdue, earliest first', () {
      final items = tasksDueToday(
        data(
          tasks: [
            task('today', due: today, position: 1),
            task('late', due: d(2026, 11, 10)),
            task('later', due: d(2026, 11, 19)),
            task('done', due: today, done: true),
            task('undated'),
            task('archived', goalId: 'g2', due: today),
            task('finished', goalId: 'g3', due: today),
          ],
        ),
        today,
      );
      expect(items.map((i) => i.task.id), ['late', 'today']);
      expect(items.first.isOverdue(today), isTrue);
      expect(items.last.isOverdue(today), isFalse);
      expect(items.last.goal.title, 'Videos');
      expect(items.last.project.name, 'Content');
    });
  });

  group('todayHabits', () {
    test('habits of active goals and the unlinked ones; not those of a '
        'finished or archived goal', () {
      final habits = [
        habit(id: 'free'),
        habit(id: 'videos').copyWith(goalId: () => 'g1'),
        habit(id: 'archived').copyWith(goalId: () => 'g2'),
        habit(id: 'finished').copyWith(goalId: () => 'g3'),
        // Goal not on this device yet: shown as "Not linked to a goal".
        habit(id: 'unknown').copyWith(goalId: () => 'gx'),
      ];
      expect(todayHabits(habits, data()).map((h) => h.id), [
        'free',
        'videos',
        'unknown',
      ]);
    });
  });
}
