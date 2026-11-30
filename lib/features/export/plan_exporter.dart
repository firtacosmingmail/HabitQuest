import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/habit_repository.dart';
import '../../domain/providers.dart';
import '../projects/data/project_repository.dart';
import '../projects/projects_providers.dart';
import 'export_delivery.dart';
import 'plan_export.dart';
import 'plan_export_markdown.dart';

/// "Export my plan": collects the plan, renders the JSON and Markdown
/// files and hands both to [delivery].
class PlanExporter {
  PlanExporter({
    required this.projects,
    required this.habits,
    required this.delivery,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final ProjectRepository projects;
  final HabitRepository habits;
  final ExportDelivery delivery;
  final DateTime Function() _now;

  /// The two files of an export: `<base>.json` then `<base>.md`.
  static List<ExportFile> filesFor(PlanExport e) => [
    ExportFile.text(
      '${e.fileBaseName}.json',
      'application/json',
      e.toJsonString(),
    ),
    ExportFile.text(
      '${e.fileBaseName}.md',
      'text/markdown',
      planExportToMarkdown(e),
    ),
  ];

  /// Builds the export from the current data and delivers it. Returns it
  /// (counts for the UI, tests).
  Future<PlanExport> export({Rect? origin}) async {
    final e = PlanExport.collect(
      projects: projects,
      habits: habits,
      now: _now(),
    );
    await delivery.deliver(filesFor(e), origin: origin);
    return e;
  }
}

/// Share sheet on mobile and desktop, a download on the web.
final exportDeliveryProvider = Provider<ExportDelivery>(
  (ref) => kIsWeb
      ? const BrowserDownloadDelivery()
      : const ShareSheetDelivery(),
);

final planExporterProvider = Provider<PlanExporter>(
  (ref) => PlanExporter(
    projects: ref.watch(projectRepositoryProvider),
    habits: ref.watch(habitRepositoryProvider),
    delivery: ref.watch(exportDeliveryProvider),
    now: ref.watch(clockProvider),
  ),
);
