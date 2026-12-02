/// Pomodoro-style phases of a focus session (work, break, work, …), see
/// docs/FOCUS.md "Work and break phases".
///
/// Everything here is pure: the phases are DERIVED from the session's
/// timestamps (its focused time so far, pauses excluded) and the
/// [FocusPlan] captured when it started, never from a ticking counter, so
/// they survive the app being killed.
library;

import '../models/focus_session.dart';

/// The kind of a phase. JSON / widget name: [jsonName].
enum FocusPhaseKind {
  work,
  breakTime;

  /// `work` or `break` (the widget snapshot and docs use these).
  String get jsonName => this == work ? 'work' : 'break';

  static FocusPhaseKind? fromJson(Object? v) => switch (v) {
    'work' => work,
    'break' => breakTime,
    _ => null,
  };
}

/// The user's work and break lengths (Settings › Focus timer), stored on
/// the device. [breakMinutes] 0 means no breaks: a plain timer.
class FocusTimerSettings {
  final int workMinutes;
  final int breakMinutes;

  static const defaultWorkMinutes = 50;
  static const defaultBreakMinutes = 10;
  static const minWork = 10;
  static const maxWork = 120;
  static const minBreak = 0;
  static const maxBreak = 30;

  const FocusTimerSettings({
    this.workMinutes = defaultWorkMinutes,
    this.breakMinutes = defaultBreakMinutes,
  });

  static const defaults = FocusTimerSettings();

  /// Values out of range are clamped (a hand-edited or older store).
  factory FocusTimerSettings.clamped({required int work, required int rest}) =>
      FocusTimerSettings(
        workMinutes: work.clamp(minWork, maxWork),
        breakMinutes: rest.clamp(minBreak, maxBreak),
      );

  bool get hasBreaks => breakMinutes > 0;

  FocusTimerSettings copyWith({int? workMinutes, int? breakMinutes}) =>
      FocusTimerSettings.clamped(
        work: workMinutes ?? this.workMinutes,
        rest: breakMinutes ?? this.breakMinutes,
      );

  Map<String, dynamic> toJson() => {
    'workMinutes': workMinutes,
    'breakMinutes': breakMinutes,
  };

  /// Missing or malformed values fall back to the defaults.
  factory FocusTimerSettings.fromJson(Map<String, dynamic> json) =>
      FocusTimerSettings.clamped(
        work: (json['workMinutes'] as num?)?.toInt() ?? defaultWorkMinutes,
        rest: (json['breakMinutes'] as num?)?.toInt() ?? defaultBreakMinutes,
      );

  @override
  bool operator ==(Object other) =>
      other is FocusTimerSettings &&
      other.workMinutes == workMinutes &&
      other.breakMinutes == breakMinutes;

  @override
  int get hashCode => Object.hash(workMinutes, breakMinutes);

  @override
  String toString() => 'FocusTimerSettings($workMinutes/$breakMinutes)';
}

/// The phase plan of ONE session: the lengths captured when it started (so
/// a settings change mid-session does not shift it) and the breaks the user
/// skipped. Synced on the session itself ([FocusSession.workMinutes] …);
/// sessions started before that keep theirs in the device-local store.
class FocusPlan {
  final int workMinutes;
  final int breakMinutes;

  /// Focused time (seconds since the start, pauses excluded) at which a
  /// break was cut short with "Skip break", ascending. The next work phase
  /// starts there.
  final List<int> skippedBreaks;

  const FocusPlan({
    required this.workMinutes,
    required this.breakMinutes,
    this.skippedBreaks = const [],
  });

  /// No breaks: one work phase for the whole block (the timer before
  /// phases existed; also a session with no synced plan and no local one,
  /// e.g. started by an older app on another device).
  static const plain = FocusPlan(workMinutes: 0, breakMinutes: 0);

  factory FocusPlan.of(FocusTimerSettings s) =>
      FocusPlan(workMinutes: s.workMinutes, breakMinutes: s.breakMinutes);

  /// The plan synced on [s] (`workMinutes` / `breakMinutes` /
  /// `skippedBreaks`), or `null` when the session carries none.
  static FocusPlan? fromSession(FocusSession s) => s.hasPlan
      ? FocusPlan(
          workMinutes: s.workMinutes!,
          breakMinutes: s.breakMinutes ?? 0,
          skippedBreaks: s.skippedBreaks,
        )
      : null;

  /// [s] carrying this plan (the synced fields); the caller bumps
  /// `updatedAt`.
  FocusSession applyTo(FocusSession s) => s.copyWith(
    workMinutes: workMinutes,
    breakMinutes: breakMinutes,
    skippedBreaks: skippedBreaks,
  );

  bool get hasBreaks => workMinutes > 0 && breakMinutes > 0;

  FocusPlan withSkip(int atSecond) => FocusPlan(
    workMinutes: workMinutes,
    breakMinutes: breakMinutes,
    skippedBreaks: [...skippedBreaks, atSecond]..sort(),
  );

  Map<String, dynamic> toJson() => {
    'workMinutes': workMinutes,
    'breakMinutes': breakMinutes,
    'skippedBreaks': skippedBreaks,
  };

  factory FocusPlan.fromJson(Map<String, dynamic> json) => FocusPlan(
    workMinutes: (json['workMinutes'] as num?)?.toInt() ?? 0,
    breakMinutes: (json['breakMinutes'] as num?)?.toInt() ?? 0,
    skippedBreaks: [
      for (final v in (json['skippedBreaks'] as List? ?? const []))
        if (v is num) v.toInt(),
    ]..sort(),
  );

  @override
  bool operator ==(Object other) =>
      other is FocusPlan &&
      other.workMinutes == workMinutes &&
      other.breakMinutes == breakMinutes &&
      _sameList(other.skippedBreaks, skippedBreaks);

  @override
  int get hashCode =>
      Object.hash(workMinutes, breakMinutes, Object.hashAll(skippedBreaks));

  @override
  String toString() =>
      'FocusPlan($workMinutes/$breakMinutes, skipped: $skippedBreaks)';
}

bool _sameList(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// One phase, in FOCUSED time (offsets from the start, pauses excluded).
class FocusPhase {
  final FocusPhaseKind kind;

  /// 1-based: work 1, break 1, work 2, break 2, …
  final int cycle;
  final Duration start;
  final Duration end;

  const FocusPhase(this.kind, this.cycle, this.start, this.end);

  bool get isWork => kind == FocusPhaseKind.work;
  bool get isBreak => kind == FocusPhaseKind.breakTime;
  Duration get length => end - start;

  @override
  bool operator ==(Object other) =>
      other is FocusPhase &&
      other.kind == kind &&
      other.cycle == cycle &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(kind, cycle, start, end);

  @override
  String toString() =>
      'FocusPhase(${kind.jsonName} $cycle, ${start.inSeconds}s–${end.inSeconds}s)';
}

/// The phases of a block of [total] focused time under [plan]: work, break,
/// work, … starting with work, the last one cut at [total]. No breaks
/// ([FocusPlan.hasBreaks] false): one work phase. A skipped break ends at
/// the skip; a skip exactly at a break's start drops that break.
List<FocusPhase> focusPhases(FocusPlan plan, Duration total) {
  final l = total.inSeconds;
  if (l <= 0) return const [];
  if (!plan.hasBreaks) {
    return [FocusPhase(FocusPhaseKind.work, 1, Duration.zero, total)];
  }
  final w = plan.workMinutes * 60;
  final b = plan.breakMinutes * 60;
  final out = <FocusPhase>[];
  var t = 0;
  var cycle = 1;
  while (t < l) {
    final we = t + w < l ? t + w : l;
    out.add(_phase(FocusPhaseKind.work, cycle, t, we));
    t = we;
    if (t >= l) break;
    var be = t + b;
    for (final s in plan.skippedBreaks) {
      if (s >= t && s < be) {
        be = s;
        break;
      }
    }
    if (be > l) be = l;
    if (be > t) out.add(_phase(FocusPhaseKind.breakTime, cycle, t, be));
    t = be;
    cycle++;
  }
  return out;
}

FocusPhase _phase(FocusPhaseKind kind, int cycle, int from, int to) =>
    FocusPhase(kind, cycle, Duration(seconds: from), Duration(seconds: to));

/// Where a session is at one moment.
class FocusPhaseState {
  /// Every phase of the block (see [focusPhases]).
  final List<FocusPhase> phases;

  /// Index of the current phase in [phases].
  final int index;

  /// Focused time so far.
  final Duration focused;

  const FocusPhaseState(this.phases, this.index, this.focused);

  FocusPhase get phase => phases[index];

  /// The phase after the current one, or `null` when the block ends with it.
  FocusPhase? get next => index + 1 < phases.length ? phases[index + 1] : null;

  /// Work cycles in the block (the "3" of "2 of 3").
  int get cycles => phases.isEmpty ? 0 : phases.last.cycle;

  /// Time left in the current phase (frozen while paused).
  Duration get phaseRemaining {
    final d = phase.end - focused;
    return d.isNegative ? Duration.zero : d;
  }

  /// More than one phase: show phases (a plain timer has one).
  bool get hasPhases => phases.length > 1;
}

/// The phase of [s] at [now] under [plan], or `null` for a zero-length
/// session. Paused: the phase at the pause (frozen). Past the block's end:
/// the last phase, with nothing left.
FocusPhaseState? focusPhaseAt(FocusSession s, FocusPlan plan, DateTime now) {
  final phases = focusPhases(plan, s.plannedLength);
  if (phases.isEmpty) return null;
  final focused = s.focusedAt(now);
  var i = phases.indexWhere((p) => focused < p.end);
  if (i < 0) i = phases.length - 1;
  return FocusPhaseState(phases, i, focused);
}

/// The wall-clock instant (UTC) at which focused time [offset] is reached
/// if [s] keeps running from now on. Only meaningful while running:
/// `plannedEnd` already includes every pause so far.
DateTime focusWallTime(FocusSession s, Duration offset) =>
    s.plannedEnd.subtract(s.plannedLength - offset);

/// Whole minutes of [d], rounded up ("Break time — 10 min").
int focusMinutesCeil(Duration d) => (d.inSeconds + 59) ~/ 60;
