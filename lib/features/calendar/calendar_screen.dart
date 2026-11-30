import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/widgets/message_view.dart';
import '../../data/models/completion_log.dart';
import '../../data/models/habit.dart';
import '../../domain/providers.dart';
import '../../domain/recurrence.dart';
import '../projects/projects_providers.dart';
import '../projects/ui/work_split_view.dart';
import 'calendar_month.dart';
import 'widgets/day_cell.dart';
import 'widgets/day_habit_list.dart';
import 'widgets/day_task_list.dart';

/// The Week tab's two views.
enum CalendarMode { month, workSplit }

/// Week tab (`/week`), with a "Week | Month" toggle:
/// * Week (the tab's default): the [WorkSplitView] week of every project's
///   time blocks;
/// * Month: a Monday-first month grid showing each day's habit progress and
///   plan-task delivery markers, with the selected day's due habits and
///   tasks listed below.
///
/// [initialMode] and [initialDate] come from the route
/// (`/week?view=month&date=yyyy-MM-dd`; the Work split widget's deep link
/// opens `/week?date=`): the view to open and the day whose week / month to
/// show.
class CalendarScreen extends ConsumerStatefulWidget {
  final CalendarMode initialMode;
  final DateTime? initialDate;

  const CalendarScreen({
    super.key,
    this.initialMode = CalendarMode.month,
    this.initialDate,
  });

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  late DateTime _month;
  late DateTime _selected;
  late CalendarMode _mode = widget.initialMode;

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  void initState() {
    super.initState();
    final DateTime today = ref.read(todayProvider);
    final day = widget.initialDate ?? today;
    _month = startOfMonth(day);
    _selected = day;
  }

  void _changeMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      final today = ref.read(todayProvider);
      // Keep the selection inside the visible month: today if it is there,
      // otherwise the 1st.
      _selected = isSameDay(startOfMonth(today), _month) ? today : _month;
    });
  }

  void _goToToday() {
    final today = ref.read(todayProvider);
    setState(() {
      _month = startOfMonth(today);
      _selected = today;
    });
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final habits = ref.watch(habitsProvider);
    final log = ref.watch(completionsProvider);
    final onTodayView =
        isSameDay(_month, startOfMonth(today)) && isSameDay(_selected, today);
    final workSplit = _mode == CalendarMode.workSplit;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: workSplit ? 1100 : 560),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          workSplit ? 'Week' : 'Month',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                      if (!workSplit)
                        FilledButton.tonalIcon(
                          key: const ValueKey('calendar-today-button'),
                          onPressed: onTodayView ? null : _goToToday,
                          icon: const Icon(Icons.today_rounded),
                          label: const Text('Today'),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: SegmentedButton<CalendarMode>(
                    key: const ValueKey('calendar-mode-toggle'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: CalendarMode.workSplit,
                        icon: Icon(Icons.view_week_rounded),
                        label: Text(
                          'Week',
                          key: ValueKey('calendar-mode-work-split'),
                        ),
                      ),
                      ButtonSegment(
                        value: CalendarMode.month,
                        icon: Icon(Icons.calendar_month_rounded),
                        label: Text(
                          'Month',
                          key: ValueKey('calendar-mode-month'),
                        ),
                      ),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (s) => setState(() => _mode = s.first),
                  ),
                ),
                if (workSplit)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: WorkSplitView(
                        key: const ValueKey('calendar-work-split'),
                        initialDate: widget.initialDate,
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: switch ((habits, log)) {
                      (AsyncValue(error: final Object e), _) ||
                      (_, AsyncValue(error: final Object e)) => MessageView(
                        emoji: '😵',
                        title: 'Something went wrong',
                        message: 'The calendar could not be loaded.\n$e',
                      ),
                      (
                        AsyncValue(value: final List<Habit> h),
                        AsyncValue(value: final CompletionLog l),
                      ) =>
                        _body(context, today, h, l),
                      _ => const Center(child: CircularProgressIndicator()),
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    DateTime today,
    List<Habit> habits,
    CompletionLog log,
  ) {
    final theme = Theme.of(context);
    final cells = monthGridDays(_month);
    final perfectCount = perfectDaysInMonth(_month, today, habits, log);
    final selectedStatus = dayStatus(_selected, today, habits, log);
    final dueOnSelected = dueHabitsOn(habits, _selected, log);
    final selectedIsFuture = _selected.isAfter(today);
    // Computed here from the data stream (not a derived provider): see the
    // note in lib/domain/providers.dart.
    final projects = ref.watch(projectsDataProvider).value;
    final taskMarkers = projects == null
        ? const <String, ({int due, int done})>{}
        : taskMarkersByDay(projects);

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragEnd: (details) {
                final v = details.primaryVelocity ?? 0;
                if (v.abs() < 200) return;
                _changeMonth(v < 0 ? 1 : -1);
              },
              child: Column(
                children: [
                  _MonthHeader(
                    month: _month,
                    onPrevious: () => _changeMonth(-1),
                    onNext: () => _changeMonth(1),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      for (final w in _weekdays)
                        Expanded(
                          child: Center(
                            child: Text(
                              w,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.6,
                                ),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Column(
                      key: ValueKey(dateKey(_month)),
                      children: [
                        for (var r = 0; r < cells.length; r += 7)
                          Row(
                            children: [
                              for (final day in cells.sublist(r, r + 7))
                                Expanded(
                                  child: AspectRatio(
                                    aspectRatio: 1,
                                    child: day == null
                                        ? const SizedBox.shrink()
                                        : DayCell(
                                            status: dayStatus(
                                              day,
                                              today,
                                              habits,
                                              log,
                                            ),
                                            isToday: isSameDay(day, today),
                                            isSelected: isSameDay(
                                              day,
                                              _selected,
                                            ),
                                            tasks:
                                                taskMarkers[dateKey(day)] ??
                                                (due: 0, done: 0),
                                            onTap: () =>
                                                setState(() => _selected = day),
                                          ),
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        _MonthSummary(count: perfectCount),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _selectedTitle(today),
                  key: const ValueKey('calendar-selected-title'),
                  style: theme.textTheme.titleLarge,
                ),
              ),
              if (selectedStatus.kind == DayKind.tracked)
                Text(
                  selectedStatus.isPerfect
                      ? '⭐ Perfect!'
                      : '${selectedStatus.done}/${selectedStatus.due} done',
                  key: const ValueKey('calendar-selected-progress'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: selectedStatus.isPerfect
                        ? AppColors.perfectDayInk
                        : AppColors.success,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
        ),
        if (selectedIsFuture && dueOnSelected.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
            child: Text(
              'A peek at what’s coming — check-ins open on the day.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
        DayHabitList(
          date: _selected,
          habits: dueOnSelected,
          log: log,
          readOnly: selectedIsFuture,
          hasHabits: habits.any((h) => !h.archived),
        ),
        DayTaskList(date: _selected),
      ],
    );
  }

  String _selectedTitle(DateTime today) {
    if (isSameDay(_selected, today)) return 'Today';
    final diff = daysBetween(today, _selected);
    if (diff == -1) return 'Yesterday';
    if (diff == 1) return 'Tomorrow';
    return DateFormat('EEEE, MMM d').format(_selected);
  }
}

class _MonthHeader extends StatelessWidget {
  final DateTime month;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  const _MonthHeader({
    required this.month,
    required this.onPrevious,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        IconButton.filledTonal(
          key: const ValueKey('calendar-prev-month'),
          tooltip: 'Previous month',
          onPressed: onPrevious,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: Text(
            DateFormat('MMMM yyyy').format(month),
            key: const ValueKey('calendar-month-title'),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
        ),
        IconButton.filledTonal(
          key: const ValueKey('calendar-next-month'),
          tooltip: 'Next month',
          onPressed: onNext,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

class _MonthSummary extends StatelessWidget {
  final int count;

  const _MonthSummary({required this.count});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = switch (count) {
      0 => 'No Perfect Days yet this month — today could be the one!',
      1 => '⭐ 1 Perfect Day this month',
      _ => '⭐ $count Perfect Days this month',
    };
    return Container(
      key: const ValueKey('calendar-month-summary'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.perfectDay.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.18 : 0.25,
        ),
        borderRadius: BorderRadius.circular(AppTheme.radius),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
