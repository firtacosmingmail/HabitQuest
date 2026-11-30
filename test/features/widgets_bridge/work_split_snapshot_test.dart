import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/core/utils/dates.dart';
import 'package:habit_quest/features/projects/models/goal.dart';
import 'package:habit_quest/features/projects/models/projects_data.dart';
import 'package:habit_quest/features/projects/models/session_mark.dart';
import 'package:habit_quest/features/projects/ui/widgets/project_widgets.dart';
import 'package:habit_quest/features/widgets_bridge/widget_constants.dart';
import 'package:habit_quest/features/widgets_bridge/work_split_snapshot.dart';

import '../projects/helpers.dart';

WorkSplitSnapshot build(
  ProjectsData data, {
  DateTime? today,
  bool signedIn = true,
}) => buildWorkSplitSnapshot(
  signedIn: signedIn,
  today: today ?? DateTime(2026, 11, 29),
  data: data,
  now: DateTime.utc(2026, 11, 29, 8),
);

void main() {
  group('range', () {
    test('covers this and next ISO week and the full grids of this and next '
        'month', () {
      // Sunday 29 Nov 2026: week Mon 23 Nov; months Nov and Dec.
      final s = build(ProjectsData.empty);
      expect(s.today, '2026-11-29');
      expect(s.weekStart, '2026-11-23');
      expect(s.nextWeekStart, '2026-11-30');
      expect(s.monthStart, '2026-11-01');
      expect(s.nextMonthStart, '2026-12-01');
      // Mon of the week of 1 Nov (a Sunday) .. Sun of the week of 31 Dec.
      expect(s.rangeStart, '2026-10-26');
      expect(s.rangeEnd, '2027-01-03');
    });

    test('year end: next month is January of the next year', () {
      final s = build(ProjectsData.empty, today: DateTime(2026, 12, 31));
      expect(s.weekStart, '2026-12-28');
      expect(s.nextWeekStart, '2027-01-04');
      expect(s.nextMonthStart, '2027-01-01');
      expect(s.rangeStart, '2026-11-30');
      expect(s.rangeEnd, '2027-01-31'); // 31 Jan 2027 is a Sunday
    });

    test('the week of today starts before the month (1st is not a Monday)', () {
      final s = build(ProjectsData.empty, today: DateTime(2026, 12, 1));
      expect(s.weekStart, '2026-11-30');
      expect(s.rangeStart, '2026-11-30');
      expect(
        parseDateKey(s.rangeStart).isAfter(parseDateKey(s.weekStart)),
        isFalse,
      );
    });

    test('sessions are expanded over the whole range, and only there', () {
      final data = ProjectsData.fromRecords(
        projects: [project('p1', name: 'Book')],
        timeBlocks: [
          weekly('b1', days: {1}),
        ], // Mondays
      );
      final s = build(data);
      final mondays = s.days.keys.toList();
      expect(mondays.first, '2026-10-26');
      expect(mondays.last, '2026-12-28');
      expect(mondays.length, 10);
      for (final k in mondays) {
        expect(parseDateKey(k).weekday, DateTime.monday);
      }
    });
  });

  group('sessions', () {
    test('carry times, project, colour and the label (else project name)', () {
      final data = ProjectsData.fromRecords(
        projects: [
          project('p1', name: 'Book'),
          project('p2', name: 'Gym'),
        ],
        timeBlocks: [
          weekly('b1', days: {7}, start: '09:00', end: '10:30', label: 'Draft'),
          weekly(
            'b2',
            projectId: 'p2',
            days: {7},
            start: '07:15',
            end: '08:00',
          ),
        ],
      );
      final day = build(data).days['2026-11-29']!;
      expect(day.sessionCount, 2);
      expect(day.sessions.map((x) => (x.start, x.end, x.projectId, x.label)), [
        ('07:15', '08:00', 'p2', 'Gym'),
        ('09:00', '10:30', 'p1', 'Draft'),
      ]);
      final s = build(data);
      expect(s.projects['p1']!.name, 'Book');
      expect(s.projects['p1']!.color, projectColor('p1').toARGB32());
      expect(s.projects['p1']!.colorHex, matches(RegExp(r'^#[0-9A-F]{6}$')));
    });

    test('attended flags come from the session marks', () {
      final data = ProjectsData.fromRecords(
        projects: [project('p1')],
        timeBlocks: [
          weekly('b1', days: {6, 7}),
        ],
        sessionMarks: [
          SessionMark(
            timeBlockId: 'b1',
            date: DateTime(2026, 11, 28),
            attended: true,
            updatedAt: DateTime.utc(2026, 11, 28),
          ),
          SessionMark(
            timeBlockId: 'b1',
            date: DateTime(2026, 11, 29),
            attended: false,
            updatedAt: DateTime.utc(2026, 11, 29),
          ),
        ],
      );
      final s = build(data);
      expect(s.days['2026-11-28']!.sessions.single.attended, isTrue);
      expect(s.days['2026-11-29']!.sessions.single.attended, isFalse);
      expect(s.days['2026-12-05']!.sessions.single.attended, isFalse);
    });

    test('archived projects are left out', () {
      final data = ProjectsData.fromRecords(
        projects: [project('p1'), project('p2', archived: true)],
        timeBlocks: [
          weekly('b1', days: {7}),
          weekly('b2', projectId: 'p2', days: {7}),
        ],
        goals: [goal('g2', projectId: 'p2', deadline: DateTime(2026, 11, 30))],
      );
      final s = build(data);
      expect(s.days['2026-11-29']!.sessions.map((x) => x.projectId), ['p1']);
      expect(s.days.containsKey('2026-11-30'), isFalse);
      expect(s.projects.keys, ['p1']);
    });
  });

  group('deadline markers', () {
    test('a goal shows on its deadline day with its status', () {
      final data = ProjectsData.fromRecords(
        projects: [project('p1')],
        goals: [
          goal('g1', title: 'Ship', deadline: DateTime(2026, 12, 15)),
          goal(
            'g2',
            title: 'Old',
            deadline: DateTime(2026, 11, 2),
            status: GoalStatus.done,
          ),
          // Outside the range: not included.
          goal('g3', deadline: DateTime(2027, 2, 1)),
          goal('g4', deadline: DateTime(2026, 10, 25)),
        ],
      );
      final s = build(data);
      expect(s.days.keys, ['2026-11-02', '2026-12-15']);
      final d = s.days['2026-12-15']!;
      expect(d.sessionCount, 0);
      expect(d.sessions, isEmpty);
      expect(d.deadlineCount, 1);
      expect(d.deadlines.single.goalId, 'g1');
      expect(d.deadlines.single.title, 'Ship');
      expect(d.deadlines.single.projectId, 'p1');
      expect(d.deadlines.single.done, isFalse);
      expect(s.days['2026-11-02']!.deadlines.single.done, isTrue);
      expect(s.projects.keys, ['p1']);
    });
  });

  group('caps', () {
    test('per day: the real count and the first N items', () {
      final blocks = [
        for (var i = 0; i < 9; i++)
          weekly(
            'b$i',
            days: {7},
            start: '${(8 + i).toString().padLeft(2, '0')}:00',
            end: '${(8 + i).toString().padLeft(2, '0')}:30',
          ),
      ];
      final goals = [
        for (var i = 0; i < 5; i++)
          goal('g$i', deadline: DateTime(2026, 11, 29)),
      ];
      final data = ProjectsData.fromRecords(
        projects: [project('p1')],
        timeBlocks: blocks,
        goals: goals,
      );
      final day = build(data).days['2026-11-29']!;
      expect(day.sessionCount, 9);
      expect(day.sessions.length, WorkSplitSnapshot.maxSessionsPerDay);
      expect(day.sessions.first.start, '08:00'); // earliest first
      expect(day.deadlineCount, 5);
      expect(day.deadlines.length, WorkSplitSnapshot.maxDeadlinesPerDay);
    });

    test('long texts are cut', () {
      final long = 'x' * 100;
      final data = ProjectsData.fromRecords(
        projects: [project('p1', name: long)],
        timeBlocks: [
          weekly('b1', days: {7}, label: long),
        ],
      );
      final s = build(data);
      expect(s.projects['p1']!.name.length, WorkSplitSnapshot.maxTextLength);
      expect(s.projects['p1']!.name.endsWith('…'), isTrue);
      expect(
        s.days['2026-11-29']!.sessions.single.label.length,
        WorkSplitSnapshot.maxTextLength,
      );
    });

    test('a busy schedule stays small', () {
      // 10 projects, each with 3 daily blocks: 30 sessions per day.
      final projects = [
        for (var p = 0; p < 10; p++)
          project('00000000-0000-4000-8000-00000000000$p', name: 'Project $p'),
      ];
      final blocks = [
        for (var p = 0; p < 10; p++)
          for (var b = 0; b < 3; b++)
            weekly(
              'blk-$p-$b',
              projectId: projects[p].id,
              days: {1, 2, 3, 4, 5, 6, 7},
              label: 'A fairly long block label $b',
              start: '${(6 + b * 4).toString().padLeft(2, '0')}:00',
              end: '${(8 + b * 4).toString().padLeft(2, '0')}:00',
            ),
      ];
      final s = build(
        ProjectsData.fromRecords(projects: projects, timeBlocks: blocks),
      );
      final bytes = utf8.encode(s.encode()).length;
      expect(s.days.length, 70);
      expect(s.days.values.every((d) => d.sessionCount == 30), isTrue);
      expect(bytes, lessThan(64 * 1024));
    });
  });

  group('DST', () {
    // Europe: clocks go back on Sun 25 Oct 2026 and forward on Sun 28 Mar
    // 2027. Run with TZ=Europe/Bucharest (or any DST zone) to exercise it;
    // the expectations hold in every zone.
    test('autumn change: every day once, wall-clock times unchanged', () {
      final data = ProjectsData.fromRecords(
        projects: [project('p1')],
        timeBlocks: [
          weekly(
            'b1',
            days: {1, 2, 3, 4, 5, 6, 7},
            start: '02:30',
            end: '03:30',
          ),
        ],
      );
      final s = build(data, today: DateTime(2026, 10, 25));
      expect(s.rangeStart, '2026-09-28');
      expect(s.rangeEnd, '2026-12-06');
      final keys = s.days.keys.toList();
      expect(keys.length, 70);
      expect(keys.toSet().length, keys.length);
      expect(keys, contains('2026-10-25'));
      expect(keys, contains('2026-10-26'));
      expect(s.days['2026-10-25']!.sessions.single.start, '02:30');
      expect(s.weekStart, '2026-10-19');
      expect(s.nextWeekStart, '2026-10-26');
    });

    test('spring change: the skipped hour keeps its wall-clock time', () {
      final data = ProjectsData.fromRecords(
        projects: [project('p1')],
        timeBlocks: [
          weekly('b1', days: {7}, start: '03:15', end: '04:00'),
        ],
      );
      final s = build(data, today: DateTime(2027, 3, 28));
      expect(s.weekStart, '2027-03-22');
      expect(s.nextWeekStart, '2027-03-29');
      final d = s.days['2027-03-28']!.sessions.single;
      expect((d.start, d.end), ('03:15', '04:00'));
      expect(
        s.days.keys,
        everyElement(
          predicate<String>((k) => parseDateKey(k).weekday == DateTime.sunday),
        ),
      );
    });
  });

  group('state and JSON', () {
    test('signed out: no days', () {
      final data = ProjectsData.fromRecords(
        projects: [project('p1')],
        timeBlocks: [
          weekly('b1', days: {7}),
        ],
      );
      final s = build(data, signedIn: false);
      expect(s.state, WorkSplitState.signedOut);
      expect(s.days, isEmpty);
      expect(s.projects, isEmpty);
    });

    test('round-trips and matches the documented shape', () {
      final data = ProjectsData.fromRecords(
        projects: [project('p1', name: 'Book')],
        timeBlocks: [
          weekly('b1', days: {7}, start: '09:00', end: '10:00'),
        ],
        goals: [goal('g1', deadline: DateTime(2026, 11, 29))],
      );
      final s = build(data);
      final json = jsonDecode(s.encode()) as Map<String, dynamic>;
      expect(json['version'], WidgetConstants.workSplitSchemaVersion);
      expect(json['state'], 'ok');
      expect(json['generatedAt'], '2026-11-29T08:00:00.000Z');
      expect(json['projects']['p1'].keys, ['name', 'color', 'colorHex']);
      final day = json['days']['2026-11-29'] as Map<String, dynamic>;
      expect(day.keys, [
        'sessionCount',
        'sessions',
        'deadlineCount',
        'deadlines',
      ]);
      expect(day['sessions'][0], {
        'start': '09:00',
        'end': '10:00',
        'projectId': 'p1',
        'label': 'Book',
        'attended': false,
      });
      final back = WorkSplitSnapshot.tryDecode(s.encode())!;
      expect(back.encode(), s.encode());
      expect(back.sameContentAs(build(data)), isTrue);
      expect(WorkSplitSnapshot.tryDecode('nope'), isNull);
    });
  });
}
