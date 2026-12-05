import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/data/repositories/in_memory_habit_repository.dart';
import 'package:habit_quest/features/export/plan_export.dart';
import 'package:habit_quest/features/export/plan_export_markdown.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';

import 'export_fixture.dart';

void main() {
  late String md;

  setUp(() async {
    md = planExportToMarkdown(
      PlanExport.collect(
        projects: InMemoryProjectRepository(seed: fixtureProjectRecords()),
        habits: await fixtureHabits(),
        now: exportTime,
      ),
    );
  });

  test('title and export line', () {
    expect(md, startsWith('# My plan\n\nExported from Perseveo on '));
    expect(md, contains('Format version 1.'));
  });

  test('project, goal, plan, consistent actions and profile answers', () {
    expect(
      md,
      contains(
        '## YouTube channel\n'
        '\n'
        '### Goal: 5 videos\n'
        '\n'
        '- Deadline: 2026-12-24\n'
        '- Status: In progress\n'
        '\n'
        '**Plan** (1 of 2 done)\n'
        '\n'
        '- [x] Script video 1\n'
        '- [ ] Edit video 1 (due 2026-12-03)\n'
        '\n'
        '**Consistent actions**\n'
        '\n'
        '- Publish on Fridays\n'
        '\n'
        '**About this goal**\n'
        '\n'
        '- Kind of goal: Make or write something\n'
        '- What gets in the way: Not enough time, Waiting until it feels '
        'perfect\n'
        '- Note: Evenings are busy\n'
        '- What helps: A timer while I work\n',
      ),
    );
  });

  test('habits for the goal and habits not linked to a goal', () {
    expect(
      md,
      contains(
        '**Habits for this goal**\n'
        '\n'
        '- 🎬 Film b-roll: Mon, Wed · reminder 08:30 · 3 check-ins, last '
        '2026-11-05\n',
      ),
    );
    expect(
      md,
      endsWith(
        '## Habits not linked to a goal\n'
        '\n'
        '- 💧 Drink water: every day · no check-ins yet\n',
      ),
    );
  });

  test('time block with its session log (marks, overrides, focus)', () {
    expect(
      md,
      contains(
        '### Time blocks\n'
        '\n'
        '#### Editing\n'
        '\n'
        '- When: Mon, Wed, Fri, 10:00–13:00\n'
        '- Active: 2026-11-02 to no end date\n'
        '\n'
        'Session log:\n'
        '\n'
        '- 2026-11-04: attended\n'
        '- 2026-11-06: attended; focused 45 min (finished)\n'
        '- 2026-11-09: moved to 2026-11-10 14:00–17:00\n'
        '- 2026-11-11: let go\n',
      ),
    );
  });

  test('nothing deleted shows up', () {
    for (final hidden in [
      'Deleted project',
      'Orphan',
      'Deleted task',
      'Old habit',
      '2026-11-02:',
    ]) {
      expect(md, isNot(contains(hidden)), reason: hidden);
    }
  });

  test('an empty plan says so', () {
    final empty = planExportToMarkdown(
      PlanExport.collect(
        projects: InMemoryProjectRepository(),
        habits: InMemoryHabitRepository(),
        now: exportTime,
      ),
    );
    expect(empty, endsWith('_No projects yet._\n'));
  });
}
