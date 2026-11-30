import '../../projects/models/json.dart';

/// The onboarding answers about one goal (wizard steps 3 and 4): what
/// usually gets in the way and what would help. Personal data: it is shown
/// only to its owner and is used later by the review (docs/PROJECTS.md
/// "Goal profile").
///
/// The answers are stable option ids (see `onboarding_options.dart`) so
/// the wording can change without touching stored data; unknown ids (a
/// newer app's options) are kept as they are. [obstacleNote] is the only
/// free text and is optional.
///
/// Synced like the projects records (last-write-wins on [updatedAt],
/// tombstone [deletedAt]); it is tombstoned with its goal.
class GoalProfile {
  /// Max length of [obstacleNote] (also enforced by the server).
  static const maxNoteLength = 500;

  /// Max number of answers per list (also enforced by the server).
  static const maxAnswers = 12;

  final String id;

  /// The `Goal.id`.
  final String goalId;

  /// The kind of goal picked in step 1 (e.g. `creative`), or `null`.
  final String? goalType;

  /// Step 3 option ids, in the order shown.
  final List<String> obstacles;

  /// Step 3 optional free text (trimmed; blank → `null`).
  final String? obstacleNote;

  /// Step 4 option ids, in the order shown.
  final List<String> helps;

  final DateTime createdAt;

  /// Last change (UTC), last-write-wins.
  final DateTime updatedAt;

  /// Tombstone (UTC); `null` when alive.
  final DateTime? deletedAt;

  GoalProfile({
    required this.id,
    required this.goalId,
    this.goalType,
    List<String> obstacles = const [],
    String? obstacleNote,
    List<String> helps = const [],
    required DateTime createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) : obstacles = List.unmodifiable(obstacles),
       helps = List.unmodifiable(helps),
       obstacleNote = normalizeNote(obstacleNote),
       createdAt = createdAt.toUtc(),
       updatedAt = (updatedAt ?? createdAt).toUtc(),
       deletedAt = deletedAt?.toUtc();

  bool get isDeleted => deletedAt != null;

  /// Trims [note]; blank → `null`; cut to [maxNoteLength].
  static String? normalizeNote(String? note) {
    final t = note?.trim();
    if (t == null || t.isEmpty) return null;
    return t.length > maxNoteLength ? t.substring(0, maxNoteLength) : t;
  }

  GoalProfile copyWith({
    String? Function()? goalType,
    List<String>? obstacles,
    String? Function()? obstacleNote,
    List<String>? helps,
    DateTime? updatedAt,
    DateTime? Function()? deletedAt,
  }) => GoalProfile(
    id: id,
    goalId: goalId,
    goalType: goalType != null ? goalType() : this.goalType,
    obstacles: obstacles ?? this.obstacles,
    obstacleNote: obstacleNote != null ? obstacleNote() : this.obstacleNote,
    helps: helps ?? this.helps,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt != null ? deletedAt() : this.deletedAt,
  );

  /// Contract JSON (docs/PROJECTS.md, supabase/API.md "goal-profiles").
  Map<String, dynamic> toJson() => {
    'id': id,
    'goalId': goalId,
    'goalType': goalType,
    'obstacles': obstacles,
    'obstacleNote': obstacleNote,
    'helps': helps,
    'createdAt': formatTimestamp(createdAt),
    'updatedAt': formatTimestamp(updatedAt),
    'deletedAt': formatOptionalTimestamp(deletedAt),
  };

  factory GoalProfile.fromJson(Map<String, dynamic> json) => GoalProfile(
    id: json['id'] as String,
    goalId: json['goalId'] as String,
    goalType: json['goalType'] as String?,
    obstacles: _strings(json['obstacles']),
    obstacleNote: json['obstacleNote'] as String?,
    helps: _strings(json['helps']),
    createdAt: DateTime.parse(json['createdAt'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
    deletedAt: parseOptionalTimestamp(json['deletedAt']),
  );

  static List<String> _strings(Object? v) =>
      v == null ? const [] : [for (final s in v as List) s as String];

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is GoalProfile &&
      other.id == id &&
      other.goalId == goalId &&
      other.goalType == goalType &&
      _sameList(other.obstacles, obstacles) &&
      other.obstacleNote == obstacleNote &&
      _sameList(other.helps, helps) &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt &&
      other.deletedAt == deletedAt;

  @override
  int get hashCode => Object.hash(
    id,
    goalId,
    goalType,
    Object.hashAll(obstacles),
    obstacleNote,
    Object.hashAll(helps),
    createdAt,
    updatedAt,
    deletedAt,
  );

  @override
  String toString() =>
      'GoalProfile($id, goal $goalId, obstacles: $obstacles, helps: $helps)';
}
