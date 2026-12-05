import '../../focus/models/focus_session.dart';
import '../../onboarding/models/goal_profile.dart';
import '../data/project_repository.dart';
import '../models/consistent_action.dart';
import '../models/goal.dart';
import '../models/plan_task.dart';
import '../models/project.dart';
import '../models/session_mark.dart';
import '../models/session_override.dart';
import '../models/time_block.dart';

enum ProjectChangeType { created, updated, archived, unarchived, deleted }

/// Emitted by `ProjectService` after a project, goal, plan task, time block,
/// consistent action or session override (a moved / shrunk / skipped
/// session) was persisted (like `HabitChangeEvent`). The notification
/// planner re-plans on every event, so a moved session gets its reminders
/// at the new time.
///
/// Local events never have [kind] [ProjectEntityKind.sessionMark]
/// (attendance has its own `SessionAttendanceEvent`) or
/// [ProjectEntityKind.focusSession] (`FocusService.events`); both appear
/// only on `ProjectService.remoteChanges`. `archived` / `unarchived` only occur for
/// projects. Deleting a parent emits one `deleted` event per deleted
/// record (children first, the parent last).
class ProjectChangeEvent {
  final ProjectChangeType type;
  final ProjectEntityKind kind;

  /// The record after the change (for `deleted`: the tombstone).
  final Object record;

  /// The record before the change (`null` for `created`).
  final Object? previous;

  const ProjectChangeEvent({
    required this.type,
    required this.kind,
    required this.record,
    this.previous,
  });

  /// The record's id.
  String get id => switch (record) {
        Project r => r.id,
        Goal r => r.id,
        PlanTask r => r.id,
        TimeBlock r => r.id,
        ConsistentAction r => r.id,
        SessionMark r => r.key,
        FocusSession r => r.id,
        SessionOverride r => r.key,
        GoalProfile r => r.id,
        _ => throw StateError('Unexpected record $record'),
      };

  Project? get project => record is Project ? record as Project : null;
  Goal? get goal => record is Goal ? record as Goal : null;
  PlanTask? get planTask => record is PlanTask ? record as PlanTask : null;
  TimeBlock? get timeBlock =>
      record is TimeBlock ? record as TimeBlock : null;
  FocusSession? get focusSession =>
      record is FocusSession ? record as FocusSession : null;
  SessionOverride? get sessionOverride =>
      record is SessionOverride ? record as SessionOverride : null;
  GoalProfile? get goalProfile =>
      record is GoalProfile ? record as GoalProfile : null;
  ConsistentAction? get consistentAction =>
      record is ConsistentAction ? record as ConsistentAction : null;

  @override
  String toString() => 'ProjectChangeEvent(${type.name}, ${kind.name}, $id)';
}

/// Emitted by `ProjectService` after the user marked a session attended
/// (or un-marked it). The XP task listens to this (like `CompletionEvent`).
/// Never emitted for data that arrived through sync.
class SessionAttendanceEvent {
  final String timeBlockId;
  final String projectId;

  /// Date-only (local).
  final DateTime date;
  final bool attended;

  const SessionAttendanceEvent({
    required this.timeBlockId,
    required this.projectId,
    required this.date,
    required this.attended,
  });

  @override
  bool operator ==(Object other) =>
      other is SessionAttendanceEvent &&
      other.timeBlockId == timeBlockId &&
      other.projectId == projectId &&
      other.date == date &&
      other.attended == attended;

  @override
  int get hashCode =>
      Object.hash(timeBlockId, projectId, date, attended);

  @override
  String toString() =>
      'SessionAttendanceEvent($timeBlockId, $date, $attended)';
}
