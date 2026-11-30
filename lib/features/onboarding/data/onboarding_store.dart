import 'dart:convert';
import 'dart:developer' as developer;

import '../../../data/sync/string_store.dart';
import '../models/onboarding_draft.dart';

/// Device-local onboarding state in the hive box [boxName] (JSON strings):
///
/// | key | value |
/// |---|---|
/// | `draft:<userId>` | `OnboardingDraft.toJson()` while the wizard is unfinished |
/// | `done:<userId>` | `"1"` once that account finished the wizard |
/// | `permissionHandled` | `"1"` once the wizard asked for notification permission |
///
/// Never synced. Keyed by account so another account on the same device
/// starts fresh.
class OnboardingStore {
  static const boxName = 'onboarding';

  final StringStore _store;

  OnboardingStore(this._store);

  /// The saved draft of [userId], or `null` (none / unreadable).
  OnboardingDraft? draft(String userId) {
    final raw = _store.get('draft:$userId');
    if (raw == null) return null;
    try {
      return OnboardingDraft.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object catch (e) {
      developer.log('Unreadable onboarding draft: $e', name: 'Onboarding');
      return null;
    }
  }

  Future<void> saveDraft(String userId, OnboardingDraft draft) =>
      _store.put('draft:$userId', jsonEncode(draft.toJson()));

  Future<void> clearDraft(String userId) => _store.delete('draft:$userId');

  bool isDone(String userId) => _store.get('done:$userId') == '1';

  Future<void> markDone(String userId) => _store.put('done:$userId', '1');

  /// The wizard's last screen asked for notification permission (granted
  /// or not): the Projects reminders then never ask again on their own.
  bool get permissionHandled => _store.get('permissionHandled') == '1';

  Future<void> markPermissionHandled() => _store.put('permissionHandled', '1');
}
