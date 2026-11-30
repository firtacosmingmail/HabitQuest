import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../plan_exporter.dart';

/// The Settings "Your data" section with the "Export my plan" row.
class ExportPlanSection extends ConsumerStatefulWidget {
  const ExportPlanSection({super.key});

  @override
  ConsumerState<ExportPlanSection> createState() => _ExportPlanSectionState();
}

class _ExportPlanSectionState extends ConsumerState<ExportPlanSection> {
  bool _busy = false;

  Future<void> _export(BuildContext tileContext) async {
    if (_busy) return;
    final box = tileContext.findRenderObject() as RenderBox?;
    final origin = box == null || !box.hasSize
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await ref.read(planExporterProvider).export(origin: origin);
      if (kIsWeb) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Your plan was downloaded.')),
        );
      }
    } catch (e, st) {
      debugPrint('Export failed: $e\n$st');
      messenger.showSnackBar(
        const SnackBar(
          key: ValueKey('settings-export-error'),
          content: Text('Could not export your plan. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Text('Your data', style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          child: Builder(
            builder: (tileContext) => ListTile(
              key: const ValueKey('settings-export'),
              leading: const Text('📤', style: TextStyle(fontSize: 24)),
              title: const Text('Export my plan'),
              subtitle: Text(
                kIsWeb
                    ? 'Downloads a JSON file and a readable Markdown copy'
                    : 'A JSON file and a readable Markdown copy, through the '
                          'share sheet',
              ),
              trailing: _busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.ios_share_rounded),
              enabled: !_busy,
              onTap: () => _export(tileContext),
            ),
          ),
        ),
      ],
    );
  }
}
