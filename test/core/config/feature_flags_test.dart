import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/config/feature_flags.dart';

void main() {
  group('FeatureFlags.resolve', () {
    test('nothing defined: the Release A flags are on, paywall and ai off',
        () {
      expect(FeatureFlags.resolve(), FeatureFlags.releaseA);
      final flags = FeatureFlags.resolve();
      expect(flags.focusTimer, isTrue);
      expect(flags.missedBlock, isTrue);
      expect(flags.onboarding, isTrue);
      expect(flags.goalHabits, isTrue);
      expect(flags.paywall, isFalse);
      expect(flags.ai, isFalse);
    });

    test('FeatureFlags.off has every flag off', () {
      expect(FeatureFlags.off.focusTimer, isFalse);
      expect(FeatureFlags.off.missedBlock, isFalse);
      expect(FeatureFlags.off.onboarding, isFalse);
      expect(FeatureFlags.off.goalHabits, isFalse);
      expect(FeatureFlags.off.paywall, isFalse);
      expect(FeatureFlags.off.ai, isFalse);
    });

    test('paywall and ai turn on only with their own define', () {
      final paywall = FeatureFlags.resolve(paywall: 'true');
      expect(paywall.paywall, isTrue);
      expect(paywall.ai, isFalse);
      final ai = FeatureFlags.resolve(ai: 'true');
      expect(ai.ai, isTrue);
      expect(ai.paywall, isFalse);
    });

    test('each Release A flag can be turned off on its own', () {
      expect(FeatureFlags.resolve(focusTimer: 'false').focusTimer, isFalse);
      expect(FeatureFlags.resolve(missedBlock: 'off').missedBlock, isFalse);
      expect(FeatureFlags.resolve(onboarding: '0').onboarding, isFalse);
      final noGoalHabits = FeatureFlags.resolve(goalHabits: 'no');
      expect(noGoalHabits.goalHabits, isFalse);
      // The others keep their default.
      expect(noGoalHabits.focusTimer, isTrue);
      expect(noGoalHabits.onboarding, isTrue);
    });

    test('accepts true/1/yes/on in any case, with spaces', () {
      for (final v in ['true', '1', 'yes', 'on', ' TRUE ', 'On']) {
        expect(FeatureFlags.resolve(ai: v).ai, isTrue, reason: v);
      }
    });

    test('unknown or off values keep the flag off', () {
      for (final v in ['false', '0', 'no', 'off', 'maybe', '']) {
        expect(FeatureFlags.resolve(ai: v).ai, isFalse, reason: v);
      }
    });

    test('FF_ALL turns every flag on', () {
      expect(FeatureFlags.resolve(all: 'true'), FeatureFlags.all);
    });

    test('an explicit off wins over FF_ALL', () {
      final flags = FeatureFlags.resolve(all: 'true', paywall: 'false');
      expect(flags.paywall, isFalse);
      expect(flags.ai, isTrue);
      expect(flags.focusTimer, isTrue);
    });
  });

  test('the build used by tests ships the Release A flags (no FF_* defines)',
      () {
    expect(FeatureFlags.fromEnvironment(), FeatureFlags.releaseA);
    expect(FeatureFlags.current, FeatureFlags.releaseA);
    // main.dart runs the goal-habits local migration when this is on.
    expect(FeatureFlags.current.goalHabits, isTrue);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(featureFlagsProvider), FeatureFlags.releaseA);
  });

  test('featureFlagsProvider can be overridden', () {
    final container = ProviderContainer(
      overrides: [featureFlagsProvider.overrideWithValue(FeatureFlags.all)],
    );
    addTearDown(container.dispose);
    expect(container.read(featureFlagsProvider).goalHabits, isTrue);
  });
}
