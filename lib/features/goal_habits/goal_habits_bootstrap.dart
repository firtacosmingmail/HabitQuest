import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../projects/projects_providers.dart';
import 'goal_habits_providers.dart';

/// Starts the [goalHabitsArchiverProvider] ("deleting or finishing a goal
/// archives its habits") when `FeatureFlags.goalHabits` is on. Wraps the
/// app in `main.dart`.
class GoalHabitsBootstrap extends ConsumerStatefulWidget {
  final Widget child;

  const GoalHabitsBootstrap({super.key, required this.child});

  @override
  ConsumerState<GoalHabitsBootstrap> createState() =>
      _GoalHabitsBootstrapState();
}

class _GoalHabitsBootstrapState extends ConsumerState<GoalHabitsBootstrap> {
  @override
  void initState() {
    super.initState();
    if (ref.read(goalHabitsEnabledProvider)) {
      ref
          .read(goalHabitsArchiverProvider)
          .start(ref.read(projectChangesProvider));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
