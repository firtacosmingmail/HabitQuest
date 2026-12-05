import 'dart:async';

import '../../../data/repositories/watch.dart';
import '../../../data/sync/change_recorder.dart';
import '../../focus/models/focus_session.dart';
import '../../onboarding/models/goal_profile.dart';
import '../models/consistent_action.dart';
import '../models/goal.dart';
import '../models/plan_task.dart';
import '../models/project.dart';
import '../models/projects_data.dart';
import '../models/session_mark.dart';
import '../models/session_override.dart';
import '../models/time_block.dart';

/// The stored projects record kinds (focus sessions and session overrides
/// included: they hang off a time block and sync like session marks; goal
/// profiles hang off a goal).
enum ProjectEntityKind {
  project(SyncEntityType.project),
  goal(SyncEntityType.goal),
  planTask(SyncEntityType.planTask),
  timeBlock(SyncEntityType.timeBlock),
  consistentAction(SyncEntityType.consistentAction),
  sessionMark(SyncEntityType.sessionMark),
  focusSession(SyncEntityType.focusSession),
  sessionOverride(SyncEntityType.sessionOverride),
  goalProfile(SyncEntityType.goalProfile);

  const ProjectEntityKind(this.syncType);

  /// The matching sync queue type.
  final SyncEntityType syncType;
}

/// A batch of projects records to write (tombstones included).
class ProjectRecords {
  final List<Project> projects;
  final List<Goal> goals;
  final List<PlanTask> planTasks;
  final List<TimeBlock> timeBlocks;
  final List<ConsistentAction> consistentActions;
  final List<SessionMark> sessionMarks;
  final List<FocusSession> focusSessions;
  final List<SessionOverride> sessionOverrides;
  final List<GoalProfile> goalProfiles;

  const ProjectRecords({
    this.projects = const [],
    this.goals = const [],
    this.planTasks = const [],
    this.timeBlocks = const [],
    this.consistentActions = const [],
    this.sessionMarks = const [],
    this.focusSessions = const [],
    this.sessionOverrides = const [],
    this.goalProfiles = const [],
  });

  bool get isEmpty =>
      projects.isEmpty &&
      goals.isEmpty &&
      planTasks.isEmpty &&
      timeBlocks.isEmpty &&
      consistentActions.isEmpty &&
      sessionMarks.isEmpty &&
      focusSessions.isEmpty &&
      sessionOverrides.isEmpty &&
      goalProfiles.isEmpty;
}

/// Persistence boundary for projects, goals, plan tasks, time blocks,
/// consistent actions and session marks.
///
/// Implementations: `HiveProjectRepository` (app) and
/// `InMemoryProjectRepository` (tests). UI code goes through
/// `ProjectService` and the providers instead.
///
/// Records are never hard-deleted by local writes: deletion is a tombstone
/// (`deletedAt`) written by the service, hidden from [getData] (with its
/// descendants) but kept in the `getAll*Records` lists for sync.
abstract interface class ProjectRepository {
  /// Snapshot of every visible record (see `ProjectsData`).
  ProjectsData getData();

  /// Emits [getData] immediately, then after every change.
  Stream<ProjectsData> watchData();

  /// Every record, tombstones included (sync).
  List<Project> getAllProjectRecords();
  List<Goal> getAllGoalRecords();
  List<PlanTask> getAllPlanTaskRecords();
  List<TimeBlock> getAllTimeBlockRecords();
  List<ConsistentAction> getAllConsistentActionRecords();
  List<SessionMark> getAllSessionMarkRecords();
  List<FocusSession> getAllFocusSessionRecords();
  List<SessionOverride> getAllSessionOverrideRecords();
  List<GoalProfile> getAllGoalProfileRecords();

  /// Single records, tombstones included (`null` if unknown).
  Project? getProjectRecord(String id);
  Goal? getGoalRecord(String id);
  PlanTask? getPlanTaskRecord(String id);
  TimeBlock? getTimeBlockRecord(String id);
  ConsistentAction? getConsistentActionRecord(String id);
  SessionMark? getSessionMarkRecord(String timeBlockId, DateTime date);
  FocusSession? getFocusSessionRecord(String id);
  SessionOverride? getSessionOverrideRecord(String timeBlockId, DateTime date);
  GoalProfile? getGoalProfileRecord(String id);

  /// Local write: inserts or replaces [records] (keyed by id / mark key)
  /// in one batch, records each one for sync, then emits once. The caller
  /// stamps `updatedAt` / `deletedAt` (see `ProjectService`).
  Future<void> save(ProjectRecords records);

  /// Writes records that came from the server (already resolved by
  /// last-write-wins) without recording them for upload.
  Future<void> applyRemote(ProjectRecords records);

  /// Removes everything (account switch / account deletion).
  Future<void> clearAll();

  /// Releases resources.
  Future<void> close();
}

/// Shared [ProjectRepository] logic over an in-memory cache of every
/// record. Subclasses persist with [persist]; reads come from the cache.
abstract class CachedProjectRepository implements ProjectRepository {
  CachedProjectRepository({this.recorder});

  /// Notified of local writes (the sync queue); `null` = no sync.
  final ChangeRecorder? recorder;

  final Map<String, Project> projectRecords = {};
  final Map<String, Goal> goalRecords = {};
  final Map<String, PlanTask> planTaskRecords = {};
  final Map<String, TimeBlock> timeBlockRecords = {};
  final Map<String, ConsistentAction> consistentActionRecords = {};
  final Map<String, SessionMark> sessionMarkRecords = {};
  final Map<String, FocusSession> focusSessionRecords = {};
  final Map<String, SessionOverride> sessionOverrideRecords = {};
  final Map<String, GoalProfile> goalProfileRecords = {};

  final _changes = StreamController<void>.broadcast(sync: true);
  ProjectsData? _cache;

  /// Persists JSON records of one kind (`null` value = remove the key).
  Future<void> persist(
    ProjectEntityKind kind,
    Map<String, Map<String, dynamic>?> changes,
  );

  Future<void> clearStorage();

  Future<void> closeStorage();

  /// Loads records into the cache (subclass `open` / seeding).
  void cacheRecords(ProjectRecords r) {
    for (final p in r.projects) {
      projectRecords[p.id] = p;
    }
    for (final g in r.goals) {
      goalRecords[g.id] = g;
    }
    for (final t in r.planTasks) {
      planTaskRecords[t.id] = t;
    }
    for (final b in r.timeBlocks) {
      timeBlockRecords[b.id] = b;
    }
    for (final a in r.consistentActions) {
      consistentActionRecords[a.id] = a;
    }
    for (final m in r.sessionMarks) {
      sessionMarkRecords[m.key] = m;
    }
    for (final f in r.focusSessions) {
      focusSessionRecords[f.id] = f;
    }
    for (final o in r.sessionOverrides) {
      sessionOverrideRecords[o.key] = o;
    }
    for (final x in r.goalProfiles) {
      goalProfileRecords[x.id] = x;
    }
    _cache = null;
  }

  @override
  ProjectsData getData() => _cache ??= ProjectsData.fromRecords(
        projects: projectRecords.values,
        goals: goalRecords.values,
        planTasks: planTaskRecords.values,
        timeBlocks: timeBlockRecords.values,
        consistentActions: consistentActionRecords.values,
        sessionMarks: sessionMarkRecords.values,
        sessionOverrides: sessionOverrideRecords.values,
      );

  @override
  Stream<ProjectsData> watchData() => watchValue(getData, _changes.stream);

  @override
  List<Project> getAllProjectRecords() => projectRecords.values.toList();
  @override
  List<Goal> getAllGoalRecords() => goalRecords.values.toList();
  @override
  List<PlanTask> getAllPlanTaskRecords() => planTaskRecords.values.toList();
  @override
  List<TimeBlock> getAllTimeBlockRecords() =>
      timeBlockRecords.values.toList();
  @override
  List<ConsistentAction> getAllConsistentActionRecords() =>
      consistentActionRecords.values.toList();
  @override
  List<SessionMark> getAllSessionMarkRecords() =>
      sessionMarkRecords.values.toList();
  @override
  List<FocusSession> getAllFocusSessionRecords() =>
      focusSessionRecords.values.toList();
  @override
  List<GoalProfile> getAllGoalProfileRecords() =>
      goalProfileRecords.values.toList();

  @override
  List<SessionOverride> getAllSessionOverrideRecords() =>
      sessionOverrideRecords.values.toList();

  @override
  Project? getProjectRecord(String id) => projectRecords[id];
  @override
  Goal? getGoalRecord(String id) => goalRecords[id];
  @override
  PlanTask? getPlanTaskRecord(String id) => planTaskRecords[id];
  @override
  TimeBlock? getTimeBlockRecord(String id) => timeBlockRecords[id];
  @override
  ConsistentAction? getConsistentActionRecord(String id) =>
      consistentActionRecords[id];
  @override
  SessionMark? getSessionMarkRecord(String timeBlockId, DateTime date) =>
      sessionMarkRecords[SessionMark.keyFor(timeBlockId, date)];
  @override
  FocusSession? getFocusSessionRecord(String id) => focusSessionRecords[id];
  @override
  SessionOverride? getSessionOverrideRecord(
          String timeBlockId, DateTime date) =>
      sessionOverrideRecords[SessionOverride.keyFor(timeBlockId, date)];
  @override
  GoalProfile? getGoalProfileRecord(String id) => goalProfileRecords[id];

  @override
  Future<void> save(ProjectRecords records) async {
    if (records.isEmpty) return;
    final r = recorder;
    if (r != null) {
      for (final (kind, key) in _keys(records)) {
        await r.recordChange(kind.syncType, key);
      }
    }
    await _write(records);
  }

  @override
  Future<void> applyRemote(ProjectRecords records) async {
    if (records.isEmpty) return;
    await _write(records);
  }

  Future<void> _write(ProjectRecords r) async {
    cacheRecords(r);
    if (r.projects.isNotEmpty) {
      await persist(ProjectEntityKind.project,
          {for (final x in r.projects) x.id: x.toJson()});
    }
    if (r.goals.isNotEmpty) {
      await persist(ProjectEntityKind.goal,
          {for (final x in r.goals) x.id: x.toJson()});
    }
    if (r.planTasks.isNotEmpty) {
      await persist(ProjectEntityKind.planTask,
          {for (final x in r.planTasks) x.id: x.toJson()});
    }
    if (r.timeBlocks.isNotEmpty) {
      await persist(ProjectEntityKind.timeBlock,
          {for (final x in r.timeBlocks) x.id: x.toJson()});
    }
    if (r.consistentActions.isNotEmpty) {
      await persist(ProjectEntityKind.consistentAction,
          {for (final x in r.consistentActions) x.id: x.toJson()});
    }
    if (r.sessionMarks.isNotEmpty) {
      await persist(ProjectEntityKind.sessionMark,
          {for (final x in r.sessionMarks) x.key: x.toJson()});
    }
    if (r.focusSessions.isNotEmpty) {
      await persist(ProjectEntityKind.focusSession,
          {for (final x in r.focusSessions) x.id: x.toJson()});
    }
    if (r.sessionOverrides.isNotEmpty) {
      await persist(ProjectEntityKind.sessionOverride,
          {for (final x in r.sessionOverrides) x.key: x.toJson()});
    }
    if (r.goalProfiles.isNotEmpty) {
      await persist(ProjectEntityKind.goalProfile,
          {for (final x in r.goalProfiles) x.id: x.toJson()});
    }
    _changed();
  }

  Iterable<(ProjectEntityKind, String)> _keys(ProjectRecords r) sync* {
    for (final x in r.projects) {
      yield (ProjectEntityKind.project, x.id);
    }
    for (final x in r.goals) {
      yield (ProjectEntityKind.goal, x.id);
    }
    for (final x in r.planTasks) {
      yield (ProjectEntityKind.planTask, x.id);
    }
    for (final x in r.timeBlocks) {
      yield (ProjectEntityKind.timeBlock, x.id);
    }
    for (final x in r.consistentActions) {
      yield (ProjectEntityKind.consistentAction, x.id);
    }
    for (final x in r.sessionMarks) {
      yield (ProjectEntityKind.sessionMark, x.key);
    }
    for (final x in r.focusSessions) {
      yield (ProjectEntityKind.focusSession, x.id);
    }
    for (final x in r.sessionOverrides) {
      yield (ProjectEntityKind.sessionOverride, x.key);
    }
    for (final x in r.goalProfiles) {
      yield (ProjectEntityKind.goalProfile, x.id);
    }
  }

  @override
  Future<void> clearAll() async {
    projectRecords.clear();
    goalRecords.clear();
    planTaskRecords.clear();
    timeBlockRecords.clear();
    consistentActionRecords.clear();
    sessionMarkRecords.clear();
    focusSessionRecords.clear();
    sessionOverrideRecords.clear();
    goalProfileRecords.clear();
    await clearStorage();
    _changed();
  }

  @override
  Future<void> close() async {
    await _changes.close();
    await closeStorage();
  }

  void _changed() {
    _cache = null;
    if (!_changes.isClosed) _changes.add(null);
  }
}

/// Non-persistent [ProjectRepository] for tests and previews.
class InMemoryProjectRepository extends CachedProjectRepository {
  InMemoryProjectRepository({
    ProjectRecords seed = const ProjectRecords(),
    super.recorder,
  }) {
    cacheRecords(seed);
  }

  @override
  Future<void> persist(
    ProjectEntityKind kind,
    Map<String, Map<String, dynamic>?> changes,
  ) async {}

  @override
  Future<void> clearStorage() async {}

  @override
  Future<void> closeStorage() async {}
}
