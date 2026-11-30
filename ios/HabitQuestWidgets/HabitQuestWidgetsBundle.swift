import SwiftUI
import WidgetKit

/// The Perseveo widget extension's entry point. Every widget reads a
/// snapshot the app's widget bridge writes into the App Group
/// (docs/WIDGETS.md).
///
/// The deployment target is iOS 15, but the Work split widget's Edit menu
/// (an AppIntent configuration) needs iOS 17. A `WidgetBundleBuilder` only
/// supports `if #available` without an `else`, so the split happens here:
/// iOS 17+ runs `HabitQuestWidgetsBundle` (configurable Work split), older
/// systems run `HabitQuestWidgetsLegacyBundle` (static Work split). Both use
/// the same kind, `WorkSplitWidget`, so the app's `reloadTimelines(ofKind:)`
/// reaches either one, and only one bundle is ever active on a device.
@main
struct HabitQuestWidgetsMain {
  @MainActor
  static func main() {
    if #available(iOSApplicationExtension 17.0, *) {
      HabitQuestWidgetsBundle.main()
    } else {
      HabitQuestWidgetsLegacyBundle.main()
    }
  }
}

/// iOS 17 and later.
@available(iOSApplicationExtension 17.0, *)
struct HabitQuestWidgetsBundle: WidgetBundle {
  var body: some Widget {
    TodayHabitsWidget()
    DailyQuoteWidget()
    WorkSplitWidget()
    FocusWidget()
  }
}

/// iOS 15 and 16.
struct HabitQuestWidgetsLegacyBundle: WidgetBundle {
  var body: some Widget {
    TodayHabitsWidget()
    DailyQuoteWidget()
    WorkSplitStaticWidget()
    FocusWidget()
  }
}
