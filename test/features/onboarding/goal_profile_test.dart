import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/data/remote/fake_habit_quest_api.dart';
import 'package:habit_quest/data/remote/remote_models.dart';
import 'package:habit_quest/data/sync/change_recorder.dart';
import 'package:habit_quest/features/onboarding/models/goal_profile.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/domain/overlap.dart';
import 'package:habit_quest/features/projects/domain/project_events.dart';
import 'package:habit_quest/features/projects/domain/project_service.dart';
import 'package:habit_quest/features/projects/models/clock_time.dart';
import 'package:habit_quest/features/projects/models/time_block.dart';
import 'package:habit_quest/features/sync/remote_mapping.dart';

import '../sync/sync_harness.dart';

class _Recorder implements ChangeRecorder {
  final List<(SyncEntityType, String)> changes = [];

  @override
  Future<void> recordChange(SyncEntityType type, String id) async =>
      changes.add((type, id));
}

/// Counts repository writes (the wizard must write once).
class _CountingRepository extends InMemoryProjectRepository {
  int saves = 0;

  _CountingRepository({super.recorder});

  @override
  Future<void> save(ProjectRecords records) {
    saves++;
    return super.save(records);
  }
}

void main() {
  final now = DateTime(2026, 12, 1, 9); // a Tuesday
  final profile = GoalProfile(
    id: 'gp1',
    goalId: 'g1',
    goalType: 'creative',
    obstacles: const ['no_time', 'tired'],
    obstacleNote: '  Evenings are busy  ',
    helps: const ['shorter_blocks'],
    createdAt: DateTime.utc(2026, 12, 1, 9),
  );

  group('GoalProfile', () {
    test('JSON round trip; note trimmed; blank note is null', () {
      expect(profile.obstacleNote, 'Evenings are busy');
      expect(GoalProfile.fromJson(profile.toJson()), profile);
      expect(profile.toJson()['obstacles'], ['no_time', 'tired']);
      final blank = profile.copyWith(obstacleNote: () => '   ');
      expect(blank.obstacleNote, isNull);
      expect(
        GoalProfile.fromJson({...profile.toJson(), 'helps': null}).helps,
        isEmpty,
      );
      expect(
        GoalProfile.normalizeNote('x' * 600)!.length,
        GoalProfile.maxNoteLength,
      );
    });
  });

  group('ProjectService.createPlanFromWizard', () {
    late _Recorder recorder;
    late _CountingRepository repo;
    late ProjectService service;
    var n = 0;

    setUp(() {
      n = 0;
      recorder = _Recorder();
      repo = _CountingRepository(recorder: recorder);
      service = ProjectService(
        repo,
        now: () => now,
        idGenerator: () => 'id${n++}',
      );
    });

    Future<({String projectId, String goalId})> create() async {
      final r = await service.createPlanFromWizard(
        projectName: 'Novel',
        goalTitle: 'Finish the first draft',
        deadline: DateTime(2027, 3, 1),
        planTasks: const ['Outline', 'Chapter 1'],
        timeBlocks: [
          (
            start: const ClockTime(8, 0),
            end: const ClockTime(8, 25),
            weekdays: {1, 3},
          ),
          (
            start: const ClockTime(8, 30),
            end: const ClockTime(8, 55),
            weekdays: {5},
          ),
        ],
        goalType: 'creative',
        obstacles: const ['no_time'],
        obstacleNote: 'Kids',
        helps: const ['shorter_blocks'],
      );
      return (projectId: r.project.id, goalId: r.goal.id);
    }

    test('writes everything in ONE save, queued for sync, one event each',
        () async {
      final events = <ProjectChangeEvent>[];
      service.changes.listen(events.add);
      final ids = await create();
      await pumpEventQueue();

      expect(repo.saves, 1);
      final d = service.data;
      expect(d.project(ids.projectId)!.name, 'Novel');
      expect(d.goal(ids.goalId)!.deadline, DateTime(2027, 3, 1));
      expect(
        [for (final t in d.planTasksOf(ids.goalId)) (t.title, t.position)],
        [('Outline', 0), ('Chapter 1', 1)],
      );
      final blocks = d.timeBlocksOf(ids.projectId);
      expect(blocks, hasLength(2));
      expect(blocks.first.recurrence, WeeklyRecurrence({1, 3}));
      expect(blocks.first.startDate, DateTime(2026, 12, 1));
      final p = service.goalProfileOf(ids.goalId)!;
      expect((p.goalType, p.obstacleNote), ('creative', 'Kids'));
      expect(p.obstacles, ['no_time']);
      expect(p.helps, ['shorter_blocks']);

      expect(
        recorder.changes.map((c) => c.$1).toSet(),
        {
          SyncEntityType.project,
          SyncEntityType.goal,
          SyncEntityType.planTask,
          SyncEntityType.timeBlock,
          SyncEntityType.goalProfile,
        },
      );
      expect(
        [for (final e in events) (e.type, e.kind)],
        [
          (ProjectChangeType.created, ProjectEntityKind.project),
          (ProjectChangeType.created, ProjectEntityKind.goal),
          (ProjectChangeType.created, ProjectEntityKind.planTask),
          (ProjectChangeType.created, ProjectEntityKind.planTask),
          (ProjectChangeType.created, ProjectEntityKind.timeBlock),
          (ProjectChangeType.created, ProjectEntityKind.timeBlock),
          (ProjectChangeType.created, ProjectEntityKind.goalProfile),
        ],
      );
    });

    test('a clash with an existing block saves nothing', () async {
      final other = await service.createProject(name: 'Work');
      await service.createTimeBlock(
        projectId: other.id,
        startTime: const ClockTime(8, 0),
        endTime: const ClockTime(9, 0),
        recurrence: WeeklyRecurrence({3}),
      );
      final saves = repo.saves;
      await expectLater(create(), throwsA(isA<TimeBlockOverlapException>()));
      expect(repo.saves, saves);
      expect(service.data.projects.map((p) => p.name), ['Work']);
      expect(repo.getAllGoalProfileRecords(), isEmpty);
    });

    test('blank names are refused before anything is saved', () async {
      await expectLater(
        service.createPlanFromWizard(
          projectName: ' ',
          goalTitle: 'x',
          deadline: DateTime(2027),
        ),
        throwsArgumentError,
      );
      expect(repo.saves, 0);
    });

    test('deleting the goal or the project tombstones the profile', () async {
      var ids = await create();
      await service.deleteGoal(ids.goalId);
      expect(service.goalProfileOf(ids.goalId), isNull);
      expect(repo.getAllGoalProfileRecords().single.isDeleted, isTrue);

      // A new plan (no clash: the first project's blocks are still alive,
      // so use the project delete first).
      await service.deleteProject(ids.projectId);
      ids = await create();
      await service.deleteProject(ids.projectId);
      expect(
        repo.getAllGoalProfileRecords().every((p) => p.isDeleted),
        isTrue,
      );
    });

    test('clearLocalData announces the profiles as deleted', () async {
      await create();
      final events = <ProjectChangeEvent>[];
      service.remoteChanges.listen(events.add);
      await service.clearLocalData();
      await pumpEventQueue();
      expect(
        events.where((e) => e.kind == ProjectEntityKind.goalProfile),
        hasLength(1),
      );
      expect(repo.getAllGoalProfileRecords(), isEmpty);
    });
  });

  group('sync', () {
    test('mapping round trip through the contract JSON', () {
      final repo = InMemoryProjectRepository(
        seed: ProjectRecords(goalProfiles: [profile]),
      );
      final remote = localProjectRecord(
        repo,
        ProjectResource.goalProfiles,
        'gp1',
      )!;
      expect(remote.resource.function, 'goal-profiles');
      expect(remote.resource.parentField, 'goalId');
      expect(remote.resource.parent, ProjectResource.goals);
      expect(
        projectRecordsFromRemote([remote]).goalProfiles.single,
        profile,
      );
      expect(
        localProjectIds(repo, ProjectResource.goalProfiles).toList(),
        ['gp1'],
      );
      expect(
        syncTypeOf(ProjectResource.goalProfiles),
        SyncEntityType.goalProfile,
      );
    });

    test('a wizard plan pushes after its goal and reaches a second device',
        () async {
      final clock = TestClock();
      final server = FakeHabitQuestApi();
      final a = Device('A', clock: clock, api: server);
      final b = Device('B', clock: clock, api: server);
      final r = await a.projects.createPlanFromWizard(
        projectName: 'Novel',
        goalTitle: 'Draft',
        deadline: DateTime(2026, 3, 1),
        planTasks: const ['Outline'],
        timeBlocks: [
          (
            start: const ClockTime(19, 0),
            end: const ClockTime(19, 45),
            weekdays: {2},
          ),
        ],
        obstacles: const ['tired'],
        helps: const ['reminders'],
      );
      await pumpEventQueue();
      final report = await a.sync();
      expect(report.issues, isEmpty);
      expect(a.queue.isEmpty, isTrue);
      final posts = [
        for (final c in server.calls)
          if (c.startsWith('POST') && c.endsWith('/batch')) c,
      ];
      expect(
        posts.indexOf('POST goal-profiles/batch'),
        greaterThan(posts.indexOf('POST goals/batch')),
      );

      await b.sync();
      final got = b.projects.goalProfileOf(r.goal.id)!;
      expect(got.obstacles, ['tired']);
      expect(got.helps, ['reminders']);
      expect(
        b.remoteProjectEvents.where(
          (e) => e.kind == ProjectEntityKind.goalProfile,
        ),
        hasLength(1),
      );
      expect(b.queue.isEmpty, isTrue);
    });
  });
}
