import '../../core/utils/dates.dart';
import '../../data/models/habit.dart';
import '../../data/models/habit_schedule.dart';
import '../focus/models/focus_session.dart';
import '../onboarding/domain/onboarding_options.dart';
import '../projects/models/goal.dart';
import '../projects/models/session_override.dart';
import '../projects/models/time_block.dart';
import 'plan_export.dart';

/// The readable Markdown version of a [PlanExport] (docs/EXPORT.md
/// "Markdown"). Read-only: the JSON file is the one to keep for data.
///
/// Layout: one section per project with its goals (status, deadline,
/// plan, consistent actions, profile answers, linked habits), its time
/// blocks and each block's session log (attended marks, moved / shrunk /
/// skipped sessions, focus timer runs); then the habits not linked to a
/// goal. Dates are `yyyy-MM-dd`, times local `HH:mm`.
String planExportToMarkdown(PlanExport e) {
  final out = StringBuffer();
  void line([String s = '']) => out.writeln(s);

  final exported = e.exportedAt.toLocal();
  line('# My plan');
  line();
  line(
    'Exported from Perseveo on ${dateKey(exported)} at '
    '${_hm(exported)}. Format version ${PlanExport.formatVersion}.',
  );

  final goalIds = {for (final g in e.goals) g.id};

  if (e.projects.isEmpty) {
    line();
    line('_No projects yet._');
  }

  for (final p in e.projects) {
    line();
    line('## ${p.name}${p.archived ? ' (archived)' : ''}');

    final goals = e.goals.where((g) => g.projectId == p.id);
    for (final g in goals) {
      line();
      line('### Goal: ${g.title}');
      line();
      line('- Deadline: ${dateKey(g.deadline)}');
      line('- Status: ${_status(g.status)}');

      final tasks = e.planTasks.where((t) => t.goalId == g.id).toList();
      if (tasks.isNotEmpty) {
        final done = tasks.where((t) => t.done).length;
        line();
        line('**Plan** ($done of ${tasks.length} done)');
        line();
        for (final t in tasks) {
          final due = t.deliveryDate == null
              ? ''
              : ' (due ${dateKey(t.deliveryDate!)})';
          line('- [${t.done ? 'x' : ' '}] ${t.title}$due');
        }
      }

      final actions = e.consistentActions.where((a) => a.goalId == g.id);
      if (actions.isNotEmpty) {
        line();
        line('**Consistent actions**');
        line();
        for (final a in actions) {
          line('- ${a.text}');
        }
      }

      for (final pr in e.goalProfiles.where((x) => x.goalId == g.id)) {
        line();
        line('**About this goal**');
        line();
        if (pr.goalType != null) {
          line('- Kind of goal: ${_option(goalTypes, pr.goalType!)}');
        }
        if (pr.obstacles.isNotEmpty) {
          line(
            '- What gets in the way: '
            '${pr.obstacles.map((o) => _option(obstacleOptions, o)).join(', ')}',
          );
        }
        if (pr.obstacleNote != null) line('- Note: ${pr.obstacleNote}');
        if (pr.helps.isNotEmpty) {
          line(
            '- What helps: '
            '${pr.helps.map((o) => _option(helpOptions, o)).join(', ')}',
          );
        }
      }

      final habits = e.habits.where((h) => h.habit.goalId == g.id).toList();
      if (habits.isNotEmpty) {
        line();
        line('**Habits for this goal**');
        line();
        for (final h in habits) {
          line(_habitLine(h));
        }
      }
    }

    final blocks = e.timeBlocks.where((b) => b.projectId == p.id).toList();
    if (blocks.isNotEmpty) {
      line();
      line('### Time blocks');
      for (final b in blocks) {
        line();
        line('#### ${_blockTitle(b)}');
        line();
        line('- When: ${_recurrence(b.recurrence)}, ${b.startTime}–${b.endTime}');
        final from = b.startDate == null ? null : dateKey(b.startDate!);
        final to = b.endDate == null ? null : dateKey(b.endDate!);
        if (from != null || to != null) {
          line(
            '- Active: ${from ?? 'from creation'} to ${to ?? 'no end date'}',
          );
        }
        final log = _sessionLog(e, b);
        if (log.isNotEmpty) {
          line();
          line('Session log:');
          line();
          for (final l in log) {
            line(l);
          }
        }
      }
    }
  }

  final unlinked = e.habits
      .where((h) => h.habit.goalId == null || !goalIds.contains(h.habit.goalId))
      .toList();
  if (unlinked.isNotEmpty) {
    line();
    line('## Habits not linked to a goal');
    line();
    for (final h in unlinked) {
      line(_habitLine(h));
    }
  }

  return out.toString();
}

String _two(int n) => n.toString().padLeft(2, '0');

String _hm(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

String _status(GoalStatus s) => switch (s) {
  GoalStatus.notStarted => 'Not started',
  GoalStatus.inProgress => 'In progress',
  GoalStatus.done => 'Done',
};

String _option(List<OnboardingOption> options, String id) =>
    optionLabel(options, id) ?? id;

String _blockTitle(TimeBlock b) =>
    b.label ?? 'Block ${b.startTime}–${b.endTime}';

const _weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _recurrence(BlockRecurrence r) => switch (r) {
  WeeklyRecurrence(:final weekdays) => (weekdays.toList()..sort())
      .map((d) => _weekdayNames[d - 1])
      .join(', '),
  MonthlyRecurrence(:final monthDays) =>
    'monthly on day ${(monthDays.toList()..sort()).join(', ')}',
};

String _schedule(HabitSchedule s) => switch (s) {
  DailySchedule() => 'every day',
  WeekdaysSchedule(:final days) => (days.toList()..sort())
      .map((d) => _weekdayNames[d - 1])
      .join(', '),
  EveryNDaysSchedule(:final n) => 'every $n days',
  TimesPerWeekSchedule(:final times) => '$times times a week',
};

String _habitLine(ExportedHabit h) {
  final Habit habit = h.habit;
  final parts = <String>[_schedule(habit.schedule)];
  if (habit.reminderTime != null) parts.add('reminder ${habit.reminderTime}');
  final n = h.checkIns.length;
  parts.add(
    n == 0
        ? 'no check-ins yet'
        : '$n check-in${n == 1 ? '' : 's'}, last ${dateKey(h.checkIns.last.date)}',
  );
  if (habit.archived) parts.add('archived');
  return '- ${habit.emoji} ${habit.name}: ${parts.join(' · ')}';
}

String _minutes(Duration d) => '${d.inMinutes} min';

String _focusText(FocusSession f) {
  final focused = _minutes(f.focusedAt(f.endedAt ?? f.updatedAt));
  return switch (f.outcome) {
    FocusOutcome.finished => 'focused $focused (finished)',
    FocusOutcome.abandoned => 'focused $focused (stopped early)',
    null => 'focus timer not ended ($focused so far)',
  };
}

String _overrideText(SessionOverride o) => switch (o.kind) {
  SessionOverrideKind.moved =>
    'moved to ${o.newDate == null ? '?' : dateKey(o.newDate!)}'
        '${o.startTime == null ? '' : ' ${o.startTime}–${o.endTime}'}',
  SessionOverrideKind.shrunk =>
    'shrunk to a short session'
        '${o.startTime == null ? '' : ' (${o.startTime}–${o.endTime})'}',
  SessionOverrideKind.skipped => 'let go',
};

/// One line per session date with any record, oldest first.
List<String> _sessionLog(PlanExport e, TimeBlock b) {
  final byDate = <DateTime, List<String>>{};
  void add(DateTime d, String s) => (byDate[d] ??= []).add(s);
  for (final o in e.sessionOverrides.where((x) => x.timeBlockId == b.id)) {
    add(o.date, _overrideText(o));
  }
  for (final m in e.sessionMarks.where((x) => x.timeBlockId == b.id)) {
    add(m.date, m.attended ? 'attended' : 'not attended');
  }
  for (final f in e.focusSessions.where((x) => x.timeBlockId == b.id)) {
    add(f.date, _focusText(f));
  }
  final dates = byDate.keys.toList()..sort();
  return [for (final d in dates) '- ${dateKey(d)}: ${byDate[d]!.join('; ')}'];
}
