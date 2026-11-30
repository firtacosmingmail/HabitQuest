import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/router/app_routes.dart';
import '../../../core/utils/dates.dart';
import '../../../domain/providers.dart';
import '../../focus/domain/focus_events.dart';
import '../../focus/focus_providers.dart';
import '../domain/missed_block.dart';
import '../domain/overlap.dart';
import '../models/session.dart';
import '../projects_providers.dart';
import 'widgets/project_widgets.dart';

/// What the user chose on the [MissedBlockSheet].
enum MissedBlockChoice { moved, shrunk, skipped }

/// The length of the short focus session offered instead ("Shrink").
const kShrinkFocusLength = Duration(minutes: 10);

/// Opens the sheet for a session that slipped by (docs/PROJECTS.md "Missed
/// blocks"). Resolves to the choice, or `null` when closed without one.
///
/// Wording rule: this screen never says "missed", "failed" or anything
/// about streaks.
Future<MissedBlockChoice?> showMissedBlockSheet(
  BuildContext context, {
  required Session session,
}) => showModalBottomSheet<MissedBlockChoice>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => MissedBlockSheet(session: session),
);

/// Move it (one of the next three free slots this week), do 10 minutes
/// now (a short focus session), or let it go (it disappears).
class MissedBlockSheet extends ConsumerStatefulWidget {
  final Session session;

  const MissedBlockSheet({super.key, required this.session});

  @override
  ConsumerState<MissedBlockSheet> createState() => _MissedBlockSheetState();
}

class _MissedBlockSheetState extends ConsumerState<MissedBlockSheet> {
  bool _busy = false;
  String? _error;

  Session get s => widget.session;

  Future<void> _run(
    MissedBlockChoice choice,
    Future<void> Function() action,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop(choice);
    } on SessionOverlapException {
      if (mounted) {
        setState(() => _error = 'That time just filled up. Pick another one.');
      }
    } on FocusSessionActiveException {
      if (mounted) {
        setState(() => _error = 'A focus session is already running.');
      }
    } on Object {
      if (mounted) setState(() => _error = 'That did not work. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _move(SessionSlot slot) => _run(
    MissedBlockChoice.moved,
    () => ref
        .read(projectServiceProvider)
        .moveSession(
          s.timeBlockId,
          s.originalDate,
          newDate: slot.date,
          startTime: slot.start,
          endTime: slot.end,
        ),
  );

  Future<void> _shrink() {
    final router = GoRouter.maybeOf(context);
    return _run(MissedBlockChoice.shrunk, () async {
      await ref
          .read(focusServiceProvider)
          .start(
            timeBlockId: s.timeBlockId,
            date: s.originalDate,
            duration: kShrinkFocusLength,
          );
      await ref
          .read(projectServiceProvider)
          .shrinkSession(s.timeBlockId, s.originalDate);
      router?.push(AppRoutes.focus);
    });
  }

  Future<void> _letGo() => _run(
    MissedBlockChoice.skipped,
    () => ref
        .read(projectServiceProvider)
        .skipSession(s.timeBlockId, s.originalDate),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data =
        ref.watch(projectsDataProvider).value ??
        ref.read(projectServiceProvider).data;
    final now = ref.watch(clockProvider)();
    final project = data.project(s.projectId);
    final color = projectColor(s.projectId);
    final title = s.label ?? project?.name ?? 'Your block';
    final slots = freeSlotsThisWeek(data, s, now: now);
    final focusOn = ref.watch(featureFlagsProvider).focusTimer;

    return SafeArea(
      child: Padding(
        key: const ValueKey('missed-block-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 6,
                  height: 44,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleLarge),
                      Text(
                        '${shortDate(s.date)} · ${s.startTime}–${s.endTime}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Plans change. What would help with this block now?',
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            Text('Move it', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (slots.isEmpty)
              Text(
                'No free time left this week.',
                key: const ValueKey('missed-block-no-slots'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final slot in slots)
                    OutlinedButton(
                      key: ValueKey('missed-block-slot-${slot.startAt}'),
                      onPressed: _busy ? null : () => _move(slot),
                      child: Text(_slotLabel(slot, now)),
                    ),
                ],
              ),
            if (focusOn) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('missed-block-shrink'),
                onPressed: _busy ? null : _shrink,
                icon: const Icon(Icons.timer_outlined),
                label: const Text('Do 10 minutes now'),
              ),
            ],
            const SizedBox(height: 8),
            TextButton(
              key: const ValueKey('missed-block-let-go'),
              onPressed: _busy ? null : _letGo,
              child: const Text('Let it go'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  key: const ValueKey('missed-block-error'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _slotLabel(SessionSlot slot, DateTime now) {
    final today = dateOnly(now);
    final day = slot.date == today
        ? 'Today'
        : (slot.date == addDays(today, 1) ? 'Tomorrow' : shortDate(slot.date));
    return '$day · ${slot.start}–${slot.end}';
  }
}

/// Whether the page holding [context] is the top route of its navigator,
/// i.e. nothing (/focus, a wizard, a full-screen page, a dialog) covers it.
bool _isOnTop(BuildContext context) =>
    context.mounted && (ModalRoute.of(context)?.isCurrent ?? true);

/// On app open and on return to the foreground (flag on): offers the sheet,
/// one after another, for each recent session that slipped by and was not
/// offered yet on this device. Skipped while a focus session runs.
///
/// [context] is the tabs shell's: the sheet only opens while that page is
/// the top route, never over /focus, the wizards or another pushed page.
/// Returns false when it stopped for that reason with sessions still to
/// offer (the caller retries once the tabs are back on top), true
/// otherwise.
///
/// Safe to call repeatedly; a call while another one is running (from a
/// context still mounted) does nothing.
Future<bool> offerMissedBlocks(BuildContext context, WidgetRef ref) async {
  if (!ref.read(featureFlagsProvider).missedBlock) return true;
  // A sheet removed without a result (its page was replaced by a `go`)
  // never completes; a run whose shell is gone must not block later ones.
  if (_offeringFrom?.mounted ?? false) return true;
  _offeringFrom = context;
  final run = ++_offerRun;
  try {
    final focus = ref.read(focusServiceProvider);
    if (focus.active != null) return true;
    final store = ref.read(missedBlockPromptStoreProvider);
    final now = ref.read(clockProvider)();
    await store.prune(now);
    final pending = recentMissedSessions(
      ref.read(projectServiceProvider).data,
      now: now,
      hasFocusSession: focus.hasFocusSession,
    ).where((s) => !store.wasOffered(s.key)).toList();
    for (final s in pending) {
      if (!context.mounted) return true;
      if (!_isOnTop(context)) return false;
      // Still slipped by (another device or an earlier sheet may have
      // handled it meanwhile)?
      final current = recentMissedSessions(
        ref.read(projectServiceProvider).data,
        now: ref.read(clockProvider)(),
        hasFocusSession: focus.hasFocusSession,
      ).where((x) => x.key == s.key).firstOrNull;
      if (current == null) continue;
      await store.markOffered(s.key);
      if (!context.mounted) return true;
      final choice = await showMissedBlockSheet(context, session: current);
      if (choice == MissedBlockChoice.shrunk) return true;
    }
    return true;
  } finally {
    if (_offerRun == run) _offeringFrom = null;
  }
}

BuildContext? _offeringFrom;
int _offerRun = 0;
