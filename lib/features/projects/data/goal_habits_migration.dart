/// One-off conversion of a goal's CONSISTENT ACTIONS into daily HABITS
/// linked to that goal (implementation plan Phase 4, "Habits linked to
/// goals"; docs/PROJECTS.md "Habits for a goal"):
///
/// * every live (not tombstoned) consistent action becomes a habit with
///   THE SAME ID, `name` = the action's text, a daily schedule, no
///   reminder, `goalId` = the action's goal, `startDate` = the day of the
///   migration (no back-dated "missed" days), and the action's
///   `createdAt` / `updatedAt` (so two devices that migrate the same
///   action produce the same habit and last-write-wins settles it);
/// * the habit is archived when its goal is deleted or done (like "deleting
///   or finishing a goal archives its habits"); a goal that is not on this
///   device (yet) keeps the link, and the habit shows under "Not linked to
///   a goal" until the goal arrives;
/// * a habit that already exists with that id (pulled from another device,
///   or a tombstone the user deleted) is never touched;
/// * each new habit is queued for sync (`habit:<id>` in the sync queue).
///
/// The consistent actions themselves are left untouched, locally and on
/// the server: older app versions still read and write them through the
/// `consistent-actions` function. They are retired later (docs/PROJECTS.md).
///
/// Works on raw JSON through [StringStore]s, like `projects_storage_migration
/// .dart`, so it is testable in memory and never emits HabitService events
/// (no XP, no "created" reminders). Idempotent: guarded by
/// `goalHabitsVersion` in the `projects_meta` box, written last; every step
/// is also safe to re-run after a crash (existing ids are skipped).
library;

import 'dart:convert';
import 'dart:developer' as developer;

import '../../../core/utils/dates.dart';
import '../../../data/models/habit_schedule.dart';
import '../../../data/sync/change_recorder.dart';
import '../../../data/sync/string_store.dart';
import '../../../data/sync/sync_queue.dart';

/// The current version of this migration (marker value).
const goalHabitsMigrationVersion = 1;

/// Emoji of a habit made from a consistent action.
const migratedHabitEmoji = '🎯';

/// Colour of a habit made from a consistent action (`HabitPalette` ocean;
/// kept as an int so the data layer stays free of Flutter).
const migratedHabitColor = 0xFF4361EE;

/// A habit name is at most 200 characters (server `habits.name`), a
/// consistent action's text up to 500: longer texts are cut.
const maxMigratedNameLength = 200;

const _markerKey = 'goalHabitsVersion';

/// The stores the migration reads and writes.
class GoalHabitsStores {
  /// `projects_meta`: holds the marker.
  final StringStore meta;

  /// `project_consistent_actions` (read only).
  final StringStore consistentActions;

  /// `project_goals` (read only).
  final StringStore goals;

  /// `habits` (`Habit.toJson()` per id).
  final StringStore habits;

  /// The sync queue box (`null`: no sync, e.g. tests).
  final StringStore? syncQueue;

  const GoalHabitsStores({
    required this.meta,
    required this.consistentActions,
    required this.goals,
    required this.habits,
    this.syncQueue,
  });
}

/// Whether the migration already ran on this device.
bool goalHabitsMigrated(StringStore meta) =>
    (int.tryParse(meta.get(_markerKey) ?? '') ?? 0) >=
    goalHabitsMigrationVersion;

/// Converts the consistent actions unless already done. Returns the ids of
/// the habits created (empty when it had already run).
Future<List<String>> migrateConsistentActionsToHabits(
  GoalHabitsStores s, {
  DateTime Function() now = DateTime.now,
}) async {
  if (goalHabitsMigrated(s.meta)) return const [];
  final today = dateOnly(now());
  final created = <String>[];
  var seq = _maxSeq(s.syncQueue);

  for (final key in s.consistentActions.keys) {
    final action = _decode(s.consistentActions, key);
    if (action == null) continue;
    final id = action['id'];
    final goalId = action['goalId'];
    final text = action['text'];
    final createdAt = action['createdAt'];
    if (id is! String || goalId is! String || text is! String) continue;
    if (createdAt is! String) continue;
    if (action['deletedAt'] != null) continue;
    final name = _limit(text.trim(), maxMigratedNameLength);
    if (name.isEmpty) continue;
    // Never overwrite a habit (or a habit tombstone) with this id.
    if (s.habits.get(id) != null) continue;

    final goal = _decode(s.goals, goalId);
    final archived =
        goal != null && (goal['deletedAt'] != null || goal['status'] == 'done');
    final habit = <String, dynamic>{
      'id': id,
      'name': name,
      'emoji': migratedHabitEmoji,
      'colorValue': migratedHabitColor,
      'schedule': const DailySchedule().toJson(),
      'reminderTime': null,
      'createdAt': createdAt,
      'startDate': dateKey(today),
      'archived': archived,
      'updatedAt': action['updatedAt'] ?? createdAt,
      'deletedAt': null,
      'goalId': goalId,
    };
    await s.habits.put(id, jsonEncode(habit));
    created.add(id);

    final queue = s.syncQueue;
    if (queue != null) {
      final queueKey = SyncQueueEntry.keyFor(SyncEntityType.habit, id);
      if (queue.get(queueKey) == null) {
        seq++;
        await queue.put(
          queueKey,
          jsonEncode(
            SyncQueueEntry(
              type: SyncEntityType.habit,
              id: id,
              seq: seq,
              queuedAt: now(),
            ).toJson(),
          ),
        );
      }
    }
  }

  await s.meta.put(_markerKey, '$goalHabitsMigrationVersion');
  return created;
}

String _limit(String s, int max) {
  final runes = s.runes;
  return runes.length <= max
      ? s
      : String.fromCharCodes(runes.take(max)).trimRight();
}

int _maxSeq(StringStore? queue) {
  var max = 0;
  if (queue == null) return max;
  for (final key in queue.keys) {
    final seq = _decode(queue, key)?['seq'];
    if (seq is num && seq.toInt() > max) max = seq.toInt();
  }
  return max;
}

Map<String, dynamic>? _decode(StringStore store, String key) {
  final raw = store.get(key);
  if (raw == null) return null;
  try {
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  } on Object catch (e) {
    developer.log('Skipping unreadable $key: $e', name: 'GoalHabitsMigration');
    return null;
  }
}

/// Opens the Hive boxes and runs [migrateConsistentActionsToHabits]
/// (`main.dart`, after `migrateHiveProjectsStorage` and BEFORE the habit
/// repository and the sync queue load the same boxes). [boxPrefix]
/// isolates test data. The boxes it opened stay open for the repositories.
Future<List<String>> migrateHiveGoalHabits({
  String boxPrefix = '',
  StringStore? syncQueue,
}) async {
  final meta = await HiveStringStore.open('${boxPrefix}projects_meta');
  if (goalHabitsMigrated(meta)) return const [];
  Future<HiveStringStore> open(String name) =>
      HiveStringStore.open('$boxPrefix$name');
  return migrateConsistentActionsToHabits(
    GoalHabitsStores(
      meta: meta,
      consistentActions: await open('project_consistent_actions'),
      goals: await open('project_goals'),
      habits: await open('habits'),
      syncQueue: syncQueue,
    ),
  );
}
