/// Step 5 of the onboarding wizard: turn "which days, which part of the
/// day, how long" into weekly time blocks that do not clash with the
/// user's other blocks (the same overlap check as `ProjectService`).
library;

import '../../../core/utils/dates.dart';
import '../../projects/domain/overlap.dart';
import '../../projects/models/clock_time.dart';
import '../../projects/models/projects_data.dart';
import '../../projects/models/time_block.dart';
import 'onboarding_options.dart';

/// One proposed weekly block.
class ProposedBlock {
  final ClockTime start;
  final ClockTime end;

  /// ISO weekdays (1 = Monday).
  final Set<int> weekdays;

  /// `true` when it starts later or earlier than the part of the day's
  /// usual time, to stay clear of another block.
  final bool shifted;

  const ProposedBlock({
    required this.start,
    required this.end,
    required this.weekdays,
    this.shifted = false,
  });

  @override
  bool operator ==(Object other) =>
      other is ProposedBlock &&
      other.start == start &&
      other.end == end &&
      other.shifted == shifted &&
      other.weekdays.length == weekdays.length &&
      other.weekdays.containsAll(weekdays);

  @override
  int get hashCode =>
      Object.hash(start, end, shifted, Object.hashAllUnordered(weekdays));

  @override
  String toString() =>
      'ProposedBlock(${describeRecurrence(WeeklyRecurrence(weekdays))} '
      '$start–$end${shifted ? ', shifted' : ''})';
}

/// What [proposeBlocks] found.
class BlockProposal {
  /// Blocks free of clashes, one per distinct start time, earliest day
  /// first.
  final List<ProposedBlock> blocks;

  /// Days with no free slot in that part of the day, with what is in the
  /// way at the usual time.
  final Map<int, List<TimeBlockClash>> blockedDays;

  const BlockProposal({required this.blocks, required this.blockedDays});

  bool get isEmpty => blocks.isEmpty;
  bool get hasBlockedDays => blockedDays.isNotEmpty;

  /// A short user-facing explanation of the blocked days, or `null`.
  String? get blockedMessage {
    if (blockedDays.isEmpty) return null;
    final days = blockedDays.keys.toList()..sort();
    final names = days.map((d) => weekdayShortNames[d - 1]).join(', ');
    final first = blockedDays[days.first]!.first;
    return '$names: no free time left in that part of the day '
        '(${first.describe()}). Pick another part of the day or a '
        'shorter session, or drop ${days.length == 1 ? 'that day' : 'those days'}.';
  }
}

const weekdayShortNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// How far a session may move from the preferred start, in 15-minute steps.
const _stepMinutes = 15;

/// Proposes weekly blocks of [minutes] in [part] on [weekdays], starting
/// [today], that clash with none of the blocks in [data].
///
/// Each day starts at [PartOfDay.preferred] when that is free; otherwise
/// the nearest free start inside the part of the day is used (later
/// first, then earlier, in 15-minute steps). A day with no free start is
/// reported in [BlockProposal.blockedDays]. Days that end up with the
/// same time are grouped into one block.
BlockProposal proposeBlocks({
  required Set<int> weekdays,
  required PartOfDay part,
  required int minutes,
  required ProjectsData data,
  required DateTime today,
}) {
  final byStart = <int, Set<int>>{};
  final shiftedStarts = <int>{};
  final blocked = <int, List<TimeBlockClash>>{};
  final pref = part.preferred.minutesOfDay;
  final from = part.from.minutesOfDay;
  final latest = part.to.minutesOfDay - minutes;

  // Preferred first, then +15, -15, +30, -30 ... within [from, latest].
  final candidates = <int>[
    if (pref <= latest) pref,
    for (var k = 1; k * _stepMinutes <= 24 * 60; k++) ...[
      if (pref + k * _stepMinutes <= latest) pref + k * _stepMinutes,
      if (pref - k * _stepMinutes >= from && pref - k * _stepMinutes <= latest)
        pref - k * _stepMinutes,
    ],
  ];

  for (final day in weekdays.toList()..sort()) {
    List<TimeBlockClash>? firstClashes;
    int? chosen;
    for (final start in candidates) {
      final clashes = findTimeBlockClashes(
        _candidate(day, start, minutes, today),
        data,
      );
      if (clashes.isEmpty) {
        chosen = start;
        break;
      }
      firstClashes ??= clashes;
    }
    if (chosen == null) {
      blocked[day] = firstClashes ?? const [];
    } else {
      byStart.putIfAbsent(chosen, () => {}).add(day);
      if (chosen != pref) shiftedStarts.add(chosen);
    }
  }

  final blocks = [
    for (final MapEntry(key: start, value: days) in byStart.entries)
      ProposedBlock(
        start: _clock(start),
        end: _clock(start + minutes),
        weekdays: days,
        shifted: shiftedStarts.contains(start),
      ),
  ]..sort((a, b) {
      final c = a.weekdays.reduce(_min).compareTo(b.weekdays.reduce(_min));
      return c != 0 ? c : a.start.compareTo(b.start);
    });
  return BlockProposal(blocks: blocks, blockedDays: blocked);
}

int _min(int a, int b) => a < b ? a : b;

ClockTime _clock(int minutesOfDay) =>
    ClockTime(minutesOfDay ~/ 60, minutesOfDay % 60);

TimeBlock _candidate(int weekday, int start, int minutes, DateTime today) =>
    TimeBlock(
      id: 'onboarding-candidate',
      projectId: 'onboarding-candidate',
      startTime: _clock(start),
      endTime: _clock(start + minutes),
      recurrence: WeeklyRecurrence({weekday}),
      startDate: dateOnly(today),
      createdAt: today,
    );

/// The sessions of [blocks] from [now] over the next 7 days (today's
/// sessions only if they have not started yet), in time order.
List<({DateTime date, ClockTime start, ClockTime end})> firstWeekSessions(
  List<ProposedBlock> blocks,
  DateTime now,
) {
  final today = dateOnly(now);
  final out = <({DateTime date, ClockTime start, ClockTime end})>[];
  for (var i = 0; i < 7; i++) {
    final day = addDays(today, i);
    for (final b in blocks) {
      if (!b.weekdays.contains(day.weekday)) continue;
      if (i == 0 && !b.start.on(day).isAfter(now)) continue;
      out.add((date: day, start: b.start, end: b.end));
    }
  }
  out.sort((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : a.start.compareTo(b.start);
  });
  return out;
}
