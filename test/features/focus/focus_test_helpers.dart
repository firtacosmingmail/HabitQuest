import 'package:habit_quest/data/sync/string_store.dart';
import 'package:habit_quest/features/focus/data/focus_local_store.dart';
import 'package:habit_quest/features/focus/domain/focus_phases.dart';
import 'package:habit_quest/features/focus/domain/focus_service.dart';
import 'package:habit_quest/features/notifications/scheduler/fake_notification_scheduler.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/domain/project_service.dart';

import '../projects/helpers.dart';

/// A settable clock (local time).
class FakeClock {
  DateTime now;

  FakeClock(this.now);

  DateTime call() => now;

  void advance(Duration d) => now = now.add(d);
}

/// Monday 5 Jan 2026, 10:00 local: inside block `b1` (Mon–Fri 10:00–11:00).
DateTime get focusMonday => DateTime(2026, 1, 5, 10);

/// Project `p1` ('Thesis') with block `b1` (label 'Writing', weekdays
/// 10:00–11:00) and `b2` (no label, weekdays 14:00–14:30).
ProjectRecords focusSeed() => ProjectRecords(
  projects: [project('p1', name: 'Thesis')],
  timeBlocks: [
    weekly(
      'b1',
      label: 'Writing',
      days: {1, 2, 3, 4, 5},
      start: '10:00',
      end: '11:00',
    ),
    weekly('b2', days: {1, 2, 3, 4, 5}, start: '14:00', end: '14:30'),
  ],
);

/// No breaks: the plain timer the tests written before phases expect.
const plainTimer = FocusTimerSettings(breakMinutes: 0);

/// A memory [FocusLocalStore] with [settings] already saved.
FocusLocalStore focusLocalStore([FocusTimerSettings settings = plainTimer]) {
  final store = FocusLocalStore(MemoryStringStore());
  store.updateSettings(settings);
  return store;
}

class FocusHarness {
  final FakeClock clock;
  final InMemoryProjectRepository repo;
  final ProjectService projects;
  final FakeNotificationScheduler scheduler;
  final FocusService focus;
  final FocusLocalStore local;
  int _ids = 0;

  FocusHarness._(
    this.clock,
    this.repo,
    this.projects,
    this.scheduler,
    this.focus,
    this.local,
  );

  /// [settings] default to the plain timer (no breaks).
  factory FocusHarness({
    DateTime? now,
    FocusTimerSettings settings = plainTimer,
  }) {
    final clock = FakeClock(now ?? focusMonday);
    final repo = InMemoryProjectRepository(seed: focusSeed());
    final projects = ProjectService(repo, now: clock.call);
    final scheduler = FakeNotificationScheduler();
    final local = focusLocalStore(settings);
    late final FocusHarness h;
    final focus = FocusService(
      projects: projects,
      scheduler: scheduler,
      local: local,
      now: clock.call,
      idGenerator: () => 'f${++h._ids}',
    );
    h = FocusHarness._(clock, repo, projects, scheduler, focus, local);
    return h;
  }
}
