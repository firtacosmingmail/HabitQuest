import '../../../core/utils/dates.dart';
import '../../projects/models/json.dart';

/// How a focus session ended.
enum FocusOutcome {
  /// The user finished (early or on time), or the block ran to its end.
  finished,

  /// The user stopped without finishing. Never marks the session attended.
  abandoned,
}

/// One focus timer run on a session (a time block on a calendar day).
///
/// State is stored as **timestamps**, never as a ticking counter, so a
/// session survives the app being killed: everything (remaining time,
/// focused time, paused or not) is derived from the fields and a clock.
///
/// * Running: `endedAt == null && pausedAt == null`.
/// * Paused: `pausedAt != null` (since then the clock is stopped).
/// * Ended: `endedAt != null`, with an [outcome].
///
/// [plannedEnd] always means "when it ends if it keeps running": a resume
/// pushes it back by the length of the pause (and adds that to
/// [pausedSeconds]), so a countdown to [plannedEnd] is always right while
/// running. Synced like the projects records (last-write-wins on
/// [updatedAt], tombstone [deletedAt]).
class FocusSession {
  final String id;

  /// The `TimeBlock.id`.
  final String timeBlockId;

  /// Date-only (local) of the session the user is working on.
  final DateTime date;

  /// When the timer started (UTC).
  final DateTime startedAt;

  /// When it ends if it keeps running (UTC).
  final DateTime plannedEnd;

  /// When the current pause began (UTC); `null` when not paused.
  final DateTime? pausedAt;

  /// Seconds spent in pauses that are over (the current one excluded).
  final int pausedSeconds;

  /// When it ended (UTC); `null` while active.
  final DateTime? endedAt;

  /// `null` while active.
  final FocusOutcome? outcome;

  final DateTime createdAt;

  /// Last change (UTC), last-write-wins.
  final DateTime updatedAt;

  /// Tombstone (UTC); `null` when alive.
  final DateTime? deletedAt;

  FocusSession({
    required this.id,
    required this.timeBlockId,
    required DateTime date,
    required DateTime startedAt,
    required DateTime plannedEnd,
    DateTime? pausedAt,
    this.pausedSeconds = 0,
    DateTime? endedAt,
    this.outcome,
    required DateTime createdAt,
    required DateTime updatedAt,
    DateTime? deletedAt,
  })  : date = dateOnly(date),
        startedAt = startedAt.toUtc(),
        plannedEnd = plannedEnd.toUtc(),
        pausedAt = pausedAt?.toUtc(),
        endedAt = endedAt?.toUtc(),
        createdAt = createdAt.toUtc(),
        updatedAt = updatedAt.toUtc(),
        deletedAt = deletedAt?.toUtc();

  bool get isDeleted => deletedAt != null;

  /// Not ended and not deleted (running or paused).
  bool get isActive => endedAt == null && !isDeleted;

  bool get isPaused => isActive && pausedAt != null;

  bool get isRunning => isActive && pausedAt == null;

  bool get isEnded => endedAt != null;

  /// The length it was planned for (the block's length unless started with
  /// a custom duration): [plannedEnd] − [startedAt] − every pause so far.
  Duration get plannedLength =>
      plannedEnd.difference(startedAt) - Duration(seconds: pausedSeconds);

  /// Time actually focused at [now] (pauses excluded, never negative,
  /// never past the end).
  Duration focusedAt(DateTime now) {
    final stop = endedAt ?? pausedAt ?? _min(now.toUtc(), plannedEnd);
    final d = stop.difference(startedAt) -
        Duration(seconds: pausedSeconds);
    return d.isNegative ? Duration.zero : d;
  }

  /// Time left at [now] (frozen while paused, zero once ended or due).
  Duration remainingAt(DateTime now) {
    if (isEnded) return Duration.zero;
    final from = pausedAt ?? now.toUtc();
    final d = plannedEnd.difference(from);
    return d.isNegative ? Duration.zero : d;
  }

  /// Running and [plannedEnd] has passed: the block is done.
  bool isDueAt(DateTime now) =>
      isRunning && !now.toUtc().isBefore(plannedEnd);

  static DateTime _min(DateTime a, DateTime b) => a.isBefore(b) ? a : b;

  FocusSession copyWith({
    DateTime? plannedEnd,
    DateTime? Function()? pausedAt,
    int? pausedSeconds,
    DateTime? Function()? endedAt,
    FocusOutcome? Function()? outcome,
    DateTime? updatedAt,
    DateTime? Function()? deletedAt,
  }) =>
      FocusSession(
        id: id,
        timeBlockId: timeBlockId,
        date: date,
        startedAt: startedAt,
        plannedEnd: plannedEnd ?? this.plannedEnd,
        pausedAt: pausedAt != null ? pausedAt() : this.pausedAt,
        pausedSeconds: pausedSeconds ?? this.pausedSeconds,
        endedAt: endedAt != null ? endedAt() : this.endedAt,
        outcome: outcome != null ? outcome() : this.outcome,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
      );

  /// Contract JSON (docs/FOCUS.md, supabase/API.md "focus-sessions").
  Map<String, dynamic> toJson() => {
        'id': id,
        'timeBlockId': timeBlockId,
        'date': dateKey(date),
        'startedAt': formatTimestamp(startedAt),
        'plannedEnd': formatTimestamp(plannedEnd),
        'pausedAt': formatOptionalTimestamp(pausedAt),
        'pausedSeconds': pausedSeconds,
        'endedAt': formatOptionalTimestamp(endedAt),
        'outcome': outcome?.name,
        'createdAt': formatTimestamp(createdAt),
        'updatedAt': formatTimestamp(updatedAt),
        'deletedAt': formatOptionalTimestamp(deletedAt),
      };

  factory FocusSession.fromJson(Map<String, dynamic> json) {
    final outcome = json['outcome'] as String?;
    return FocusSession(
      id: json['id'] as String,
      timeBlockId: json['timeBlockId'] as String,
      date: parseDateKey(json['date'] as String),
      startedAt: DateTime.parse(json['startedAt'] as String),
      plannedEnd: DateTime.parse(json['plannedEnd'] as String),
      pausedAt: parseOptionalTimestamp(json['pausedAt']),
      pausedSeconds: (json['pausedSeconds'] as num?)?.toInt() ?? 0,
      endedAt: parseOptionalTimestamp(json['endedAt']),
      outcome: outcome == null
          ? null
          : FocusOutcome.values.firstWhere(
              (o) => o.name == outcome,
              orElse: () =>
                  throw FormatException('Unknown focus outcome', outcome),
            ),
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      deletedAt: parseOptionalTimestamp(json['deletedAt']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FocusSession &&
      other.id == id &&
      other.timeBlockId == timeBlockId &&
      other.date == date &&
      other.startedAt == startedAt &&
      other.plannedEnd == plannedEnd &&
      other.pausedAt == pausedAt &&
      other.pausedSeconds == pausedSeconds &&
      other.endedAt == endedAt &&
      other.outcome == outcome &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt &&
      other.deletedAt == deletedAt;

  @override
  int get hashCode => Object.hash(id, timeBlockId, date, startedAt, plannedEnd,
      pausedAt, pausedSeconds, endedAt, outcome, createdAt, updatedAt, deletedAt);

  @override
  String toString() => 'FocusSession($id, $timeBlockId ${dateKey(date)}, '
      '${isEnded ? outcome!.name : (isPaused ? 'paused' : 'running')})';
}
