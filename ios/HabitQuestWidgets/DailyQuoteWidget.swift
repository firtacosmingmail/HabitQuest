import SwiftUI
import WidgetKit

/// "Daily quote": RETIRED. Quotes are no longer part of Perseveo's first-run
/// path. The widget stays in the bundle so one already on a Home or Lock
/// Screen keeps rendering (WidgetKit drops placed widgets whose kind
/// disappears): a static card that says it is retired and opens the app
/// (`perseveo://open`, the Today tab). WidgetKit has no way to hide a kind
/// from the gallery, so its name and description say it is retired.
struct DailyQuoteWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: WidgetConstants.dailyQuoteKind, provider: SnapshotProvider()) {
      _ in
      RetiredQuoteView()
    }
    .configurationDisplayName("Daily quote (retired)")
    .description("No longer updated. You can remove it.")
    .supportedFamilies(Self.families)
  }

  private static var families: [WidgetFamily] {
    if #available(iOSApplicationExtension 16.0, *) {
      return [.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline]
    }
    return [.systemSmall, .systemMedium]
  }
}

struct RetiredQuoteView: View {
  @Environment(\.widgetFamily) private var family

  var body: some View {
    content
      .widgetURL(WidgetConstants.openURL)
      .widgetBackground(background)
  }

  @ViewBuilder
  private var content: some View {
    if isAccessory {
      Text("Open Perseveo")
    } else {
      OpenAppPrompt(
        title: "Daily quote",
        message: "This widget is retired. Touch and hold it to remove it.")
    }
  }

  @ViewBuilder
  private var background: some View {
    if isAccessory {
      Color.clear
    } else {
      LinearGradient(
        colors: [WidgetPalette.brand.opacity(0.18), WidgetPalette.background],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    }
  }

  private var isAccessory: Bool {
    if #available(iOSApplicationExtension 16.0, *) {
      return family == .accessoryRectangular || family == .accessoryInline
    }
    return false
  }
}
