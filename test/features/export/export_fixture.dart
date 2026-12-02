import 'package:habit_quest/data/models/habit.dart';
import 'package:habit_quest/data/models/habit_schedule.dart';
import 'package:habit_quest/data/repositories/in_memory_habit_repository.dart';
import 'package:habit_quest/features/focus/models/focus_session.dart';
import 'package:habit_quest/features/onboarding/models/goal_profile.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/models/clock_time.dart';
import 'package:habit_quest/features/projects/models/consistent_action.dart';
import 'package:habit_quest/features/projects/models/goal.dart';
import 'package:habit_quest/features/projects/models/plan_task.dart';
import 'package:habit_quest/features/projects/models/project.dart';
import 'package:habit_quest/features/projects/models/session_mark.dart';
import 'package:habit_quest/features/projects/models/session_override.dart';
import 'package:habit_quest/features/projects/models/time_block.dart';

final t0 = DateTime.utc(2026, 11, 1, 9);
final deleted = DateTime.utc(2026, 11, 20);
final exportTime = DateTime.utc(2026, 11, 30, 14, 5);

/// A plan with one of every record kind, plus tombstones and hidden
/// records that the export must leave out.
ProjectRecords fixtureProjectRecords() {
  final block = TimeBlock(
    id: 'b1',
    projectId: 'p1',
    label: 'Editing',
    startTime: const ClockTime(10, 0),
    endTime: const ClockTime(13, 0),
    recurrence: WeeklyRecurrence({1, 3, 5}),
    startDate: DateTime(2026, 11, 2),
    createdAt: t0,
  );
  return ProjectRecords(
    projects: [
      Project(id: 'p1', name: 'YouTube channel', createdAt: t0),
      Project(
        id: 'p-gone',
        name: 'Deleted project',
        createdAt: t0,
        deletedAt: deleted,
      ),
    ],
    goals: [
      Goal(
        id: 'g1',
        projectId: 'p1',
        title: '5 videos',
        deadline: DateTime(2026, 12, 24),
        status: GoalStatus.inProgress,
        createdAt: t0,
      ),
      // Hidden: its project is deleted.
      Goal(
        id: 'g-orphan',
        projectId: 'p-gone',
        title: 'Orphan',
        deadline: DateTime(2026, 12, 1),
        createdAt: t0,
      ),
    ],
    planTasks: [
      PlanTask(
        id: 't2',
        goalId: 'g1',
        title: 'Edit video 1',
        position: 1,
        deliveryDate: DateTime(2026, 12, 3),
        createdAt: t0,
      ),
      PlanTask(
        id: 't1',
        goalId: 'g1',
        title: 'Script video 1',
        position: 0,
        done: true,
        createdAt: t0,
      ),
      PlanTask(
        id: 't-gone',
        goalId: 'g1',
        title: 'Deleted task',
        createdAt: t0,
        deletedAt: deleted,
      ),
    ],
    timeBlocks: [block],
    consistentActions: [
      ConsistentAction(
        id: 'a1',
        goalId: 'g1',
        text: 'Publish on Fridays',
        createdAt: t0,
      ),
    ],
    sessionMarks: [
      SessionMark(
        timeBlockId: 'b1',
        date: DateTime(2026, 11, 6),
        attended: true,
        updatedAt: t0,
      ),
      SessionMark(
        timeBlockId: 'b1',
        date: DateTime(2026, 11, 4),
        attended: true,
        updatedAt: t0,
      ),
      SessionMark(
        timeBlockId: 'b1',
        date: DateTime(2026, 11, 2),
        attended: true,
        updatedAt: t0,
        deletedAt: deleted,
      ),
    ],
    sessionOverrides: [
      SessionOverride(
        timeBlockId: 'b1',
        date: DateTime(2026, 11, 9),
        kind: SessionOverrideKind.moved,
        newDate: DateTime(2026, 11, 10),
        startTime: const ClockTime(14, 0),
        endTime: const ClockTime(17, 0),
        updatedAt: t0,
      ),
      SessionOverride(
        timeBlockId: 'b1',
        date: DateTime(2026, 11, 11),
        kind: SessionOverrideKind.skipped,
        updatedAt: t0,
      ),
    ],
    focusSessions: [
      FocusSession(
        id: 'f1',
        timeBlockId: 'b1',
        date: DateTime(2026, 11, 6),
        startedAt: DateTime.utc(2026, 11, 6, 9),
        plannedEnd: DateTime.utc(2026, 11, 6, 12),
        endedAt: DateTime.utc(2026, 11, 6, 9, 45),
        outcome: FocusOutcome.finished,
        workMinutes: 50,
        breakMinutes: 10,
        skippedBreaks: const [3300],
        createdAt: DateTime.utc(2026, 11, 6, 9),
        updatedAt: DateTime.utc(2026, 11, 6, 9, 45),
      ),
      FocusSession(
        id: 'f-gone',
        timeBlockId: 'b1',
        date: DateTime(2026, 11, 4),
        startedAt: DateTime.utc(2026, 11, 4, 9),
        plannedEnd: DateTime.utc(2026, 11, 4, 12),
        createdAt: DateTime.utc(2026, 11, 4, 9),
        updatedAt: DateTime.utc(2026, 11, 4, 9),
        deletedAt: deleted,
      ),
    ],
    goalProfiles: [
      GoalProfile(
        id: 'gp1',
        goalId: 'g1',
        goalType: 'creative',
        obstacles: const ['no_time', 'perfectionism'],
        obstacleNote: 'Evenings are busy',
        helps: const ['focus_timer'],
        createdAt: t0,
      ),
      GoalProfile(id: 'gp-orphan', goalId: 'g-orphan', createdAt: t0),
    ],
  );
}

Habit fixtureHabit(String id, String name, {String? goalId, DateTime? del}) =>
    Habit(
      id: id,
      name: name,
      emoji: id == 'h1' ? '🎬' : '💧',
      colorValue: 0xFF7C4DFF,
      schedule: id == 'h1' ? WeekdaysSchedule({1, 3}) : DailySchedule(),
      reminderTime: id == 'h1' ? const ReminderTime(hour: 8, minute: 30) : null,
      createdAt: id == 'h1' ? t0 : t0.add(const Duration(hours: 1)),
      startDate: DateTime(2026, 11, 1),
      goalId: goalId,
      deletedAt: del,
    );

/// h1 linked to g1 (3 done days, one un-checked), h2 not linked (none),
/// h-gone deleted.
Future<InMemoryHabitRepository> fixtureHabits() async {
  final repo = InMemoryHabitRepository(
    habits: [
      fixtureHabit('h1', 'Film b-roll', goalId: 'g1'),
      fixtureHabit('h2', 'Drink water'),
      fixtureHabit('h-gone', 'Old habit', del: deleted),
    ],
    completions: {
      'h1': [DateTime(2026, 11, 5), DateTime(2026, 11, 3), DateTime(2026, 11, 4)],
      'h-gone': [DateTime(2026, 11, 3)],
    },
  );
  await repo.setCompletion('h1', DateTime(2026, 11, 4), false);
  await repo.setCompletion('h1', DateTime(2026, 11, 2), true);
  return repo;
}
