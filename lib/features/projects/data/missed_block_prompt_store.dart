import '../../../core/utils/dates.dart';
import '../../../data/sync/string_store.dart';

/// Device-local memory of the sessions the missed-block sheet was already
/// offered for on app open, so closing the sheet without a choice does not
/// bring it back on every open. Keys are `Session.key`
/// (`timeBlockId|yyyy-MM-dd`, original day); values are unused.
///
/// Not synced: each device offers it once. Entries older than
/// [keepDays] are dropped on [prune].
class MissedBlockPromptStore {
  static const boxName = 'missed_block_prompts';
  static const keepDays = 7;

  final StringStore _store;

  MissedBlockPromptStore(this._store);

  bool wasOffered(String sessionKey) => _store.get(sessionKey) != null;

  Future<void> markOffered(String sessionKey) => _store.put(sessionKey, '1');

  /// Drops keys whose day is more than [keepDays] before [today] (and any
  /// unreadable key).
  Future<void> prune(DateTime today) async {
    final cutoff = addDays(dateOnly(today), -keepDays);
    for (final k in _store.keys.toList()) {
      final i = k.lastIndexOf('|');
      DateTime? day;
      if (i > 0) {
        try {
          day = parseDateKey(k.substring(i + 1));
        } on FormatException {
          day = null;
        }
      }
      if (day == null || day.isBefore(cutoff)) await _store.delete(k);
    }
  }

  Future<void> clear() => _store.clear();
}
