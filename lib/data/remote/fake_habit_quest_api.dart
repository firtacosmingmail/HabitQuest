import 'api_exception.dart';
import 'habit_quest_api.dart';
import 'remote_models.dart';

/// In-memory [HabitQuestApi] that behaves like the Edge Functions for a
/// single signed-in user: strict last-write-wins on `updatedAt`, soft-delete
/// tombstones, `since` delta pulls on a server-side change time (with the
/// server's 5 s overlap, so pulls repeat rows), the contract's validation
/// (`400 invalid_input`), batches of at most [maxBatch] items that are
/// all-or-nothing (one invalid item → `400` naming its index, nothing
/// written; a check-in of an unknown habit → `409 habit_not_found`), and 404s.
/// The Projects functions behave the same way, with the parent-first rule
/// (`409 parent_not_found`, a tombstoned parent counts) and no overlap check.
///
/// For tests: inject failures with [offline] / [failNextWith], inspect
/// [calls], seed rows with [seedHabit] / [seedCheckIn] /
/// [seedProjectRecord] (bypassing LWW).
class FakeHabitQuestApi implements HabitQuestApi {
  FakeHabitQuestApi({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  final _habits = <String, _Row<RemoteHabit>>{};
  final _checkIns = <String, _Row<RemoteCheckIn>>{};
  _Row<RemoteGameState>? _gameState;
  final _projects = {
    for (final r in ProjectResource.values)
      r: <String, _Row<RemoteProjectRecord>>{},
  };
  DateTime? _lastServerTime;

  /// When true every call throws a `network_error` [ApiException].
  bool offline = false;

  /// Thrown (once) by the next call, after recording it in [calls].
  ApiException? failNextWith;

  /// Every call as `"<method> <function>[/<id>]"`, e.g. `PUT habits/h1`.
  final List<String> calls = [];

  /// Max items per batch, as on the server.
  static const maxBatch = 500;

  /// `serverTime` is the server clock minus this overlap (as on the server),
  /// so a pull may return rows the client has already seen.
  static const serverTimeOverlap = Duration(seconds: 5);

  // Inspection --------------------------------------------------------------

  /// Stored habits by id (tombstones included).
  Map<String, RemoteHabit> get habits => {
    for (final e in _habits.entries) e.key: e.value.item,
  };

  /// Stored check-ins by id (tombstones included).
  Map<String, RemoteCheckIn> get checkIns => {
    for (final e in _checkIns.entries) e.key: e.value.item,
  };

  RemoteGameState? get gameState => _gameState?.item;

  /// Stored Projects records of [resource] by id (tombstones included).
  Map<String, RemoteProjectRecord> projectRecords(ProjectResource resource) => {
    for (final e in _projects[resource]!.entries) e.key: e.value.item,
  };

  /// Stores a Projects record as if another device had written it.
  void seedProjectRecord(RemoteProjectRecord record) =>
      _projects[record.resource]![record.id] = _Row(record, _tick());

  /// Stores a habit as if another device had written it (no LWW).
  void seedHabit(RemoteHabit habit) => _habits[habit.id] = _Row(habit, _tick());

  void seedCheckIn(RemoteCheckIn checkIn) =>
      _checkIns[checkIn.id] = _Row(checkIn, _tick());

  void seedGameState(RemoteGameState state) =>
      _gameState = _Row(state, _tick());

  // Habits ------------------------------------------------------------------

  @override
  Future<DeltaPage<RemoteHabit>> listHabits({DateTime? since}) async {
    _enter('GET habits');
    return _list(_habits, since, (_) => true);
  }

  @override
  Future<RemoteHabit?> getHabit(String id) async {
    _enter('GET habits/$id');
    return _habits[id]?.item;
  }

  @override
  Future<WriteResult<RemoteHabit>> putHabit(RemoteHabit habit) async {
    _enter('PUT habits/${habit.id}');
    _invalidIf(_habitError(habit));
    return _upsert(_habits, habit);
  }

  @override
  Future<WriteResult<RemoteHabit>> deleteHabit(
    String id, {
    required DateTime updatedAt,
  }) async {
    _enter('DELETE habits/$id');
    final row = _habits[id];
    if (row == null) throw _notFound;
    final t = updatedAt.toUtc();
    return _upsert(
      _habits,
      row.item.copyWith(updatedAt: t, deletedAt: () => t),
    );
  }

  @override
  Future<List<BatchItemResult<RemoteHabit>>> batchHabits(
    List<RemoteHabit> habits,
  ) async {
    _enter('POST habits/batch');
    _validateBatch(habits, _habitError);
    return [for (final h in habits) _toBatch(h.id, _upsert(_habits, h))];
  }

  // Check-ins ---------------------------------------------------------------

  @override
  Future<DeltaPage<RemoteCheckIn>> listCheckIns({
    DateTime? since,
    String? habitId,
  }) async {
    _enter('GET check-ins');
    return _list(
      _checkIns,
      since,
      (c) => habitId == null || c.habitId == habitId,
    );
  }

  @override
  Future<RemoteCheckIn?> getCheckIn(String id) async {
    _enter('GET check-ins/$id');
    return _checkIns[id]?.item;
  }

  @override
  Future<WriteResult<RemoteCheckIn>> putCheckIn(RemoteCheckIn checkIn) async {
    _enter('PUT check-ins/${checkIn.id}');
    _invalidIf(_checkInError(checkIn));
    _requireHabits([checkIn]);
    return _upsert(_checkIns, checkIn);
  }

  @override
  Future<WriteResult<RemoteCheckIn>> deleteCheckIn(
    String id, {
    required DateTime updatedAt,
  }) async {
    _enter('DELETE check-ins/$id');
    final row = _checkIns[id];
    if (row == null) throw _notFound;
    final t = updatedAt.toUtc();
    return _upsert(
      _checkIns,
      row.item.copyWith(updatedAt: t, deletedAt: () => t),
    );
  }

  @override
  Future<List<BatchItemResult<RemoteCheckIn>>> batchCheckIns(
    List<RemoteCheckIn> checkIns,
  ) async {
    _enter('POST check-ins/batch');
    _validateBatch(checkIns, _checkInError);
    _requireHabits(checkIns); // atomic: nothing written on failure
    return [for (final c in checkIns) _toBatch(c.id, _upsert(_checkIns, c))];
  }

  // Game state --------------------------------------------------------------

  @override
  Future<GameStateSnapshot> getGameState() async {
    _enter('GET game-state');
    return GameStateSnapshot(item: _gameState?.item, serverTime: _tick());
  }

  @override
  Future<WriteResult<RemoteGameState>> putGameState(
    RemoteGameState state,
  ) async {
    _enter('PUT game-state');
    final current = _gameState;
    if (current != null && !state.updatedAt.isAfter(current.item.updatedAt)) {
      return WriteResult(item: current.item, applied: false);
    }
    _gameState = _Row(state, _tick());
    return WriteResult(item: state, applied: true);
  }

  @override
  Future<void> deleteGameState() async {
    _enter('DELETE game-state');
    _gameState = null;
  }

  // Projects ----------------------------------------------------------------

  @override
  Future<DeltaPage<RemoteProjectRecord>> listProjectRecords(
    ProjectResource resource, {
    DateTime? since,
  }) async {
    _enter('GET ${resource.function}');
    return _list(_projects[resource]!, since, (_) => true);
  }

  @override
  Future<WriteResult<RemoteProjectRecord>> putProjectRecord(
    RemoteProjectRecord record,
  ) async {
    _enter('PUT ${record.resource.function}/${record.id}');
    _invalidIf(_projectRecordError(record));
    _requireParents([record]);
    return _upsert(_projects[record.resource]!, record);
  }

  @override
  Future<WriteResult<RemoteProjectRecord>> deleteProjectRecord(
    ProjectResource resource,
    String id, {
    required DateTime updatedAt,
  }) async {
    _enter('DELETE ${resource.function}/$id');
    final table = _projects[resource]!;
    final row = table[id];
    if (row == null) throw _notFound;
    final t = updatedAt.toUtc();
    return _upsert(table, row.item.withStamps(t, t));
  }

  @override
  Future<List<BatchItemResult<RemoteProjectRecord>>> batchProjectRecords(
    ProjectResource resource,
    List<RemoteProjectRecord> records,
  ) async {
    _enter('POST ${resource.function}/batch');
    _validateBatch(records, _projectRecordError);
    _requireParents(records); // atomic: nothing written on failure
    final table = _projects[resource]!;
    return [for (final r in records) _toBatch(r.id, _upsert(table, r))];
  }

  void _requireParents(List<RemoteProjectRecord> records) {
    for (final r in records) {
      final parent = r.resource.parent;
      if (parent == null) continue;
      if (!_projects[parent]!.containsKey(r.parentId)) {
        throw ApiException(
          status: 409,
          code: ApiException.parentNotFound,
          message: '${parent.function} ${r.parentId} does not exist',
        );
      }
    }
  }

  /// A light version of the server's Projects validation.
  static String? _projectRecordError(RemoteProjectRecord r) {
    final j = r.json;
    String? blank(String field) {
      final v = j[field];
      return v is String && v.trim().isNotEmpty
          ? null
          : '$field must not be blank';
    }

    return switch (r.resource) {
      ProjectResource.projects => blank('name'),
      ProjectResource.goals || ProjectResource.planTasks =>
        blank('title') ?? blank(r.resource.parentField!),
      ProjectResource.consistentActions =>
        blank('text') ?? blank(r.resource.parentField!),
      ProjectResource.timeBlocks ||
      ProjectResource.sessionMarks ||
      ProjectResource.focusSessions ||
      ProjectResource.sessionOverrides ||
      ProjectResource.goalProfiles => blank(r.resource.parentField!),
    };
  }

  // Internals ---------------------------------------------------------------

  static const _notFound = ApiException(
    status: 404,
    code: ApiException.notFound,
    message: 'Not found',
  );

  void _enter(String call) {
    calls.add(call);
    if (offline) {
      throw const ApiException(
        code: ApiException.networkError,
        message: 'Offline (fake)',
      );
    }
    final fail = failNextWith;
    if (fail != null) {
      failNextWith = null;
      throw fail;
    }
  }

  /// Strictly increasing server clock (like `server_updated_at`).
  DateTime _tick() {
    var t = _now().toUtc();
    final last = _lastServerTime;
    if (last != null && !t.isAfter(last)) {
      t = last.add(const Duration(milliseconds: 1));
    }
    return _lastServerTime = t;
  }

  DeltaPage<T> _list<T extends RemoteEntity>(
    Map<String, _Row<T>> table,
    DateTime? since,
    bool Function(T) where,
  ) {
    final rows =
        table.values
            .where((r) => since == null || r.serverUpdatedAt.isAfter(since))
            .where((r) => where(r.item))
            .toList()
          ..sort((a, b) => a.serverUpdatedAt.compareTo(b.serverUpdatedAt));
    return DeltaPage(
      items: [for (final r in rows) r.item],
      serverTime: _tick().subtract(serverTimeOverlap),
    );
  }

  WriteResult<T> _upsert<T extends RemoteEntity>(
    Map<String, _Row<T>> table,
    T incoming,
  ) {
    final current = table[incoming.id];
    if (current != null &&
        !incoming.updatedAt.isAfter(current.item.updatedAt)) {
      return WriteResult(item: current.item, applied: false);
    }
    table[incoming.id] = _Row(incoming, _tick());
    return WriteResult(item: incoming, applied: true);
  }

  void _requireHabits(List<RemoteCheckIn> checkIns) {
    for (final c in checkIns) {
      if (!_habits.containsKey(c.habitId)) {
        throw ApiException(
          status: 409,
          code: ApiException.habitNotFound,
          message: 'Habit ${c.habitId} does not exist',
        );
      }
    }
  }

  /// The whole batch is validated before anything is written.
  void _validateBatch<T>(List<T> items, String? Function(T) error) {
    if (items.length > maxBatch) {
      _invalidIf('At most $maxBatch items per batch');
    }
    for (var i = 0; i < items.length; i++) {
      final e = error(items[i]);
      if (e != null) _invalidIf('items[$i]: $e');
    }
  }

  static void _invalidIf(String? message) {
    if (message == null) return;
    throw ApiException(
      status: 400,
      code: ApiException.invalidInput,
      message: message,
    );
  }

  static final _hhmm = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

  /// The server's Habit validation (`supabase/functions/_shared/validation.ts`).
  static String? _habitError(RemoteHabit h) {
    if (h.id.isEmpty || h.id.length > 200) {
      return 'id must be 1 to 200 characters';
    }
    if (h.name.trim().isEmpty) return 'name must not be blank';
    if (h.name.length > 200) return 'name must be at most 200 characters';
    if (h.emoji.length > 32) return 'emoji must be at most 32 characters';
    if (h.color < 0 || h.color > 0xFFFFFFFF) {
      return 'color must be an integer ARGB value (0..4294967295)';
    }
    final r = h.reminderTime;
    if (r != null && !_hhmm.hasMatch(r)) {
      return 'reminderTime must be "HH:mm" or null';
    }
    return null;
  }

  static String? _checkInError(RemoteCheckIn c) {
    if (c.habitId.isEmpty) return 'habitId is required';
    if (c.id.length > 200) return 'id must be 1 to 200 characters';
    return null;
  }

  static BatchItemResult<T> _toBatch<T>(String id, WriteResult<T> r) =>
      BatchItemResult(id: id, applied: r.applied, item: r.item);
}

class _Row<T> {
  final T item;
  final DateTime serverUpdatedAt;

  _Row(this.item, this.serverUpdatedAt);
}
