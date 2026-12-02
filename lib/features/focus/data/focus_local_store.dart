/// Device-local focus timer state: the work / break settings and the phase
/// plan of the active session (docs/FOCUS.md "Work and break phases").
library;

import 'dart:async';
import 'dart:convert';

import '../../../data/sync/string_store.dart';
import '../domain/focus_phases.dart';

/// Persists [FocusTimerSettings] and per-session [FocusPlan]s in a
/// [StringStore] (a hive box in the app, memory in tests).
///
/// The settings are local on purpose, like the notification toggles. The
/// per-session plans are LEGACY: since the plan is synced on the session
/// (`FocusSession.workMinutes` …) the app no longer writes them; it only
/// reads them as a fallback for sessions started before that, and prunes
/// them once those end. [putPlan] stays for tests and that migration path.
class FocusLocalStore {
  static const boxName = 'focus_local';
  static const _settingsKey = 'settings';
  static const _planPrefix = 'plan:';

  final StringStore _store;
  final _changes = StreamController<FocusTimerSettings>.broadcast();
  FocusTimerSettings _settings;

  FocusLocalStore(this._store) : _settings = _readSettings(_store);

  static FocusTimerSettings _readSettings(StringStore store) {
    final raw = store.get(_settingsKey);
    if (raw == null) return FocusTimerSettings.defaults;
    try {
      return FocusTimerSettings.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return FocusTimerSettings.defaults;
    }
  }

  FocusTimerSettings get settings => _settings;

  /// Emits the new settings after each [updateSettings] that changed them.
  Stream<FocusTimerSettings> get changes => _changes.stream;

  Future<void> updateSettings(FocusTimerSettings next) async {
    if (next == _settings) return;
    _settings = next;
    _changes.add(next);
    await _store.put(_settingsKey, jsonEncode(next.toJson()));
  }

  /// The plan captured for [sessionId], or `null` when this device has none.
  FocusPlan? plan(String sessionId) {
    final raw = _store.get('$_planPrefix$sessionId');
    if (raw == null) return null;
    try {
      return FocusPlan.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> putPlan(String sessionId, FocusPlan plan) =>
      _store.put('$_planPrefix$sessionId', jsonEncode(plan.toJson()));

  Future<void> deletePlan(String sessionId) =>
      _store.delete('$_planPrefix$sessionId');

  /// Removes the plans of every session not in [keep] (ended sessions,
  /// also ones ended on another device).
  Future<void> prunePlans({Set<String> keep = const {}}) async {
    for (final k in _store.keys.toList()) {
      if (k.startsWith(_planPrefix) &&
          !keep.contains(k.substring(_planPrefix.length))) {
        await _store.delete(k);
      }
    }
  }

  Future<void> dispose() => _changes.close();
}
