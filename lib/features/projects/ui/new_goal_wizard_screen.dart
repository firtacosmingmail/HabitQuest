import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_routes.dart';
import '../../../core/utils/dates.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/providers.dart';
import '../../goal_habits/goal_habits_providers.dart';
import '../../habits/habit_draft.dart';
import '../../habits/habit_form_screen.dart';
import '../../habits/widgets/schedule_summary.dart';
import '../projects_providers.dart';
import 'goal_editor_screen.dart'
    show PlanTaskInput, consistentActionMaxLength, showPlanTaskDialog;
import 'widgets/project_widgets.dart';

/// New goal (`/projects/:id/goals/new`): a 4-step wizard.
///
/// 1. **Goal**: the title (required). Goals have no description field in
///    the data model / sync contract (docs/PROJECTS.md), so there is none.
/// 2. **Deadline**: required, nothing picked at first.
/// 3. **Plan**: tasks (title + optional delivery date). Optional.
/// 4. **Consistent actions**: text items, reorderable. Optional. With
///    `FeatureFlags.goalHabits` on: **Habits for this goal**, entered with
///    the habit form ([HabitFormScreen.draft]) and created with the goal
///    (linked to it) at the end.
///
/// Nothing is saved until **Create goal** on the last step; then the goal
/// and its children are written in one go
/// ([ProjectService.createGoalWithChildren], status Not started) and the
/// goal's screen replaces the wizard. Back keeps what was entered; leaving
/// with something entered asks to discard it. Editing an existing goal uses
/// [GoalEditorScreen].
class NewGoalWizardScreen extends ConsumerStatefulWidget {
  final String projectId;

  const NewGoalWizardScreen({super.key, required this.projectId});

  /// Number of steps.
  static const stepCount = 4;

  @override
  ConsumerState<NewGoalWizardScreen> createState() =>
      _NewGoalWizardScreenState();
}

class _DraftTask {
  final int id;
  String title;
  DateTime? deliveryDate;

  _DraftTask(this.id, this.title, this.deliveryDate);
}

class _DraftAction {
  final int id;
  final TextEditingController controller;

  _DraftAction(this.id, String text)
    : controller = TextEditingController(text: text);
}

const _stepNames = ['Goal', 'Deadline', 'Plan', 'Consistent actions'];

/// The last step's name with `FeatureFlags.goalHabits` on.
const _habitsStepName = 'Habits';

class _NewGoalWizardScreenState extends ConsumerState<NewGoalWizardScreen> {
  int _step = 0;
  bool _forward = true;

  final _title = TextEditingController();
  DateTime? _deadline;
  final _tasks = <_DraftTask>[];
  final _actions = <_DraftAction>[];
  final _habits = <HabitDraft>[];
  final _newAction = TextEditingController();
  final _newActionFocus = FocusNode();
  int _nextId = 0;

  bool _saving = false;
  bool _leaving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _newAction.dispose();
    _newActionFocus.dispose();
    for (final a in _actions) {
      a.controller.dispose();
    }
    super.dispose();
  }

  List<String> get _actionTexts => [
    for (final a in _actions)
      if (a.controller.text.trim().isNotEmpty) a.controller.text.trim(),
    if (_newAction.text.trim().isNotEmpty) _newAction.text.trim(),
  ];

  bool get _dirty =>
      _title.text.trim().isNotEmpty ||
      _deadline != null ||
      _tasks.isNotEmpty ||
      _actionTexts.isNotEmpty ||
      _habits.isNotEmpty;

  bool get _goalHabits => ref.read(goalHabitsEnabledProvider);

  bool get _stepValid => switch (_step) {
    0 => _title.text.trim().isNotEmpty,
    1 => _deadline != null,
    _ => true,
  };

  bool get _isLast => _step == NewGoalWizardScreen.stepCount - 1;

  void _goTo(int step) {
    FocusScope.of(context).unfocus();
    setState(() {
      _forward = step > _step;
      _step = step;
      _error = null;
    });
  }

  void _next() {
    if (!_stepValid || _saving) return;
    if (_isLast) {
      _finish();
    } else {
      _goTo(_step + 1);
    }
  }

  void _back() {
    if (_step > 0) _goTo(_step - 1);
  }

  /// Leaves the wizard, asking first when something was entered.
  Future<void> _leave() async {
    if (_dirty) {
      final ok = await confirmDialog(
        context,
        title: 'Discard this goal?',
        message: 'Nothing has been saved yet. What you entered will be lost.',
        confirmLabel: 'Discard',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _leaving = true);
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.projectDetails(widget.projectId));
    }
  }

  Future<void> _finish() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final goal = await ref
          .read(projectServiceProvider)
          .createGoalWithChildren(
            projectId: widget.projectId,
            title: _title.text,
            deadline: _deadline!,
            planTasks: [
              for (final t in _tasks)
                (title: t.title, deliveryDate: t.deliveryDate),
            ],
            consistentActions: _goalHabits ? const [] : _actionTexts,
          );
      // Habits for this goal: created after the goal, linked to it.
      final habits = ref.read(habitServiceProvider);
      for (final h in _habits) {
        await habits.createHabit(
          name: h.name,
          emoji: h.emoji,
          colorValue: h.colorValue,
          schedule: h.schedule,
          reminderTime: h.reminderTime,
          startDate: h.startDate,
          goalId: goal.id,
        );
      }
      if (!mounted) return;
      setState(() => _leaving = true);
      context.pushReplacement(AppRoutes.goalEditor(widget.projectId, goal.id));
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _error = '${e.message}');
    } on StateError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // Step 2 -------------------------------------------------------------------

  Future<void> _pickDeadline() async {
    final today = ref.read(todayProvider);
    final picked = await showDatePicker(
      context: context,
      initialDate: _deadline ?? today,
      firstDate: today,
      lastDate: DateTime(2100),
      helpText: 'Deadline',
    );
    if (picked != null) setState(() => _deadline = dateOnly(picked));
  }

  // Step 3 -------------------------------------------------------------------

  Future<void> _addTask() async {
    final r = await showPlanTaskDialog(context);
    if (r == null) return;
    setState(() => _tasks.add(_DraftTask(_nextId++, r.title, r.deliveryDate)));
  }

  Future<void> _editTask(_DraftTask t) async {
    final PlanTaskInput initial = (
      title: t.title,
      deliveryDate: t.deliveryDate,
    );
    final r = await showPlanTaskDialog(context, initial: initial);
    if (r == null) return;
    setState(() {
      t.title = r.title;
      t.deliveryDate = r.deliveryDate;
    });
  }

  // Step 4 -------------------------------------------------------------------

  void _addAction() {
    final text = _newAction.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _actions.add(_DraftAction(_nextId++, text));
      _newAction.clear();
    });
    _newActionFocus.requestFocus();
  }

  void _removeAction(_DraftAction a) {
    setState(() => _actions.remove(a));
    WidgetsBinding.instance.addPostFrameCallback((_) => a.controller.dispose());
  }

  void _reorderAction(int from, int to) {
    // `to` is the index after `from` has been removed (adjusted by the caller).
    if (from == to) return;
    setState(() => _actions.insert(to, _actions.removeAt(from)));
  }

  /// Opens the habit form in draft mode; adds or replaces [index].
  Future<void> _editHabit([int? index]) async {
    FocusScope.of(context).unfocus();
    final draft = await Navigator.of(context).push<HabitDraft>(
      MaterialPageRoute(
        builder: (_) => HabitFormScreen.draft(
          initialDraft: index == null ? null : _habits[index],
          draftGoalTitle: _title.text,
        ),
      ),
    );
    if (draft == null || !mounted) return;
    setState(() {
      if (index == null) {
        _habits.add(draft);
      } else {
        _habits[index] = draft;
      }
    });
  }

  // Build --------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectByIdProvider(widget.projectId)).value;
    final color = projectColor(widget.projectId);
    final stepKey = ValueKey('wizard-step-$_step');

    return PopScope(
      canPop: _leaving || (_step == 0 && !_dirty),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_step > 0) {
          _back();
        } else {
          _leave();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const ValueKey('wizard-close'),
            tooltip: 'Close',
            icon: const Icon(Icons.close_rounded),
            onPressed: _leave,
          ),
          title: Text(
            _title.text.trim().isEmpty ? 'New goal' : _title.text.trim(),
            key: const ValueKey('wizard-app-title'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                children: [
                  _StepIndicator(
                    step: _step,
                    color: color,
                    goalHabits: ref.watch(goalHabitsEnabledProvider),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.topCenter,
                        children: [...previous, ?current],
                      ),
                      transitionBuilder: (child, animation) {
                        final incoming = child.key == stepKey;
                        final dx = (_forward ? 1.0 : -1.0) * 0.18;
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
                      child: KeyedSubtree(
                        key: stepKey,
                        child: _buildStep(project?.name, color),
                      ),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: OverlapMessageCard(
                        key: const ValueKey('wizard-error'),
                        title: 'Could not create the goal',
                        message: _error!,
                      ),
                    ),
                  _BottomBar(
                    step: _step,
                    canGoNext: _stepValid && !_saving,
                    isLast: _isLast,
                    nextLabel: _step == 2 && _tasks.isEmpty ? 'Skip' : 'Next',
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

  Widget _buildStep(String? projectName, Color color) => switch (_step) {
    0 => _goalStep(projectName, color),
    1 => _deadlineStep(color),
    2 => _planStep(color),
    _ => _goalHabits ? _habitsStep(color) : _actionsStep(color),
  };

  Widget _goalStep(String? projectName, Color color) => _StepBody(
    emoji: '🎯',
    title: 'What do you want to achieve?',
    subtitle: projectName == null ? null : 'A new goal in $projectName',
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: TextField(
          key: const ValueKey('wizard-title'),
          controller: _title,
          autofocus: true,
          maxLength: 80,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _next(),
          decoration: const InputDecoration(
            labelText: 'Goal',
            hintText: 'e.g. 5 videos',
            prefixIcon: Icon(Icons.flag_circle_rounded),
          ),
        ),
      ),
      const NoteText(
        'Keep it short and concrete, so you know when it is done.',
      ),
    ],
  );

  Widget _deadlineStep(Color color) {
    final theme = Theme.of(context);
    final today = ref.watch(todayProvider);
    final d = _deadline;
    final days = d?.difference(today).inDays;
    final quick = <(String, String, DateTime)>[
      ('1w', 'In 1 week', addDays(today, 7)),
      ('1m', 'In 1 month', DateTime(today.year, today.month + 1, today.day)),
      ('3m', 'In 3 months', DateTime(today.year, today.month + 3, today.day)),
    ];
    return _StepBody(
      emoji: '🗓️',
      title: 'When is the deadline?',
      subtitle: 'Pick the day you want it done by.',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              key: const ValueKey('wizard-deadline'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 6,
              ),
              leading: Icon(Icons.flag_rounded, color: color, size: 32),
              title: Text(
                d == null ? 'No date picked yet' : longDate(d),
                style: theme.textTheme.titleMedium,
              ),
              subtitle: Text(switch (days) {
                null => 'Required',
                0 => 'Today',
                1 => 'Tomorrow',
                _ => 'In $days days',
              }),
              trailing: const Icon(Icons.edit_calendar_rounded),
              onTap: _pickDeadline,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (k, label, date) in quick)
                ChoiceChip(
                  key: ValueKey('wizard-deadline-$k'),
                  label: Text(label),
                  selected: d == date,
                  onSelected: (_) => setState(() => _deadline = date),
                ),
            ],
          ),
        ),
        const NoteText(
          'Used for reminders and progress; it does not stop your time '
          'blocks.',
        ),
      ],
    );
  }

  Widget _planStep(Color color) => _StepBody(
    emoji: '🧩',
    title: 'Plan the tasks',
    subtitle: 'Optional. Break the goal into steps; you can change them later.',
    children: [
      for (var i = 0; i < _tasks.length; i++)
        Card(
          key: ValueKey('wizard-task-${_tasks[i].id}'),
          child: ListTile(
            leading: CircleAvatar(
              radius: 14,
              backgroundColor: color.withValues(alpha: 0.15),
              child: Text(
                '${i + 1}',
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
            ),
            title: Text(_tasks[i].title),
            subtitle: _tasks[i].deliveryDate == null
                ? null
                : Text('Deliver by ${longDate(_tasks[i].deliveryDate!)}'),
            onTap: () => _editTask(_tasks[i]),
            trailing: IconButton(
              key: ValueKey('wizard-task-delete-${_tasks[i].id}'),
              tooltip: 'Remove task',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => setState(() => _tasks.removeAt(i)),
            ),
          ),
        ),
      if (_tasks.isEmpty)
        const NoteText('e.g. “5 scripts”, “5 recordings”, “5 edits”.'),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            key: const ValueKey('wizard-add-task'),
            onPressed: _addTask,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add task'),
          ),
        ),
      ),
    ],
  );

  /// Step 4 with `FeatureFlags.goalHabits` on: habits for this goal.
  Widget _habitsStep(Color color) => _StepBody(
    emoji: '🔁',
    title: 'Habits for this goal',
    subtitle:
        'Optional. What will you keep doing to get there? e.g. “Post one '
        'short a day”. Each habit keeps its own days, reminder and streak.',
    children: [
      for (var i = 0; i < _habits.length; i++)
        ListTile(
          key: ValueKey('wizard-habit-$i'),
          leading: CircleAvatar(
            backgroundColor: HabitPalette.fromValue(
              _habits[i].colorValue,
            ).withValues(alpha: 0.18),
            child: Text(_habits[i].emoji),
          ),
          title: Text(_habits[i].name),
          subtitle: Text(scheduleSummary(_habits[i].schedule)),
          onTap: () => _editHabit(i),
          trailing: IconButton(
            key: ValueKey('wizard-habit-delete-$i'),
            tooltip: 'Remove',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => setState(() => _habits.removeAt(i)),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: OutlinedButton.icon(
          key: const ValueKey('wizard-add-habit'),
          onPressed: _saving ? null : () => _editHabit(),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add a habit'),
        ),
      ),
      _summaryCard(color),
    ],
  );

  /// The recap card at the bottom of the last step.
  Widget _summaryCard(Color color) {
    final theme = Theme.of(context);
    final summary = [
      '“${_title.text.trim()}”',
      if (_deadline != null) 'due ${longDate(_deadline!)}',
      switch (_tasks.length) {
        0 => 'no tasks',
        1 => '1 task',
        final n => '$n tasks',
      },
      if (_goalHabits)
        switch (_habits.length) {
          0 => 'no habits',
          1 => '1 habit',
          final n => '$n habits',
        },
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Card(
        margin: EdgeInsets.zero,
        color: color.withValues(alpha: 0.10),
        elevation: 0,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.auto_awesome_rounded, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  summary,
                  key: const ValueKey('wizard-summary'),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionsStep(Color color) {
    final theme = Theme.of(context);
    return _StepBody(
      emoji: '🔁',
      title: 'Consistent actions',
      subtitle:
          'Optional. What will you keep doing to get there? e.g. “Post one '
          'short a day”.',
      children: [
        ReorderableListView(
          key: const ValueKey('wizard-actions-list'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          padding: EdgeInsets.zero,
          // onReorder, not onReorderItem: release CI pins Flutter 3.38.10,
          // which has no onReorderItem (see goal_editor_screen.dart, #20).
          // onReorder's `newIndex` counts the dragged item's old slot, so
          // shift it down when moving an item later in the list.
          // ignore: deprecated_member_use
          onReorder: (from, to) =>
              _reorderAction(from, from < to ? to - 1 : to),
          proxyDecorator: (child, _, animation) => AnimatedBuilder(
            animation: animation,
            builder: (context, child) => Material(
              color: Colors.transparent,
              elevation: 6 * animation.value,
              shadowColor: color.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(20),
              child: child,
            ),
            child: child,
          ),
          children: [
            for (var i = 0; i < _actions.length; i++)
              Card(
                key: ValueKey('wizard-action-${_actions[i].id}'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Row(
                    children: [
                      ReorderableDragStartListener(
                        index: i,
                        child: Padding(
                          key: ValueKey(
                            'wizard-action-handle-${_actions[i].id}',
                          ),
                          padding: const EdgeInsets.all(12),
                          child: Icon(
                            Icons.drag_indicator_rounded,
                            color: color,
                            semanticLabel: 'Drag to reorder',
                          ),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          key: ValueKey(
                            'wizard-action-field-${_actions[i].id}',
                          ),
                          controller: _actions[i].controller,
                          maxLength: consistentActionMaxLength,
                          textCapitalization: TextCapitalization.sentences,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            isDense: true,
                            counterText: '',
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                          ),
                        ),
                      ),
                      IconButton(
                        key: ValueKey('wizard-action-delete-${_actions[i].id}'),
                        tooltip: 'Delete',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => _removeAction(_actions[i]),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (_actions.length > 1)
          const NoteText('Tap a text to edit it, drag ≡ to reorder.'),
        // Keyed: the note above appears with the 2nd action and shifts this
        // row's index in the ListView; without a key the field would be
        // rebuilt, closing the keyboard after Enter / +.
        Padding(
          key: const ValueKey('wizard-action-new-row'),
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('wizard-action-new'),
                  controller: _newAction,
                  focusNode: _newActionFocus,
                  maxLength: consistentActionMaxLength,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() {}),
                  // onEditingComplete (not onSubmitted): when it is set, the
                  // field does not unfocus on Done/Enter, so the keyboard
                  // stays open for the next action, like the + button.
                  onEditingComplete: _addAction,
                  decoration: const InputDecoration(
                    hintText: 'Add a consistent action',
                    prefixIcon: Icon(Icons.repeat_rounded),
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton.filledTonal(
                key: const ValueKey('wizard-add-action'),
                tooltip: 'Add',
                onPressed: _newAction.text.trim().isEmpty ? null : _addAction,
                icon: const Icon(Icons.add_rounded),
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ],
          ),
        ),
        _summaryCard(color),
      ],
    );
  }
}

/// "Step n/4 · Name" and four rounded segments that fill as you go.
class _StepIndicator extends StatelessWidget {
  final int step;
  final Color color;
  final bool goalHabits;

  const _StepIndicator({
    required this.step,
    required this.color,
    this.goalHabits = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const n = NewGoalWizardScreen.stepCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${step + 1}/$n',
                key: const ValueKey('wizard-step-indicator'),
                style: theme.textTheme.titleMedium?.copyWith(color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  goalHabits && step == n - 1
                      ? _habitsStepName
                      : _stepNames[step],
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            label: 'Step ${step + 1} of $n',
            child: Row(
              children: [
                for (var i = 0; i < n; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      height: 8,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: i <= step
                            ? color
                            : theme.colorScheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The scrollable content of one step: emoji, Fredoka title, a muted
/// subtitle, then the step's fields.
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
  final bool isLast;
  final String nextLabel;
  final bool saving;
  final VoidCallback onBack;
  final VoidCallback onNext;

  const _BottomBar({
    required this.step,
    required this.canGoNext,
    required this.isLast,
    required this.nextLabel,
    required this.saving,
    required this.onBack,
    required this.onNext,
  });

  /// Shared look for Back and Next / Skip / Create goal: same height,
  /// padding and label style, so the outlined Back button matches the
  /// filled one next to it (light and dark use the theme's colors).
  static ButtonStyle _style(BuildContext context) {
    final theme = Theme.of(context);
    return ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 52)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      ),
      textStyle: WidgetStatePropertyAll(theme.textTheme.titleMedium),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = _style(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        children: [
          if (step > 0)
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('wizard-back'),
                style: style,
                onPressed: saving ? null : onBack,
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text(
                  'Back',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
          else
            const Spacer(),
          const SizedBox(width: 12),
          Expanded(
            child: isLast
                ? FilledButton.icon(
                    key: const ValueKey('wizard-finish'),
                    style: style,
                    onPressed: canGoNext ? onNext : null,
                    icon: saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_rounded),
                    label: const Text(
                      'Create goal',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  )
                : FilledButton.icon(
                    key: const ValueKey('wizard-next'),
                    style: style,
                    onPressed: canGoNext ? onNext : null,
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: Text(
                      nextLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
