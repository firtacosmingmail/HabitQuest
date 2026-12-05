import '../../../core/utils/dates.dart';
import '../domain/onboarding_options.dart';

/// The onboarding wizard's answers so far. Device-local (never synced):
/// it is saved after every change, so leaving the app mid-wizard loses
/// nothing, and deleted once the plan is written.
class OnboardingDraft {
  /// Index of the step shown (0 … [lastStep]).
  final int step;

  /// Step 1.
  final String? goalType;
  final String goalTitle;

  /// Step 1 (optional): the project's name; blank = the goal title.
  final String projectName;

  /// Step 2 (date-only).
  final DateTime? deadline;

  /// Step 3: option ids and the optional free text.
  final List<String> obstacles;
  final String obstacleNote;

  /// Step 4: option ids.
  final List<String> helps;

  /// Step 5: ISO weekdays, the part of the day and the length (`null` =
  /// [defaultSessionMinutes] of the helps).
  final Set<int> weekdays;
  final PartOfDay? partOfDay;
  final int? minutes;

  /// Step 6: the editable tasks (`null` = not proposed yet).
  final List<String>? tasks;

  /// The goal type [tasks] were proposed for.
  final String? tasksGoalType;

  /// The user changed [tasks] (then a new goal type does not replace them).
  final bool tasksEdited;

  static const lastStep = 6;
  static const defaultWeekdays = {1, 3, 5};

  const OnboardingDraft({
    this.step = 0,
    this.goalType,
    this.goalTitle = '',
    this.projectName = '',
    this.deadline,
    this.obstacles = const [],
    this.obstacleNote = '',
    this.helps = const [],
    this.weekdays = defaultWeekdays,
    this.partOfDay,
    this.minutes,
    this.tasks,
    this.tasksGoalType,
    this.tasksEdited = false,
  });

  static const empty = OnboardingDraft();

  /// The session length in use.
  int get sessionMinutes => minutes ?? defaultSessionMinutes(helps);

  /// The project name to create.
  String get effectiveProjectName =>
      projectName.trim().isEmpty ? goalTitle.trim() : projectName.trim();

  /// Nothing answered yet.
  bool get isBlank =>
      step == 0 &&
      goalType == null &&
      goalTitle.trim().isEmpty &&
      projectName.trim().isEmpty;

  OnboardingDraft copyWith({
    int? step,
    String? Function()? goalType,
    String? goalTitle,
    String? projectName,
    DateTime? Function()? deadline,
    List<String>? obstacles,
    String? obstacleNote,
    List<String>? helps,
    Set<int>? weekdays,
    PartOfDay? Function()? partOfDay,
    int? Function()? minutes,
    List<String>? Function()? tasks,
    String? Function()? tasksGoalType,
    bool? tasksEdited,
  }) => OnboardingDraft(
    step: step ?? this.step,
    goalType: goalType != null ? goalType() : this.goalType,
    goalTitle: goalTitle ?? this.goalTitle,
    projectName: projectName ?? this.projectName,
    deadline: deadline != null ? deadline() : this.deadline,
    obstacles: obstacles ?? this.obstacles,
    obstacleNote: obstacleNote ?? this.obstacleNote,
    helps: helps ?? this.helps,
    weekdays: weekdays ?? this.weekdays,
    partOfDay: partOfDay != null ? partOfDay() : this.partOfDay,
    minutes: minutes != null ? minutes() : this.minutes,
    tasks: tasks != null ? tasks() : this.tasks,
    tasksGoalType: tasksGoalType != null ? tasksGoalType() : this.tasksGoalType,
    tasksEdited: tasksEdited ?? this.tasksEdited,
  );

  Map<String, dynamic> toJson() => {
    'v': 1,
    'step': step,
    'goalType': goalType,
    'goalTitle': goalTitle,
    'projectName': projectName,
    'deadline': deadline == null ? null : dateKey(deadline!),
    'obstacles': obstacles,
    'obstacleNote': obstacleNote,
    'helps': helps,
    'weekdays': weekdays.toList()..sort(),
    'partOfDay': partOfDay?.name,
    'minutes': minutes,
    'tasks': tasks,
    'tasksGoalType': tasksGoalType,
    'tasksEdited': tasksEdited,
  };

  /// Lenient: missing or malformed fields fall back to the defaults.
  factory OnboardingDraft.fromJson(Map<String, dynamic> j) {
    List<String> strings(Object? v) =>
        v is List ? [for (final s in v) if (s is String) s] : const [];
    DateTime? date(Object? v) {
      if (v is! String) return null;
      try {
        return parseDateKey(v);
      } on FormatException {
        return null;
      }
    }

    final days = j['weekdays'];
    final step = j['step'];
    return OnboardingDraft(
      step: step is int ? step.clamp(0, lastStep) : 0,
      goalType: j['goalType'] as String?,
      goalTitle: j['goalTitle'] as String? ?? '',
      projectName: j['projectName'] as String? ?? '',
      deadline: date(j['deadline']),
      obstacles: strings(j['obstacles']),
      obstacleNote: j['obstacleNote'] as String? ?? '',
      helps: strings(j['helps']),
      weekdays: days is List
          ? {for (final d in days) if (d is int && d >= 1 && d <= 7) d}
          : defaultWeekdays,
      partOfDay: PartOfDay.fromName(j['partOfDay'] as String?),
      minutes: j['minutes'] as int?,
      tasks: j['tasks'] is List ? strings(j['tasks']) : null,
      tasksGoalType: j['tasksGoalType'] as String?,
      tasksEdited: j['tasksEdited'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OnboardingDraft &&
      _json(other) == _json(this);

  static String _json(OnboardingDraft d) => d.toJson().toString();

  @override
  int get hashCode => _json(this).hashCode;
}
