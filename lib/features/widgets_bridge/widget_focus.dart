/// The `focus` object of the widget snapshot (`hq_widget_snapshot`): the
/// running or paused focus session, or the next time blocks, for the Focus
/// widget. Schema: `docs/WIDGETS.md` ("Focus widget").
library;

import '../../core/utils/dates.dart';
import '../focus/models/focus_session.dart';
import '../projects/domain/sessions.dart';
import '../projects/models/projects_data.dart';
import '../projects/models/session.dart';
import '../projects/ui/widgets/project_widgets.dart' show projectColor;
import 'widget_constants.dart';

String _hex(int color) =>
    '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

String _cut(String s) {
  final t = s.trim();
  if (t.length <= WidgetFocus.maxTextLength) return t;
  return '${t.substring(0, WidgetFocus.maxTextLength - 1)}…';
}

DateTime? _parseUtc(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toUtc() : null;

/// The running or paused focus session as the widgets see it.
class WidgetFocusSession {
  final String id;
  final String timeBlockId;

  /// `yyyy-MM-dd`, the block session's day.
  final String date;

  /// The block label, else the project name.
  final String label;

  /// The project name.
  final String project;
  final String projectId;

  /// ARGB (`0xAARRGGBB`), the app's project colour.
  final int color;
  final DateTime startedAt;

  /// When it ends if it keeps running (UTC). Count down to it.
  final DateTime plannedEnd;

  /// Set while paused (UTC); the countdown is frozen at
  /// [remainingSeconds].
  final DateTime? pausedAt;

  /// While paused: the frozen seconds left to show (`plannedEnd −
  /// pausedAt`). `null` while running (count down to [plannedEnd]; a value
  /// that changes every second would rewrite the snapshot on every write).
  final int? remainingSeconds;

  const WidgetFocusSession({
    required this.id,
    required this.timeBlockId,
    required this.date,
    required this.label,
    required this.project,
    required this.projectId,
    required this.color,
    required this.startedAt,
    required this.plannedEnd,
    this.pausedAt,
    this.remainingSeconds,
  });

  bool get paused => pausedAt != null;

  Map<String, dynamic> toJson() => {
    'id': id,
    'timeBlockId': timeBlockId,
    'date': date,
    'label': label,
    'project': project,
    'projectId': projectId,
    'color': color,
    'colorHex': _hex(color),
    'startedAt': startedAt.toUtc().toIso8601String(),
    'plannedEnd': plannedEnd.toUtc().toIso8601String(),
    'paused': paused,
    'pausedAt': pausedAt?.toUtc().toIso8601String(),
    'remainingSeconds': remainingSeconds,
  };

  static WidgetFocusSession? fromJson(Map<String, dynamic> json) {
    final startedAt = _parseUtc(json['startedAt']);
    final plannedEnd = _parseUtc(json['plannedEnd']);
    if (startedAt == null || plannedEnd == null) return null;
    return WidgetFocusSession(
      id: json['id'] as String? ?? '',
      timeBlockId: json['timeBlockId'] as String? ?? '',
      date: json['date'] as String? ?? '',
      label: json['label'] as String? ?? '',
      project: json['project'] as String? ?? '',
      projectId: json['projectId'] as String? ?? '',
      color: (json['color'] as num?)?.toInt() ?? 0xFF7C4DFF,
      startedAt: startedAt,
      plannedEnd: plannedEnd,
      pausedAt: _parseUtc(json['pausedAt']),
      remainingSeconds: (json['remainingSeconds'] as num?)?.toInt(),
    );
  }
}

/// One upcoming (or in-progress) block session.
class WidgetFocusBlock {
  final String timeBlockId;
  final String projectId;

  /// The block label, else the project name.
  final String label;

  /// The project name.
  final String project;

  /// ARGB (`0xAARRGGBB`).
  final int color;

  /// `yyyy-MM-dd` (local day).
  final String date;

  /// Local wall-clock `HH:mm` (for display).
  final String start;
  final String end;

  /// The same start and end as instants (UTC), for countdowns and timeline
  /// scheduling.
  final DateTime startsAt;
  final DateTime endsAt;

  const WidgetFocusBlock({
    required this.timeBlockId,
    required this.projectId,
    required this.label,
    required this.project,
    required this.color,
    required this.date,
    required this.start,
    required this.end,
    required this.startsAt,
    required this.endsAt,
  });

  Map<String, dynamic> toJson() => {
    'timeBlockId': timeBlockId,
    'projectId': projectId,
    'label': label,
    'project': project,
    'color': color,
    'colorHex': _hex(color),
    'date': date,
    'start': start,
    'end': end,
    'startsAt': startsAt.toUtc().toIso8601String(),
    'endsAt': endsAt.toUtc().toIso8601String(),
  };

  static WidgetFocusBlock? fromJson(Map<String, dynamic> json) {
    final startsAt = _parseUtc(json['startsAt']);
    final endsAt = _parseUtc(json['endsAt']);
    if (startsAt == null || endsAt == null) return null;
    return WidgetFocusBlock(
      timeBlockId: json['timeBlockId'] as String? ?? '',
      projectId: json['projectId'] as String? ?? '',
      label: json['label'] as String? ?? '',
      project: json['project'] as String? ?? '',
      color: (json['color'] as num?)?.toInt() ?? 0xFF7C4DFF,
      date: json['date'] as String? ?? '',
      start: json['start'] as String? ?? '',
      end: json['end'] as String? ?? '',
      startsAt: startsAt,
      endsAt: endsAt,
    );
  }
}

/// The `focus` object: what the Focus widget shows.
class WidgetFocus {
  /// `FeatureFlags.focusTimer`. Off: [session] is `null` and [next] empty
  /// (the widget shows its empty state).
  final bool enabled;

  /// The running or paused session, or `null`.
  final WidgetFocusSession? session;

  /// The next block sessions (at most [maxNext]) whose end is after the
  /// write time, soonest first, excluding [session]'s block session and the
  /// ones already attended or focused on.
  final List<WidgetFocusBlock> next;

  const WidgetFocus({
    required this.enabled,
    this.session,
    this.next = const [],
  });

  static const disabled = WidgetFocus(enabled: false);

  static const maxNext = 5;

  /// How many days ahead (after today) the next blocks are looked for.
  static const lookAheadDays = 7;

  static const maxTextLength = 40;

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'uri': WidgetConstants.focusUri,
    'session': session?.toJson(),
    'next': [for (final b in next) b.toJson()],
  };

  factory WidgetFocus.fromJson(Map<String, dynamic> json) => WidgetFocus(
    enabled: json['enabled'] as bool? ?? false,
    session: json['session'] is Map
        ? WidgetFocusSession.fromJson(
            Map<String, dynamic>.from(json['session'] as Map),
          )
        : null,
    next: [
      for (final b in (json['next'] as List? ?? const []))
        if (b is Map) ?WidgetFocusBlock.fromJson(Map<String, dynamic>.from(b)),
    ],
  );
}

/// Pure builder of the `focus` object.
///
/// * [enabled] false (`FeatureFlags.focusTimer` off) → [WidgetFocus.disabled].
/// * [active] → `session` (the running or paused one; ignored when its time
///   block is gone).
/// * `next`: the sessions of the non-archived projects from today to
///   [WidgetFocus.lookAheadDays] days ahead whose end is after [now], minus
///   the active session's one, attended ones and ones [hasFocusSession]
///   says were already focused on; at most [WidgetFocus.maxNext].
WidgetFocus buildWidgetFocus({
  required bool enabled,
  required ProjectsData? data,
  required FocusSession? active,
  bool Function(String timeBlockId, DateTime date)? hasFocusSession,
  required DateTime now,
}) {
  if (!enabled || data == null) return WidgetFocus.disabled;
  WidgetFocusSession? session;
  final a = active;
  if (a != null && a.isActive) {
    final block = data.timeBlock(a.timeBlockId);
    final project = block == null ? null : data.project(block.projectId);
    if (block != null && project != null) {
      final blockLabel = block.label?.trim();
      session = WidgetFocusSession(
        id: a.id,
        timeBlockId: a.timeBlockId,
        date: dateKey(a.date),
        label: _cut(
          blockLabel == null || blockLabel.isEmpty ? project.name : blockLabel,
        ),
        project: _cut(project.name),
        projectId: project.id,
        color: projectColor(project.id).toARGB32(),
        startedAt: a.startedAt.toUtc(),
        plannedEnd: a.plannedEnd.toUtc(),
        pausedAt: a.pausedAt?.toUtc(),
        remainingSeconds: a.isPaused ? a.remainingAt(now).inSeconds : null,
      );
    }
  }
  final today = dateOnly(now);
  final sessions = sessionsInRange(
    data,
    from: today,
    to: addDays(today, WidgetFocus.lookAheadDays),
    includeArchivedProjects: false,
  );
  final next = <WidgetFocusBlock>[];
  for (final Session s in sessions) {
    if (next.length >= WidgetFocus.maxNext) break;
    if (!s.end.isAfter(now)) continue;
    if (s.attended) continue;
    if (session != null &&
        s.timeBlockId == session.timeBlockId &&
        dateKey(s.originalDate) == session.date) {
      continue;
    }
    if (hasFocusSession?.call(s.timeBlockId, s.originalDate) ?? false) continue;
    final project = data.project(s.projectId);
    if (project == null) continue;
    final label = s.label?.trim();
    next.add(
      WidgetFocusBlock(
        timeBlockId: s.timeBlockId,
        projectId: s.projectId,
        label: _cut(label == null || label.isEmpty ? project.name : label),
        project: _cut(project.name),
        color: projectColor(project.id).toARGB32(),
        date: dateKey(s.originalDate),
        start: s.startTime.toString(),
        end: s.endTime.toString(),
        startsAt: s.start.toUtc(),
        endsAt: s.end.toUtc(),
      ),
    );
  }
  return WidgetFocus(enabled: true, session: session, next: next);
}
