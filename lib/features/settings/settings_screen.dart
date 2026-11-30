import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/feature_flags.dart';
import '../ads/ad_privacy_settings.dart';
import '../export/ui/export_plan_section.dart';
import '../notifications/notifications_providers.dart';
import '../notifications/scheduler/notification_scheduler.dart';
import '../projects/notifications/project_notification_settings.dart';
import '../projects/notifications/project_notifications_providers.dart';

/// App settings (reached from Profile): the Projects notification toggles,
/// "Export my plan" (docs/EXPORT.md) and, when Google UMP asks for one, the
/// ad privacy choices entry.
/// Stored on this device only; turning one off cancels its pending
/// notifications at once.
///
/// With `FeatureFlags.focusTimer`: the "15 minutes before" toggle and, on
/// Android when "Alarms & reminders" is off, a warning row that opens it
/// (re-checked when the app comes back).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      // Back from the system "Alarms & reminders" screen.
      onResume: () => ref.invalidate(exactAlarmsAllowedProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> _allowExactAlarms() async {
    final scheduler = ref.read(notificationSchedulerProvider);
    if (scheduler is ExactAlarmAccess) {
      await (scheduler as ExactAlarmAccess).requestExactAlarms();
    }
    ref.invalidate(exactAlarmsAllowedProvider);
    // Re-plan so the session reminders use exact alarms right away.
    await ref.read(projectNotificationsControllerProvider).resync();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(projectNotificationSettingsProvider);
    final notifier = ref.read(projectNotificationSettingsProvider.notifier);
    final focusTimer = ref.watch(featureFlagsProvider).focusTimer;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    // The exact-alarm warning: only for the session start and lead
    // reminders, only when one of them is on and the permission is off.
    final sessionReminders =
        settings.workSplits || (focusTimer && settings.workSplitLeads);
    final exactAllowed = focusTimer && sessionReminders
        ? ref.watch(exactAlarmsAllowedProvider).value
        : null;

    Widget toggle({
      required String key,
      required String emoji,
      required String title,
      required String subtitle,
      required bool value,
      required ProjectNotificationSettings Function(bool) apply,
    }) => SwitchListTile(
      key: ValueKey(key),
      secondary: Text(emoji, style: const TextStyle(fontSize: 24)),
      title: Text(title),
      subtitle: Text(subtitle),
      value: value,
      onChanged: (v) => notifier.set(apply(v)),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Project notifications', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            kIsWeb
                ? 'Project notifications only fire in the mobile apps.'
                : 'Gentle reminders for your projects.',
            style: muted,
          ),
          if (kIsWeb) ...[
            const SizedBox(height: 4),
            Text(
              key: const ValueKey('settings-web-note'),
              'In the browser, reminders only fire while a Perseveo tab is '
              'open.',
              style: muted,
            ),
          ],
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                toggle(
                  key: 'settings-work-splits',
                  emoji: '🕒',
                  title: 'Time block starts',
                  subtitle: 'When a session of a project time block begins',
                  value: settings.workSplits,
                  apply: (v) => settings.copyWith(workSplits: v),
                ),
                if (focusTimer)
                  toggle(
                    key: 'settings-work-split-leads',
                    emoji: '🔔',
                    title: '15 minutes before',
                    subtitle: 'A heads-up before each time block session',
                    value: settings.workSplitLeads,
                    apply: (v) => settings.copyWith(workSplitLeads: v),
                  ),
                if (exactAllowed == false)
                  ListTile(
                    key: const ValueKey('settings-exact-alarms-warning'),
                    leading: Icon(
                      Icons.alarm_off_rounded,
                      color: theme.colorScheme.error,
                    ),
                    title: const Text('Time block reminders may be late'),
                    subtitle: const Text(
                      'Allow "Alarms & reminders" so they arrive on time.',
                    ),
                    trailing: TextButton(
                      key: const ValueKey('settings-exact-alarms-allow'),
                      onPressed: _allowExactAlarms,
                      child: const Text('Allow'),
                    ),
                    onTap: _allowExactAlarms,
                  ),
                toggle(
                  key: 'settings-deadlines',
                  emoji: '⏳',
                  title: 'Goal deadlines',
                  subtitle:
                      '3 days before, 1 day before and on the morning '
                      'of a goal\'s deadline',
                  value: settings.deadlines,
                  apply: (v) => settings.copyWith(deadlines: v),
                ),
                toggle(
                  key: 'settings-task-deliveries',
                  emoji: '📦',
                  title: 'Plan task deliveries',
                  subtitle: 'The morning before a goal\'s plan task is due',
                  value: settings.taskDeliveries,
                  apply: (v) => settings.copyWith(taskDeliveries: v),
                ),
              ],
            ),
          ),
          const ExportPlanSection(),
          const AdPrivacySettings(),
        ],
      ),
    );
  }
}
