import 'dart:async';

import 'package:uuid/uuid.dart';

import '../../../core/utils/dates.dart';
import '../../../core/utils/stamps.dart';
import '../../focus/models/focus_session.dart';
import '../../onboarding/models/goal_profile.dart';
import '../data/project_repository.dart';
import '../models/clock_time.dart';
import '../models/consistent_action.dart';
import '../models/goal.dart';
import '../models/plan_task.dart';
import '../models/project.dart';
import '../models/projects_data.dart';
import '../models/session_mark.dart';
import '../models/session_override.dart';
import '../models/time_block.dart';
import 'overlap.dart';
import 'project_events.dart';
import 'sessions.dart';

/// Application service for every projects mutation (mirrors
/// `HabitService`). Screens, notifications and the game engine use it
/// through `projectServiceProvider` so events stay consistent.
///
/// * Unknown / deleted ids throw [StateError]; invalid input throws
///   [ArgumentError]; a clashing time block throws
///   [TimeBlockOverlapException] and nothing is saved.
/// * Events fire after the repository write; no event when nothing changed.
/// * Status is never changed automatically.
class ProjectService {
  final ProjectRepository _repository;
  final DateTime Function() _now;
  final String Function() _newId;

  final _changes = StreamController<ProjectChangeEvent>.broadcast();
  final _remoteChanges = StreamController<ProjectChangeEvent>.broadcast();
  final _attendance = StreamController<SessionAttendanceEvent>.broadcast();

  ProjectService(
    this._repository, {
    DateTime Function()? now,
    String Function()? idGenerator,
  })  : _now = now ?? DateTime.now,
        _newId = idGenerator ?? const Uuid().v4;

  ProjectRepository get repository => _repository;

  /// The current visible snapshot.
  ProjectsData get data => _repository.getData();

  /// Today's date according to the injected clock.
  DateTime get today => dateOnly(_now());

  /// Local changes (after persistence).
  Stream<ProjectChangeEvent> get changes => _changes.stream;

  /// Changes that arrived through sync ([applyRemote]) or a local wipe
  /// ([clearLocalData]). Notifications listen to both streams; the game
  /// engine only to local events.
  Stream<ProjectChangeEvent> get remoteChanges => _remoteChanges.stream;

  /// Attended marks set / removed by the user.
  Stream<SessionAttendanceEvent> get attendanceEvents => _attendance.stream;

  // Projects -----------------------------------------------------------------

  Future<Project> createProject({required String name}) async {
    final now = _now();
    final p = Project(
      id: _newId(),
      name: _required(name, 'name'),
      createdAt: now,
      updatedAt: now.toUtc(),
    );
    await _repository.save(ProjectRecords(projects: [p]));
    _emit(ProjectChangeType.created, ProjectEntityKind.project, p);
    return p;
  }

  /// Saves an edited project (name / archived). Emits `archived` /
  /// `unarchived` when the flag changed, else `updated`.
  Future<Project> updateProject(Project edited) async {
    final previous = _project(edited.id);
    final p = edited.copyWith(
      name: _required(edited.name, 'name'),
      updatedAt: nextStamp(_now(), previous.updatedAt),
      deletedAt: () => null,
    );
    if (p == previous) return previous;
    await _repository.save(ProjectRecords(projects: [p]));
    final type = previous.archived == p.archived
        ? ProjectChangeType.updated
        : (p.archived ? ProjectChangeType.archived : ProjectChangeType.unarchived);
    _emit(type, ProjectEntityKind.project, p, previous);
    return p;
  }

  Future<Project> renameProject(String id, String name) =>
      updateProject(_project(id).copyWith(name: name));

  Future<Project> archiveProject(String id, {bool archived = true}) =>
      updateProject(_project(id).copyWith(archived: archived));

  /// Soft-deletes the project and all of its goals (with their plan tasks
  /// and consistent actions) and time blocks (session marks are hidden
  /// with their block).
  Future<void> deleteProject(String id) async {
    final p = _project(id);
    final d = data;
    final goals = d.goalsOf(id);
    await _deleteCascade(
      projects: [p],
      goals: goals,
      planTasks: [for (final g in goals) ...d.planTasksOf(g.id)],
      consistentActions: [
        for (final g in goals) ...d.consistentActionsOf(g.id),
      ],
      timeBlocks: d.timeBlocksOf(id),
      goalProfiles: [for (final g in goals) ..._liveProfilesOf(g.id)],
    );
  }

  // Goals --------------------------------------------------------------------

  Future<Goal> createGoal({
    required String projectId,
    required String title,
    required DateTime deadline,
    GoalStatus status = GoalStatus.notStarted,
  }) async {
    _project(projectId);
    final now = _now();
    final g = Goal(
      id: _newId(),
      projectId: projectId,
      title: _required(title, 'title'),
      deadline: deadline,
      status: status,
      createdAt: now,
      updatedAt: now.toUtc(),
    );
    await _repository.save(ProjectRecords(goals: [g]));
    _emit(ProjectChangeType.created, ProjectEntityKind.goal, g);
    return g;
  }

  /// Creates a goal together with its plan tasks and consistent actions in
  /// one repository write (the new-goal wizard). Tasks get positions and
  /// actions sort orders `0…n-1` in the given order. Everything is validated
  /// before anything is saved; then one `created` event fires per record,
  /// the goal first. The status is always [GoalStatus.notStarted].
  Future<Goal> createGoalWithChildren({
    required String projectId,
    required String title,
    required DateTime deadline,
    List<({String title, DateTime? deliveryDate})> planTasks = const [],
    List<String> consistentActions = const [],
  }) async {
    _project(projectId);
    final now = _now();
    final stamp = now.toUtc();
    final g = Goal(
      id: _newId(),
      projectId: projectId,
      title: _required(title, 'title'),
      deadline: dateOnly(deadline),
      createdAt: now,
      updatedAt: stamp,
    );
    final tasks = [
      for (var i = 0; i < planTasks.length; i++)
        PlanTask(
          id: _newId(),
          goalId: g.id,
          title: _required(planTasks[i].title, 'title'),
          deliveryDate: planTasks[i].deliveryDate == null
              ? null
              : dateOnly(planTasks[i].deliveryDate!),
          position: i,
          createdAt: now,
          updatedAt: stamp,
        ),
    ];
    final actions = [
      for (var i = 0; i < consistentActions.length; i++)
        ConsistentAction(
          id: _newId(),
          goalId: g.id,
          text: _required(consistentActions[i], 'text'),
          sortOrder: i,
          createdAt: now,
          updatedAt: stamp,
        ),
    ];
    await _repository.save(
      ProjectRecords(goals: [g], planTasks: tasks, consistentActions: actions),
    );
    _emit(ProjectChangeType.created, ProjectEntityKind.goal, g);
    for (final t in tasks) {
      _emit(ProjectChangeType.created, ProjectEntityKind.planTask, t);
    }
    for (final a in actions) {
      _emit(ProjectChangeType.created, ProjectEntityKind.consistentAction, a);
    }
    return g;
  }

  /// Saves an edited goal (title, deadline, status). The deadline does not
  /// affect the project's time blocks.
  Future<Goal> updateGoal(Goal edited) async {
    final previous = _goal(edited.id);
    if (edited.projectId != previous.projectId) {
      throw ArgumentError.value(edited.projectId, 'projectId', 'cannot change');
    }
    final g = edited.copyWith(
      title: _required(edited.title, 'title'),
      updatedAt: nextStamp(_now(), previous.updatedAt),
      deletedAt: () => null,
    );
    if (g == previous) return previous;
    await _repository.save(ProjectRecords(goals: [g]));
    _emit(ProjectChangeType.updated, ProjectEntityKind.goal, g, previous);
    return g;
  }

  /// Sets the status (manual only).
  Future<Goal> setGoalStatus(String id, GoalStatus status) =>
      updateGoal(_goal(id).copyWith(status: status));

  /// Soft-deletes the goal, its plan tasks and its consistent actions.
  Future<void> deleteGoal(String id) async {
    final g = _goal(id);
    final d = data;
    await _deleteCascade(
      goals: [g],
      planTasks: d.planTasksOf(id),
      consistentActions: d.consistentActionsOf(id),
      goalProfiles: _liveProfilesOf(id),
    );
  }

  // Plan tasks ---------------------------------------------------------------

  /// Adds a task at the end of the goal's plan.
  Future<PlanTask> addPlanTask({
    required String goalId,
    required String title,
    DateTime? deliveryDate,
  }) async {
    _goal(goalId);
    final existing = data.planTasksOf(goalId);
    final position = existing.isEmpty ? 0 : existing.last.position + 1;
    final now = _now();
    final task = PlanTask(
      id: _newId(),
      goalId: goalId,
      title: _required(title, 'title'),
      deliveryDate: deliveryDate,
      position: position,
      createdAt: now,
      updatedAt: now.toUtc(),
    );
    await _repository.save(ProjectRecords(planTasks: [task]));
    _emit(ProjectChangeType.created, ProjectEntityKind.planTask, task);
    return task;
  }

  /// Saves an edited task (title, delivery date, done, position).
  Future<PlanTask> updatePlanTask(PlanTask edited) async {
    final previous = _planTask(edited.id);
    if (edited.goalId != previous.goalId) {
      throw ArgumentError.value(edited.goalId, 'goalId', 'cannot change');
    }
    final task = edited.copyWith(
      title: _required(edited.title, 'title'),
      updatedAt: nextStamp(_now(), previous.updatedAt),
      deletedAt: () => null,
    );
    if (task == previous) return previous;
    await _repository.save(ProjectRecords(planTasks: [task]));
    _emit(ProjectChangeType.updated, ProjectEntityKind.planTask, task, previous);
    return task;
  }

  Future<PlanTask> setPlanTaskDone(String id, bool done) =>
      updatePlanTask(_planTask(id).copyWith(done: done));

  /// Reorders a goal's plan: [orderedIds] must be exactly its task ids.
  Future<void> reorderPlanTasks(String goalId, List<String> orderedIds) async {
    _goal(goalId);
    final tasks = {for (final t in data.planTasksOf(goalId)) t.id: t};
    _checkOrder(orderedIds, tasks.keys, 'task');
    final changed = <(PlanTask, PlanTask)>[];
    for (var i = 0; i < orderedIds.length; i++) {
      final before = tasks[orderedIds[i]]!;
      if (before.position == i) continue;
      changed.add((
        before.copyWith(position: i, updatedAt: nextStamp(_now(), before.updatedAt)),
        before,
      ));
    }
    if (changed.isEmpty) return;
    await _repository.save(
        ProjectRecords(planTasks: [for (final c in changed) c.$1]));
    for (final (t, before) in changed) {
      _emit(ProjectChangeType.updated, ProjectEntityKind.planTask, t, before);
    }
  }

  Future<void> deletePlanTask(String id) async {
    final task = _planTask(id);
    await _deleteCascade(planTasks: [task]);
  }

  // Consistent actions (text items of a goal) ---------------------------------

  /// Adds a consistent action at the end of the goal's list.
  Future<ConsistentAction> addConsistentAction({
    required String goalId,
    required String text,
  }) async {
    _goal(goalId);
    final existing = data.consistentActionsOf(goalId);
    final order = existing.isEmpty ? 0 : existing.last.sortOrder + 1;
    final now = _now();
    final a = ConsistentAction(
      id: _newId(),
      goalId: goalId,
      text: _required(text, 'text'),
      sortOrder: order,
      createdAt: now,
      updatedAt: now.toUtc(),
    );
    await _repository.save(ProjectRecords(consistentActions: [a]));
    _emit(ProjectChangeType.created, ProjectEntityKind.consistentAction, a);
    return a;
  }

  /// Saves an edited consistent action (text, sort order).
  Future<ConsistentAction> updateConsistentAction(
      ConsistentAction edited) async {
    final previous = _consistentAction(edited.id);
    if (edited.goalId != previous.goalId) {
      throw ArgumentError.value(edited.goalId, 'goalId', 'cannot change');
    }
    final a = edited.copyWith(
      text: _required(edited.text, 'text'),
      updatedAt: nextStamp(_now(), previous.updatedAt),
      deletedAt: () => null,
    );
    if (a == previous) return previous;
    await _repository.save(ProjectRecords(consistentActions: [a]));
    _emit(ProjectChangeType.updated, ProjectEntityKind.consistentAction, a,
        previous);
    return a;
  }

  /// Changes the text of a consistent action.
  Future<ConsistentAction> editConsistentAction(String id, String text) =>
      updateConsistentAction(_consistentAction(id).copyWith(text: text));

  /// Reorders a goal's consistent actions: [orderedIds] must be exactly
  /// its action ids.
  Future<void> reorderConsistentActions(
      String goalId, List<String> orderedIds) async {
    _goal(goalId);
    final items = {for (final a in data.consistentActionsOf(goalId)) a.id: a};
    _checkOrder(orderedIds, items.keys, 'consistent action');
    final changed = <(ConsistentAction, ConsistentAction)>[];
    for (var i = 0; i < orderedIds.length; i++) {
      final before = items[orderedIds[i]]!;
      if (before.sortOrder == i) continue;
      changed.add((
        before.copyWith(
            sortOrder: i, updatedAt: nextStamp(_now(), before.updatedAt)),
        before,
      ));
    }
    if (changed.isEmpty) return;
    await _repository.save(
        ProjectRecords(consistentActions: [for (final c in changed) c.$1]));
    for (final (a, before) in changed) {
      _emit(ProjectChangeType.updated, ProjectEntityKind.consistentAction, a,
          before);
    }
  }

  Future<void> deleteConsistentAction(String id) async {
    final a = _consistentAction(id);
    await _deleteCascade(consistentActions: [a]);
  }

  // Time blocks (of a project) -----------------------------------------------

  /// The blocks (any project) that [block] would clash with if saved. For
  /// live validation in forms.
  List<TimeBlockClash> clashesFor(TimeBlock block) =>
      findTimeBlockClashes(block, data);

  /// Creates a time block on a project. Throws [ArgumentError] when the
  /// end is not after the start (or the end date is before the start
  /// date), and [TimeBlockOverlapException] (nothing saved) when it
  /// overlaps another block of any project.
  Future<TimeBlock> createTimeBlock({
    required String projectId,
    String? label,
    required ClockTime startTime,
    required ClockTime endTime,
    required BlockRecurrence recurrence,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    _project(projectId);
    final now = _now();
    final b = TimeBlock(
      id: _newId(),
      projectId: projectId,
      label: label,
      startTime: startTime,
      endTime: endTime,
      recurrence: recurrence,
      startDate: startDate,
      endDate: endDate,
      createdAt: now,
      updatedAt: now.toUtc(),
    );
    _checkOverlap(b);
    await _repository.save(ProjectRecords(timeBlocks: [b]));
    _emit(ProjectChangeType.created, ProjectEntityKind.timeBlock, b);
    return b;
  }

  /// Saves an edited block (label, times, recurrence, start / end date).
  /// Throws [TimeBlockOverlapException] (nothing saved) when the new
  /// schedule overlaps; a label-only edit is never refused.
  Future<TimeBlock> updateTimeBlock(TimeBlock edited) async {
    final previous = _timeBlock(edited.id);
    if (edited.projectId != previous.projectId) {
      throw ArgumentError.value(edited.projectId, 'projectId', 'cannot change');
    }
    final b = edited.copyWith(
      updatedAt: nextStamp(_now(), previous.updatedAt),
      deletedAt: () => null,
    );
    if (b == previous) return previous;
    // A label-only edit cannot add a clash; skipping the check lets the user
    // rename a block that already clashes (merged or migrated data).
    final scheduleChanged = b.startTime != previous.startTime ||
        b.endTime != previous.endTime ||
        b.recurrence != previous.recurrence ||
        b.startDate != previous.startDate ||
        b.endDate != previous.endDate;
    if (scheduleChanged) _checkOverlap(b);
    await _repository.save(ProjectRecords(timeBlocks: [b]));
    _emit(ProjectChangeType.updated, ProjectEntityKind.timeBlock, b, previous);
    return b;
  }

  Future<void> deleteTimeBlock(String id) async {
    final b = _timeBlock(id);
    await _deleteCascade(timeBlocks: [b]);
  }

  // Sessions -----------------------------------------------------------------

  bool isAttended(String timeBlockId, DateTime date) =>
      data.isAttended(timeBlockId, date);

  /// Marks the session of [timeBlockId] on [date] attended (or not). No-op
  /// (no event) when unchanged. Throws [ArgumentError] for a future date
  /// or a day without a session of that block, [StateError] for an
  /// unknown block.
  Future<void> setSessionAttended(
    String timeBlockId,
    DateTime date,
    bool attended,
  ) async {
    final b = _timeBlock(timeBlockId);
    final d = dateOnly(date);
    if (d.isAfter(today)) {
      throw ArgumentError.value(date, 'date', 'cannot attend a future session');
    }
    if (!hasSessionOn(b, date: d)) {
      throw ArgumentError.value(
          date, 'date', 'no session of $timeBlockId that day');
    }
    if (isAttended(timeBlockId, d) == attended) return;
    final current = _repository.getSessionMarkRecord(timeBlockId, d);
    final mark = SessionMark(
      timeBlockId: timeBlockId,
      date: d,
      attended: attended,
      updatedAt: nextStamp(_now(), current?.updatedAt),
    );
    await _repository.save(ProjectRecords(sessionMarks: [mark]));
    _attendance.add(SessionAttendanceEvent(
      timeBlockId: timeBlockId,
      projectId: b.projectId,
      date: d,
      attended: attended,
    ));
  }

  // Session overrides (the missed-block path) --------------------------------

  /// The visible override of the session of [timeBlockId] originally on
  /// [date], or `null`.
  SessionOverride? sessionOverride(String timeBlockId, DateTime date) =>
      data.sessionOverride(timeBlockId, date);

  /// Moves the session of [timeBlockId] originally on [date] to [newDate]
  /// at [startTime]–[endTime] (a moved `SessionOverride`; moving again
  /// replaces it). Emits a `sessionOverride` change, which re-plans its
  /// reminders. Throws [StateError] for an unknown block, [ArgumentError]
  /// for a day without a session of that block, a new day before today or
  /// an end not after the start, and [SessionOverlapException] (nothing
  /// saved) when the new time overlaps another session.
  Future<SessionOverride> moveSession(
    String timeBlockId,
    DateTime date, {
    required DateTime newDate,
    required ClockTime startTime,
    required ClockTime endTime,
  }) async {
    final b = _timeBlock(timeBlockId);
    final d = _checkSession(b, date);
    final to = dateOnly(newDate);
    if (to.isBefore(today)) {
      throw ArgumentError.value(newDate, 'newDate', 'cannot move to the past');
    }
    if (!startTime.isBefore(endTime)) {
      throw ArgumentError.value(endTime, 'endTime', 'must be after start');
    }
    final clashes = findSessionClashes(
      date: to,
      start: startTime,
      end: endTime,
      sessions: sessionsInRange(data, from: to, to: to),
      exceptKey: SessionOverride.keyFor(timeBlockId, d),
    );
    if (clashes.isNotEmpty) {
      throw SessionOverlapException(to, startTime, endTime, clashes);
    }
    return _writeOverride(SessionOverride.moved(
      timeBlockId: timeBlockId,
      date: d,
      newDate: to,
      startTime: startTime,
      endTime: endTime,
      updatedAt: _stampFor(timeBlockId, d),
    ));
  }

  /// Records that the user did a short focus session instead of the
  /// session of [timeBlockId] on [date] (the focus session itself is
  /// started by `FocusService`). The session stays where it was.
  Future<SessionOverride> shrinkSession(String timeBlockId, DateTime date) =>
      _simpleOverride(timeBlockId, date, SessionOverrideKind.shrunk);

  /// Lets the session of [timeBlockId] on [date] go: it no longer appears
  /// anywhere (no reminder either).
  Future<SessionOverride> skipSession(String timeBlockId, DateTime date) =>
      _simpleOverride(timeBlockId, date, SessionOverrideKind.skipped);

  /// Removes the override (the session is back on its schedule). No-op
  /// when there is none.
  Future<void> clearSessionOverride(String timeBlockId, DateTime date) async {
    final previous = data.sessionOverride(timeBlockId, date);
    if (previous == null) return;
    final at = nextStamp(_now(), previous.updatedAt);
    final o = previous.copyWith(updatedAt: at, deletedAt: () => at);
    await _repository.save(ProjectRecords(sessionOverrides: [o]));
    _emit(ProjectChangeType.deleted, ProjectEntityKind.sessionOverride, o,
        previous);
  }

  Future<SessionOverride> _simpleOverride(
      String timeBlockId, DateTime date, SessionOverrideKind kind) {
    final d = _checkSession(_timeBlock(timeBlockId), date);
    return _writeOverride(SessionOverride(
      timeBlockId: timeBlockId,
      date: d,
      kind: kind,
      updatedAt: _stampFor(timeBlockId, d),
    ));
  }

  DateTime _checkSession(TimeBlock b, DateTime date) {
    final d = dateOnly(date);
    if (!hasSessionOn(b, date: d)) {
      throw ArgumentError.value(date, 'date', 'no session of ${b.id} that day');
    }
    return d;
  }

  DateTime _stampFor(String timeBlockId, DateTime date) => nextStamp(
      _now(), _repository.getSessionOverrideRecord(timeBlockId, date)?.updatedAt);

  Future<SessionOverride> _writeOverride(SessionOverride o) async {
    final previous = data.sessionOverride(o.timeBlockId, o.date);
    await _repository.save(ProjectRecords(sessionOverrides: [o]));
    _emit(
        previous == null ? ProjectChangeType.created : ProjectChangeType.updated,
        ProjectEntityKind.sessionOverride,
        o,
        previous);
    return o;
  }

  /// Flips the attended mark; returns the new state.
  Future<bool> toggleSessionAttended(String timeBlockId, DateTime date) async {
    final next = !isAttended(timeBlockId, date);
    await setSessionAttended(timeBlockId, date, next);
    return next;
  }

  // Goal profiles (onboarding answers) ---------------------------------------

  /// The goal's live profile (the newest if sync ever brought two), or
  /// `null`.
  GoalProfile? goalProfileOf(String goalId) {
    final live = _liveProfilesOf(goalId)
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return live.isEmpty ? null : live.first;
  }

  // The onboarding wizard ----------------------------------------------------

  /// Creates a whole plan in ONE repository write (the onboarding wizard,
  /// docs/PROJECTS.md "Onboarding"): a project, its goal, the plan tasks
  /// (positions `0…n-1`), weekly time blocks and the goal's profile.
  ///
  /// Everything is validated first: blank names / titles throw
  /// [ArgumentError]; a block that clashes with an existing block (any
  /// project) or with another block of this plan throws
  /// [TimeBlockOverlapException]. Then nothing is saved. After the write
  /// one `created` event fires per record (project, goal, tasks, blocks,
  /// profile), so sync, notifications and the game engine behave as for
  /// records made by hand.
  Future<({Project project, Goal goal, List<TimeBlock> timeBlocks})>
  createPlanFromWizard({
    required String projectName,
    required String goalTitle,
    required DateTime deadline,
    List<String> planTasks = const [],
    List<({ClockTime start, ClockTime end, Set<int> weekdays})> timeBlocks =
        const [],
    String? goalType,
    List<String> obstacles = const [],
    String? obstacleNote,
    List<String> helps = const [],
  }) async {
    final now = _now();
    final stamp = now.toUtc();
    final p = Project(
      id: _newId(),
      name: _required(projectName, 'projectName'),
      createdAt: now,
      updatedAt: stamp,
    );
    final g = Goal(
      id: _newId(),
      projectId: p.id,
      title: _required(goalTitle, 'goalTitle'),
      deadline: dateOnly(deadline),
      createdAt: now,
      updatedAt: stamp,
    );
    final tasks = [
      for (var i = 0; i < planTasks.length; i++)
        PlanTask(
          id: _newId(),
          goalId: g.id,
          title: _required(planTasks[i], 'title'),
          position: i,
          createdAt: now,
          updatedAt: stamp,
        ),
    ];
    final blocks = <TimeBlock>[];
    for (final spec in timeBlocks) {
      final b = TimeBlock(
        id: _newId(),
        projectId: p.id,
        startTime: spec.start,
        endTime: spec.end,
        recurrence: WeeklyRecurrence(spec.weekdays),
        startDate: dateOnly(now),
        createdAt: now,
        updatedAt: stamp,
      );
      final clashes = findTimeBlockClashes(b, data);
      for (final other in blocks) {
        final first = firstOverlapDate(b, other);
        if (first != null) {
          clashes.add(
              TimeBlockClash(block: other, project: p, firstDate: first));
        }
      }
      if (clashes.isNotEmpty) throw TimeBlockOverlapException(b, clashes);
      blocks.add(b);
    }
    final profile = GoalProfile(
      id: _newId(),
      goalId: g.id,
      goalType: goalType,
      obstacles: obstacles,
      obstacleNote: obstacleNote,
      helps: helps,
      createdAt: now,
      updatedAt: stamp,
    );
    await _repository.save(ProjectRecords(
      projects: [p],
      goals: [g],
      planTasks: tasks,
      timeBlocks: blocks,
      goalProfiles: [profile],
    ));
    _emit(ProjectChangeType.created, ProjectEntityKind.project, p);
    _emit(ProjectChangeType.created, ProjectEntityKind.goal, g);
    for (final t in tasks) {
      _emit(ProjectChangeType.created, ProjectEntityKind.planTask, t);
    }
    for (final b in blocks) {
      _emit(ProjectChangeType.created, ProjectEntityKind.timeBlock, b);
    }
    _emit(ProjectChangeType.created, ProjectEntityKind.goalProfile, profile);
    return (project: p, goal: g, timeBlocks: blocks);
  }

  // Sync / maintenance -------------------------------------------------------

  ProjectRecords _keepFocusPlans(ProjectRecords r) {
    if (!r.focusSessions.any((f) => !f.hasPlan)) return r;
    return ProjectRecords(
      projects: r.projects,
      goals: r.goals,
      planTasks: r.planTasks,
      timeBlocks: r.timeBlocks,
      consistentActions: r.consistentActions,
      sessionMarks: r.sessionMarks,
      focusSessions: [
        for (final f in r.focusSessions)
          if (f.hasPlan) f else _withLocalPlan(f),
      ],
      sessionOverrides: r.sessionOverrides,
      goalProfiles: r.goalProfiles,
    );
  }

  FocusSession _withLocalPlan(FocusSession remote) {
    final local = _repository.getFocusSessionRecord(remote.id);
    if (local == null || !local.hasPlan) return remote;
    return remote.copyWith(
      workMinutes: local.workMinutes,
      breakMinutes: local.breakMinutes,
      skippedBreaks: local.skippedBreaks,
    );
  }

  /// Applies records pulled from the server (already resolved by
  /// last-write-wins). No local events and no attendance events (no XP:
  /// the sync engine grants it silently through `GameEngine.reconcileSynced`);
  /// every changed record, session marks included, is announced on
  /// [remoteChanges] so the UI, notifications and calendar refresh.
  ///
  /// A pulled focus session WITHOUT a phase plan (written by an older app,
  /// or served before the backend stored the plan) keeps the plan of the
  /// local copy, like the server does (docs/FOCUS.md "Work and break
  /// phases"): a plan is never removed by sync.
  Future<void> applyRemote(ProjectRecords incoming) async {
    if (incoming.isEmpty) return;
    final records = _keepFocusPlans(incoming);
    final before = data;
    final marksBefore = {
      for (final m in records.sessionMarks)
        m.key: _repository.getSessionMarkRecord(m.timeBlockId, m.date),
    };
    final overridesBefore = {
      for (final o in records.sessionOverrides)
        o.key: _repository.getSessionOverrideRecord(o.timeBlockId, o.date),
    };
    final focusBefore = {
      for (final f in records.focusSessions)
        f.id: _repository.getFocusSessionRecord(f.id),
    };
    final profilesBefore = {
      for (final x in records.goalProfiles)
        x.id: _repository.getGoalProfileRecord(x.id),
    };
    await _repository.applyRemote(records);
    void announce(ProjectEntityKind kind, String id, Object record,
        bool deleted, Object? previous) {
      final ProjectChangeType type;
      if (deleted) {
        if (previous == null) return;
        type = ProjectChangeType.deleted;
      } else if (previous == null) {
        type = ProjectChangeType.created;
      } else if (record is Project &&
          previous is Project &&
          record.archived != previous.archived) {
        type = record.archived
            ? ProjectChangeType.archived
            : ProjectChangeType.unarchived;
      } else {
        type = ProjectChangeType.updated;
      }
      _remoteChanges.add(ProjectChangeEvent(
          type: type, kind: kind, record: record, previous: previous));
    }

    for (final r in records.projects) {
      announce(ProjectEntityKind.project, r.id, r, r.isDeleted,
          before.project(r.id));
    }
    for (final r in records.goals) {
      announce(ProjectEntityKind.goal, r.id, r, r.isDeleted, before.goal(r.id));
    }
    for (final r in records.planTasks) {
      announce(ProjectEntityKind.planTask, r.id, r, r.isDeleted,
          before.planTask(r.id));
    }
    for (final r in records.timeBlocks) {
      announce(ProjectEntityKind.timeBlock, r.id, r, r.isDeleted,
          before.timeBlock(r.id));
    }
    for (final r in records.consistentActions) {
      announce(ProjectEntityKind.consistentAction, r.id, r, r.isDeleted,
          before.consistentAction(r.id));
    }
    for (final m in records.sessionMarks) {
      final previous = marksBefore[m.key];
      _remoteChanges.add(ProjectChangeEvent(
          type: m.deletedAt != null
              ? ProjectChangeType.deleted
              : (previous == null
                  ? ProjectChangeType.created
                  : ProjectChangeType.updated),
          kind: ProjectEntityKind.sessionMark,
          record: m,
          previous: previous));
    }
    for (final o in records.sessionOverrides) {
      final previous = overridesBefore[o.key];
      _remoteChanges.add(ProjectChangeEvent(
          type: o.isDeleted
              ? ProjectChangeType.deleted
              : (previous == null || previous.isDeleted
                  ? ProjectChangeType.created
                  : ProjectChangeType.updated),
          kind: ProjectEntityKind.sessionOverride,
          record: o,
          previous: previous));
    }
    for (final f in records.focusSessions) {
      final previous = focusBefore[f.id];
      _remoteChanges.add(ProjectChangeEvent(
          type: f.isDeleted
              ? ProjectChangeType.deleted
              : (previous == null
                  ? ProjectChangeType.created
                  : ProjectChangeType.updated),
          kind: ProjectEntityKind.focusSession,
          record: f,
          previous: previous));
    }
    for (final x in records.goalProfiles) {
      final previous = profilesBefore[x.id];
      if (x.isDeleted && previous == null) continue;
      _remoteChanges.add(ProjectChangeEvent(
          type: x.isDeleted
              ? ProjectChangeType.deleted
              : (previous == null
                  ? ProjectChangeType.created
                  : ProjectChangeType.updated),
          kind: ProjectEntityKind.goalProfile,
          record: x,
          previous: previous));
    }
  }

  /// Wipes every local projects record (account switch / deletion).
  /// Announced on [remoteChanges] as deletions so notifications are
  /// cancelled.
  Future<void> clearLocalData() async {
    final d = data;
    final focus = _repository.getAllFocusSessionRecords();
    final profiles = [
      for (final x in _repository.getAllGoalProfileRecords())
        if (!x.isDeleted) x,
    ];
    await _repository.clearAll();
    void gone(ProjectEntityKind kind, Iterable<Object> records) {
      for (final r in records) {
        _remoteChanges.add(ProjectChangeEvent(
            type: ProjectChangeType.deleted, kind: kind, record: r));
      }
    }

    gone(ProjectEntityKind.focusSession, focus);
    gone(ProjectEntityKind.sessionOverride, d.sessionOverrides.values);
    gone(ProjectEntityKind.goalProfile, profiles);
    gone(ProjectEntityKind.timeBlock, d.timeBlocks);
    gone(ProjectEntityKind.consistentAction, d.consistentActions);
    gone(ProjectEntityKind.planTask, d.planTasks);
    gone(ProjectEntityKind.goal, d.goals);
    gone(ProjectEntityKind.project, d.projects);
  }

  Future<void> dispose() async {
    await _changes.close();
    await _remoteChanges.close();
    await _attendance.close();
  }

  // Helpers ------------------------------------------------------------------

  void _checkOverlap(TimeBlock b) {
    final clashes = findTimeBlockClashes(b, data);
    if (clashes.isNotEmpty) throw TimeBlockOverlapException(b, clashes);
  }

  static void _checkOrder(
      List<String> orderedIds, Iterable<String> ids, String what) {
    final set = ids.toSet();
    if (orderedIds.length != set.length ||
        orderedIds.toSet().length != set.length ||
        !orderedIds.every(set.contains)) {
      throw ArgumentError.value(orderedIds, 'orderedIds',
          'must list every $what of the goal exactly once');
    }
  }

  /// Tombstones the records in one write, then emits one `deleted` event
  /// per record, children first.
  Future<void> _deleteCascade({
    List<Project> projects = const [],
    List<Goal> goals = const [],
    List<PlanTask> planTasks = const [],
    List<ConsistentAction> consistentActions = const [],
    List<TimeBlock> timeBlocks = const [],
    List<GoalProfile> goalProfiles = const [],
  }) async {
    final now = _now();
    DateTime stamp(DateTime previous) => nextStamp(now, previous);
    final dp = [
      for (final x in projects)
        x.copyWith(
            updatedAt: stamp(x.updatedAt), deletedAt: () => stamp(x.updatedAt)),
    ];
    final dg = [
      for (final x in goals)
        x.copyWith(
            updatedAt: stamp(x.updatedAt), deletedAt: () => stamp(x.updatedAt)),
    ];
    final dk = [
      for (final x in planTasks)
        x.copyWith(
            updatedAt: stamp(x.updatedAt), deletedAt: () => stamp(x.updatedAt)),
    ];
    final dc = [
      for (final x in consistentActions)
        x.copyWith(
            updatedAt: stamp(x.updatedAt), deletedAt: () => stamp(x.updatedAt)),
    ];
    final db = [
      for (final x in timeBlocks)
        x.copyWith(
            updatedAt: stamp(x.updatedAt), deletedAt: () => stamp(x.updatedAt)),
    ];
    final dgp = [
      for (final x in goalProfiles)
        x.copyWith(
            updatedAt: stamp(x.updatedAt), deletedAt: () => stamp(x.updatedAt)),
    ];
    await _repository.save(ProjectRecords(
      projects: dp,
      goals: dg,
      planTasks: dk,
      consistentActions: dc,
      timeBlocks: db,
      goalProfiles: dgp,
    ));
    void emitAll(ProjectEntityKind kind, List<Object> after, List<Object> before) {
      for (var i = 0; i < after.length; i++) {
        _emit(ProjectChangeType.deleted, kind, after[i], before[i]);
      }
    }

    emitAll(ProjectEntityKind.goalProfile, dgp, goalProfiles);
    emitAll(ProjectEntityKind.timeBlock, db, timeBlocks);
    emitAll(ProjectEntityKind.consistentAction, dc, consistentActions);
    emitAll(ProjectEntityKind.planTask, dk, planTasks);
    emitAll(ProjectEntityKind.goal, dg, goals);
    emitAll(ProjectEntityKind.project, dp, projects);
  }

  void _emit(ProjectChangeType type, ProjectEntityKind kind, Object record,
      [Object? previous]) {
    _changes.add(ProjectChangeEvent(
        type: type, kind: kind, record: record, previous: previous));
  }

  static String _required(String value, String name) {
    final t = value.trim();
    if (t.isEmpty) throw ArgumentError.value(value, name, 'must not be empty');
    return t;
  }

  List<GoalProfile> _liveProfilesOf(String goalId) => [
        for (final x in _repository.getAllGoalProfileRecords())
          if (x.goalId == goalId && !x.isDeleted) x,
      ];

  Project _project(String id) =>
      data.project(id) ?? (throw StateError('Unknown project: $id'));

  Goal _goal(String id) =>
      data.goal(id) ?? (throw StateError('Unknown goal: $id'));

  TimeBlock _timeBlock(String id) =>
      data.timeBlock(id) ?? (throw StateError('Unknown time block: $id'));

  ConsistentAction _consistentAction(String id) =>
      data.consistentAction(id) ??
      (throw StateError('Unknown consistent action: $id'));

  PlanTask _planTask(String id) =>
      data.planTask(id) ?? (throw StateError('Unknown plan task: $id'));
}
