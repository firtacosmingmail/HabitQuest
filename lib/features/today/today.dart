/// What the Today tab shows, as pure functions over the local data: the
/// next block, the tasks due and the habits of the active goals.
library;

import '../../core/utils/dates.dart';
import '../../data/models/habit.dart';
import '../projects/domain/sessions.dart';
import '../projects/models/goal.dart';
import '../projects/models/plan_task.dart';
import '../projects/models/project.dart';
import '../projects/models/projects_data.dart';
import '../projects/models/session.dart';

/// How many days ahead (after today) the next block is looked for.
const todayNextBlockLookAheadDays = 7;

/// The next block session to work on: the first session of a non-archived
/// project from today to [todayNextBlockLookAheadDays] days ahead whose end
/// is after [now], not attended and not already focused on
/// ([hasFocusSession]). A session in progress counts (its end is ahead).
/// `null` when there is none.
Session? nextBlockSession(
  ProjectsData data, {
  required DateTime now,
  bool Function(String timeBlockId, DateTime date)? hasFocusSession,
}) {
  final today = dateOnly(now);
  final sessions = sessionsInRange(
    data,
    from: today,
    to: addDays(today, todayNextBlockLookAheadDays),
    includeArchivedProjects: false,
  );
  for (final s in sessions) {
    if (!s.end.isAfter(now) || s.attended) continue;
    if (data.project(s.projectId) == null) continue;
    if (hasFocusSession?.call(s.timeBlockId, s.originalDate) ?? false) {
      continue;
    }
    return s;
  }
  return null;
}

/// Whether [goal] is active: live, not done, in a live project that is not
/// archived.
bool isActiveGoal(Goal goal, ProjectsData data) {
  if (goal.isDeleted || goal.isDone) return false;
  final project = data.project(goal.projectId);
  return project != null && !project.isDeleted && !project.archived;
}

/// A plan task due on the Today tab, with its goal and project.
class TodayTask {
  final PlanTask task;
  final Goal goal;
  final Project project;

  const TodayTask({
    required this.task,
    required this.goal,
    required this.project,
  });

  /// Due before [today] and still open.
  bool isOverdue(DateTime today) =>
      task.deliveryDate!.isBefore(dateOnly(today));
}

/// The open plan tasks of the active goals ([isActiveGoal]) due on or
/// before [today] (overdue ones stay until done), earliest first, then in
/// plan order.
List<TodayTask> tasksDueToday(ProjectsData data, DateTime today) {
  final day = dateOnly(today);
  final out = <TodayTask>[];
  for (final t in data.planTasks) {
    final due = t.deliveryDate;
    if (t.isDeleted || t.done || due == null) continue;
    if (dateOnly(due).isAfter(day)) continue;
    final goal = data.goal(t.goalId);
    if (goal == null || !isActiveGoal(goal, data)) continue;
    out.add(TodayTask(task: t, goal: goal, project: data.project(goal.projectId)!));
  }
  out.sort((a, b) {
    final c = dateOnly(a.task.deliveryDate!).compareTo(
      dateOnly(b.task.deliveryDate!),
    );
    if (c != 0) return c;
    final p = a.task.position.compareTo(b.task.position);
    return p != 0 ? p : a.task.id.compareTo(b.task.id);
  });
  return out;
}

/// Whether a due habit shows on the Today tab: habits of an active goal,
/// plus the "Not linked to a goal" ones (no goal, or a goal not on this
/// device yet). Habits of a finished, deleted or archived goal are left to
/// All habits.
bool isTodayHabit(Habit habit, ProjectsData data) {
  final goalId = habit.goalId;
  if (goalId == null) return true;
  final goal = data.goal(goalId);
  if (goal == null) return true;
  return isActiveGoal(goal, data);
}

/// [due] filtered with [isTodayHabit], order kept.
List<Habit> todayHabits(List<Habit> due, ProjectsData data) => [
  for (final h in due)
    if (isTodayHabit(h, data)) h,
];
