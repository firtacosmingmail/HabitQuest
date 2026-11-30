import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/features/notifications/notification_taps.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/domain/missed_block.dart';
import 'package:habit_quest/features/projects/domain/overlap.dart';
import 'package:habit_quest/features/projects/domain/project_events.dart';
import 'package:habit_quest/features/projects/domain/project_service.dart';
import 'package:habit_quest/features/projects/domain/sessions.dart';
import 'package:habit_quest/features/projects/models/projects_data.dart';
import 'package:habit_quest/features/projects/models/session.dart';
import 'package:habit_quest/features/projects/models/session_mark.dart';
import 'package:habit_quest/features/projects/models/session_override.dart';
import 'package:habit_quest/features/projects/notifications/project_notification_planner.dart';
import 'package:habit_quest/features/projects/notifications/project_notification_settings.dart';

import '../focus/focus_test_helpers.dart';
import 'helpers.dart';

/// Monday 5 Jan 2026 → Sunday 11 Jan. `focusSeed()`: block b1 'Writing'
/// weekdays 10:00–11:00, block b2 weekdays 14:00–14:30 (project p1).
final mon = DateTime(2026, 1, 5);
final tue = DateTime(2026, 1, 6);
final wed = DateTime(2026, 1, 7);
final stamp = DateTime.utc(2026, 1, 6, 9);

SessionOverride moved(
  String block,
  DateTime from,
  DateTime to,
  String start,
  String end,
) => SessionOverride.moved(
  timeBlockId: block,
  date: from,
  newDate: to,
  startTime: hm(start),
  endTime: hm(end),
  updatedAt: stamp,
);

SessionOverride simple(
  String block,
  DateTime d,
  SessionOverrideKind kind, {
  DateTime? deletedAt,
}) => SessionOverride(
  timeBlockId: block,
  date: d,
  kind: kind,
  updatedAt: stamp,
  deletedAt: deletedAt,
);

ProjectsData dataWith({
  List<SessionOverride> overrides = const [],
  List<SessionMark> marks = const [],
  bool archived = false,
}) {
  final seed = focusSeed();
  return ProjectsData.fromRecords(
    projects: [project('p1', name: 'Thesis', archived: archived)],
    timeBlocks: seed.timeBlocks,
    sessionMarks: marks,
    sessionOverrides: overrides,
  );
}

bool noFocus(String _, DateTime _) => false;

void main() {
  group('SessionOverride model', () {
    test('JSON round-trip for every kind', () {
      for (final o in [
        moved('b1', mon, tue, '12:00', '13:00'),
        simple('b1', mon, SessionOverrideKind.skipped),
        simple(
          'b1',
          mon,
          SessionOverrideKind.shrunk,
          deletedAt: DateTime.utc(2026, 1, 7),
        ),
      ]) {
        expect(SessionOverride.fromJson(o.toJson()), o);
      }
      expect(moved('b1', mon, tue, '12:00', '13:00').toJson(), {
        'timeBlockId': 'b1',
        'date': '2026-01-05',
        'kind': 'moved',
        'newDate': '2026-01-06',
        'startTime': '12:00',
        'endTime': '13:00',
        'updatedAt': '2026-01-06T09:00:00.000Z',
        'deletedAt': null,
      });
    });

    test('keyed like session marks; validates the move fields', () {
      expect(
        simple('b1', mon, SessionOverrideKind.skipped).key,
        SessionMark.keyFor('b1', mon),
      );
      expect(
        () => moved('b1', mon, tue, '13:00', '12:00'),
        throwsArgumentError,
      );
      expect(
        () => SessionOverride(
          timeBlockId: 'b1',
          date: mon,
          kind: SessionOverrideKind.skipped,
          newDate: tue,
          updatedAt: stamp,
        ),
        throwsArgumentError,
      );
      expect(
        () => SessionOverride.fromJson({
          ...simple('b1', mon, SessionOverrideKind.skipped).toJson(),
          'kind': 'nope',
        }),
        throwsFormatException,
      );
    });
  });

  group('expandSessions applies overrides', () {
    List<String> b1(ProjectsData d, DateTime from, DateTime to) => [
      for (final s in sessionsInRange(d, from: from, to: to))
        if (s.timeBlockId == 'b1') '$s',
    ];

    test('a moved session shows at its new time, not on its old day', () {
      final d = dataWith(overrides: [moved('b1', mon, tue, '12:00', '13:00')]);
      expect(b1(d, mon, tue), [
        'Session(b1, 2026-01-06 10:00–11:00)',
        'Session(b1, 2026-01-06 12:00–13:00 (moved from 2026-01-05))',
      ]);
      final s = sessionsInRange(
        d,
        from: tue,
        to: tue,
      ).firstWhere((s) => s.moved);
      expect(s.originalDate, mon);
      expect(s.key, 'b1|2026-01-05');
      // Out of the range of its new day: gone, even though its old day is in.
      expect(b1(d, mon, mon), isEmpty);
    });

    test('a skipped session disappears; a shrunk one stays', () {
      final d = dataWith(
        overrides: [
          simple('b1', mon, SessionOverrideKind.skipped),
          simple('b1', tue, SessionOverrideKind.shrunk),
        ],
      );
      expect(b1(d, mon, tue), ['Session(b1, 2026-01-06 10:00–11:00)']);
    });

    test('the attended mark of a moved session is read from its old day', () {
      final d = dataWith(
        overrides: [moved('b1', mon, wed, '12:00', '13:00')],
        marks: [
          SessionMark(
            timeBlockId: 'b1',
            date: mon,
            attended: true,
            updatedAt: stamp,
          ),
        ],
      );
      final s = sessionsInRange(
        d,
        from: wed,
        to: wed,
      ).firstWhere((s) => s.moved);
      expect(s.attended, isTrue);
    });

    test('tombstoned overrides and overrides of a day without a session are '
        'ignored', () {
      final sat = DateTime(2026, 1, 10);
      final d = dataWith(
        overrides: [
          simple(
            'b1',
            mon,
            SessionOverrideKind.skipped,
            deletedAt: DateTime.utc(2026, 1, 6, 10),
          ),
          moved('b1', sat, wed, '18:00', '19:00'),
        ],
      );
      expect(d.sessionOverrides.keys, ['b1|2026-01-10']);
      expect(b1(d, mon, wed), hasLength(3));
      expect(b1(d, mon, wed).any((s) => s.contains('18:00')), isFalse);
    });
  });

  group('missed rule (fake clock)', () {
    final session = Session(
      timeBlockId: 'b1',
      projectId: 'p1',
      date: mon,
      startTime: hm('10:00'),
      endTime: hm('11:00'),
    );

    test('missed once its end has passed', () {
      expect(
        isMissedSession(
          session,
          now: DateTime(2026, 1, 5, 10, 59),
          hasFocusSession: noFocus,
        ),
        isFalse,
      );
      expect(
        isMissedSession(
          session,
          now: DateTime(2026, 1, 5, 11),
          hasFocusSession: noFocus,
        ),
        isTrue,
      );
    });

    test('not missed when attended or a focus session ran on it', () {
      final now = DateTime(2026, 1, 6, 12);
      expect(
        isMissedSession(
          session.withAttended(true),
          now: now,
          hasFocusSession: noFocus,
        ),
        isFalse,
      );
      expect(
        isMissedSession(
          session,
          now: now,
          hasFocusSession: (b, d) => b == 'b1' && d == mon,
        ),
        isFalse,
      );
    });

    test('a moved session is judged at its new time, by its old day', () {
      final d = dataWith(overrides: [moved('b1', mon, tue, '12:00', '13:00')]);
      final s = sessionsInRange(
        d,
        from: tue,
        to: tue,
      ).firstWhere((s) => s.moved);
      expect(
        isMissedSession(
          s,
          now: DateTime(2026, 1, 6, 12, 30),
          hasFocusSession: noFocus,
        ),
        isFalse,
      );
      expect(
        isMissedSession(
          s,
          now: DateTime(2026, 1, 6, 13),
          hasFocusSession: (b, d) => d == mon,
        ),
        isFalse,
      );
    });

    test('recentMissedSessions: yesterday and today, oldest first', () {
      final now = DateTime(2026, 1, 6, 12); // Tue noon
      List<String> keys(ProjectsData d) => [
        for (final s in recentMissedSessions(
          d,
          now: now,
          hasFocusSession: noFocus,
        ))
          s.key,
      ];
      expect(keys(dataWith()), [
        'b1|2026-01-05',
        'b2|2026-01-05',
        'b1|2026-01-06',
      ]);
      expect(
        keys(
          dataWith(overrides: [simple('b1', mon, SessionOverrideKind.skipped)]),
        ),
        ['b2|2026-01-05', 'b1|2026-01-06'],
      );
      expect(keys(dataWith(archived: true)), isEmpty);
      // Wednesday: Monday's sessions are no longer recent.
      expect(
        [
          for (final s in recentMissedSessions(
            dataWith(),
            now: DateTime(2026, 1, 7, 9),
            hasFocusSession: noFocus,
          ))
            s.key,
        ],
        ['b1|2026-01-06', 'b2|2026-01-06'],
      );
    });
  });

  group('free slots this week', () {
    Session b1On(ProjectsData d, DateTime day) => sessionsInRange(
      d,
      from: day,
      to: day,
    ).firstWhere((s) => s.timeBlockId == 'b1' && !s.moved);

    List<String> slots(ProjectsData d, Session s, DateTime now) => [
      for (final x in freeSlotsThisWeek(d, s, now: now)) '$x',
    ];

    test('the earliest free slot of each of the next three days', () {
      final d = dataWith();
      expect(slots(d, b1On(d, mon), DateTime(2026, 1, 6, 11, 40)), [
        'SessionSlot(2026-01-06 12:00–13:00)',
        'SessionSlot(2026-01-07 08:00–09:00)',
        'SessionSlot(2026-01-08 08:00–09:00)',
      ]);
    });

    test('free means no overlap with any session, moved ones included', () {
      final d = dataWith(overrides: [moved('b1', mon, tue, '12:00', '13:00')]);
      expect(
        slots(d, b1On(d, tue), DateTime(2026, 1, 6, 12)).first,
        'SessionSlot(2026-01-06 13:00–14:00)',
      );
      // Before 14:00 there is no hour left between 13:00 and b2 (14:00).
      expect(
        slots(d, b1On(d, tue), DateTime(2026, 1, 6, 13, 10)).first,
        'SessionSlot(2026-01-06 14:30–15:30)',
      );
    });

    test('fills from the same day when few days are left; none on Sunday '
        'night', () {
      final d = dataWith();
      final s = b1On(d, DateTime(2026, 1, 9));
      expect(slots(d, s, DateTime(2026, 1, 11, 8)), [
        'SessionSlot(2026-01-11 08:00–09:00)',
        'SessionSlot(2026-01-11 09:00–10:00)',
        'SessionSlot(2026-01-11 10:00–11:00)',
      ]);
      expect(slots(d, s, DateTime(2026, 1, 11, 21, 30)), isEmpty);
    });
  });

  group('ProjectService overrides', () {
    late FakeClock clock;
    late InMemoryProjectRepository repo;
    late ProjectService service;
    late List<ProjectChangeEvent> events;

    setUp(() {
      clock = FakeClock(DateTime(2026, 1, 6, 12));
      repo = InMemoryProjectRepository(seed: focusSeed());
      service = ProjectService(repo, now: clock.call);
      events = [];
      service.changes.listen(events.add);
    });

    tearDown(() => service.dispose());

    test('moveSession saves, emits and moving again replaces', () async {
      await service.moveSession(
        'b1',
        mon,
        newDate: tue,
        startTime: hm('12:00'),
        endTime: hm('13:00'),
      );
      await pumpEventQueue();
      expect(service.sessionOverride('b1', mon)!.newDate, tue);
      expect(events.single.kind, ProjectEntityKind.sessionOverride);
      expect(events.single.type, ProjectChangeType.created);
      expect(events.single.id, 'b1|2026-01-05');

      clock.advance(const Duration(minutes: 1));
      await service.moveSession(
        'b1',
        mon,
        newDate: wed,
        startTime: hm('08:00'),
        endTime: hm('09:00'),
      );
      await pumpEventQueue();
      expect(events.last.type, ProjectChangeType.updated);
      expect(repo.getAllSessionOverrideRecords().single.newDate, wed);
    });

    test('a move goes through the overlap check; nothing saved', () async {
      await expectLater(
        service.moveSession(
          'b1',
          mon,
          newDate: tue,
          startTime: hm('13:30'),
          endTime: hm('14:30'),
        ),
        throwsA(
          isA<SessionOverlapException>().having(
            (e) => e.clashes.single.timeBlockId,
            'clash',
            'b2',
          ),
        ),
      );
      expect(repo.getAllSessionOverrideRecords(), isEmpty);
      // Its own old slot does not count; touching ends are fine.
      await service.moveSession(
        'b1',
        tue,
        newDate: tue,
        startTime: hm('13:00'),
        endTime: hm('14:00'),
      );
    });

    test('rejects a past day, a day without a session, bad times', () {
      expect(
        () => service.moveSession(
          'b1',
          mon,
          newDate: mon,
          startTime: hm('12:00'),
          endTime: hm('13:00'),
        ),
        throwsArgumentError,
      );
      expect(
        () => service.skipSession('b1', DateTime(2026, 1, 10)),
        throwsArgumentError,
      );
      expect(
        () => service.moveSession(
          'b1',
          mon,
          newDate: tue,
          startTime: hm('13:00'),
          endTime: hm('13:00'),
        ),
        throwsArgumentError,
      );
      expect(() => service.skipSession('nope', mon), throwsStateError);
    });

    test('skip, shrink and clear', () async {
      await service.skipSession('b1', mon);
      await service.shrinkSession('b2', mon);
      expect(service.sessionOverride('b1', mon)!.isSkipped, isTrue);
      expect(service.sessionOverride('b2', mon)!.isShrunk, isTrue);
      clock.advance(const Duration(minutes: 1));
      await service.clearSessionOverride('b1', mon);
      await pumpEventQueue();
      expect(service.sessionOverride('b1', mon), isNull);
      expect(repo.getSessionOverrideRecord('b1', mon)!.isDeleted, isTrue);
      expect(events.last.type, ProjectChangeType.deleted);
    });

    test('applyRemote announces overrides on remoteChanges', () async {
      final remote = <ProjectChangeEvent>[];
      service.remoteChanges.listen(remote.add);
      await service.applyRemote(
        ProjectRecords(
          sessionOverrides: [simple('b1', mon, SessionOverrideKind.skipped)],
        ),
      );
      await pumpEventQueue();
      expect(remote.single.kind, ProjectEntityKind.sessionOverride);
      expect(remote.single.type, ProjectChangeType.created);
      expect(service.sessionOverride('b1', mon), isNotNull);
    });
  });

  group('reminders follow a moved session', () {
    test('the planner schedules the start at the new time only', () {
      final d = dataWith(overrides: [moved('b1', tue, wed, '17:00', '18:00')]);
      final fires = [
        for (final n in planProjectNotifications(
          d,
          now: DateTime(2026, 1, 6, 8),
          settings: const ProjectNotificationSettings(),
          focusTimer: true,
        ))
          if (n.key.startsWith('split|b1|')) (n.key, n.fireAt, n.payload),
      ];
      expect(fires.where((f) => f.$1 == 'split|b1|2026-01-06'), [
        (
          'split|b1|2026-01-06',
          DateTime(2026, 1, 7, 17),
          // "Start focus" targets the session's identity (its old day).
          sessionStartPayload('p1', 'b1', tue),
        ),
      ]);
      expect(fires.any((f) => f.$2 == DateTime(2026, 1, 6, 10)), isFalse);
    });
  });
}
