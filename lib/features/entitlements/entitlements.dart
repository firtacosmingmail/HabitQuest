import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The subscription plan an account is on.
enum Plan { free, plus, pro }

/// What the signed-in account may use. The app reads features from here
/// rather than checking the [plan] directly, so the mapping from a plan to
/// its features stays in one place.
///
/// For now every account is on [Entitlements.free]: no limits are enforced,
/// AI is off and ads are shown (still subject to `ADS_ENABLED`, see
/// `adsVisibleProvider`). A later phase (paywall) will derive this from the
/// account's purchase.
class Entitlements {
  final Plan plan;

  /// How many projects may be active at once; `null` means no limit.
  final int? maxActiveProjects;

  /// AI breakdown of a goal into steps.
  final bool aiBreakdown;

  /// AI weekly review.
  final bool aiReview;

  /// Whether this account sees ads. Free accounts do; paid plans don't.
  final bool showAds;

  const Entitlements({
    required this.plan,
    required this.maxActiveProjects,
    required this.aiBreakdown,
    required this.aiReview,
    required this.showAds,
  });

  /// The free plan as it is today: no limits, no AI, ads shown.
  static const free = Entitlements(
    plan: Plan.free,
    maxActiveProjects: null,
    aiBreakdown: false,
    aiReview: false,
    showAds: true,
  );

  /// True when having [count] active projects is within the limit.
  bool canHaveActiveProjects(int count) =>
      maxActiveProjects == null || count <= maxActiveProjects!;

  @override
  bool operator ==(Object other) =>
      other is Entitlements &&
      other.plan == plan &&
      other.maxActiveProjects == maxActiveProjects &&
      other.aiBreakdown == aiBreakdown &&
      other.aiReview == aiReview &&
      other.showAds == showAds;

  @override
  int get hashCode =>
      Object.hash(plan, maxActiveProjects, aiBreakdown, aiReview, showAds);

  @override
  String toString() =>
      'Entitlements(plan: ${plan.name}, maxActiveProjects: $maxActiveProjects, '
      'aiBreakdown: $aiBreakdown, aiReview: $aiReview, showAds: $showAds)';
}

/// The current account's entitlements. Always [Entitlements.free] for now;
/// override in tests to simulate a paid plan.
final entitlementsProvider = Provider<Entitlements>((ref) => Entitlements.free);
