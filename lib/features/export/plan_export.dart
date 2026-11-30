import 'dart:convert';

import '../../core/utils/dates.dart';
import '../../data/models/check_in.dart';
import '../../data/models/habit.dart';
import '../../data/repositories/habit_repository.dart';
import '../focus/models/focus_session.dart';
import '../onboarding/models/goal_profile.dart';
import '../projects/data/project_repository.dart';
import '../projects/models/consistent_action.dart';
import '../projects/models/goal.dart';
import '../projects/models/plan_task.dart';
import '../projects/models/project.dart';
import '../projects/models/session_mark.dart';
import '../projects/models/session_override.dart';
import '../projects/models/time_block.dart';

/// A habit with its done check-ins (oldest first).
class ExportedHabit {
  final Habit habit;
  final List<CheckIn> checkIns;

  ExportedHabit(this.habit, List<CheckIn> checkIns)
    : checkIns = List.unmodifiable(checkIns);
}

/// Everything "Export my plan" writes: every VISIBLE record of the user's
/// plan at [exportedAt]. Format: docs/EXPORT.md (versioned by
/// [formatVersion]).
///
/// Tombstones (and records hidden because a parent is deleted) are left
/// out, and so are check-ins that are not done: the export is what the
/// user sees, not the sync history.
class PlanExport {
  /// The `format` field: identifies a Perseveo plan export.
  static const formatName = 'perseveo-plan-export';

  /// The `version` field. Bump it (and document the change in
  /// docs/EXPORT.md) when a field is renamed, removed or changes meaning.
  /// Adding a field is not a breaking change.
  static const formatVersion = 1;

  /// When the export was made (UTC).
  final DateTime exportedAt;

  final List<Project> projects;
  final List<Goal> goals;
  final List<PlanTask> planTasks;
  final List<TimeBlock> timeBlocks;
  final List<ConsistentAction> consistentActions;
  final List<SessionMark> sessionMarks;
  final List<SessionOverride> sessionOverrides;
  final List<FocusSession> focusSessions;
  final List<GoalProfile> goalProfiles;
  final List<ExportedHabit> habits;

  PlanExport({
    required DateTime exportedAt,
    List<Project> projects = const [],
    List<Goal> goals = const [],
    List<PlanTask> planTasks = const [],
    List<TimeBlock> timeBlocks = const [],
    List<ConsistentAction> consistentActions = const [],
    List<SessionMark> sessionMarks = const [],
    List<SessionOverride> sessionOverrides = const [],
    List<FocusSession> focusSessions = const [],
    List<GoalProfile> goalProfiles = const [],
    List<ExportedHabit> habits = const [],
  }) : exportedAt = exportedAt.toUtc(),
       projects = List.unmodifiable(projects),
       goals = List.unmodifiable(goals),
       planTasks = List.unmodifiable(planTasks),
       timeBlocks = List.unmodifiable(timeBlocks),
       consistentActions = List.unmodifiable(consistentActions),
       sessionMarks = List.unmodifiable(sessionMarks),
       sessionOverrides = List.unmodifiable(sessionOverrides),
       focusSessions = List.unmodifiable(focusSessions),
       goalProfiles = List.unmodifiable(goalProfiles),
       habits = List.unmodifiable(habits);

  /// Collects the visible records from both repositories.
  ///
  /// Order: projects, goals and time blocks by creation, plan tasks by
  /// position, consistent actions by sort order (as the app shows them);
  /// session marks and overrides by date then time block; focus sessions
  /// by start; goal profiles by goal order; habits by creation, their
  /// check-ins by date.
  factory PlanExport.collect({
    required ProjectRepository projects,
    required HabitRepository habits,
    required DateTime now,
  }) {
    final data = projects.getData();
    final blockIds = {for (final b in data.timeBlocks) b.id};
    final goalOrder = {
      for (final (i, g) in data.goals.indexed) g.id: i,
    };

    int byDateThenBlock(DateTime ad, String ab, DateTime bd, String bb) {
      final c = ad.compareTo(bd);
      return c != 0 ? c : ab.compareTo(bb);
    }

    final marks = data.sessionMarks.values.toList()
      ..sort(
        (a, b) => byDateThenBlock(a.date, a.timeBlockId, b.date, b.timeBlockId),
      );
    final overrides = data.sessionOverrides.values.toList()
      ..sort(
        (a, b) => byDateThenBlock(a.date, a.timeBlockId, b.date, b.timeBlockId),
      );
    final focus =
        projects
            .getAllFocusSessionRecords()
            .where((f) => !f.isDeleted && blockIds.contains(f.timeBlockId))
            .toList()
          ..sort((a, b) {
            final c = a.startedAt.compareTo(b.startedAt);
            return c != 0 ? c : a.id.compareTo(b.id);
          });
    final profiles =
        projects
            .getAllGoalProfileRecords()
            .where((p) => !p.isDeleted && goalOrder.containsKey(p.goalId))
            .toList()
          ..sort((a, b) {
            final c = goalOrder[a.goalId]!.compareTo(goalOrder[b.goalId]!);
            return c != 0 ? c : a.id.compareTo(b.id);
          });

    final liveHabits = habits.getHabits();
    final doneByHabit = <String, List<CheckIn>>{};
    for (final c in habits.getAllCheckIns()) {
      if (c.isDone) (doneByHabit[c.habitId] ??= []).add(c);
    }
    final exportedHabits = [
      for (final h in liveHabits)
        ExportedHabit(
          h,
          (doneByHabit[h.id] ?? [])..sort((a, b) => a.date.compareTo(b.date)),
        ),
    ];

    return PlanExport(
      exportedAt: now,
      projects: data.projects,
      goals: data.goals,
      planTasks: data.planTasks,
      timeBlocks: data.timeBlocks,
      consistentActions: data.consistentActions,
      sessionMarks: marks,
      sessionOverrides: overrides,
      focusSessions: focus,
      goalProfiles: profiles,
      habits: exportedHabits,
    );
  }

  /// The JSON document (docs/EXPORT.md). Every record uses the same shape
  /// as the app's own storage and sync contract; habits carry their
  /// check-ins in a nested `checkIns` list.
  Map<String, dynamic> toJson() => {
    'format': formatName,
    'version': formatVersion,
    'exportedAt': exportedAt.toIso8601String(),
    'projects': [for (final x in projects) x.toJson()],
    'goals': [for (final x in goals) x.toJson()],
    'planTasks': [for (final x in planTasks) x.toJson()],
    'timeBlocks': [for (final x in timeBlocks) x.toJson()],
    'consistentActions': [for (final x in consistentActions) x.toJson()],
    'sessionMarks': [for (final x in sessionMarks) x.toJson()],
    'sessionOverrides': [for (final x in sessionOverrides) x.toJson()],
    'focusSessions': [for (final x in focusSessions) x.toJson()],
    'goalProfiles': [for (final x in goalProfiles) x.toJson()],
    'habits': [
      for (final h in habits)
        {
          ...h.habit.toJson(),
          'checkIns': [for (final c in h.checkIns) c.toJson()],
        },
    ],
  };

  /// Pretty-printed [toJson] (2-space indent, trailing newline).
  String toJsonString() =>
      '${const JsonEncoder.withIndent('  ').convert(toJson())}\n';

  /// Reads an export back. Throws [FormatException] when it is not a
  /// Perseveo plan export or its version is newer than this app knows.
  /// Missing lists read as empty (a newer minor addition never breaks an
  /// older reader; an older file lacking a newer list still reads).
  factory PlanExport.fromJson(Map<String, dynamic> json) {
    if (json['format'] != formatName) {
      throw FormatException('Not a Perseveo plan export', json['format']);
    }
    final version = json['version'];
    if (version is! int || version < 1 || version > formatVersion) {
      throw FormatException('Unsupported export version', version);
    }
    List<T> list<T>(String key, T Function(Map<String, dynamic>) parse) => [
      for (final e in (json[key] as List?) ?? const [])
        parse(Map<String, dynamic>.from(e as Map)),
    ];
    return PlanExport(
      exportedAt: DateTime.parse(json['exportedAt'] as String),
      projects: list('projects', Project.fromJson),
      goals: list('goals', Goal.fromJson),
      planTasks: list('planTasks', PlanTask.fromJson),
      timeBlocks: list('timeBlocks', TimeBlock.fromJson),
      consistentActions: list('consistentActions', ConsistentAction.fromJson),
      sessionMarks: list('sessionMarks', SessionMark.fromJson),
      sessionOverrides: list('sessionOverrides', SessionOverride.fromJson),
      focusSessions: list('focusSessions', FocusSession.fromJson),
      goalProfiles: list('goalProfiles', GoalProfile.fromJson),
      habits: list(
        'habits',
        (h) => ExportedHabit(Habit.fromJson(h), [
          for (final c in (h['checkIns'] as List?) ?? const [])
            CheckIn.fromJson(Map<String, dynamic>.from(c as Map)),
        ]),
      ),
    );
  }

  /// Parses [source] (see [PlanExport.fromJson]).
  static PlanExport parse(String source) =>
      PlanExport.fromJson(Map<String, dynamic>.from(jsonDecode(source) as Map));

  /// The base file name, e.g. `perseveo-plan-2026-11-30` (local date).
  String get fileBaseName => 'perseveo-plan-${dateKey(exportedAt.toLocal())}';
}
