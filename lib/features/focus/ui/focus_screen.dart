import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/router/app_routes.dart';
import '../../../core/widgets/message_view.dart';
import '../../../domain/providers.dart';
import '../domain/focus_events.dart';
import '../domain/focus_phases.dart';
import '../domain/focus_rules.dart';
import '../focus_providers.dart';
import '../models/focus_session.dart';

/// The focus timer at `/focus`, and `/focus/start?block=<id>&date=<yyyy-MM-dd>`
/// which starts a session on that block session first (when none is
/// active). Shows the block label, the current phase (Work / Break, with
/// its countdown and the cycle, e.g. "Cycle 2 of 3"), the time left in the
/// block, pause / resume, "Skip break" during a break and finish early.
/// Everything is derived from the stored timestamps and the session's phase
/// plan, so the screen can be closed and reopened at any time.
class FocusScreen extends ConsumerStatefulWidget {
  /// `/focus/start`: the block and day to start ([startDate] defaults to
  /// today).
  final String? startBlockId;
  final DateTime? startDate;

  const FocusScreen({super.key, this.startBlockId, this.startDate});

  @override
  ConsumerState<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends ConsumerState<FocusScreen> {
  Timer? _ticker;
  StreamSubscription<FocusEvent>? _events;

  /// The last session that ended here (shown until the user leaves).
  FocusEvent? _ended;
  String? _note;
  bool _busy = false;

  bool get _enabled => ref.read(featureFlagsProvider).focusTimer;

  @override
  void initState() {
    super.initState();
    if (!_enabled) return;
    final service = ref.read(focusServiceProvider);
    _events = service.events.listen(_onEvent);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    WidgetsBinding.instance.addPostFrameCallback((_) => _startIfAsked());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _events?.cancel();
    super.dispose();
  }

  void _onEvent(FocusEvent e) {
    if (!mounted) return;
    setState(() {
      if (e.type == FocusEventType.finished ||
          e.type == FocusEventType.abandoned) {
        _ended = e;
      } else if (e.type == FocusEventType.started) {
        _ended = null;
      }
    });
  }

  Future<void> _startIfAsked() async {
    final blockId = widget.startBlockId;
    if (blockId == null || !mounted) return;
    final service = ref.read(focusServiceProvider);
    final active = service.active;
    if (active != null) {
      final sameSession =
          active.timeBlockId == blockId &&
          (widget.startDate == null || active.date == widget.startDate);
      if (!sameSession) {
        setState(
          () => _note =
              'Another block is already running. '
              'Finish or stop it first.',
        );
      }
      return;
    }
    await _run(
      () => service.start(
        timeBlockId: blockId,
        date: widget.startDate ?? ref.read(todayProvider),
      ),
    );
  }

  void _tick() {
    if (!mounted) return;
    final service = ref.read(focusServiceProvider);
    final s = service.active;
    if (s != null && s.isDueAt(ref.read(clockProvider)())) {
      service.refresh();
    }
    setState(() {});
  }

  Future<void> _run(Future<Object?> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on FocusSessionActiveException {
      _note = 'Another block is already running. Finish or stop it first.';
    } on ArgumentError {
      _note = 'This block has no session to focus on that day.';
    } on StateError {
      _note = 'That block is no longer there.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.projects);
    }
  }

  @override
  Widget build(BuildContext context) {
    final flags = ref.watch(featureFlagsProvider);
    if (!flags.focusTimer) {
      return Scaffold(
        appBar: AppBar(),
        body: MessageView(
          key: const ValueKey('focus-unavailable'),
          emoji: '🌱',
          title: 'Focus timer is coming soon',
          action: FilledButton(onPressed: _leave, child: const Text('Back')),
        ),
      );
    }
    final service = ref.watch(focusServiceProvider);
    // Rebuild on every change (also synced ones).
    ref.watch(activeFocusSessionProvider);
    final active = service.active;
    final now = ref.watch(clockProvider)();

    final Widget body;
    if (active != null) {
      body = _Running(
        session: active,
        phase: service.phaseOf(active, now),
        label: service.labelOf(active.timeBlockId),
        now: now,
        busy: _busy,
        onPause: () => _run(service.pause),
        onResume: () => _run(service.resume),
        onSkipBreak: () => _run(service.skipBreak),
        onFinish: () => _run(service.finish),
        onStop: () => _run(service.abandon),
      );
    } else if (_ended != null) {
      body = _Ended(
        event: _ended!,
        label: service.labelOf(_ended!.session.timeBlockId),
        now: now,
        onDone: _leave,
      );
    } else {
      body = MessageView(
        key: const ValueKey('focus-empty'),
        emoji: '🌿',
        title: 'Nothing running',
        message: widget.startBlockId != null && _busy
            ? 'Starting…'
            : 'Start focus from one of today’s sessions on a project.',
        action: OutlinedButton(
          onPressed: () => context.go(AppRoutes.projects),
          child: const Text('Go to projects'),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Focus'),
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close_rounded),
          onPressed: _leave,
        ),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_note != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Text(
                  _note!,
                  key: const ValueKey('focus-note'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

class _Running extends StatelessWidget {
  final FocusSession session;

  /// The current phase (`null` only for a zero-length session).
  final FocusPhaseState? phase;
  final String label;
  final DateTime now;
  final bool busy;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onSkipBreak;
  final VoidCallback onFinish;
  final VoidCallback onStop;

  const _Running({
    required this.session,
    required this.phase,
    required this.label,
    required this.now,
    required this.busy,
    required this.onPause,
    required this.onResume,
    required this.onSkipBreak,
    required this.onFinish,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = session;
    final remaining = s.remainingAt(now);
    final planned = s.plannedLength;
    final progress = planned.inSeconds <= 0
        ? 1.0
        : (1 - remaining.inSeconds / planned.inSeconds).clamp(0.0, 1.0);
    final needed = FocusAttendedRule.needed(planned);
    final focused = s.focusedAt(now);
    final counts = FocusAttendedRule.isMet(focused: focused, planned: planned);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final p = phase;
    final phased = p != null && p.hasPhases;
    final onBreak = phased && p.phase.isBreak;
    final phaseEnd = p == null ? s.plannedEnd : focusWallTime(s, p.phase.end);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              key: const ValueKey('focus-label'),
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            if (phased) ...[
              const SizedBox(height: 16),
              Text(
                onBreak ? 'Break' : 'Work',
                key: const ValueKey('focus-phase'),
                style: theme.textTheme.titleLarge?.copyWith(
                  color: onBreak
                      ? theme.colorScheme.tertiary
                      : theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                onBreak
                    ? 'Rest your eyes. Work picks up again on its own.'
                    : 'Cycle ${p.phase.cycle} of ${p.cycles}',
                key: const ValueKey('focus-cycle'),
                textAlign: TextAlign.center,
                style: muted,
              ),
            ],
            const SizedBox(height: 24),
            Text(
              formatCountdown(p?.phaseRemaining ?? remaining),
              key: const ValueKey('focus-remaining'),
              style: theme.textTheme.displayLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              // The same time the phase / "Block done" notification is
              // scheduled for.
              s.isPaused
                  ? 'Paused'
                  : 'Until ${formatClock(focusNotificationTime(phaseEnd))}',
              key: const ValueKey('focus-status'),
              style: muted,
            ),
            if (phased) ...[
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: formatCountdown(remaining),
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const TextSpan(text: ' left in the block'),
                  ],
                ),
                key: const ValueKey('focus-block-left'),
                style: muted,
              ),
            ],
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(value: progress, minHeight: 6),
            ),
            const SizedBox(height: 16),
            Text(
              counts
                  ? 'Finishing now counts as attended.'
                  : 'Counts as attended after ${needed.inMinutes} min of focus.',
              key: const ValueKey('focus-rule'),
              textAlign: TextAlign.center,
              style: muted,
            ),
            const SizedBox(height: 32),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                if (s.isPaused)
                  FilledButton.icon(
                    key: const ValueKey('focus-resume'),
                    onPressed: busy ? null : onResume,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Resume'),
                  )
                else
                  FilledButton.tonalIcon(
                    key: const ValueKey('focus-pause'),
                    onPressed: busy ? null : onPause,
                    icon: const Icon(Icons.pause_rounded),
                    label: const Text('Pause'),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey('focus-finish'),
                  onPressed: busy ? null : onFinish,
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Finish early'),
                ),
              ],
            ),
            if (onBreak) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                key: const ValueKey('focus-skip-break'),
                onPressed: busy ? null : onSkipBreak,
                icon: const Icon(Icons.skip_next_rounded),
                label: const Text('Skip break'),
              ),
            ],
            const SizedBox(height: 8),
            TextButton(
              key: const ValueKey('focus-stop'),
              onPressed: busy ? null : onStop,
              child: const Text('Stop without counting it'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Ended extends StatelessWidget {
  final FocusEvent event;
  final String label;
  final DateTime now;
  final VoidCallback onDone;

  const _Ended({
    required this.event,
    required this.label,
    required this.now,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final minutes = event.session.focusedAt(now).inMinutes;
    final String title;
    final String message;
    if (event.type == FocusEventType.abandoned) {
      title = 'Stopped';
      message = 'That’s okay. The block will be there next time.';
    } else if (event.attended) {
      title = event.reachedEnd ? 'Block done' : 'Nicely done';
      message = '$minutes min on $label. Marked as attended.';
    } else {
      title = 'Saved';
      message =
          '$minutes min on $label. A short session still moves '
          'things along.';
    }
    return MessageView(
      key: ValueKey('focus-ended-${event.type.name}'),
      emoji: event.attended ? '🌳' : '🌱',
      title: title,
      message: message,
      action: FilledButton(onPressed: onDone, child: const Text('Done')),
    );
  }
}
