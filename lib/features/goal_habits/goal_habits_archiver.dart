import 'dart:async';

import '../../domain/habit_service.dart';
import '../projects/data/project_repository.dart';
import '../projects/domain/project_events.dart';
import '../projects/models/goal.dart';
import 'goal_habits.dart';

/// "Deleting or finishing a goal archives its habits." Listens to LOCAL
/// project changes (a goal deleted, alone or with its project, or newly
/// marked done) and archives the goal's live habits through [HabitService]
/// (so reminders and sync follow as for any archive). Habits are never
/// deleted, and reopening a goal does not unarchive them: that stays the
/// user's call. Remote changes are ignored: the device that made the change
/// archived the habits and synced them.
class GoalHabitsArchiver {
  final HabitService _habits;
  StreamSubscription<ProjectChangeEvent>? _sub;
  Future<void> _pending = Future.value();

  GoalHabitsArchiver(this._habits);

  void start(Stream<ProjectChangeEvent> localChanges) {
    _sub ??= localChanges.listen((e) {
      if (e.kind != ProjectEntityKind.goal) return;
      final goal = e.goal;
      final previous = e.previous;
      if (goal == null ||
          !goalEnded(goal, previous is Goal ? previous : null)) {
        return;
      }
      _pending = _pending.then((_) => archiveHabitsOf(goal.id));
    });
  }

  /// Completes when the archives triggered so far are written (tests).
  Future<void> get idle => _pending;

  /// Archives every live, active habit of [goalId]. Returns their ids.
  Future<List<String>> archiveHabitsOf(String goalId) async {
    final all = _habits.repository.getHabits();
    final ids = <String>[];
    for (final h in habitsOfGoal(all, goalId)) {
      if (h.archived) continue;
      await _habits.archiveHabit(h.id);
      ids.add(h.id);
    }
    return ids;
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
  }
}
