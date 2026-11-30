import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/config/feature_flags.dart';

void main() {
  group('FeatureFlags.resolve', () {
    test('every flag is off when nothing is defined', () {
      expect(FeatureFlags.resolve(), FeatureFlags.off);
      expect(FeatureFlags.off.focusTimer, isFalse);
      expect(FeatureFlags.off.missedBlock, isFalse);
      expect(FeatureFlags.off.onboarding, isFalse);
      expect(FeatureFlags.off.goalHabits, isFalse);
      expect(FeatureFlags.off.paywall, isFalse);
      expect(FeatureFlags.off.ai, isFalse);
    });

    test('each define turns on only its own flag', () {
      expect(
        FeatureFlags.resolve(focusTimer: 'true'),
        const FeatureFlags(focusTimer: true),
      );
      expect(
        FeatureFlags.resolve(missedBlock: 'true'),
        const FeatureFlags(missedBlock: true),
      );
      expect(
        FeatureFlags.resolve(onboarding: 'true'),
        const FeatureFlags(onboarding: true),
      );
      expect(
        FeatureFlags.resolve(goalHabits: 'true'),
        const FeatureFlags(goalHabits: true),
      );
      expect(
        FeatureFlags.resolve(paywall: 'true'),
        const FeatureFlags(paywall: true),
      );
      expect(FeatureFlags.resolve(ai: 'true'), const FeatureFlags(ai: true));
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

  test('the build used by tests has every flag off (no FF_* defines)', () {
    expect(FeatureFlags.fromEnvironment(), FeatureFlags.off);
    expect(FeatureFlags.current, FeatureFlags.off);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(featureFlagsProvider), FeatureFlags.off);
  });

  test('featureFlagsProvider can be overridden', () {
    final container = ProviderContainer(
      overrides: [featureFlagsProvider.overrideWithValue(FeatureFlags.all)],
    );
    addTearDown(container.dispose);
    expect(container.read(featureFlagsProvider).goalHabits, isTrue);
  });
}
