import '../../../core/utils/dates.dart';
import 'clock_time.dart';
import 'json.dart';

/// What the user chose for a session that slipped by (the missed-block
/// sheet, docs/PROJECTS.md "Session overrides").
enum SessionOverrideKind {
  /// The session takes place at [SessionOverride.newDate] /
  /// [SessionOverride.startTime]–[SessionOverride.endTime] instead.
  moved,

  /// The user did a short (10-minute) focus session instead. The session
  /// stays where it was.
  shrunk,

  /// The user let it go: the session no longer appears anywhere.
  skipped;

  static SessionOverrideKind parse(String s) => values.firstWhere(
        (k) => k.name == s,
        orElse: () => throw FormatException('Unknown override kind: $s'),
      );
}

/// A change to ONE session (one time block on one calendar day). Keyed like
/// `SessionMark` by `(timeBlockId, date)` where [date] is the session's
/// ORIGINAL day, so two devices converge on one record (last-write-wins on
/// [updatedAt]); removing an override keeps a tombstone ([deletedAt]).
class SessionOverride {
  /// The `TimeBlock.id`.
  final String timeBlockId;

  /// Date-only (local): the original day of the session (its identity).
  final DateTime date;

  final SessionOverrideKind kind;

  /// [SessionOverrideKind.moved] only: the new day and wall-clock times.
  final DateTime? newDate;
  final ClockTime? startTime;
  final ClockTime? endTime;

  /// Last change (UTC), last-write-wins.
  final DateTime updatedAt;

  /// Tombstone (UTC); `null` when alive.
  final DateTime? deletedAt;

  SessionOverride({
    required this.timeBlockId,
    required DateTime date,
    required this.kind,
    DateTime? newDate,
    this.startTime,
    this.endTime,
    required DateTime updatedAt,
    DateTime? deletedAt,
  })  : date = dateOnly(date),
        newDate = newDate == null ? null : dateOnly(newDate),
        updatedAt = updatedAt.toUtc(),
        deletedAt = deletedAt?.toUtc() {
    if (kind == SessionOverrideKind.moved) {
      if (newDate == null || startTime == null || endTime == null) {
        throw ArgumentError('A move needs newDate, startTime and endTime');
      }
      if (!startTime!.isBefore(endTime!)) {
        throw ArgumentError.value(endTime, 'endTime', 'must be after start');
      }
    } else if (newDate != null || startTime != null || endTime != null) {
      throw ArgumentError('Only a move has newDate / startTime / endTime');
    }
  }

  /// A moved override.
  factory SessionOverride.moved({
    required String timeBlockId,
    required DateTime date,
    required DateTime newDate,
    required ClockTime startTime,
    required ClockTime endTime,
    required DateTime updatedAt,
  }) =>
      SessionOverride(
        timeBlockId: timeBlockId,
        date: date,
        kind: SessionOverrideKind.moved,
        newDate: newDate,
        startTime: startTime,
        endTime: endTime,
        updatedAt: updatedAt,
      );

  /// Storage / sync queue key: `timeBlockId|yyyy-MM-dd` (original day).
  static String keyFor(String timeBlockId, DateTime date) =>
      '$timeBlockId|${dateKey(date)}';

  String get key => keyFor(timeBlockId, date);

  bool get isDeleted => deletedAt != null;

  bool get isMoved => kind == SessionOverrideKind.moved;
  bool get isSkipped => kind == SessionOverrideKind.skipped;
  bool get isShrunk => kind == SessionOverrideKind.shrunk;

  SessionOverride copyWith({
    DateTime? updatedAt,
    DateTime? Function()? deletedAt,
  }) =>
      SessionOverride(
        timeBlockId: timeBlockId,
        date: date,
        kind: kind,
        newDate: newDate,
        startTime: startTime,
        endTime: endTime,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
      );

  Map<String, dynamic> toJson() => {
        'timeBlockId': timeBlockId,
        'date': dateKey(date),
        'kind': kind.name,
        'newDate': newDate == null ? null : dateKey(newDate!),
        'startTime': startTime?.toJson(),
        'endTime': endTime?.toJson(),
        'updatedAt': formatTimestamp(updatedAt),
        'deletedAt': formatOptionalTimestamp(deletedAt),
      };

  factory SessionOverride.fromJson(Map<String, dynamic> json) {
    final newDate = json['newDate'] as String?;
    final start = json['startTime'] as String?;
    final end = json['endTime'] as String?;
    return SessionOverride(
      timeBlockId: json['timeBlockId'] as String,
      date: parseDateKey(json['date'] as String),
      kind: SessionOverrideKind.parse(json['kind'] as String),
      newDate: newDate == null ? null : parseDateKey(newDate),
      startTime: start == null ? null : ClockTime.parse(start),
      endTime: end == null ? null : ClockTime.parse(end),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      deletedAt: parseOptionalTimestamp(json['deletedAt']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SessionOverride &&
      other.timeBlockId == timeBlockId &&
      other.date == date &&
      other.kind == kind &&
      other.newDate == newDate &&
      other.startTime == startTime &&
      other.endTime == endTime &&
      other.updatedAt == updatedAt &&
      other.deletedAt == deletedAt;

  @override
  int get hashCode => Object.hash(timeBlockId, date, kind, newDate, startTime,
      endTime, updatedAt, deletedAt);

  @override
  String toString() => 'SessionOverride($key, ${kind.name}'
      '${isMoved ? ' → ${dateKey(newDate!)} $startTime–$endTime' : ''})';
}
