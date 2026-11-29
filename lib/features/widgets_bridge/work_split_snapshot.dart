/// The "Work split" widget snapshot (`hq_widget_worksplit_v1`): the
/// project sessions and goal deadlines of the current and next ISO week and
/// month, so the native widgets can render Today / Week / Month and roll
/// over at midnight without the app. Schema: `docs/WIDGETS.md`
/// ("Work split widget").
library;

import 'dart:convert';

import '../../core/utils/dates.dart';
import '../projects/domain/sessions.dart';
import '../projects/models/goal.dart';
import '../projects/models/projects_data.dart';
import '../projects/ui/widgets/project_widgets.dart' show projectColor;
import 'widget_constants.dart';

/// `state` values of the work split snapshot.
enum WorkSplitState {
  /// Signed in; [WorkSplitSnapshot.days] holds the data (possibly none).
  ok('ok'),

  /// Signed out: show an "Open Perseveo" prompt.
  signedOut('signedOut');

  final String wire;
  const WorkSplitState(this.wire);

  /// Unknown or missing values count as [signedOut].
  static WorkSplitState fromWire(Object? value) =>
      values.firstWhere((s) => s.wire == value, orElse: () => signedOut);
}

/// A project referenced by the sessions or deadlines of the snapshot.
class WorkSplitProject {
  final String id;
  final String name;

  /// ARGB, `0xAARRGGBB` (opaque), the same colour as in the app.
  final int color;

  const WorkSplitProject({
    required this.id,
    required this.name,
    required this.color,
  });

  String get colorHex =>
      '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  Map<String, dynamic> toJson() => {
    'name': name,
    'color': color,
    'colorHex': colorHex,
  };

  factory WorkSplitProject.fromJson(String id, Map<String, dynamic> json) =>
      WorkSplitProject(
        id: id,
        name: json['name'] as String? ?? '',
        color: (json['color'] as num?)?.toInt() ?? 0xFF7C4DFF,
      );
}

/// One session (a time block occurrence) on a day.
class WorkSplitSession {
  /// Local wall-clock `HH:mm`.
  final String start;

  /// Local wall-clock `HH:mm`, always after [start] (no session crosses
  /// midnight).
  final String end;
  final String projectId;

  /// The block label, or the project name when the block has none.
  final String label;
  final bool attended;

  const WorkSplitSession({
    required this.start,
    required this.end,
    required this.projectId,
    required this.label,
    required this.attended,
  });

  Map<String, dynamic> toJson() => {
    'start': start,
    'end': end,
    'projectId': projectId,
    'label': label,
    'attended': attended,
  };

  factory WorkSplitSession.fromJson(Map<String, dynamic> json) =>
      WorkSplitSession(
        start: json['start'] as String,
        end: json['end'] as String,
        projectId: json['projectId'] as String,
        label: json['label'] as String? ?? '',
        attended: json['attended'] as bool? ?? false,
      );
}

/// A goal whose deadline is on a day.
class WorkSplitDeadline {
  final String goalId;
  final String projectId;
  final String title;

  /// The goal is marked done.
  final bool done;

  const WorkSplitDeadline({
    required this.goalId,
    required this.projectId,
    required this.title,
    required this.done,
  });

  Map<String, dynamic> toJson() => {
    'goalId': goalId,
    'projectId': projectId,
    'title': title,
    'done': done,
  };

  factory WorkSplitDeadline.fromJson(Map<String, dynamic> json) =>
      WorkSplitDeadline(
        goalId: json['goalId'] as String,
        projectId: json['projectId'] as String,
        title: json['title'] as String? ?? '',
        done: json['done'] as bool? ?? false,
      );
}

/// One day with at least one session or deadline. [sessionCount] and
/// [deadlineCount] are the real totals; the lists hold at most the first
/// [WorkSplitSnapshot.maxSessionsPerDay] / [WorkSplitSnapshot.maxDeadlinesPerDay].
class WorkSplitDay {
  final int sessionCount;
  final List<WorkSplitSession> sessions;
  final int deadlineCount;
  final List<WorkSplitDeadline> deadlines;

  const WorkSplitDay({
    required this.sessionCount,
    required this.sessions,
    required this.deadlineCount,
    required this.deadlines,
  });

  Map<String, dynamic> toJson() => {
    'sessionCount': sessionCount,
    'sessions': [for (final s in sessions) s.toJson()],
    'deadlineCount': deadlineCount,
    'deadlines': [for (final d in deadlines) d.toJson()],
  };

  factory WorkSplitDay.fromJson(Map<String, dynamic> json) {
    final sessions = [
      for (final s in json['sessions'] as List? ?? const [])
        WorkSplitSession.fromJson(s as Map<String, dynamic>),
    ];
    final deadlines = [
      for (final d in json['deadlines'] as List? ?? const [])
        WorkSplitDeadline.fromJson(d as Map<String, dynamic>),
    ];
    return WorkSplitDay(
      sessionCount: (json['sessionCount'] as num?)?.toInt() ?? sessions.length,
      sessions: sessions,
      deadlineCount:
          (json['deadlineCount'] as num?)?.toInt() ?? deadlines.length,
      deadlines: deadlines,
    );
  }
}

/// The work split snapshot. See `docs/WIDGETS.md` for the JSON contract.
class WorkSplitSnapshot {
  /// At most this many sessions are listed per day (earliest first).
  static const maxSessionsPerDay = 6;

  /// At most this many deadlines are listed per day.
  static const maxDeadlinesPerDay = 3;

  /// Labels, project names and goal titles are cut to this many characters
  /// (with a trailing `…`).
  static const maxTextLength = 40;

  final int version;
  final WorkSplitState state;

  /// The local day the snapshot was built for (`yyyy-MM-dd`).
  final String today;

  /// When it was written (ISO-8601 UTC).
  final DateTime generatedAt;

  /// Monday of the week of [today], and of the next week.
  final String weekStart;
  final String nextWeekStart;

  /// First day of the month of [today], and of the next month.
  final String monthStart;
  final String nextMonthStart;

  /// The covered days, inclusive: every day in `[rangeStart, rangeEnd]`
  /// that is absent from [days] has no session and no deadline.
  final String rangeStart;
  final String rangeEnd;

  /// The projects referenced by [days], by id.
  final Map<String, WorkSplitProject> projects;

  /// Days with content, by `yyyy-MM-dd`, ascending.
  final Map<String, WorkSplitDay> days;

  const WorkSplitSnapshot({
    this.version = WidgetConstants.workSplitSchemaVersion,
    required this.state,
    required this.today,
    required this.generatedAt,
    required this.weekStart,
    required this.nextWeekStart,
    required this.monthStart,
    required this.nextMonthStart,
    required this.rangeStart,
    required this.rangeEnd,
    required this.projects,
    required this.days,
  });

  Map<String, dynamic> toJson() => {
    'version': version,
    'state': state.wire,
    'today': today,
    'generatedAt': generatedAt.toUtc().toIso8601String(),
    'weekStart': weekStart,
    'nextWeekStart': nextWeekStart,
    'monthStart': monthStart,
    'nextMonthStart': nextMonthStart,
    'rangeStart': rangeStart,
    'rangeEnd': rangeEnd,
    'projects': {for (final p in projects.values) p.id: p.toJson()},
    'days': {for (final e in days.entries) e.key: e.value.toJson()},
  };

  String encode() => jsonEncode(toJson());

  /// The JSON without [generatedAt], to skip rewriting unchanged content.
  String get contentKey {
    final json = toJson()..remove('generatedAt');
    return jsonEncode(json);
  }

  bool sameContentAs(WorkSplitSnapshot other) => contentKey == other.contentKey;

  factory WorkSplitSnapshot.fromJson(Map<String, dynamic> json) {
    final projects = json['projects'] as Map<String, dynamic>? ?? const {};
    final days = json['days'] as Map<String, dynamic>? ?? const {};
    return WorkSplitSnapshot(
      version:
          (json['version'] as num?)?.toInt() ??
          WidgetConstants.workSplitSchemaVersion,
      state: WorkSplitState.fromWire(json['state']),
      today: json['today'] as String,
      generatedAt: DateTime.parse(json['generatedAt'] as String),
      weekStart: json['weekStart'] as String,
      nextWeekStart: json['nextWeekStart'] as String,
      monthStart: json['monthStart'] as String,
      nextMonthStart: json['nextMonthStart'] as String,
      rangeStart: json['rangeStart'] as String,
      rangeEnd: json['rangeEnd'] as String,
      projects: {
        for (final e in projects.entries)
          e.key: WorkSplitProject.fromJson(
            e.key,
            e.value as Map<String, dynamic>,
          ),
      },
      days: {
        for (final e in days.entries)
          e.key: WorkSplitDay.fromJson(e.value as Map<String, dynamic>),
      },
    );
  }

  /// Decodes [raw]; `null` when missing or malformed.
  static WorkSplitSnapshot? tryDecode(String? raw) {
    if (raw == null) return null;
    try {
      return WorkSplitSnapshot.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } on Object {
      return null;
    }
  }
}

/// The days the snapshot covers for [today]: from the Monday of the week
/// holding the 1st of [today]'s month to the Sunday of the week holding the
/// last day of the NEXT month. This contains the current and next ISO week
/// and the full Monday-first grids (leading and trailing days) of the
/// current and next month.
({DateTime from, DateTime to}) workSplitRange(DateTime today) {
  final t = dateOnly(today);
  final from = startOfIsoWeek(startOfMonth(t));
  final lastOfNextMonth = DateTime(t.year, t.month + 2, 0);
  return (from: from, to: endOfIsoWeek(lastOfNextMonth));
}

String _cut(String s) {
  final t = s.trim();
  if (t.length <= WorkSplitSnapshot.maxTextLength) return t;
  return '${t.substring(0, WorkSplitSnapshot.maxTextLength - 1).trimRight()}…';
}

/// Builds the work split snapshot from the projects [data].
///
/// Sessions and deadlines of archived projects are left out (like the
/// Calendar's Work split view). Signed out ([signedIn] false) or with no
/// [data], the snapshot has the `signedOut` state and no days.
WorkSplitSnapshot buildWorkSplitSnapshot({
  required bool signedIn,
  required DateTime today,
  required ProjectsData? data,
  required DateTime now,
}) {
  final t = dateOnly(today);
  final range = workSplitRange(t);
  final weekStart = startOfIsoWeek(t);
  final monthStart = startOfMonth(t);
  final projects = <String, WorkSplitProject>{};
  final days = <String, WorkSplitDay>{};

  if (signedIn && data != null) {
    bool active(String projectId) =>
        !(data.project(projectId)?.archived ?? true);

    WorkSplitProject? projectRef(String id) {
      final p = data.project(id);
      if (p == null) return null;
      return projects[id] ??= WorkSplitProject(
        id: id,
        name: _cut(p.name),
        color: projectColor(id).toARGB32(),
      );
    }

    final sessionsByDay = <String, List<WorkSplitSession>>{};
    final sessionCounts = <String, int>{};
    for (final s in sessionsInRange(
      data,
      from: range.from,
      to: range.to,
      includeArchivedProjects: false,
    )) {
      final project = projectRef(s.projectId);
      if (project == null) continue;
      final key = dateKey(s.date);
      sessionCounts[key] = (sessionCounts[key] ?? 0) + 1;
      final list = sessionsByDay.putIfAbsent(key, () => []);
      if (list.length >= WorkSplitSnapshot.maxSessionsPerDay) continue;
      final label = s.label?.trim();
      list.add(
        WorkSplitSession(
          start: s.startTime.toString(),
          end: s.endTime.toString(),
          projectId: s.projectId,
          label: _cut(label == null || label.isEmpty ? project.name : label),
          attended: s.attended,
        ),
      );
    }

    final deadlinesByDay = <String, List<WorkSplitDeadline>>{};
    final deadlineCounts = <String, int>{};
    for (final g in data.goals) {
      if (!active(g.projectId)) continue;
      if (g.deadline.isBefore(range.from) || g.deadline.isAfter(range.to)) {
        continue;
      }
      if (projectRef(g.projectId) == null) continue;
      final key = dateKey(g.deadline);
      deadlineCounts[key] = (deadlineCounts[key] ?? 0) + 1;
      final list = deadlinesByDay.putIfAbsent(key, () => []);
      if (list.length >= WorkSplitSnapshot.maxDeadlinesPerDay) continue;
      list.add(
        WorkSplitDeadline(
          goalId: g.id,
          projectId: g.projectId,
          title: _cut(g.title),
          done: g.status == GoalStatus.done,
        ),
      );
    }

    final keys = {...sessionCounts.keys, ...deadlineCounts.keys}.toList()
      ..sort();
    for (final k in keys) {
      days[k] = WorkSplitDay(
        sessionCount: sessionCounts[k] ?? 0,
        sessions: List.unmodifiable(sessionsByDay[k] ?? const []),
        deadlineCount: deadlineCounts[k] ?? 0,
        deadlines: List.unmodifiable(deadlinesByDay[k] ?? const []),
      );
    }
  }

  return WorkSplitSnapshot(
    state: signedIn && data != null
        ? WorkSplitState.ok
        : WorkSplitState.signedOut,
    today: dateKey(t),
    generatedAt: now.toUtc(),
    weekStart: dateKey(weekStart),
    nextWeekStart: dateKey(addDays(weekStart, 7)),
    monthStart: dateKey(monthStart),
    nextMonthStart: dateKey(DateTime(t.year, t.month + 1)),
    rangeStart: dateKey(range.from),
    rangeEnd: dateKey(range.to),
    projects: Map.unmodifiable(projects),
    days: Map.unmodifiable(days),
  );
}
