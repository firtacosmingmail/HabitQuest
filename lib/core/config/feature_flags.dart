import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Compile-time switches, one per implementation-plan phase.
///
/// The Release A flags ([focusTimer], [missedBlock], [onboarding],
/// [goalHabits]) are ON by default ([FeatureFlags.releaseA]); [paywall] and
/// [ai] stay OFF unless turned on with a `--dart-define`, so half-built work
/// can merge into main without reaching users.
///
/// Turn flags on for a local run (any of `true`, `1`, `yes`, `on`):
///
/// ```sh
/// flutter run --dart-define=FF_FOCUS_TIMER=true --dart-define=FF_AI=true
/// flutter run --dart-define=FF_ALL=true          # every flag on
/// ```
///
/// or put them in a gitignored `env/*.json` and use
/// `--dart-define-from-file=env/local.json`. A flag that is explicitly
/// off (`false`, `0`, `no`, `off`) stays off even with `FF_ALL=true`, and
/// a Release A flag can be turned off that way (e.g. `FF_ONBOARDING=false`).
///
/// Code reads flags through [featureFlagsProvider] (override it in tests),
/// or [FeatureFlags.current] where there is no `ref`.
class FeatureFlags {
  /// Phase 1: focus timer, its reminders and widget.
  final bool focusTimer;

  /// Phase 2: the missed-block path (move / shrink / let it go).
  final bool missedBlock;

  /// Onboarding.
  final bool onboarding;

  /// Phase 4: habits linked to goals.
  final bool goalHabits;

  /// Paywall and paid plans.
  final bool paywall;

  /// AI features (breakdown, review).
  final bool ai;

  const FeatureFlags({
    this.focusTimer = false,
    this.missedBlock = false,
    this.onboarding = false,
    this.goalHabits = false,
    this.paywall = false,
    this.ai = false,
  });

  /// Every flag off.
  static const off = FeatureFlags();

  /// Release A: what users get (the defaults of [FeatureFlags.resolve]).
  static const releaseA = FeatureFlags(
    focusTimer: true,
    missedBlock: true,
    onboarding: true,
    goalHabits: true,
  );

  /// Every flag on (handy in tests).
  static const all = FeatureFlags(
    focusTimer: true,
    missedBlock: true,
    onboarding: true,
    goalHabits: true,
    paywall: true,
    ai: true,
  );

  /// The dart-define names, in one place.
  static const allDefine = 'FF_ALL';
  static const focusTimerDefine = 'FF_FOCUS_TIMER';
  static const missedBlockDefine = 'FF_MISSED_BLOCK';
  static const onboardingDefine = 'FF_ONBOARDING';
  static const goalHabitsDefine = 'FF_GOAL_HABITS';
  static const paywallDefine = 'FF_PAYWALL';
  static const aiDefine = 'FF_AI';

  /// Pure resolution from raw define values ('' = not set). An unset flag
  /// takes its [releaseA] default, or ON with [all] on.
  factory FeatureFlags.resolve({
    String all = '',
    String focusTimer = '',
    String missedBlock = '',
    String onboarding = '',
    String goalHabits = '',
    String paywall = '',
    String ai = '',
  }) {
    final allOn = _parse(all) ?? false;
    bool pick(String raw, bool byDefault) =>
        _parse(raw) ?? (allOn || byDefault);
    const d = releaseA;
    return FeatureFlags(
      focusTimer: pick(focusTimer, d.focusTimer),
      missedBlock: pick(missedBlock, d.missedBlock),
      onboarding: pick(onboarding, d.onboarding),
      goalHabits: pick(goalHabits, d.goalHabits),
      paywall: pick(paywall, d.paywall),
      ai: pick(ai, d.ai),
    );
  }

  /// Reads the `FF_*` dart-defines compiled into this build.
  factory FeatureFlags.fromEnvironment() => FeatureFlags.resolve(
    all: const String.fromEnvironment(allDefine),
    focusTimer: const String.fromEnvironment(focusTimerDefine),
    missedBlock: const String.fromEnvironment(missedBlockDefine),
    onboarding: const String.fromEnvironment(onboardingDefine),
    goalHabits: const String.fromEnvironment(goalHabitsDefine),
    paywall: const String.fromEnvironment(paywallDefine),
    ai: const String.fromEnvironment(aiDefine),
  );

  /// The flags of this build.
  static final FeatureFlags current = FeatureFlags.fromEnvironment();

  /// `true`/`false` for a recognised value, `null` when unset or unknown.
  static bool? _parse(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'true' || '1' || 'yes' || 'on':
        return true;
      case 'false' || '0' || 'no' || 'off':
        return false;
      default:
        return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is FeatureFlags &&
      other.focusTimer == focusTimer &&
      other.missedBlock == missedBlock &&
      other.onboarding == onboarding &&
      other.goalHabits == goalHabits &&
      other.paywall == paywall &&
      other.ai == ai;

  @override
  int get hashCode =>
      Object.hash(focusTimer, missedBlock, onboarding, goalHabits, paywall, ai);

  @override
  String toString() =>
      'FeatureFlags(focusTimer: $focusTimer, missedBlock: $missedBlock, '
      'onboarding: $onboarding, goalHabits: $goalHabits, paywall: $paywall, '
      'ai: $ai)';
}

/// The feature flags of this build; override in tests.
final featureFlagsProvider = Provider<FeatureFlags>(
  (ref) => FeatureFlags.current,
);
