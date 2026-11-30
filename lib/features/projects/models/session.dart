import '../../../core/utils/dates.dart';
import 'clock_time.dart';

/// One occurrence of a project's time block on a calendar day. Computed
/// (see `expandSessions`), never stored; only the user's attended mark
/// (`SessionMark`) and a per-session change (`SessionOverride`) are stored.
///
/// A moved session (`SessionOverride` of kind moved) keeps its identity
/// ([originalDate], used by [key], attended marks, focus sessions and
/// overrides) but shows on [date] at [startTime]–[endTime].
class Session {
  final String timeBlockId;
  final String projectId;

  /// The block's label (`null` when it has none).
  final String? label;

  /// Date-only (local): the day it takes place (the new day when moved).
  final DateTime date;
  final ClockTime startTime;
  final ClockTime endTime;

  /// Whether the user marked it attended (`false` when unknown).
  final bool attended;

  /// Date-only (local): the day the block's recurrence put it on (its
  /// identity). Equals [date] unless [moved].
  final DateTime originalDate;

  /// Whether a `SessionOverride` moved it.
  final bool moved;

  Session({
    required this.timeBlockId,
    required this.projectId,
    this.label,
    required DateTime date,
    required this.startTime,
    required this.endTime,
    this.attended = false,
    DateTime? originalDate,
    this.moved = false,
  })  : date = dateOnly(date),
        originalDate = dateOnly(originalDate ?? date);

  /// Local start (wall clock on [date]).
  DateTime get start => startTime.on(date);

  /// Local end (wall clock on [date]).
  DateTime get end => endTime.on(date);

  /// Same key as `SessionMark.keyFor(timeBlockId, originalDate)` (and
  /// `SessionOverride.keyFor`).
  String get key => '$timeBlockId|${dateKey(originalDate)}';

  Session withAttended(bool attended) => Session(
        timeBlockId: timeBlockId,
        projectId: projectId,
        label: label,
        date: date,
        startTime: startTime,
        endTime: endTime,
        attended: attended,
        originalDate: originalDate,
        moved: moved,
      );

  @override
  bool operator ==(Object other) =>
      other is Session &&
      other.timeBlockId == timeBlockId &&
      other.projectId == projectId &&
      other.label == label &&
      other.date == date &&
      other.startTime == startTime &&
      other.endTime == endTime &&
      other.attended == attended &&
      other.originalDate == originalDate &&
      other.moved == moved;

  @override
  int get hashCode => Object.hash(timeBlockId, projectId, label, date,
      startTime, endTime, attended, originalDate, moved);

  @override
  String toString() =>
      'Session($timeBlockId, ${dateKey(date)} $startTime–$endTime'
      '${moved ? ' (moved from ${dateKey(originalDate)})' : ''}'
      '${attended ? ', attended' : ''})';
}
