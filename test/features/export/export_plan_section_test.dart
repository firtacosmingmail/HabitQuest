import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_quest/features/export/export_delivery.dart';
import 'package:habit_quest/features/export/plan_export.dart';
import 'package:habit_quest/features/export/plan_exporter.dart';
import 'package:habit_quest/features/projects/data/project_repository.dart';

import '../../helpers/test_app.dart';
import 'export_fixture.dart';

class FakeDelivery implements ExportDelivery {
  FakeDelivery({this.fail = false});

  final bool fail;
  final deliveries = <List<ExportFile>>[];
  Rect? lastOrigin;

  @override
  Future<void> deliver(List<ExportFile> files, {Rect? origin}) async {
    if (fail) throw StateError('share sheet unavailable');
    deliveries.add(files);
    lastOrigin = origin;
  }
}

void main() {
  test('PlanExporter delivers <base>.json then <base>.md', () async {
    final delivery = FakeDelivery();
    final exporter = PlanExporter(
      projects: InMemoryProjectRepository(seed: fixtureProjectRecords()),
      habits: await fixtureHabits(),
      delivery: delivery,
      now: () => exportTime,
    );
    final e = await exporter.export();
    final files = delivery.deliveries.single;
    expect(files.map((f) => f.name), [
      '${e.fileBaseName}.json',
      '${e.fileBaseName}.md',
    ]);
    expect(files.map((f) => f.mimeType), ['application/json', 'text/markdown']);
    final back = PlanExport.parse(utf8.decode(files.first.bytes));
    expect(back.toJson(), e.toJson());
    expect(utf8.decode(files.last.bytes), startsWith('# My plan'));
  });

  group('Settings', () {
    Future<void> pump(WidgetTester tester, FakeDelivery delivery) async {
      tester.view.physicalSize = const Size(420, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpHabitQuestApp(
        tester,
        initialLocation: '/profile/settings',
        projectRepository: InMemoryProjectRepository(
          seed: fixtureProjectRecords(),
        ),
        overrides: [exportDeliveryProvider.overrideWithValue(delivery)],
      );
    }

    testWidgets('"Export my plan" shares the two files', (tester) async {
      final delivery = FakeDelivery();
      await pump(tester, delivery);
      final tile = find.byKey(const ValueKey('settings-export'));
      await tester.scrollUntilVisible(tile, 200);
      expect(find.text('Export my plan'), findsOneWidget);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final files = delivery.deliveries.single;
      expect(files, hasLength(2));
      final json =
          jsonDecode(utf8.decode(files.first.bytes)) as Map<String, dynamic>;
      expect(json['format'], PlanExport.formatName);
      expect((json['projects'] as List).single['name'], 'YouTube channel');
      expect(delivery.lastOrigin, isNotNull);
      expect(find.byKey(const ValueKey('settings-export-error')), findsNothing);
    });

    testWidgets('a failure shows a message', (tester) async {
      await pump(tester, FakeDelivery(fail: true));
      final tile = find.byKey(const ValueKey('settings-export'));
      await tester.scrollUntilVisible(tile, 200);
      await tester.tap(tile);
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey('settings-export-error')),
        findsOneWidget,
      );
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });
  });

  testWidgets('Profile → Settings reaches "Export my plan"', (tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final delivery = FakeDelivery();
    await pumpHabitQuestApp(
      tester,
      initialLocation: '/profile',
      projectRepository: InMemoryProjectRepository(
        seed: fixtureProjectRecords(),
      ),
      overrides: [exportDeliveryProvider.overrideWithValue(delivery)],
    );
    final row = find.byKey(const ValueKey('profile-settings'));
    await tester.scrollUntilVisible(row, 200);
    expect(
      find.descendant(of: row, matching: find.text('Settings')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.textContaining('Export my plan')),
      findsOneWidget,
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('settings-export'));
    await tester.scrollUntilVisible(tile, 200);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(delivery.deliveries.single, hasLength(2));
  });
}
