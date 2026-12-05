import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/router/app_routes.dart';
import '../../../core/utils/dates.dart';
import '../../../core/widgets/message_view.dart';
import '../../../domain/providers.dart';
import '../../projects/domain/overlap.dart';
import '../../projects/notifications/project_notifications_providers.dart';
import '../../projects/models/time_block.dart';
import '../../projects/projects_providers.dart';
import '../../projects/ui/widgets/project_widgets.dart';
import '../domain/block_proposal.dart';
import '../domain/onboarding_options.dart';
import '../models/onboarding_draft.dart';
import '../onboarding_providers.dart';

/// The onboarding wizard (`/welcome`, docs/PROJECTS.md "Onboarding"):
/// seven short steps that end with one project, one goal, its first tasks
/// and a booked first week. Behind `FeatureFlags.onboarding`.
///
/// Opened on its own after sign-in for an account without projects
/// (`AppShell`), and from "New project" ([fromNewProject]). Every answer
/// is saved in the [onboardingDraftProvider] as it changes; nothing is
/// written to the projects data until the last step, then everything is
/// written in one `ProjectService.createPlanFromWizard` call.
class WelcomeScreen extends ConsumerStatefulWidget {
  /// Opened from "New project" (closing returns there) rather than on its
  /// own after sign-in (closing goes to the app).
  final bool fromNewProject;

  const WelcomeScreen({super.key, this.fromNewProject = false});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

enum _Permission { notAsked, granted, denied }

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  late final TextEditingController _title;
  late final TextEditingController _projectName;
  late final TextEditingController _note;
  final List<TextEditingController> _taskControllers = [];
  List<String>? _tasksShown;

  bool _forward = true;
  bool _saving = false;
  bool _leaving = false;
  String? _error;
  _Permission _permission = _Permission.notAsked;

  OnboardingDraft get _draft => ref.read(onboardingDraftProvider);

  Future<void> _update(OnboardingDraft Function(OnboardingDraft) change) =>
      ref.read(onboardingDraftProvider.notifier).update(change);

  @override
  void initState() {
    super.initState();
    final d = _draft;
    _title = TextEditingController(text: d.goalTitle);
    _projectName = TextEditingController(text: d.projectName);
    _note = TextEditingController(text: d.obstacleNote);
  }

  @override
  void dispose() {
    _title.dispose();
    _projectName.dispose();
    _note.dispose();
    for (final c in _taskControllers) {
      c.dispose();
    }
    super.dispose();
  }

  /// Keeps one controller per task in sync with the draft's tasks (only
  /// rebuilt when the list was replaced, not on each keystroke).
  void _syncTaskControllers(List<String> tasks) {
    if (identical(tasks, _tasksShown)) return;
    final same = _tasksShown != null &&
        _tasksShown!.length == tasks.length &&
        _taskControllers.length == tasks.length &&
        [for (final c in _taskControllers) c.text].join('\n') ==
            tasks.join('\n');
    _tasksShown = tasks;
    if (same) return;
    for (final c in _taskControllers) {
      c.dispose();
    }
    _taskControllers
      ..clear()
      ..addAll([for (final t in tasks) TextEditingController(text: t)]);
  }

  // Validation ---------------------------------------------------------------

  BlockProposal _proposal(OnboardingDraft d) {
    final part = d.partOfDay;
    if (part == null || d.weekdays.isEmpty) {
      return const BlockProposal(blocks: [], blockedDays: {});
    }
    return proposeBlocks(
      weekdays: d.weekdays,
      part: part,
      minutes: d.sessionMinutes,
      data: ref.read(projectServiceProvider).data,
      today: ref.read(todayProvider),
    );
  }

  bool _stepValid(OnboardingDraft d) {
    final today = ref.read(todayProvider);
    return switch (d.step) {
      0 => d.goalTitle.trim().isNotEmpty,
      1 => d.deadline != null && !d.deadline!.isBefore(today),
      2 || 3 => true,
      4 => () {
          final p = _proposal(d);
          return !p.isEmpty && !p.hasBlockedDays;
        }(),
      5 => (d.tasks ?? const []).any((t) => t.trim().isNotEmpty),
      _ => !_saving,
    };
  }

  // Navigation ---------------------------------------------------------------

  Future<void> _next() async {
    final d = _draft;
    if (!_stepValid(d)) return;
    if (d.step == OnboardingDraft.lastStep) return _finish();
    var next = d.copyWith(step: d.step + 1);
    if (next.step == 5 &&
        (next.tasks == null ||
            (!next.tasksEdited && next.tasksGoalType != next.goalType))) {
      next = next.copyWith(
        tasks: () => starterTasksFor(next.goalType),
        tasksGoalType: () => next.goalType,
        tasksEdited: false,
      );
    }
    setState(() {
      _forward = true;
      _error = null;
    });
    FocusScope.of(context).unfocus();
    await _update((_) => next);
  }

  Future<void> _back() async {
    final d = _draft;
    if (d.step == 0) return _leave();
    setState(() {
      _forward = false;
      _error = null;
    });
    FocusScope.of(context).unfocus();
    await _update((x) => x.copyWith(step: x.step - 1));
  }

  Future<void> _leave() async {
    final ok = await confirmDialog(
      context,
      title: 'Finish this later?',
      message:
          'Your answers are kept on this device. You can pick up where you '
          'left off from Projects › New project.',
      confirmLabel: 'Leave for now',
      destructive: false,
    );
    if (!ok || !mounted) return;
    setState(() => _leaving = true);
    if (widget.fromNewProject && context.canPop()) {
      context.pop();
    } else {
      ref.read(onboardingDismissedProvider.notifier).dismiss();
      context.go(AppRoutes.projects);
    }
  }

  Future<void> _finish() async {
    final d = _draft;
    setState(() {
      _saving = true;
      _error = null;
    });
    final proposal = _proposal(d);
    try {
      final result = await ref
          .read(projectServiceProvider)
          .createPlanFromWizard(
            projectName: d.effectiveProjectName,
            goalTitle: d.goalTitle,
            deadline: d.deadline!,
            planTasks: [
              for (final t in d.tasks ?? const <String>[])
                if (t.trim().isNotEmpty) t.trim(),
            ],
            timeBlocks: [
              for (final b in proposal.blocks)
                (start: b.start, end: b.end, weekdays: b.weekdays),
            ],
            goalType: d.goalType,
            obstacles: d.obstacles,
            obstacleNote: d.obstacleNote,
            helps: d.helps,
          );
      await ref.read(onboardingDraftProvider.notifier).complete();
      if (!mounted) return;
      setState(() => _leaving = true);
      context.go(AppRoutes.projectDetails(result.project.id));
    } on TimeBlockOverlapException catch (e) {
      // Another block appeared since step 5 (e.g. from another device).
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.message;
      });
      await _update((x) => x.copyWith(step: 4));
    } on ArgumentError catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '${e.message}';
      });
    }
  }

  Future<void> _askPermission() async {
    final granted = await ref
        .read(projectNotificationSchedulerProvider)
        .requestPermission();
    await ref.read(onboardingStoreProvider).markPermissionHandled();
    if (!mounted) return;
    setState(
      () => _permission = granted ? _Permission.granted : _Permission.denied,
    );
  }

  Future<void> _declinePermission() async {
    await ref.read(onboardingStoreProvider).markPermissionHandled();
    if (!mounted) return;
    setState(() => _permission = _Permission.denied);
  }

  // Build --------------------------------------------------------------------

  static const _titles = [
    'Your goal',
    'Deadline',
    'What gets in the way',
    'What helps',
    'Your time',
    'First steps',
    'Your first week',
  ];

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(featureFlagsProvider).onboarding) {
      return Scaffold(
        appBar: AppBar(),
        body: const MessageView(
          key: ValueKey('welcome-disabled'),
          emoji: '🚧',
          title: 'Not available yet',
          message: 'The guided setup is coming soon.',
        ),
      );
    }
    final d = ref.watch(onboardingDraftProvider);
    // Rebuild the proposal when the other blocks change.
    ref.watch(projectsDataProvider);
    final stepKey = ValueKey('welcome-step-${d.step}');
    final scheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: _leaving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const ValueKey('welcome-close'),
            tooltip: 'Finish later',
            icon: const Icon(Icons.close_rounded),
            onPressed: _leave,
          ),
          title: Text(_titles[d.step]),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        key: const ValueKey('welcome-progress'),
                        value: (d.step + 1) / (OnboardingDraft.lastStep + 1),
                        minHeight: 6,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.topCenter,
                        children: [...previous, ?current],
                      ),
                      transitionBuilder: (child, animation) {
                        final incoming = child.key == stepKey;
                        final dx = (_forward ? 1.0 : -1.0) * 0.15;
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween(
                              begin: Offset(incoming ? dx : -dx, 0),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        );
                      },
                      child: KeyedSubtree(key: stepKey, child: _step(d)),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: OverlapMessageCard(
                        key: const ValueKey('welcome-error'),
                        title: 'Could not create your plan',
                        message: _error!,
                      ),
                    ),
                  _BottomBar(
                    step: d.step,
                    canGoNext: _stepValid(d) && !_saving,
                    nextLabel: (d.step == 2 && d.obstacles.isEmpty &&
                                d.obstacleNote.trim().isEmpty) ||
                            (d.step == 3 && d.helps.isEmpty)
                        ? 'Skip'
                        : 'Next',
                    saving: _saving,
                    onBack: _back,
                    onNext: _next,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _step(OnboardingDraft d) => switch (d.step) {
    0 => _goalStep(d),
    1 => _deadlineStep(d),
    2 => _obstaclesStep(d),
    3 => _helpsStep(d),
    4 => _timeStep(d),
    5 => _tasksStep(d),
    _ => _firstWeekStep(d),
  };

  // Step 1 -------------------------------------------------------------------

  Widget _goalStep(OnboardingDraft d) => _StepBody(
    emoji: '🎯',
    title: 'What do you want to finish?',
    subtitle: widget.fromNewProject
        ? 'A new project, set up in a few questions.'
        : 'A few questions, then you leave with a plan and a booked first '
              'week.',
    children: [
      const _Label('What kind of goal is it?'),
      _Chips(
        children: [
          for (final o in goalTypes)
            ChoiceChip(
              key: ValueKey('welcome-type-${o.id}'),
              label: Text('${o.emoji}  ${o.label}'),
              selected: d.goalType == o.id,
              onSelected: (on) =>
                  _update((x) => x.copyWith(goalType: () => on ? o.id : null)),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: TextField(
          key: const ValueKey('welcome-title'),
          controller: _title,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          onChanged: (v) => _update((x) => x.copyWith(goalTitle: v)),
          onSubmitted: (_) => _next(),
          decoration: const InputDecoration(
            labelText: 'Your goal',
            hintText: 'e.g. Finish the first draft of my novel',
            prefixIcon: Icon(Icons.flag_circle_rounded),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: TextField(
          key: const ValueKey('welcome-project-name'),
          controller: _projectName,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (v) => _update((x) => x.copyWith(projectName: v)),
          decoration: const InputDecoration(
            labelText: 'Project name (optional)',
            hintText: 'Same as the goal if left empty',
            prefixIcon: Icon(Icons.rocket_launch_rounded),
          ),
        ),
      ),
    ],
  );

  // Step 2 -------------------------------------------------------------------

  Future<void> _pickDeadline(OnboardingDraft d) async {
    final today = ref.read(todayProvider);
    final picked = await showDatePicker(
      context: context,
      initialDate: d.deadline ?? DateTime(today.year, today.month + 1, today.day),
      firstDate: today,
      lastDate: DateTime(today.year + 10),
    );
    if (picked != null) {
      await _update((x) => x.copyWith(deadline: () => dateOnly(picked)));
    }
  }

  Widget _deadlineStep(OnboardingDraft d) {
    final theme = Theme.of(context);
    final today = ref.watch(todayProvider);
    final quick = <(String, String, DateTime)>[
      ('2w', 'In 2 weeks', addDays(today, 14)),
      ('1m', 'In 1 month', DateTime(today.year, today.month + 1, today.day)),
      ('3m', 'In 3 months', DateTime(today.year, today.month + 3, today.day)),
      ('6m', 'In 6 months', DateTime(today.year, today.month + 6, today.day)),
    ];
    final days = d.deadline?.difference(today).inDays;
    return _StepBody(
      emoji: '🗓️',
      title: 'By when?',
      subtitle: 'A real date makes it easier to plan backwards.',
      children: [
        _Chips(
          children: [
            for (final (k, label, date) in quick)
              ChoiceChip(
                key: ValueKey('welcome-deadline-$k'),
                label: Text(label),
                selected: d.deadline == date,
                onSelected: (_) =>
                    _update((x) => x.copyWith(deadline: () => date)),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              key: const ValueKey('welcome-deadline'),
              leading: const Icon(Icons.flag_rounded, size: 32),
              title: Text(
                d.deadline == null ? 'Pick a date' : longDate(d.deadline!),
                style: theme.textTheme.titleMedium,
              ),
              subtitle: Text(switch (days) {
                null => 'Or choose one above',
                0 => 'Today',
                1 => 'Tomorrow',
                _ => 'In $days days',
              }),
              trailing: const Icon(Icons.edit_calendar_rounded),
              onTap: () => _pickDeadline(d),
            ),
          ),
        ),
      ],
    );
  }

  // Steps 3 and 4 --------------------------------------------------------------

  Widget _multiChips(
    String prefix,
    List<OnboardingOption> options,
    List<String> selected,
    OnboardingDraft Function(OnboardingDraft, List<String>) apply,
  ) => _Chips(
    children: [
      for (final o in options)
        FilterChip(
          key: ValueKey('$prefix-${o.id}'),
          label: Text('${o.emoji}  ${o.label}'),
          selected: selected.contains(o.id),
          onSelected: (on) => _update((x) {
            final current = prefix == 'welcome-obstacle'
                ? x.obstacles
                : x.helps;
            // Keep the order of the options.
            final next = [
              for (final p in options)
                if (p.id == o.id ? on : current.contains(p.id)) p.id,
              // Answers from a newer app version are kept.
              for (final id in current)
                if (!options.any((p) => p.id == id)) id,
            ];
            return apply(x, next);
          }),
        ),
    ],
  );

  Widget _obstaclesStep(OnboardingDraft d) => _StepBody(
    emoji: '🧱',
    title: 'What usually gets in the way?',
    subtitle: 'Pick any that fit, or none. Only you see these answers.',
    children: [
      _multiChips(
        'welcome-obstacle',
        obstacleOptions,
        d.obstacles,
        (x, v) => x.copyWith(obstacles: v),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: TextField(
          key: const ValueKey('welcome-obstacle-note'),
          controller: _note,
          maxLength: 500,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (v) => _update((x) => x.copyWith(obstacleNote: v)),
          decoration: const InputDecoration(
            labelText: 'Anything else? (optional)',
          ),
        ),
      ),
    ],
  );

  Widget _helpsStep(OnboardingDraft d) => _StepBody(
    emoji: '🛟',
    title: 'What would help?',
    subtitle: 'We use this to set up your plan. "Shorter sessions" starts '
        'you with 25-minute blocks.',
    children: [
      _multiChips(
        'welcome-help',
        helpOptions,
        d.helps,
        (x, v) => x.copyWith(helps: v),
      ),
    ],
  );

  // Step 5 -------------------------------------------------------------------

  Widget _timeStep(OnboardingDraft d) {
    final theme = Theme.of(context);
    final proposal = _proposal(d);
    return _StepBody(
      emoji: '⏰',
      title: 'When can you work on it?',
      subtitle: 'Pick the days, the part of the day and how long. We book '
          'times that do not clash with your other blocks.',
      children: [
        const _Label('Days'),
        _Chips(
          children: [
            for (var day = 1; day <= 7; day++)
              FilterChip(
                key: ValueKey('welcome-day-$day'),
                label: Text(weekdayShortNames[day - 1]),
                selected: d.weekdays.contains(day),
                onSelected: (on) => _update(
                  (x) => x.copyWith(
                    weekdays: on
                        ? {...x.weekdays, day}
                        : ({...x.weekdays}..remove(day)),
                  ),
                ),
              ),
          ],
        ),
        const _Label('Part of the day'),
        _Chips(
          children: [
            for (final p in PartOfDay.values)
              ChoiceChip(
                key: ValueKey('welcome-part-${p.name}'),
                label: Text('${p.emoji}  ${p.label}'),
                selected: d.partOfDay == p,
                onSelected: (on) =>
                    _update((x) => x.copyWith(partOfDay: () => on ? p : null)),
              ),
          ],
        ),
        const _Label('How long each time'),
        _Chips(
          children: [
            for (final m in sessionLengths)
              ChoiceChip(
                key: ValueKey('welcome-length-$m'),
                label: Text('$m min'),
                selected: d.sessionMinutes == m,
                onSelected: (_) => _update((x) => x.copyWith(minutes: () => m)),
              ),
          ],
        ),
        if (d.partOfDay != null && d.weekdays.isNotEmpty) ...[
          const _Label('Your time blocks'),
          for (final b in proposal.blocks)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  key: ValueKey(
                    'welcome-block-${(b.weekdays.toList()..sort()).join()}',
                  ),
                  leading: const Icon(Icons.event_repeat_rounded),
                  title: Text(
                    '${describeRecurrence(WeeklyRecurrence(b.weekdays))} '
                    '${b.start}–${b.end}',
                    style: theme.textTheme.titleMedium,
                  ),
                  subtitle: b.shifted
                      ? const Text('Moved a little to stay clear of '
                          'another block')
                      : null,
                ),
              ),
            ),
          if (proposal.blockedMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: OverlapMessageCard(
                key: const ValueKey('welcome-clash'),
                title: 'Some days are already full',
                message: proposal.blockedMessage!,
              ),
            ),
        ],
      ],
    );
  }

  // Step 6 -------------------------------------------------------------------

  Future<void> _setTasks(List<String> tasks) => _update(
    (x) => x.copyWith(tasks: () => tasks, tasksEdited: true),
  );

  Widget _tasksStep(OnboardingDraft d) {
    final tasks = d.tasks ?? const <String>[];
    _syncTaskControllers(tasks);
    return _StepBody(
      emoji: '🪜',
      title: 'Your first steps',
      subtitle: 'A starting point for this kind of goal. Edit, remove or add '
          'steps; you can change them any time.',
      children: [
        for (var i = 0; i < _taskControllers.length; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: ValueKey('welcome-task-$i'),
                    controller: _taskControllers[i],
                    maxLength: 120,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => _setTasks(
                      [for (final c in _taskControllers) c.text],
                    ),
                    decoration: InputDecoration(
                      labelText: 'Step ${i + 1}',
                      counterText: '',
                    ),
                  ),
                ),
                IconButton(
                  key: ValueKey('welcome-task-delete-$i'),
                  tooltip: 'Remove',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => _setTasks([
                    for (var j = 0; j < _taskControllers.length; j++)
                      if (j != i) _taskControllers[j].text,
                  ]),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 16, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('welcome-add-task'),
              onPressed: _taskControllers.length >= 10
                  ? null
                  : () => _setTasks([
                      for (final c in _taskControllers) c.text,
                      '',
                    ]),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add a step'),
            ),
          ),
        ),
      ],
    );
  }

  // Step 7 -------------------------------------------------------------------

  Widget _firstWeekStep(OnboardingDraft d) {
    final theme = Theme.of(context);
    final now = ref.read(clockProvider)();
    final sessions = firstWeekSessions(_proposal(d).blocks, now);
    final firstTask = (d.tasks ?? const <String>[]).firstWhere(
      (t) => t.trim().isNotEmpty,
      orElse: () => '',
    );
    return _StepBody(
      emoji: '🚀',
      title: 'Your first week',
      subtitle: '${d.goalTitle.trim()} · by ${longDate(d.deadline!)}',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Card(
            key: const ValueKey('welcome-week'),
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (sessions.isEmpty)
                    const ListTile(
                      title: Text('Your first session is next week.'),
                    ),
                  for (final s in sessions)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.event_available_rounded),
                      title: Text(
                        '${weekdayShortNames[s.date.weekday - 1]} '
                        '${s.date.day}/${s.date.month}',
                      ),
                      trailing: Text(
                        '${s.start}–${s.end}',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  if (firstTask.isNotEmpty)
                    ListTile(
                      leading: const Icon(Icons.play_arrow_rounded),
                      title: const Text('Start with'),
                      subtitle: Text(firstTask),
                    ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: _NotificationsCard(
            permission: _permission,
            onAllow: _askPermission,
            onDecline: _declinePermission,
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: _ProCard(),
        ),
      ],
    );
  }
}

/// The reminders explanation and the permission request (moved here from
/// "the first reminder exists"; existing users keep the old path).
class _NotificationsCard extends StatelessWidget {
  final _Permission permission;
  final VoidCallback onAllow;
  final VoidCallback onDecline;

  const _NotificationsCard({
    required this.permission,
    required this.onAllow,
    required this.onDecline,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: const ValueKey('welcome-notifications'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('🔔  Two reminders per block', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text('• 15 minutes before, so you can wrap up what you are '
                'doing.'),
            const Text('• At the start, with a "Start focus" button that '
                'opens the timer.'),
            const SizedBox(height: 12),
            switch (permission) {
              _Permission.notAsked => Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('welcome-allow-notifications'),
                    onPressed: onAllow,
                    icon: const Icon(Icons.notifications_active_rounded),
                    label: const Text('Turn on reminders'),
                  ),
                  TextButton(
                    key: const ValueKey('welcome-skip-notifications'),
                    onPressed: onDecline,
                    child: const Text('Not now'),
                  ),
                ],
              ),
              _Permission.granted => const Text(
                'Reminders are on. You can change them in Settings.',
                key: ValueKey('welcome-notifications-on'),
              ),
              _Permission.denied => const Text(
                'No reminders for now. You can allow them later in your '
                "phone's settings.",
                key: ValueKey('welcome-notifications-off'),
              ),
            },
          ],
        ),
      ),
    );
  }
}

/// What Pro will add. No price and no payment step.
class _ProCard extends StatelessWidget {
  const _ProCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: const ValueKey('welcome-pro'),
      margin: EdgeInsets.zero,
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('✨  Coming with Pro', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text('• A one-tap breakdown of any goal into clear steps.'),
            const Text('• A weekly review that learns what gets in your way.'),
            const SizedBox(height: 8),
            Text(
              'Everything you set up today stays free.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;

  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );
}

class _Chips extends StatelessWidget {
  final List<Widget> children;

  const _Chips({required this.children});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: Wrap(spacing: 8, runSpacing: 8, children: children),
  );
}

class _StepBody extends StatelessWidget {
  final String emoji;
  final String title;
  final String? subtitle;
  final List<Widget> children;

  const _StepBody({
    required this.emoji,
    required this.title,
    this.subtitle,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.only(top: 12, bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(emoji, style: const TextStyle(fontSize: 40)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Text(title, style: theme.textTheme.headlineSmall),
        ),
        if (subtitle != null) NoteText(subtitle!),
        ...children,
      ],
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int step;
  final bool canGoNext;
  final String nextLabel;
  final bool saving;
  final VoidCallback onBack;
  final VoidCallback onNext;

  const _BottomBar({
    required this.step,
    required this.canGoNext,
    required this.nextLabel,
    required this.saving,
    required this.onBack,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 52)),
      textStyle: WidgetStatePropertyAll(theme.textTheme.titleMedium),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
    );
    final isLast = step == OnboardingDraft.lastStep;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        children: [
          if (step > 0)
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('welcome-back'),
                style: style,
                onPressed: saving ? null : onBack,
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text('Back'),
              ),
            )
          else
            const Spacer(),
          const SizedBox(width: 12),
          Expanded(
            child: isLast
                ? FilledButton.icon(
                    key: const ValueKey('welcome-finish'),
                    style: style,
                    onPressed: canGoNext ? onNext : null,
                    icon: saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_rounded),
                    label: const Text('Start my plan'),
                  )
                : FilledButton.icon(
                    key: const ValueKey('welcome-next'),
                    style: style,
                    onPressed: canGoNext ? onNext : null,
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: Text(nextLabel),
                  ),
          ),
        ],
      ),
    );
  }
}
