import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';
import 'package:habit_quest/features/projects/domain/project_service.dart';
import 'package:habit_quest/features/projects/models/goal.dart';
import 'package:habit_quest/features/projects/projects_providers.dart';
import 'package:habit_quest/features/projects/ui/goal_editor_screen.dart';
import 'package:habit_quest/features/projects/ui/new_goal_wizard_screen.dart';
import 'package:habit_quest/features/projects/ui/project_details_screen.dart';

import '../../helpers/test_app.dart';
import 'helpers.dart';

/// Wednesday 18 Nov 2026, 09:00.
DateTime clock() => DateTime(2026, 11, 18, 9);

Finder key(String k) => find.byKey(ValueKey(k));

void main() {
  late ProjectService service;

  /// Opens the project p1 "Content business" (no goals), then the wizard
  /// through the "New goal" button. [size] is the logical screen size.
  Future<void> openWizard(
    WidgetTester tester, {
    Size size = const Size(412, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = await pumpHabitQuestApp(
      tester,
      projectRepository: InMemoryProjectRepository(
        seed: ProjectRecords(
          projects: [project('p1', name: 'Content business')],
        ),
      ),
      clock: clock,
      initialLocation: '/projects/p1',
      // The 4-step wizard with consistent actions (goal habits off).
      overrides: [flagsOffOverride],
    );
    service = c.read(projectServiceProvider);
    await tester.tap(key('new-goal-fab'));
    await tester.pumpAndSettle();
    expect(find.byType(NewGoalWizardScreen), findsOneWidget);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  String stepText(WidgetTester tester) =>
      tester.widget<Text>(key('wizard-step-indicator')).data!;

  bool enabled(WidgetTester tester, String k) =>
      tester.widget<ButtonStyleButton>(key(k)).onPressed != null;

  Future<void> enter(WidgetTester tester, Finder f, String text) async {
    await tester.ensureVisible(f);
    await tester.enterText(f, text);
    await tester.pumpAndSettle();
  }

  Future<void> addTask(
    WidgetTester tester,
    String title, {
    String? deliveryDay,
  }) async {
    await tap(tester, key('wizard-add-task'));
    await tester.enterText(key('plan-task-title'), title);
    if (deliveryDay != null) {
      await tester.tap(key('plan-task-pick-date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(deliveryDay));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }
    await tester.tap(key('plan-task-save'));
    await tester.pumpAndSettle();
  }

  Future<void> addAction(WidgetTester tester, String text) async {
    await enter(tester, key('wizard-action-new'), text);
    await tap(tester, key('wizard-add-action'));
  }

  /// Fills step 1 and 2 (deadline "in 1 week" = 25 Nov) and stops on 3/4.
  Future<void> toPlanStep(
    WidgetTester tester, {
    String title = 'Launch',
  }) async {
    await enter(tester, key('wizard-title'), title);
    await tap(tester, key('wizard-next'));
    await tap(tester, key('wizard-deadline-1w'));
    await tap(tester, key('wizard-next'));
    expect(stepText(tester), '3/4');
  }

  group('new goal wizard', () {
    testWidgets('steps 1/4 → 4/4 with validation on title and deadline', (
      tester,
    ) async {
      await openWizard(tester);
      expect(stepText(tester), '1/4');
      expect(key('wizard-back'), findsNothing);
      expect(enabled(tester, 'wizard-next'), isFalse);

      // Whitespace is not a title.
      await enter(tester, key('wizard-title'), '   ');
      expect(enabled(tester, 'wizard-next'), isFalse);
      await enter(tester, key('wizard-title'), '5 videos');
      expect(enabled(tester, 'wizard-next'), isTrue);
      await tap(tester, key('wizard-next'));

      // Deadline: required, nothing picked at first.
      expect(stepText(tester), '2/4');
      expect(find.text('No date picked yet'), findsOneWidget);
      expect(enabled(tester, 'wizard-next'), isFalse);
      await tap(tester, key('wizard-deadline'));
      await tester.tap(find.text('30'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('30 Nov 2026'), findsOneWidget);
      expect(find.text('In 12 days'), findsOneWidget);
      expect(enabled(tester, 'wizard-next'), isTrue);
      await tap(tester, key('wizard-next'));

      // Plan: optional, the button reads "Skip" while empty.
      expect(stepText(tester), '3/4');
      expect(find.text('Skip'), findsOneWidget);
      await addTask(tester, 'Scripts');
      expect(find.text('Skip'), findsNothing);
      expect(find.text('Next'), findsOneWidget);
      await tap(tester, key('wizard-next'));

      expect(stepText(tester), '4/4');
      expect(key('wizard-next'), findsNothing);
      expect(enabled(tester, 'wizard-finish'), isTrue);
      expect(
        tester.widget<Text>(key('wizard-summary')).data,
        '“5 videos” · due 30 Nov 2026 · 1 task',
      );
      // Nothing saved yet.
      expect(service.data.goalsOf('p1'), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('skipping plan and actions creates a bare goal, then opens '
        'its screen', (tester) async {
      await openWizard(tester);
      await toPlanStep(tester, title: 'Bare goal');
      await tap(tester, key('wizard-next')); // Skip
      expect(stepText(tester), '4/4');
      await tap(tester, key('wizard-finish'));

      final g = service.data.goalsOf('p1').single;
      expect(g.title, 'Bare goal');
      expect(g.deadline, DateTime(2026, 11, 25));
      expect(g.status, GoalStatus.notStarted);
      expect(service.data.planTasksOf(g.id), isEmpty);
      expect(service.data.consistentActionsOf(g.id), isEmpty);
      expect(find.byType(NewGoalWizardScreen), findsNothing);
      expect(
        tester.widget<GoalEditorScreen>(find.byType(GoalEditorScreen)).goalId,
        g.id,
      );
      // The wizard was replaced: back goes to the project.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ProjectDetailsScreen), findsOneWidget);
      expect(find.text('Bare goal'), findsOneWidget);
    });

    testWidgets('Back keeps everything that was entered', (tester) async {
      await openWizard(tester);
      await toPlanStep(tester, title: 'Keep me');
      await addTask(tester, 'Mic');
      await tap(tester, key('wizard-next'));
      await addAction(tester, 'Record daily');
      await enter(tester, key('wizard-action-new'), 'half typed');

      await tap(tester, key('wizard-back'));
      expect(stepText(tester), '3/4');
      expect(find.text('Mic'), findsOneWidget);
      await tap(tester, key('wizard-back'));
      expect(stepText(tester), '2/4');
      expect(find.text('25 Nov 2026'), findsOneWidget);
      expect(enabled(tester, 'wizard-next'), isTrue);
      await tap(tester, key('wizard-back'));
      expect(stepText(tester), '1/4');
      expect(
        tester.widget<TextField>(key('wizard-title')).controller!.text,
        'Keep me',
      );

      // The system back on a later step goes to the previous step too.
      await tap(tester, key('wizard-next'));
      await tap(tester, key('wizard-next'));
      expect(stepText(tester), '3/4');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(stepText(tester), '2/4');
      await tap(tester, key('wizard-next'));
      await tap(tester, key('wizard-next'));

      expect(stepText(tester), '4/4');
      expect(find.text('Record daily'), findsOneWidget);
      expect(find.text('half typed'), findsOneWidget);
      expect(service.data.goalsOf('p1'), isEmpty);
    });

    testWidgets('leaving mid-way asks to discard; nothing is saved', (
      tester,
    ) async {
      await openWizard(tester);
      await toPlanStep(tester);

      // Cancel stays where it was.
      await tap(tester, key('wizard-close'));
      expect(find.text('Discard this goal?'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(find.byType(NewGoalWizardScreen), findsOneWidget);
      expect(stepText(tester), '3/4');

      // System back on step 1 with data asks too.
      await tap(tester, key('wizard-back'));
      await tap(tester, key('wizard-back'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard this goal?'), findsOneWidget);
      await tap(tester, key('confirm-dialog-ok'));
      expect(find.byType(NewGoalWizardScreen), findsNothing);
      expect(find.byType(ProjectDetailsScreen), findsOneWidget);
      expect(service.data.goalsOf('p1'), isEmpty);

      // Nothing entered: closes without asking.
      await tap(tester, key('new-goal-fab'));
      await tap(tester, key('wizard-close'));
      expect(find.text('Discard this goal?'), findsNothing);
      expect(find.byType(ProjectDetailsScreen), findsOneWidget);
    });

    testWidgets('Finish creates the goal with its tasks and actions', (
      tester,
    ) async {
      await openWizard(tester);
      await toPlanStep(tester, title: '5 videos');

      // Tasks: add, edit (title + date), remove.
      await addTask(tester, '5 scripts', deliveryDay: '20');
      await addTask(tester, '5 recordings');
      await addTask(tester, 'Oops');
      expect(find.text('Deliver by 20 Nov 2026'), findsOneWidget);
      await tap(tester, find.text('5 recordings'));
      expect(find.text('Edit task'), findsOneWidget);
      await tester.enterText(key('plan-task-title'), '5 takes');
      await tester.tap(key('plan-task-pick-date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('22'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(key('plan-task-save'));
      await tester.pumpAndSettle();
      final oops = find.ancestor(
        of: find.text('Oops'),
        matching: find.byType(Card),
      );
      await tap(
        tester,
        find.descendant(of: oops, matching: find.byIcon(Icons.close_rounded)),
      );
      expect(find.text('Oops'), findsNothing);
      await tap(tester, key('wizard-next'));

      // Actions: add, edit in place, reorder, delete; a typed but not
      // added text is kept too.
      expect(enabled(tester, 'wizard-finish'), isTrue);
      await addAction(tester, 'Post one short');
      await addAction(tester, 'Reply to fans');
      await addAction(tester, 'Delete me');
      final fields = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.key as ValueKey<String>?)?.value.startsWith(
                  'wizard-action-field-',
                ) ==
                true,
      );
      expect(fields, findsNWidgets(3));
      await enter(tester, fields.at(0), 'Post one short a day');

      String idOf(String text) {
        final field = tester
            .widgetList<TextField>(fields)
            .firstWhere((f) => f.controller!.text == text);
        return (field.key! as ValueKey<String>).value.replaceFirst(
          'wizard-action-field-',
          '',
        );
      }

      await tap(tester, key('wizard-action-delete-${idOf('Delete me')}'));
      expect(fields, findsNWidgets(2));

      // Drag "Reply to fans" above the first one.
      final handle = key('wizard-action-handle-${idOf('Reply to fans')}');
      await tester.ensureVisible(handle);
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, -40));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -80));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        tester.widgetList<TextField>(fields).map((f) => f.controller!.text),
        ['Reply to fans', 'Post one short a day'],
      );
      await enter(tester, key('wizard-action-new'), 'Thumbnail Fridays');

      await tap(tester, key('wizard-finish'));

      final g = service.data.goalsOf('p1').single;
      expect(g.title, '5 videos');
      expect(g.deadline, DateTime(2026, 11, 25));
      expect(g.status, GoalStatus.notStarted);
      final tasks = service.data.planTasksOf(g.id);
      expect(tasks.map((t) => (t.title, t.deliveryDate, t.done)), [
        ('5 scripts', DateTime(2026, 11, 20), false),
        ('5 takes', DateTime(2026, 11, 22), false),
      ]);
      expect(service.data.consistentActionsOf(g.id).map((a) => a.text), [
        'Reply to fans',
        'Post one short a day',
        'Thumbnail Fridays',
      ]);
      // The goal's screen shows what was created.
      expect(find.byType(GoalEditorScreen), findsOneWidget);
      expect(find.text('5 takes'), findsOneWidget);
      expect(find.text('Thumbnail Fridays'), findsOneWidget);
    });

    testWidgets('fits a small phone (320×568) on every step', (tester) async {
      await openWizard(tester, size: const Size(320, 568));
      await toPlanStep(tester);
      await addTask(tester, 'A rather long task title that has to wrap');
      await tap(tester, key('wizard-next'));
      await addAction(tester, 'Something to keep doing every single day');
      expect(stepText(tester), '4/4');
      expect(tester.takeException(), isNull);
      await tap(tester, key('wizard-finish'));
      expect(service.data.goalsOf('p1'), hasLength(1));
    });
    testWidgets('Back shows its "Back" label, as tall as Next / Create goal, '
        'in light and dark', (tester) async {
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      for (final brightness in [Brightness.light, Brightness.dark]) {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        await openWizard(tester, size: const Size(360, 780));
        expect(
          Theme.of(tester.element(key('wizard-next'))).brightness,
          brightness,
        );
        await toPlanStep(tester);
        // The label is visible (not ellipsized away) on a narrow phone.
        final back = find.descendant(
          of: key('wizard-back'),
          matching: find.text('Back'),
        );
        expect(back, findsOneWidget);
        final label = tester.renderObject<RenderParagraph>(back);
        expect(label.didExceedMaxLines, isFalse, reason: '$brightness');
        expect(
          tester.getSize(key('wizard-back')).height,
          tester.getSize(key('wizard-next')).height,
        );
        await tap(tester, key('wizard-next'));
        expect(
          tester.getSize(key('wizard-back')).height,
          tester.getSize(key('wizard-finish')).height,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the app bar shows the typed name live, and "New goal" when '
        'the title is cleared', (tester) async {
      await openWizard(tester);
      String appTitle() => tester.widget<Text>(key('wizard-app-title')).data!;
      expect(appTitle(), 'New goal');
      await enter(tester, key('wizard-title'), '  5 videos  ');
      expect(appTitle(), '5 videos');
      final t = tester.widget<Text>(key('wizard-app-title'));
      expect(t.maxLines, 1);
      expect(t.overflow, TextOverflow.ellipsis);
      await enter(tester, key('wizard-title'), '   ');
      expect(appTitle(), 'New goal');
      await enter(tester, key('wizard-title'), 'Launch the channel');
      // Kept on every step.
      await tap(tester, key('wizard-next'));
      expect(appTitle(), 'Launch the channel');
      await tap(tester, key('wizard-deadline-1w'));
      await tap(tester, key('wizard-next'));
      expect(appTitle(), 'Launch the channel');
      await tap(tester, key('wizard-next'));
      expect(appTitle(), 'Launch the channel');
      // Back to step 1 and clear it: "New goal" again.
      for (var i = 0; i < 3; i++) {
        await tap(tester, key('wizard-back'));
      }
      await enter(tester, key('wizard-title'), '');
      expect(appTitle(), 'New goal');
    });

    testWidgets('Enter on step 4 adds the action, clears the field and '
        'keeps focus', (tester) async {
      await openWizard(tester);
      await toPlanStep(tester);
      await tap(tester, key('wizard-next'));
      expect(stepText(tester), '4/4');

      final field = key('wizard-action-new');
      await tester.tap(field);
      await tester.pumpAndSettle();
      for (final text in [
        'Post one short a day',
        'Edit on Sundays',
        'Plan Mondays',
      ]) {
        await tester.enterText(field, text);
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        final editable = tester.widget<EditableText>(
          find.descendant(of: field, matching: find.byType(EditableText)),
        );
        expect(editable.controller.text, isEmpty);
        expect(editable.focusNode.hasFocus, isTrue);
        // The keyboard connection stays open.
        expect(tester.testTextInput.isVisible, isTrue);
        expect(tester.testTextInput.hasAnyClients, isTrue);
      }
      expect(find.text('Post one short a day'), findsOneWidget);
      expect(find.text('Edit on Sundays'), findsOneWidget);
      expect(find.text('Plan Mondays'), findsOneWidget);

      await tap(tester, key('wizard-finish'));
      final g = service.data.goalsOf('p1').single;
      expect(service.data.consistentActionsOf(g.id).map((a) => a.text), [
        'Post one short a day',
        'Edit on Sundays',
        'Plan Mondays',
      ]);
    });
  });
}
