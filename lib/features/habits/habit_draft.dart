import '../../data/models/habit.dart';
import '../../data/models/habit_schedule.dart';

/// A habit entered in the habit form but not saved yet: the new-goal
/// wizard collects these ("habits for this goal") and creates them with
/// the goal at the end (Phase 4).
class HabitDraft {
  final String name;
  final String emoji;
  final int colorValue;
  final HabitSchedule schedule;
  final ReminderTime? reminderTime;
  final DateTime startDate;

  const HabitDraft({
    required this.name,
    required this.emoji,
    required this.colorValue,
    required this.schedule,
    this.reminderTime,
    required this.startDate,
  });

  @override
  String toString() => 'HabitDraft($emoji $name, $schedule)';
}
