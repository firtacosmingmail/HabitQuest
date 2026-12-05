import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/features/focus/domain/focus_phases.dart';
import 'package:habit_quest/features/focus/models/focus_session.dart';
import 'package:habit_quest/features/projects/models/projects_data.dart';
import 'package:habit_quest/features/projects/models/session_mark.dart';
import 'package:habit_quest/features/projects/ui/widgets/project_widgets.dart';
import 'package:habit_quest/features/widgets_bridge/widget_constants.dart';
import 'package:habit_quest/features/widgets_bridge/widget_links.dart';
import 'package:habit_quest/features/widgets_bridge/widget_snapshot.dart';
import 'package:habit_quest/core/router/app_routes.dart';
import 'package:habit_quest/data/models/completion_log.dart';

import '../projects/helpers.dart';

// Sunday 29 Nov 2026, 09:30 local.
final now = DateTime(2026, 11, 29, 9, 30);

ProjectsData data({List<SessionMark> marks = const []}) =>
    ProjectsData.fromRecords(
      projects: [
        project('p1', name: 'Book'),
        project('p2', name: 'Gym'),
        project('p3', name: 'Old', archived: true),
      ],
      timeBlocks: [
        // Every day 09:00–10:30 "Draft chapter" (in progress at 09:30).
        weekly(
          'b1',
          days: {1, 2, 3, 4, 5, 6, 7},
          start: '09:00',
          end: '10:30',
          label: 'Draft chapter',
        ),
        // Sundays 07:00–08:00 (already over at 09:30).
        weekly('b2', projectId: 'p2', days: {7}, start: '07:00', end: '08:00'),
        // Sundays 18:00–19:00, no label.
        weekly('b3', projectId: 'p2', days: {7}, start: '18:00', end: '19:00'),
        // Archived project: never listed.
        weekly('b4', projectId: 'p3', days: {7}, start: '12:00', end: '13:00'),
      ],
      sessionMarks: marks,
    );

FocusSession focusOn(String blockId, {DateTime? pausedAt, DateTime? endedAt}) =>
    FocusSession(
      id: 'f1',
      timeBlockId: blockId,
      date: DateTime(2026, 11, 29),
      startedAt: DateTime(2026, 11, 29, 9, 5),
      plannedEnd: DateTime(2026, 11, 29, 10, 35),
      pausedAt: pausedAt,
      endedAt: endedAt,
      outcome: endedAt == null ? null : FocusOutcome.finished,
      createdAt: DateTime(2026, 11, 29, 9, 5),
      updatedAt: DateTime(2026, 11, 29, 9, 5),
    );

const pomodoro = FocusPlan(workMinutes: 50, breakMinutes: 10);

void main() {
  group('buildWidgetFocus', () {
    test('flag off: disabled, no session, no next block', () {
      final f = buildWidgetFocus(
        enabled: false,
        data: data(),
        active: focusOn('b1'),
        now: now,
      );
      expect(f.enabled, isFalse);
      expect(f.session, isNull);
      expect(f.next, isEmpty);
      expect(f.toJson(), {
        'enabled': false,
        'uri': 'perseveo://focus',
        'session': null,
        'next': <Object>[],
      });
    });

    test('no session: the next blocks, soonest first, in progress included, '
        'past and archived ones left out', () {
      final f = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: null,
        now: now,
      );
      expect(f.session, isNull);
      expect(f.next.map((b) => (b.timeBlockId, b.date, b.start, b.end)), [
        ('b1', '2026-11-29', '09:00', '10:30'),
        ('b3', '2026-11-29', '18:00', '19:00'),
        ('b1', '2026-11-30', '09:00', '10:30'),
        ('b1', '2026-12-01', '09:00', '10:30'),
        ('b1', '2026-12-02', '09:00', '10:30'),
      ]);
      expect(f.next.length, WidgetFocus.maxNext);
      final first = f.next.first;
      expect(first.label, 'Draft chapter');
      expect(first.project, 'Book');
      expect(first.projectId, 'p1');
      expect(first.color, projectColor('p1').toARGB32());
      expect(first.startsAt, DateTime(2026, 11, 29, 9).toUtc());
      expect(first.endsAt, DateTime(2026, 11, 29, 10, 30).toUtc());
      // No label: the project name.
      expect(f.next[1].label, 'Gym');
    });

    test('attended and already focused sessions are not "next"', () {
      final f = buildWidgetFocus(
        enabled: true,
        data: data(
          marks: [
            SessionMark(
              timeBlockId: 'b1',
              date: DateTime(2026, 11, 29),
              attended: true,
              updatedAt: DateTime.utc(2026, 11, 29),
            ),
          ],
        ),
        active: null,
        hasFocusSession: (id, d) => id == 'b3' && d == DateTime(2026, 11, 29),
        now: now,
      );
      expect(f.next.first.date, '2026-11-30');
      expect(f.next.any((b) => b.timeBlockId == 'b3'), isFalse);
    });

    test('nothing scheduled: enabled with an empty next list', () {
      final f = buildWidgetFocus(
        enabled: true,
        data: ProjectsData.empty,
        active: null,
        now: now,
      );
      expect(f.enabled, isTrue);
      expect(f.session, isNull);
      expect(f.next, isEmpty);
    });

    test('running: plannedEnd to count down to, no frozen remaining, and '
        'its own block session is not "next"', () {
      final f = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: focusOn('b1'),
        now: now,
      );
      final s = f.session!;
      expect(s.paused, isFalse);
      expect(s.label, 'Draft chapter');
      expect(s.project, 'Book');
      expect(s.date, '2026-11-29');
      expect(s.plannedEnd, DateTime(2026, 11, 29, 10, 35).toUtc());
      expect(s.remainingSeconds, isNull);
      expect(s.toJson()['plannedEnd'], endsWith('Z'));
      expect(f.next.first.timeBlockId, 'b3');
    });

    test('running: the content does not change as time passes', () {
      FocusSession a() => focusOn('b1');
      final at1 = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: a(),
        now: now,
      );
      final at2 = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: a(),
        now: now.add(const Duration(minutes: 1)),
      );
      expect(jsonEncode(at1.toJson()), jsonEncode(at2.toJson()));
    });

    test('paused: frozen remaining seconds (plannedEnd − pausedAt)', () {
      final f = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: focusOn('b1', pausedAt: DateTime(2026, 11, 29, 9, 20)),
        now: now,
      );
      final s = f.session!;
      expect(s.paused, isTrue);
      expect(s.pausedAt, DateTime(2026, 11, 29, 9, 20).toUtc());
      expect(s.remainingSeconds, 75 * 60);
      expect(s.toJson()['paused'], isTrue);
    });

    test('an ended session is not shown', () {
      final f = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: focusOn('b1', endedAt: DateTime(2026, 11, 29, 9, 25)),
        now: now,
      );
      expect(f.session, isNull);
    });

    test('a session whose block is gone is not shown', () {
      final f = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: focusOn('gone'),
        now: now,
      );
      expect(f.session, isNull);
    });

    test('long names are cut to 40 characters', () {
      final long = 'x' * 60;
      final f = buildWidgetFocus(
        enabled: true,
        data: ProjectsData.fromRecords(
          projects: [project('p1', name: long)],
          timeBlocks: [
            weekly('b1', days: {7}, start: '18:00', end: '19:00'),
          ],
        ),
        active: null,
        now: now,
      );
      expect(f.next.first.label.length, 40);
      expect(f.next.first.label, endsWith('…'));
      expect(f.next.first.project.length, 40);
    });
  });

  group('phases (version 3)', () {
    // 09:05–10:35 at 50/10: work 09:05–09:55, break –10:05, work –10:35.
    test('running: current phase, its end, the next one and the phases '
        'ahead as instants', () {
      final s = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: focusOn('b1'),
        planOf: (_) => pomodoro,
        now: now,
      ).session!;
      expect(s.phased, isTrue);
      expect(s.phase, 'work');
      expect(s.phaseEndsAt, DateTime(2026, 11, 29, 9, 55).toUtc());
      expect(s.phaseRemainingSeconds, isNull);
      expect(s.nextPhase, 'break');
      expect((s.cycle, s.cycles), (1, 2));
      expect(s.phases.map((p) => (p.kind, p.cycle, p.startsAt, p.endsAt)), [
        (
          'work',
          1,
          DateTime(2026, 11, 29, 9, 5).toUtc(),
          DateTime(2026, 11, 29, 9, 55).toUtc(),
        ),
        (
          'break',
          1,
          DateTime(2026, 11, 29, 9, 55).toUtc(),
          DateTime(2026, 11, 29, 10, 5).toUtc(),
        ),
        (
          'work',
          2,
          DateTime(2026, 11, 29, 10, 5).toUtc(),
          DateTime(2026, 11, 29, 10, 35).toUtc(),
        ),
      ]);
      final json = s.toJson();
      expect(json['phase'], 'work');
      expect(json['phaseEndsAt'], endsWith('Z'));
      expect((json['phases'] as List), hasLength(3));
    });

    test('in the break: the phases from the break on', () {
      final s = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: focusOn('b1'),
        planOf: (_) => pomodoro,
        now: DateTime(2026, 11, 29, 10),
      ).session!;
      expect(s.phase, 'break');
      expect(s.phaseEndsAt, DateTime(2026, 11, 29, 10, 5).toUtc());
      expect(s.nextPhase, 'work');
      expect(s.phases.map((p) => p.kind), ['break', 'work']);
    });

    test('paused: the frozen time left in the phase, no instants', () {
      final s = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: focusOn('b1', pausedAt: DateTime(2026, 11, 29, 9, 20)),
        planOf: (_) => pomodoro,
        now: now,
      ).session!;
      expect(s.phase, 'work');
      expect(s.phaseRemainingSeconds, 35 * 60);
      expect(s.phaseEndsAt, isNull);
      expect(s.phases, isEmpty);
      expect(s.remainingSeconds, 75 * 60);
    });

    test('no plan (plain timer): one work phase to plannedEnd', () {
      final s = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: focusOn('b1'),
        now: now,
      ).session!;
      expect(s.phased, isFalse);
      expect(s.phase, 'work');
      expect(s.phaseEndsAt, s.plannedEnd);
      expect(s.nextPhase, isNull);
      expect(s.phases, hasLength(1));
    });

    test('an older snapshot without phase fields decodes as a plain timer', () {
      final json = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: focusOn('b1'),
        now: now,
      ).session!.toJson();
      for (final k in [
        'phased',
        'phase',
        'phaseEndsAt',
        'phaseRemainingSeconds',
        'nextPhase',
        'cycle',
        'cycles',
        'phases',
      ]) {
        json.remove(k);
      }
      final back = WidgetFocusSession.fromJson(json)!;
      expect(back.phased, isFalse);
      expect(back.phase, 'work');
      expect(back.phases, isEmpty);
    });
  });

  group('snapshot JSON', () {
    WidgetSnapshot snapshot(WidgetFocus? focus) => buildWidgetSnapshot(
      signedIn: true,
      today: DateTime(2026, 11, 29),
      dueToday: const [],
      log: const CompletionLog.empty(),
      focus: focus,
      now: now,
    );

    test('version 3 with the focus object; round-trips', () {
      final focus = buildWidgetFocus(
        enabled: true,
        data: data(),
        active: focusOn('b1', pausedAt: DateTime(2026, 11, 29, 9, 20)),
        planOf: (_) => pomodoro,
        now: now,
      );
      final s = snapshot(focus);
      final json = jsonDecode(s.encode()) as Map<String, dynamic>;
      expect(json['version'], 3);
      expect(WidgetConstants.snapshotSchemaVersion, 3);
      final f = json['focus'] as Map<String, dynamic>;
      expect(f['enabled'], isTrue);
      expect(f['uri'], WidgetConstants.focusUri);
      expect((f['session'] as Map)['remainingSeconds'], 75 * 60);
      expect((f['next'] as List).first, containsPair('timeBlockId', 'b3'));
      final back = WidgetSnapshot.tryDecode(s.encode())!;
      expect(back.sameContentAs(s), isTrue);
      expect(jsonEncode(back.focus!.toJson()), jsonEncode(focus.toJson()));
    });

    test('signed out: no focus object', () {
      final s = buildWidgetSnapshot(
        signedIn: false,
        today: DateTime(2026, 11, 29),
        dueToday: const [],
        log: const CompletionLog.empty(),
        focus: WidgetFocus.disabled,
        now: now,
      );
      expect(s.focus, isNull);
      expect(s.toJson()['focus'], isNull);
    });

    test('a version 1 snapshot (no focus) still decodes', () {
      final v1 = snapshot(null).toJson()
        ..remove('focus')
        ..['version'] = 1;
      final back = WidgetSnapshot.tryDecode(jsonEncode(v1))!;
      expect(back.version, 1);
      expect(back.focus, isNull);
    });

    test('the check-off path keeps the focus object (copyWith)', () {
      final s = snapshot(
        buildWidgetFocus(enabled: true, data: data(), active: null, now: now),
      );
      final copy = s.copyWith(habits: const []);
      expect(copy.sameFocusAs(s), isTrue);
      expect(s.copyWith(clearFocus: true).focus, isNull);
    });

    test('sameFocusAs / sameContentExceptFocusAs split the two parts', () {
      final a = snapshot(WidgetFocus.disabled);
      final b = snapshot(
        buildWidgetFocus(enabled: true, data: data(), active: null, now: now),
      );
      expect(a.sameContentAs(b), isFalse);
      expect(a.sameContentExceptFocusAs(b), isTrue);
      expect(a.sameFocusAs(b), isFalse);
    });
  });

  test('perseveo://focus opens /focus', () {
    expect(
      widgetDeepLinkLocation(Uri.parse('perseveo://focus')),
      AppRoutes.focus,
    );
    expect(
      widgetDeepLinkLocation(Uri.parse(WidgetConstants.focusUri)),
      AppRoutes.focus,
    );
  });
}
