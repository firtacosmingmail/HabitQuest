/// Plain JSON DTOs for the Edge Function resources (shared API contract).
///
/// These are deliberately independent of the local hive models: mapping
/// between the two belongs to the sync layer.
library;

import 'json_utils.dart';

/// A server-side row with last-write-wins metadata.
abstract interface class RemoteEntity {
  String get id;
  DateTime get updatedAt;

  /// Tombstone time, `null` when alive.
  DateTime? get deletedAt;

  Map<String, dynamic> toJson();
}

/// Contract Habit JSON.
class RemoteHabit implements RemoteEntity {
  @override
  final String id;
  final String name;
  final String emoji;

  /// ARGB colour.
  final int color;

  /// The app's `HabitSchedule.toJson()`; the server stores it opaquely.
  final Map<String, dynamic> schedule;

  /// `"HH:mm"` or `null`.
  final String? reminderTime;
  final DateTime createdAt;
  final bool archived;
  @override
  final DateTime updatedAt;
  @override
  final DateTime? deletedAt;

  /// `Goal.id` or `null` (Phase 4). Always sent by this app (`null` clears
  /// the link); older apps omit it and the server then keeps the stored
  /// value (supabase/API.md).
  final String? goalId;

  const RemoteHabit({
    required this.id,
    required this.name,
    required this.emoji,
    required this.color,
    required this.schedule,
    this.reminderTime,
    required this.createdAt,
    this.archived = false,
    required this.updatedAt,
    this.deletedAt,
    this.goalId,
  });

  bool get isDeleted => deletedAt != null;

  factory RemoteHabit.fromJson(Map<String, dynamic> json) => RemoteHabit(
    id: readString(json, 'id'),
    name: readString(json, 'name'),
    emoji: json['emoji'] as String? ?? '',
    color: (json['color'] as num).toInt(),
    schedule: Map<String, dynamic>.from(readObject(json, 'schedule')),
    reminderTime: json['reminderTime'] as String?,
    createdAt: parseTimestamp(json['createdAt'], 'createdAt'),
    archived: json['archived'] as bool? ?? false,
    updatedAt: parseTimestamp(json['updatedAt'], 'updatedAt'),
    deletedAt: parseTimestampOrNull(json['deletedAt'], 'deletedAt'),
    goalId: json['goalId'] as String?,
  );

  @override
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'emoji': emoji,
    'color': color,
    'schedule': schedule,
    'reminderTime': reminderTime,
    'createdAt': formatTimestamp(createdAt),
    'archived': archived,
    'updatedAt': formatTimestamp(updatedAt),
    'deletedAt': deletedAt == null ? null : formatTimestamp(deletedAt!),
    'goalId': goalId,
  };

  RemoteHabit copyWith({
    String? name,
    String? emoji,
    int? color,
    Map<String, dynamic>? schedule,
    String? Function()? reminderTime,
    bool? archived,
    DateTime? updatedAt,
    DateTime? Function()? deletedAt,
    String? Function()? goalId,
  }) => RemoteHabit(
    id: id,
    name: name ?? this.name,
    emoji: emoji ?? this.emoji,
    color: color ?? this.color,
    schedule: schedule ?? this.schedule,
    reminderTime: reminderTime != null ? reminderTime() : this.reminderTime,
    createdAt: createdAt,
    archived: archived ?? this.archived,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
    goalId: goalId != null ? goalId() : this.goalId,
  );

  @override
  bool operator ==(Object other) =>
      other is RemoteHabit && _jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => Object.hash(id, updatedAt);

  @override
  String toString() => 'RemoteHabit${toJson()}';
}

/// Contract CheckIn JSON. [id] is always `"<habitId>_<yyyy-MM-dd>"`.
class RemoteCheckIn implements RemoteEntity {
  final String habitId;

  /// Local-midnight date (the app's date convention).
  final DateTime date;
  final bool completed;
  @override
  final DateTime updatedAt;
  @override
  final DateTime? deletedAt;

  RemoteCheckIn({
    required this.habitId,
    required DateTime date,
    required this.completed,
    required this.updatedAt,
    this.deletedAt,
  }) : date = DateTime(date.year, date.month, date.day);

  /// The contract id for a habit/date pair.
  static String idFor(String habitId, DateTime date) =>
      '${habitId}_${formatDate(date)}';

  @override
  String get id => idFor(habitId, date);

  bool get isDeleted => deletedAt != null;

  factory RemoteCheckIn.fromJson(Map<String, dynamic> json) => RemoteCheckIn(
    habitId: readString(json, 'habitId'),
    date: parseDate(json['date'], 'date'),
    completed: json['completed'] as bool? ?? false,
    updatedAt: parseTimestamp(json['updatedAt'], 'updatedAt'),
    deletedAt: parseTimestampOrNull(json['deletedAt'], 'deletedAt'),
  );

  @override
  Map<String, dynamic> toJson() => {
    'id': id,
    'habitId': habitId,
    'date': formatDate(date),
    'completed': completed,
    'updatedAt': formatTimestamp(updatedAt),
    'deletedAt': deletedAt == null ? null : formatTimestamp(deletedAt!),
  };

  RemoteCheckIn copyWith({
    bool? completed,
    DateTime? updatedAt,
    DateTime? Function()? deletedAt,
  }) => RemoteCheckIn(
    habitId: habitId,
    date: date,
    completed: completed ?? this.completed,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
  );

  @override
  bool operator ==(Object other) =>
      other is RemoteCheckIn && _jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => Object.hash(id, updatedAt);

  @override
  String toString() => 'RemoteCheckIn${toJson()}';
}

/// Contract GameState JSON: an opaque [state] object plus [updatedAt].
class RemoteGameState {
  final Map<String, dynamic> state;
  final DateTime updatedAt;

  const RemoteGameState({required this.state, required this.updatedAt});

  factory RemoteGameState.fromJson(Map<String, dynamic> json) =>
      RemoteGameState(
        state: Map<String, dynamic>.from(readObject(json, 'state')),
        updatedAt: parseTimestamp(json['updatedAt'], 'updatedAt'),
      );

  Map<String, dynamic> toJson() => {
    'state': state,
    'updatedAt': formatTimestamp(updatedAt),
  };

  @override
  bool operator ==(Object other) =>
      other is RemoteGameState && _jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => updatedAt.hashCode;

  @override
  String toString() => 'RemoteGameState${toJson()}';
}

/// Response of a `GET ?since=` delta pull.
class DeltaPage<T> {
  final List<T> items;

  /// Store this and send it as `since` on the next pull.
  final DateTime serverTime;

  const DeltaPage({required this.items, required this.serverTime});
}

/// Response of an upsert / soft delete: the row as stored afterwards, and
/// whether the write won last-write-wins.
class WriteResult<T> {
  final T item;
  final bool applied;

  const WriteResult({required this.item, required this.applied});
}

/// One entry of a `POST /batch` response (same order as the request).
class BatchItemResult<T> {
  final String id;
  final bool applied;
  final T item;

  const BatchItemResult({
    required this.id,
    required this.applied,
    required this.item,
  });
}

/// Response of `GET /game-state`.
class GameStateSnapshot {
  final RemoteGameState? item;
  final DateTime serverTime;

  const GameStateSnapshot({required this.item, required this.serverTime});
}

bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !_jsonEquals(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// The Projects Edge Functions (`supabase/API.md` "Projects"), in
/// parent-first push order: project, then goals and time blocks, then
/// their children (plan tasks, consistent actions, session marks, focus
/// sessions, session overrides, goal profiles).
enum ProjectResource {
  projects('projects'),
  goals('goals'),
  timeBlocks('time-blocks'),
  planTasks('plan-tasks'),
  consistentActions('consistent-actions'),
  sessionMarks('session-marks'),
  focusSessions('focus-sessions'),
  sessionOverrides('session-overrides'),
  goalProfiles('goal-profiles');

  const ProjectResource(this.function);

  /// The Edge Function name.
  final String function;

  /// The parent's id field (`null` for projects).
  String? get parentField => switch (this) {
    projects => null,
    goals || timeBlocks => 'projectId',
    planTasks || consistentActions || goalProfiles => 'goalId',
    sessionMarks || focusSessions || sessionOverrides => 'timeBlockId',
  };

  /// The resource the parent lives in (`null` for projects).
  ProjectResource? get parent => switch (this) {
    projects => null,
    goals || timeBlocks => projects,
    planTasks || consistentActions || goalProfiles => goals,
    sessionMarks || focusSessions || sessionOverrides => timeBlocks,
  };
}

/// One Projects record as contract JSON (`docs/PROJECTS.md`): the local
/// model's `toJson()` **is** the wire shape, so the payload stays opaque
/// here and the sync layer maps it to / from the models.
///
/// [id] is the record's UUID, or for session marks and session overrides
/// the derived key `timeBlockId|yyyy-MM-dd` (which the server also returns
/// as `id`).
class RemoteProjectRecord implements RemoteEntity {
  final ProjectResource resource;
  final Map<String, dynamic> json;
  @override
  final String id;
  @override
  final DateTime updatedAt;
  @override
  final DateTime? deletedAt;

  RemoteProjectRecord._(
    this.resource,
    this.json,
    this.id,
    this.updatedAt,
    this.deletedAt,
  );

  /// Parses (and checks the LWW fields of) a record of [resource].
  factory RemoteProjectRecord.fromJson(
    ProjectResource resource,
    Map<String, dynamic> json,
  ) {
    final id =
        resource == ProjectResource.sessionMarks ||
            resource == ProjectResource.sessionOverrides
        ? '${readString(json, 'timeBlockId')}|'
              '${formatDate(parseDate(json['date'], 'date'))}'
        : readString(json, 'id');
    return RemoteProjectRecord._(
      resource,
      Map<String, dynamic>.unmodifiable(json),
      id,
      parseTimestamp(json['updatedAt'], 'updatedAt'),
      parseTimestampOrNull(json['deletedAt'], 'deletedAt'),
    );
  }

  bool get isDeleted => deletedAt != null;

  /// The parent record's id (`null` for projects).
  String? get parentId {
    final f = resource.parentField;
    return f == null ? null : json[f] as String?;
  }

  /// The same record with new LWW fields (fakes: soft delete).
  RemoteProjectRecord withStamps(DateTime updatedAt, DateTime? deletedAt) =>
      RemoteProjectRecord.fromJson(resource, {
        ...json,
        'updatedAt': formatTimestamp(updatedAt),
        'deletedAt': deletedAt == null ? null : formatTimestamp(deletedAt),
      });

  @override
  Map<String, dynamic> toJson() => {
    // Session marks / overrides: the server derives `id`; sending it is
    // allowed.
    ...json,
    'id': id,
  };

  @override
  bool operator ==(Object other) =>
      other is RemoteProjectRecord &&
      other.resource == resource &&
      _jsonEquals(toJson(), other.toJson());

  @override
  int get hashCode => Object.hash(resource, id, updatedAt);

  @override
  String toString() => 'RemoteProjectRecord(${resource.function}, $json)';
}
