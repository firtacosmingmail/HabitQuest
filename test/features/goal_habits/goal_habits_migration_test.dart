import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/data/models/habit.dart';
import 'package:habit_quest/data/models/habit_schedule.dart';
import 'package:habit_quest/data/sync/change_recorder.dart';
import 'package:habit_quest/data/sync/string_store.dart';
import 'package:habit_quest/data/sync/sync_queue.dart';
import 'package:habit_quest/features/projects/data/goal_habits_migration.dart';

Map<String, String> encodeAll(Map<String, Map<String, dynamic>> m) =>
    m.map((k, v) => MapEntry(k, jsonEncode(v)));

Map<String, dynamic> goal(
  String id, {
  String status = 'inProgress',
  String? deletedAt,
}) => {
  'id': id,
  'projectId': 'p1',
  'title': 'Goal $id',
  'deadline': '2026-12-31',
  'status': status,
  'createdAt': '2026-11-01T08:00:00.000Z',
  'updatedAt': '2026-11-02T08:00:00.000Z',
  'deletedAt': deletedAt,
};

Map<String, dynamic> action(
  String id,
  String goalId,
  String text, {
  String? deletedAt,
}) => {
  'id': id,
  'goalId': goalId,
  'text': text,
  'sortOrder': 0,
  'createdAt': '2026-11-03T08:00:00.000Z',
  'updatedAt': '2026-11-04T09:30:00.000Z',
  'deletedAt': deletedAt,
};

void main() {
  final now = DateTime(2026, 11, 30, 10);

  late MemoryStringStore meta;
  late MemoryStringStore actions;
  late MemoryStringStore goals;
  late MemoryStringStore habits;
  late MemoryStringStore queue;

  GoalHabitsStores stores() => GoalHabitsStores(
    meta: meta,
    consistentActions: actions,
    goals: goals,
    habits: habits,
    syncQueue: queue,
  );

  Habit habit(String id) =>
      Habit.fromJson(jsonDecode(habits.get(id)!) as Map<String, dynamic>);

  setUp(() {
    meta = MemoryStringStore();
    goals = MemoryStringStore(
      encodeAll({
        'g1': goal('g1'),
        'gDone': goal('gDone', status: 'done'),
        'gDeleted': goal('gDeleted', deletedAt: '2026-11-10T00:00:00.000Z'),
      }),
    );
    actions = MemoryStringStore(
      encodeAll({
        'a1': action('a1', 'g1', '  Post one short a day '),
        'a2': action('a2', 'gDone', 'Read 10 pages'),
        'a3': action('a3', 'gDeleted', 'Stretch'),
        'a4': action('a4', 'gUnknown', 'Walk'),
        'a5': action('a5', 'g1', 'Gone', deletedAt: '2026-11-05T00:00:00.000Z'),
      }),
    );
    habits = MemoryStringStore(
      encodeAll({
        'h0': {
          'id': 'h0',
          'name': 'Water',
          'emoji': '💧',
          'colorValue': 0xFF4CC9F0,
          'schedule': const DailySchedule().toJson(),
          'reminderTime': null,
          'createdAt': '2026-10-01T08:00:00.000',
          'startDate': '2026-10-01',
          'archived': false,
        },
      }),
    );
    queue = MemoryStringStore(
      encodeAll({
        'checkIn:h0|2026-11-29': SyncQueueEntry(
          type: SyncEntityType.checkIn,
          id: 'h0|2026-11-29',
          seq: 7,
          queuedAt: DateTime.utc(2026, 11, 29),
        ).toJson(),
      }),
    );
  });

  test(
    'each live consistent action becomes a daily habit with its goal',
    () async {
      final created = await migrateConsistentActionsToHabits(
        stores(),
        now: () => now,
      );
      expect(created, unorderedEquals(['a1', 'a2', 'a3', 'a4']));

      final h = habit('a1');
      expect(h.id, 'a1'); // old id kept
      expect(h.name, 'Post one short a day');
      expect(h.goalId, 'g1');
      expect(h.schedule, const DailySchedule());
      expect(h.reminderTime, isNull);
      expect(h.archived, isFalse);
      expect(h.isDeleted, isFalse);
      expect(h.startDate, DateTime(2026, 11, 30));
      expect(h.createdAt, DateTime.utc(2026, 11, 3, 8));
      expect(h.updatedAt, DateTime.utc(2026, 11, 4, 9, 30));
    },
  );

  test('habits of a done or deleted goal are archived, not deleted', () async {
    await migrateConsistentActionsToHabits(stores(), now: () => now);
    expect(habit('a2').archived, isTrue);
    expect(habit('a3').archived, isTrue);
    expect(habit('a3').isDeleted, isFalse);
    // Unknown goal (not synced yet): kept, linked, active.
    expect(habit('a4').goalId, 'gUnknown');
    expect(habit('a4').archived, isFalse);
  });

  test(
    'tombstoned actions are skipped; existing habits are untouched',
    () async {
      final before = habits.get('h0');
      await migrateConsistentActionsToHabits(stores(), now: () => now);
      expect(habits.get('a5'), isNull);
      expect(habits.get('h0'), before);
      expect(habit('h0').goalId, isNull);
    },
  );

  test(
    'never overwrites a habit (or tombstone) that has the same id',
    () async {
      final existing = Habit(
        id: 'a1',
        name: 'Pulled from another device',
        emoji: '🎯',
        colorValue: 1,
        schedule: const DailySchedule(),
        createdAt: DateTime.utc(2026, 11, 3, 8),
        startDate: DateTime(2026, 11, 20),
        goalId: 'g1',
        deletedAt: DateTime.utc(2026, 11, 25),
      );
      await habits.put('a1', jsonEncode(existing.toJson()));
      final created = await migrateConsistentActionsToHabits(
        stores(),
        now: () => now,
      );
      expect(created, isNot(contains('a1')));
      expect(habit('a1'), existing);
      expect(queue.get('habit:a1'), isNull);
    },
  );

  test('queues every new habit for sync after the existing entries', () async {
    await migrateConsistentActionsToHabits(stores(), now: () => now);
    final q = SyncQueue(queue);
    final ids = q.entriesOf(SyncEntityType.habit).map((e) => e.id);
    expect(ids, unorderedEquals(['a1', 'a2', 'a3', 'a4']));
    expect(q.entriesOf(SyncEntityType.habit).every((e) => e.seq > 7), isTrue);
    expect(q.entryFor(SyncEntityType.checkIn, 'h0|2026-11-29'), isNotNull);
  });

  test('is idempotent: a second run changes nothing', () async {
    await migrateConsistentActionsToHabits(stores(), now: () => now);
    expect(goalHabitsMigrated(meta), isTrue);
    final snapshot = Map.of(habits.data);
    final queueSnapshot = Map.of(queue.data);
    // Even an action added later is not converted by a re-run.
    await actions.put('a6', jsonEncode(action('a6', 'g1', 'Later')));
    final again = await migrateConsistentActionsToHabits(
      stores(),
      now: () => now.add(const Duration(days: 1)),
    );
    expect(again, isEmpty);
    expect(habits.data, snapshot);
    expect(queue.data, queueSnapshot);
  });

  test('a crash before the marker is safe to re-run', () async {
    await migrateConsistentActionsToHabits(stores(), now: () => now);
    await meta.delete('goalHabitsVersion');
    final snapshot = Map.of(habits.data);
    final again = await migrateConsistentActionsToHabits(
      stores(),
      now: () => now,
    );
    expect(again, isEmpty);
    expect(habits.data, snapshot);
    expect(goalHabitsMigrated(meta), isTrue);
  });

  test('leaves the consistent actions in place (old app versions)', () async {
    final before = Map.of(actions.data);
    await migrateConsistentActionsToHabits(stores(), now: () => now);
    expect(actions.data, before);
  });

  test('long texts are cut to the habit name limit', () async {
    await actions.put('long', jsonEncode(action('long', 'g1', 'x' * 500)));
    await migrateConsistentActionsToHabits(stores(), now: () => now);
    expect(habit('long').name.length, maxMigratedNameLength);
  });

  test('unreadable entries are skipped; works without a sync queue', () async {
    await actions.put('bad', '{not json');
    final created = await migrateConsistentActionsToHabits(
      GoalHabitsStores(
        meta: meta,
        consistentActions: actions,
        goals: goals,
        habits: habits,
      ),
      now: () => now,
    );
    expect(created, hasLength(4));
    expect(habits.get('bad'), isNull);
  });

  test('Habit.goalId round-trips through JSON and old JSON has none', () {
    final h = habit('h0');
    expect(h.goalId, isNull);
    expect(h.toJson().containsKey('goalId'), isFalse);
    final linked = h.copyWith(goalId: () => 'g1');
    expect(Habit.fromJson(linked.toJson()).goalId, 'g1');
    expect(linked.copyWith(goalId: () => null).goalId, isNull);
    expect(linked == h, isFalse);
  });
}
