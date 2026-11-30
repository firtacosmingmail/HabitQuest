/// Pure rules of the missed-block path (docs/PROJECTS.md "Missed blocks"):
/// which sessions slipped by, and where a slipped session can move.
///
/// Every function takes the clock as a parameter, so tests use a fixed
/// `now`.
library;

import '../../../core/utils/dates.dart';
import '../models/clock_time.dart';
import '../models/projects_data.dart';
import '../models/session.dart';
import 'overlap.dart';
import 'sessions.dart';

/// Whether a run of the focus timer exists on a session, identified by its
/// block and ORIGINAL day (`FocusService.hasFocusSession`).
typedef HasFocusSession = bool Function(String timeBlockId, DateTime date);

/// The missed rule: [session]'s end has passed (at or before [now]), it is
/// not marked attended and no focus session was run on it.
///
/// Skipped sessions never reach here (`expandSessions` drops them); a
/// shrunk one has its 10-minute focus session, so it is not missed either.
bool isMissedSession(
  Session session, {
  required DateTime now,
  required HasFocusSession hasFocusSession,
}) =>
    !now.isBefore(session.end) &&
    !session.attended &&
    !hasFocusSession(session.timeBlockId, session.originalDate);

/// The recent missed sessions the sheet offers on app open: those that
/// took place since the start of yesterday and ended by [now], of projects
/// that are not archived, oldest first.
List<Session> recentMissedSessions(
  ProjectsData data, {
  required DateTime now,
  required HasFocusSession hasFocusSession,
}) {
  final today = dateOnly(now);
  return [
    for (final s in sessionsInRange(
      data,
      from: addDays(today, -1),
      to: today,
      includeArchivedProjects: false,
    ))
      if (isMissedSession(s, now: now, hasFocusSession: hasFocusSession)) s,
  ];
}

/// A free slot for a move.
class SessionSlot {
  /// Date-only (local).
  final DateTime date;
  final ClockTime start;
  final ClockTime end;

  SessionSlot({required DateTime date, required this.start, required this.end})
      : date = dateOnly(date);

  DateTime get startAt => start.on(date);

  @override
  bool operator ==(Object other) =>
      other is SessionSlot &&
      other.date == date &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(date, start, end);

  @override
  String toString() => 'SessionSlot(${dateKey(date)} $start–$end)';
}

/// The earliest time a moved session may start on a day.
const kSlotDayStart = ClockTime(8, 0);

/// The latest time a moved session may end on a day.
const kSlotDayEnd = ClockTime(22, 0);

/// Candidate starts are on this grid (minutes past the hour).
const kSlotStepMinutes = 30;

/// Up to [count] free slots this ISO week (today through Sunday) as long
/// as [session], for moving it. A slot starts on the half-hour grid, at
/// or after [now], between [dayStart] and [dayEnd], and overlaps no other
/// session of any project (`findSessionClashes`; [session] itself is
/// ignored).
///
/// To offer real choices, the earliest free slot of each day is taken
/// first; when fewer than [count] days have room, later slots of those
/// days (not overlapping each other) fill the rest. Sorted by time.
List<SessionSlot> freeSlotsThisWeek(
  ProjectsData data,
  Session session, {
  required DateTime now,
  int count = 3,
  ClockTime dayStart = kSlotDayStart,
  ClockTime dayEnd = kSlotDayEnd,
}) {
  final length =
      session.endTime.minutesOfDay - session.startTime.minutesOfDay;
  if (length <= 0 || count <= 0) return const [];
  final today = dateOnly(now);
  final sunday = endOfIsoWeek(today);
  final busy = sessionsInRange(data, from: today, to: sunday);

  // Every free candidate, per day, in time order.
  final perDay = <List<SessionSlot>>[];
  for (var day = today; !day.isAfter(sunday); day = addDays(day, 1)) {
    final slots = <SessionSlot>[];
    var m = _roundUp(dayStart.minutesOfDay);
    while (m + length <= dayEnd.minutesOfDay) {
      final start = ClockTime(m ~/ 60, m % 60);
      final end = ClockTime((m + length) ~/ 60, (m + length) % 60);
      if (!start.on(day).isBefore(now) &&
          findSessionClashes(
            date: day,
            start: start,
            end: end,
            sessions: busy,
            exceptKey: session.key,
          ).isEmpty) {
        slots.add(SessionSlot(date: day, start: start, end: end));
      }
      m += kSlotStepMinutes;
    }
    if (slots.isNotEmpty) perDay.add(slots);
  }

  final chosen = <SessionSlot>[
    for (final slots in perDay.take(count)) slots.first,
  ];
  for (final slots in perDay) {
    for (final s in slots) {
      if (chosen.length >= count) break;
      final clash = chosen.any((c) =>
          c.date == s.date && timesOverlap(c.start, c.end, s.start, s.end));
      if (!clash) chosen.add(s);
    }
  }
  chosen.sort((a, b) => a.startAt.compareTo(b.startAt));
  return chosen;
}

int _roundUp(int minutes) =>
    (minutes + kSlotStepMinutes - 1) ~/ kSlotStepMinutes * kSlotStepMinutes;
