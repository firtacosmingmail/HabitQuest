import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/config/env.dart';
import 'package:habit_quest/features/ads/ad_config.dart';
import 'package:habit_quest/features/ads/ad_placement.dart';
import 'package:habit_quest/features/ads/ad_service.dart';
import 'package:habit_quest/features/ads/ad_slot.dart';
import 'package:habit_quest/features/ads/ads_bootstrap.dart';
import 'package:habit_quest/features/entitlements/entitlements.dart';

import '../../helpers/fake_ad_service.dart';

const _paid = Entitlements(
  plan: Plan.plus,
  maxActiveProjects: null,
  aiBreakdown: true,
  aiReview: true,
  showAds: false,
);

const _adsOff = AdConfig(enabled: false, ids: admobTestIds);

void main() {
  group('Entitlements', () {
    test('free: no limits, AI off, ads shown', () {
      const free = Entitlements.free;
      expect(free.plan, Plan.free);
      expect(free.maxActiveProjects, isNull);
      expect(free.aiBreakdown, isFalse);
      expect(free.aiReview, isFalse);
      expect(free.showAds, isTrue);
      expect(free.canHaveActiveProjects(1000), isTrue);
    });

    test('a project limit is inclusive', () {
      const limited = Entitlements(
        plan: Plan.free,
        maxActiveProjects: 2,
        aiBreakdown: false,
        aiReview: false,
        showAds: true,
      );
      expect(limited.canHaveActiveProjects(2), isTrue);
      expect(limited.canHaveActiveProjects(3), isFalse);
    });

    test('value equality', () {
      expect(
        const Entitlements(
          plan: Plan.free,
          maxActiveProjects: null,
          aiBreakdown: false,
          aiReview: false,
          showAds: true,
        ),
        Entitlements.free,
      );
      expect(_paid == Entitlements.free, isFalse);
    });

    test('entitlementsProvider is always the free plan for now', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(entitlementsProvider), Entitlements.free);
    });
  });

  group('adsVisibleProvider (showAds && ADS_ENABLED)', () {
    bool visible(List overrides) {
      final container = ProviderContainer(overrides: [...overrides]);
      addTearDown(container.dispose);
      return container.read(adsVisibleProvider);
    }

    test('free plan with ads enabled: visible (today\'s behaviour)', () {
      expect(visible([]), isTrue);
    });

    test('paid plan: hidden', () {
      expect(visible([entitlementsProvider.overrideWithValue(_paid)]), isFalse);
    });

    test('ADS_ENABLED=false: hidden even on the free plan', () {
      expect(visible([adConfigProvider.overrideWithValue(_adsOff)]), isFalse);
    });
  });

  group('AdSlot and AdsBootstrap', () {
    Future<FakeAdService> pump(WidgetTester tester, List overrides) async {
      final fake = FakeAdService();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [fakeAdsOverride(fake), ...overrides],
          child: const MaterialApp(
            home: AdsBootstrap(
              child: Scaffold(body: AdSlot(placement: AdPlacement.habitsList)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return fake;
    }

    final ad = find.byKey(const ValueKey('fake-ad-habitsList'));

    testWidgets('free account: the ad shows and consent runs', (tester) async {
      final fake = await pump(tester, []);
      expect(ad, findsOneWidget);
      expect(fake.initializeCalls, 1);
    });

    testWidgets('paid account: no ad, no consent prompt', (tester) async {
      final fake = await pump(tester, [
        entitlementsProvider.overrideWithValue(_paid),
      ]);
      expect(ad, findsNothing);
      expect(fake.initializeCalls, 0);
    });

    testWidgets('ads disabled in the build: no ad, no consent prompt', (
      tester,
    ) async {
      final fake = await pump(tester, [
        adConfigProvider.overrideWithValue(_adsOff),
      ]);
      expect(ad, findsNothing);
      expect(fake.initializeCalls, 0);
    });
  });
}
