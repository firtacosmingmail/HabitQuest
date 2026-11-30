import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/feature_flags.dart';
import '../../data/models/habit.dart';
import '../../domain/providers.dart';
import '../projects/models/projects_data.dart';
import '../projects/projects_providers.dart';
import 'goal_habits.dart';
import 'goal_habits_archiver.dart';

/// Whether habits can be linked to goals in this build (Phase 4 flag).
final goalHabitsEnabledProvider = Provider<bool>(
  (ref) => ref.watch(featureFlagsProvider).goalHabits,
);

/// The live habits of a goal (archived included), in habit order.
final habitsOfGoalProvider = Provider.family<AsyncValue<List<Habit>>, String>(
  (ref, goalId) => ref
      .watch(habitsProvider)
      .whenData((all) => habitsOfGoal(all, goalId)),
);

/// Active habits grouped by goal, "Not linked to a goal" last.
final activeHabitGroupsProvider = Provider<AsyncValue<List<HabitGoalGroup>>>(
  (ref) {
    final habits = ref.watch(activeHabitsProvider);
    final data = ref.watch(projectsDataProvider);
    return habits.whenData(
      (h) => groupHabitsByGoal(h, data.value ?? ProjectsData.empty),
    );
  },
);

/// Archives a goal's habits when the goal is deleted or finished; started
/// by `GoalHabitsBootstrap` when the flag is on.
final goalHabitsArchiverProvider = Provider<GoalHabitsArchiver>((ref) {
  final archiver = GoalHabitsArchiver(ref.watch(habitServiceProvider));
  ref.onDispose(archiver.dispose);
  return archiver;
});
