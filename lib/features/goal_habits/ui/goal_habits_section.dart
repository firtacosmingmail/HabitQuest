import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/models/habit.dart';
import '../../habits/widgets/schedule_summary.dart';
import '../../projects/models/goal.dart';
import '../../projects/ui/widgets/project_widgets.dart';
import '../goal_habits_providers.dart';

/// "Habits for this goal" in the goal editor (replaces the consistent
/// actions when `FeatureFlags.goalHabits` is on). Lists the goal's habits,
/// archived ones last and dimmed; a tap opens the habit form, and "Add a
/// habit" opens it with this goal pre-filled. Check-ins, streaks and
/// reminders are the habits' own, unchanged.
class GoalHabitsSection extends ConsumerWidget {
  final Goal goal;

  const GoalHabitsSection({super.key, required this.goal});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habits =
        ref.watch(habitsOfGoalProvider(goal.id)).value ?? const <Habit>[];
    final ordered = [
      ...habits.where((h) => !h.archived),
      ...habits.where((h) => h.archived),
    ];
    return Column(
      key: const ValueKey('goal-habits-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Habits for this goal'),
        NoteText(
          ordered.isEmpty
              ? 'What will you keep doing to get there? e.g. “Post one short '
                    'a day”. Habits keep their own days, reminders and streaks.'
              : 'Tap a habit to change its days or reminder.',
        ),
        for (final h in ordered) _GoalHabitTile(habit: h),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: OutlinedButton.icon(
            key: const ValueKey('add-goal-habit'),
            onPressed: () => context.push(AppRoutes.newHabitForGoal(goal.id)),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add a habit'),
          ),
        ),
      ],
    );
  }
}

class _GoalHabitTile extends StatelessWidget {
  final Habit habit;

  const _GoalHabitTile({required this.habit});

  @override
  Widget build(BuildContext context) {
    final color = HabitPalette.fromValue(habit.colorValue);
    final tile = ListTile(
      key: ValueKey('goal-habit-${habit.id}'),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.18),
        child: Text(habit.emoji),
      ),
      title: Text(habit.name),
      subtitle: Text(
        habit.archived
            ? 'Archived · ${scheduleSummary(habit.schedule)}'
            : scheduleSummary(habit.schedule),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => context.push(AppRoutes.editHabit(habit.id)),
    );
    return habit.archived ? Opacity(opacity: 0.6, child: tile) : tile;
  }
}
