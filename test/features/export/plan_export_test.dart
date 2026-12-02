import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/utils/dates.dart';
import 'package:habit_quest/data/repositories/in_memory_habit_repository.dart';
import 'package:habit_quest/features/export/plan_export.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';

import 'export_fixture.dart';

void main() {
  late PlanExport export;

  setUp(() async {
    export = PlanExport.collect(
      projects: InMemoryProjectRepository(seed: fixtureProjectRecords()),
      habits: await fixtureHabits(),
      now: exportTime,
    );
  });

  group('collect', () {
    test('every visible record of every kind, no tombstones', () {
      expect(export.projects.map((x) => x.id), ['p1']);
      expect(export.goals.map((x) => x.id), ['g1']);
      expect(export.planTasks.map((x) => x.id), ['t1', 't2']);
      expect(export.timeBlocks.map((x) => x.id), ['b1']);
      expect(export.consistentActions.map((x) => x.id), ['a1']);
      expect(export.sessionMarks.map((x) => dateKey(x.date)), [
        '2026-11-04',
        '2026-11-06',
      ]);
      expect(export.sessionOverrides.map((x) => dateKey(x.date)), [
        '2026-11-09',
        '2026-11-11',
      ]);
      expect(export.focusSessions.map((x) => x.id), ['f1']);
      expect(export.goalProfiles.map((x) => x.id), ['gp1']);
      expect(export.habits.map((x) => x.habit.id), ['h1', 'h2']);
    });

    test('habits carry their done check-ins only, oldest first', () {
      final h1 = export.habits.first;
      expect(h1.checkIns.map((c) => dateKey(c.date)), [
        '2026-11-02',
        '2026-11-03',
        '2026-11-05',
      ]);
      expect(h1.checkIns.every((c) => c.isDone), isTrue);
      expect(export.habits.last.checkIns, isEmpty);
    });

    test('an empty plan exports empty lists', () {
      final e = PlanExport.collect(
        projects: InMemoryProjectRepository(),
        habits: InMemoryHabitRepository(),
        now: exportTime,
      );
      final json = e.toJson();
      for (final key in _listKeys) {
        expect(json[key], isEmpty, reason: key);
      }
    });
  });

  group('JSON', () {
    test('header: format, version, exportedAt (UTC)', () {
      final json = export.toJson();
      expect(json['format'], 'perseveo-plan-export');
      expect(json['version'], 1);
      expect(json['exportedAt'], '2026-11-30T14:05:00.000Z');
      expect(json.keys, ['format', 'version', 'exportedAt', ..._listKeys]);
    });

    test('records use the storage / sync shape; habits nest checkIns', () {
      final json = jsonDecode(export.toJsonString()) as Map<String, dynamic>;
      final goal = (json['goals'] as List).single as Map;
      expect(goal['title'], '5 videos');
      expect(goal['deadline'], '2026-12-24');
      expect(goal['status'], 'inProgress');
      final block = (json['timeBlocks'] as List).single as Map;
      expect(block['startTime'], '10:00');
      expect(block['recurrence'], {
        'type': 'weekly',
        'weekdays': [1, 3, 5],
      });
      final habit = (json['habits'] as List).first as Map;
      expect(habit['goalId'], 'g1');
      expect(habit['checkIns'], hasLength(3));
      expect((habit['checkIns'] as List).first, {
        'habitId': 'h1',
        'date': '2026-11-02',
        'completed': true,
        'updatedAt': isA<String>(),
        'deletedAt': null,
      });
      final profile = (json['goalProfiles'] as List).single as Map;
      expect(profile['obstacles'], ['no_time', 'perfectionism']);
      // The synced work / break plan of each focus session (null = none).
      final focus = (json['focusSessions'] as List).single as Map;
      expect(focus['workMinutes'], 50);
      expect(focus['breakMinutes'], 10);
      expect(focus['skippedBreaks'], [3300]);
      expect(json['version'], 1, reason: 'adding fields keeps the version');
    });

    test('an older export without the focus plan keys still reads', () {
      final json =
          jsonDecode(export.toJsonString()) as Map<String, dynamic>;
      for (final f in json['focusSessions'] as List) {
        (f as Map)
          ..remove('workMinutes')
          ..remove('breakMinutes')
          ..remove('skippedBreaks');
      }
      final back = PlanExport.fromJson(json);
      expect(back.focusSessions.single.hasPlan, isFalse);
    });

    test('pretty-printed with a trailing newline', () {
      final s = export.toJsonString();
      expect(s, startsWith('{\n  "format": "perseveo-plan-export",'));
      expect(s, endsWith('}\n'));
    });

    test('round trip: parse(toJsonString()) gives the same document', () {
      final back = PlanExport.parse(export.toJsonString());
      expect(back.toJson(), export.toJson());
      expect(back.exportedAt, export.exportedAt);
      expect(back.goals, export.goals);
      expect(back.timeBlocks, export.timeBlocks);
      expect(back.focusSessions, export.focusSessions);
      expect(back.goalProfiles, export.goalProfiles);
      expect(back.sessionOverrides.map((o) => o.kind), [
        for (final o in export.sessionOverrides) o.kind,
      ]);
      expect(back.habits.first.habit, export.habits.first.habit);
      expect(back.habits.first.checkIns, export.habits.first.checkIns);
    });

    test('rejects other files and newer versions', () {
      expect(
        () => PlanExport.fromJson({'format': 'something', 'version': 1}),
        throwsFormatException,
      );
      expect(
        () => PlanExport.fromJson({
          'format': 'perseveo-plan-export',
          'version': 2,
          'exportedAt': '2026-11-30T14:05:00.000Z',
        }),
        throwsFormatException,
      );
    });

    test('missing lists read as empty', () {
      final e = PlanExport.fromJson({
        'format': 'perseveo-plan-export',
        'version': 1,
        'exportedAt': '2026-11-30T14:05:00.000Z',
      });
      expect(e.projects, isEmpty);
      expect(e.habits, isEmpty);
    });
  });

  test('file base name uses the local export date', () {
    expect(
      export.fileBaseName,
      'perseveo-plan-${dateKey(exportTime.toLocal())}',
    );
  });
}

const _listKeys = [
  'projects',
  'goals',
  'planTasks',
  'timeBlocks',
  'consistentActions',
  'sessionMarks',
  'sessionOverrides',
  'focusSessions',
  'goalProfiles',
  'habits',
];
