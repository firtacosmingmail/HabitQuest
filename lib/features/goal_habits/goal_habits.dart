/// Habits linked to goals (implementation plan Phase 4, behind
/// `FeatureFlags.goalHabits`). Pure helpers: grouping and the "goal ended"
/// rule. Habits without a goal are first-class: they are never hidden.
library;

import '../../data/models/habit.dart';
import '../projects/models/goal.dart';
import '../projects/models/project.dart';
import '../projects/models/projects_data.dart';

/// The title of the group of habits with no (known) goal.
const notLinkedGroupTitle = 'Not linked to a goal';

/// A section of the habit list: the habits of one goal, or the habits not
/// linked to a goal ([goal] == null).
class HabitGoalGroup {
  final Goal? goal;
  final Project? project;
  final List<Habit> habits;

  const HabitGoalGroup({this.goal, this.project, required this.habits});

  bool get isUnlinked => goal == null;

  String get title => goal?.title ?? notLinkedGroupTitle;
}

/// Groups [habits] (order kept within a group) by goal: one group per goal
/// that has habits, in the order of [data]'s projects then goals, then the
/// "Not linked to a goal" group LAST. A habit whose goal is unknown here
/// (deleted, or not synced yet) goes to the unlinked group, so every habit
/// is in exactly one group.
List<HabitGoalGroup> groupHabitsByGoal(List<Habit> habits, ProjectsData data) {
  final byGoal = <String, List<Habit>>{};
  final unlinked = <Habit>[];
  for (final h in habits) {
    final goalId = h.goalId;
    if (goalId != null && data.goal(goalId) != null) {
      (byGoal[goalId] ??= []).add(h);
    } else {
      unlinked.add(h);
    }
  }
  final groups = <HabitGoalGroup>[];
  final added = <String>{};
  void add(Goal g) {
    if (!byGoal.containsKey(g.id) || !added.add(g.id)) return;
    groups.add(
      HabitGoalGroup(
        goal: g,
        project: data.project(g.projectId),
        habits: byGoal[g.id]!,
      ),
    );
  }

  for (final p in data.projects) {
    data.goalsOf(p.id).forEach(add);
  }
  data.goals.forEach(add);
  if (unlinked.isNotEmpty) groups.add(HabitGoalGroup(habits: unlinked));
  return groups;
}

/// The live habits of [goalId] (archived ones included), in [habits] order.
List<Habit> habitsOfGoal(List<Habit> habits, String goalId) => [
  for (final h in habits)
    if (h.goalId == goalId && !h.isDeleted) h,
];

/// Whether the change from [previous] to [goal] ENDS the goal for its
/// habits: deleted, or newly marked done.
bool goalEnded(Goal goal, Goal? previous) =>
    goal.isDeleted || (goal.isDone && previous != null && !previous.isDone);
