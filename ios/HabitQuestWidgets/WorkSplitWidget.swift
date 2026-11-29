import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Configuration (iOS 17+)

/// The display choice offered in the widget's Edit menu.
@available(iOS 17.0, *)
enum WorkSplitDisplayOption: String, AppEnum {
  case today
  case week
  case month

  static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Display")
  static let caseDisplayRepresentations: [WorkSplitDisplayOption: DisplayRepresentation] = [
    .today: "Today",
    .week: "Week",
    .month: "Month",
  ]

  var display: WorkSplitDisplay {
    switch self {
    case .today: return .today
    case .week: return .week
    case .month: return .month
    }
  }
}

@available(iOS 17.0, *)
struct WorkSplitConfigurationIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "Work split"
  static let description = IntentDescription("Choose what the Work split widget shows.")

  @Parameter(title: "Display", default: .today)
  var display: WorkSplitDisplayOption

  init() {}

  init(display: WorkSplitDisplayOption) {
    self.display = display
  }
}

@available(iOS 17.0, *)
struct WorkSplitIntentProvider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> WorkSplitEntry {
    WorkSplitTimeline.placeholder(display: .today)
  }

  func snapshot(for configuration: WorkSplitConfigurationIntent, in context: Context) async
    -> WorkSplitEntry
  {
    WorkSplitTimeline.snapshotEntry(
      display: configuration.display.display, isPreview: context.isPreview)
  }

  func timeline(for configuration: WorkSplitConfigurationIntent, in context: Context) async
    -> Timeline<WorkSplitEntry>
  {
    WorkSplitTimeline.timeline(display: configuration.display.display)
  }
}

/// "Work split" on iOS 17+: one widget, the display (Today, Week, Month)
/// chosen per widget in its Edit menu.
@available(iOS 17.0, *)
struct WorkSplitWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: WorkSplitConstants.kind, intent: WorkSplitConfigurationIntent.self,
      provider: WorkSplitIntentProvider()
    ) { entry in
      WorkSplitView(entry: entry)
    }
    .configurationDisplayName("Work split")
    .description("Your project time blocks and deadlines: today, this week or this month.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
  }
}

// MARK: - Fallback below iOS 17

/// Below iOS 17 there is no AppIntent configuration (and the deployment
/// target is iOS 15), so the same `kind` is a static widget: Today in small
/// and medium (and on the lock screen from iOS 16), Month in large.
struct WorkSplitStaticProvider: TimelineProvider {
  func placeholder(in context: Context) -> WorkSplitEntry {
    WorkSplitTimeline.placeholder(display: .today)
  }

  func getSnapshot(in context: Context, completion: @escaping (WorkSplitEntry) -> Void) {
    completion(
      WorkSplitTimeline.snapshotEntry(display: Self.display(for: context.family),
        isPreview: context.isPreview))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<WorkSplitEntry>) -> Void) {
    completion(WorkSplitTimeline.timeline(display: Self.display(for: context.family)))
  }

  static func display(for family: WidgetFamily) -> WorkSplitDisplay {
    family == .systemLarge ? .month : .today
  }
}

struct WorkSplitStaticWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: WorkSplitConstants.kind, provider: WorkSplitStaticProvider()) {
      entry in
      WorkSplitView(entry: entry)
    }
    .configurationDisplayName("Work split")
    .description("Your project time blocks and deadlines for today (this month when large).")
    .supportedFamilies(Self.families)
  }

  private static var families: [WidgetFamily] {
    var families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
    if #available(iOSApplicationExtension 16.0, *) {
      families.append(.accessoryRectangular)
    }
    return families
  }
}

// MARK: - Views

struct WorkSplitView: View {
  @Environment(\.widgetFamily) private var family
  let entry: WorkSplitEntry

  private var display: WorkSplitDisplay { entry.display.effective(for: family) }
  private var content: WorkSplitContent { entry.content }

  var body: some View {
    let status = content.status(for: display)
    if isAccessory {
      WorkSplitLockScreenView(content: content, status: status)
        .widgetURL(status == .ok ? WorkSplitConstants.dayURL(content.todayKey) : WidgetConstants.openURL)
        .workSplitAccessoryBackground()
    } else {
      Group {
        switch status {
        case .signedOut:
          OpenAppPrompt(title: "Open Perseveo", message: "Sign in to see your work split.")
        case .stale:
          OpenAppPrompt(title: "Open Perseveo", message: "Open the app to update your work split.")
        case .ok:
          switch display {
          case .today: WorkSplitTodayView(content: content, family: family)
          case .week: WorkSplitWeekView(content: content, family: family)
          case .month: WorkSplitMonthView(content: content)
          }
        }
      }
      .widgetURL(status == .ok ? WorkSplitConstants.dayURL(content.todayKey) : WidgetConstants.openURL)
      .widgetBackground(WorkSplitPalette.background)
    }
  }

  private var isAccessory: Bool {
    switch family {
    case .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge: return false
    default: return true
    }
  }
}

/// The title row: what is shown and when (the whole widget opens the Work
/// split view on today through `widgetURL`).
private struct WorkSplitHeader: View {
  let title: String
  let subtitle: String

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      Text(title)
        .font(.headline)
        .foregroundStyle(WorkSplitPalette.brand)
        .lineLimit(1)
      Spacer(minLength: 4)
      Text(subtitle)
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
  }
}

// MARK: Today

struct WorkSplitTodayView: View {
  let content: WorkSplitContent
  let family: WidgetFamily

  private var compact: Bool { family == .systemSmall }

  var body: some View {
    let day = content.day(content.todayKey)
    let nowMinutes = WorkSplitCalendar.minutesOfDay(content.now)
    let deadlineRows = day.hasDeadlines ? 1 : 0
    let maxSessions = 3 - deadlineRows
    let shown = Array(day.sessions.prefix(maxSessions))
    let hidden = day.sessionCount - shown.count

    return VStack(alignment: .leading, spacing: compact ? 5 : 6) {
      WorkSplitHeader(
        title: "Today",
        subtitle: WorkSplitCalendar.format(content.now, compact ? "EEEd" : "EEEEdMMM"))
      if day.sessionCount == 0 {
        Spacer(minLength: 0)
        Text("No time blocks today")
          .font(compact ? .caption : .subheadline)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: compact ? .leading : .center)
        Spacer(minLength: 0)
      } else {
        ForEach(Array(shown.enumerated()), id: \.offset) { _, session in
          sessionRow(session, nowMinutes: nowMinutes)
        }
        Spacer(minLength: 0)
      }
      if day.hasDeadlines {
        DeadlineLine(day: day, compact: compact)
      }
      if hidden > 0 {
        Text("+\(hidden) more")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  @ViewBuilder
  private func sessionRow(_ session: WorkSplitSnapshot.Session, nowMinutes: Int) -> some View {
    let row = WorkSplitSessionRow(
      session: session,
      title: content.snapshot?.title(for: session)
        ?? WorkSplitSessionTitle(projectName: nil, label: session.label),
      tint: content.snapshot?.tint(forProject: session.projectId)
        ?? WorkSplitPalette.brand,
      compact: compact, nowMinutes: nowMinutes)
    // Small widgets have a single tap target (the whole widget).
    if compact {
      row
    } else {
      Link(destination: WorkSplitConstants.projectURL(session.projectId)) { row }
    }
  }
}

struct WorkSplitSessionRow: View {
  let session: WorkSplitSnapshot.Session
  /// Project name (main line) and the block's own label when it differs.
  let title: WorkSplitSessionTitle
  let tint: Color
  let compact: Bool
  let nowMinutes: Int

  private var isPast: Bool { session.endMinutes <= nowMinutes }
  private var isNow: Bool { session.startMinutes <= nowMinutes && nowMinutes < session.endMinutes }

  var body: some View {
    HStack(spacing: compact ? 5 : 8) {
      RoundedRectangle(cornerRadius: 2)
        .fill(tint)
        .frame(width: 4, height: compact ? 22 : 26)
      if compact {
        // Small: the start time over "Project · label".
        VStack(alignment: .leading, spacing: 0) {
          timeText(session.start)
          Text(title.inline)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
        }
      } else {
        // "Project ······ 09:00–10:30" over the block's own label (when it differs).
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: 6) {
            Text(title.project)
              .font(.subheadline.weight(.semibold))
              .lineLimit(1)
            Spacer(minLength: 0)
            timeText("\(session.start)–\(session.end)")
          }
          if let detail = title.detail {
            Text(detail)
              .font(.caption)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
        }
      }
      Spacer(minLength: 2)
      if session.attended {
        Image(systemName: "checkmark.circle.fill")
          .font(compact ? .caption : .body)
          .foregroundStyle(WorkSplitPalette.attended)
          .accessibilityLabel("Attended")
      }
    }
    .opacity(isPast && !session.attended ? 0.55 : 1)
  }

  private func timeText(_ text: String) -> some View {
    Text(text)
      .font(.caption2.weight(isNow ? .bold : .regular))
      .monospacedDigit()
      .foregroundStyle(isNow ? tint : Color.secondary)
      .lineLimit(1)
  }
}

/// "⚑ Ship v1 +1": the day's goal deadlines on one line.
struct DeadlineLine: View {
  let day: WorkSplitSnapshot.Day
  let compact: Bool

  var body: some View {
    let first = day.deadlines.first
    let more = day.deadlineCount - (first == nil ? 0 : 1)
    HStack(spacing: 4) {
      Image(systemName: first?.done == true ? "flag.checkered" : "flag.fill")
        .font(.caption2)
        .foregroundStyle(WorkSplitPalette.deadline)
      Text(first?.title ?? "Deadline")
        .font(.caption2.weight(.semibold))
        .strikethrough(first?.done == true, color: .secondary)
        .lineLimit(1)
      if more > 0 {
        Text("+\(more)")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

// MARK: Week

struct WorkSplitWeekView: View {
  let content: WorkSplitContent
  let family: WidgetFamily

  var body: some View {
    let days = WorkSplitCalendar.week(of: content.now)
    let window = Self.window(for: days.map { content.day(WorkSplitCalendar.key($0)) })
    let large = family == .systemLarge
    return VStack(alignment: .leading, spacing: 6) {
      WorkSplitHeader(title: "Week", subtitle: Self.rangeLabel(days))
      HStack(alignment: .top, spacing: large ? 4 : 3) {
        if large { HourAxis(window: window) }
        ForEach(days, id: \.self) { date in
          let key = WorkSplitCalendar.key(date)
          Link(destination: WorkSplitConstants.dayURL(key)) {
            WeekColumn(
              date: date, day: content.day(key), isToday: key == content.todayKey,
              window: window, snapshot: content.snapshot, large: large)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  /// The visible hours: 08:00–18:00 widened to whole hours around the
  /// week's sessions.
  static func window(for days: [WorkSplitSnapshot.Day]) -> ClosedRange<Int> {
    let sessions = days.flatMap(\.sessions)
    let earliest = min(sessions.map(\.startMinutes).min() ?? 8 * 60, 8 * 60)
    let latest = max(sessions.map(\.endMinutes).max() ?? 18 * 60, 18 * 60)
    let start = (earliest / 60) * 60
    let end = min(((latest + 59) / 60) * 60, 24 * 60)
    return start...max(end, start + 60)
  }

  static func rangeLabel(_ days: [Date]) -> String {
    guard let first = days.first, let last = days.last else { return "" }
    return "\(WorkSplitCalendar.format(first, "dMMM")) – \(WorkSplitCalendar.format(last, "dMMM"))"
  }
}

private struct HourAxis: View {
  let window: ClosedRange<Int>

  var body: some View {
    VStack(alignment: .trailing, spacing: 0) {
      // Same height as a column's day label.
      Text(" ").font(.caption2).padding(.bottom, 20)
      GeometryReader { geo in
        let span = CGFloat(window.upperBound - window.lowerBound)
        ForEach(Array(stride(from: window.lowerBound, through: window.upperBound, by: 180)), id: \.self) {
          minutes in
          Text(String(format: "%02d", minutes / 60))
            .font(.system(size: 8).monospacedDigit())
            .foregroundStyle(.secondary)
            .position(
              x: geo.size.width / 2,
              y: geo.size.height * CGFloat(minutes - window.lowerBound) / span)
        }
      }
      .frame(width: 14)
    }
  }
}

private struct WeekColumn: View {
  let date: Date
  let day: WorkSplitSnapshot.Day
  let isToday: Bool
  let window: ClosedRange<Int>
  let snapshot: WorkSplitSnapshot?
  let large: Bool

  /// Block label metrics: 10 pt text, one line (≈ 12 pt) plus 1 pt padding
  /// each side; under 3 characters wide (≈ 18 pt) the block stays colour-only.
  static let labelFontSize: CGFloat = 10
  static let minLabelHeight: CGFloat = 14
  static let minLabelWidth: CGFloat = 18

  var body: some View {
    VStack(spacing: 2) {
      Text(WorkSplitCalendar.format(date, "EEEEE"))
        .font(.caption2.weight(.semibold))
        .foregroundStyle(isToday ? WorkSplitPalette.brand : Color.secondary)
      Text("\(WorkSplitCalendar.dayNumber(date))")
        .font(.caption2.weight(isToday ? .bold : .regular))
        .monospacedDigit()
        .foregroundStyle(isToday ? Color.white : Color.primary)
        .frame(width: 18, height: 18)
        .background(Circle().fill(isToday ? WorkSplitPalette.brand : Color.clear))
      GeometryReader { geo in
        let span = CGFloat(window.upperBound - window.lowerBound)
        ZStack(alignment: .top) {
          RoundedRectangle(cornerRadius: 4)
            .fill(isToday ? WorkSplitPalette.brand.opacity(0.10) : WorkSplitPalette.surface)
          ForEach(Array(day.sessions.enumerated()), id: \.offset) { _, session in
            let top = geo.size.height * CGFloat(session.startMinutes - window.lowerBound) / span
            let height = geo.size.height * CGFloat(session.endMinutes - session.startMinutes) / span
            let width = max(geo.size.width - 4, 2)
            RoundedRectangle(cornerRadius: 2)
              .fill(snapshot?.tint(forProject: session.projectId) ?? WorkSplitPalette.brand)
              .opacity(session.attended ? 1 : 0.8)
              .overlay(alignment: .topLeading) {
                // The project name when a readable 10 pt line fits, else colour-only.
                if height >= Self.minLabelHeight, width >= Self.minLabelWidth,
                  let name = snapshot?.title(for: session).project, !name.isEmpty
                {
                  Text(name)
                    .font(.system(size: Self.labelFontSize, weight: .medium))
                    .foregroundStyle(
                      snapshot?.textColor(onProject: session.projectId) ?? Color.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 1)
                }
              }
              .frame(width: width, height: max(height, 3))
              .clipped()
              .offset(y: max(top, 0))
          }
          if day.hasDeadlines {
            Image(systemName: "flag.fill")
              .font(.system(size: 8))
              .foregroundStyle(WorkSplitPalette.deadline)
              .frame(maxWidth: .infinity, alignment: .topTrailing)
              .padding(2)
          }
        }
        .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
      }
      if day.hiddenSessions > 0 {
        Text("+\(day.hiddenSessions)")
          .font(.system(size: 9))
          .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityText)
  }

  private var accessibilityText: String {
    var text = "\(WorkSplitCalendar.format(date, "EEEEdMMMM")): \(day.sessionCount) time blocks"
    if day.hasDeadlines { text += ", \(day.deadlineCount) deadlines" }
    return text
  }
}

// MARK: Month

struct WorkSplitMonthView: View {
  let content: WorkSplitContent

  private static let maxDots = 3

  var body: some View {
    let grid = WorkSplitCalendar.monthGrid(of: content.now)
    let rows = stride(from: 0, to: grid.count, by: 7).map { Array(grid[$0..<min($0 + 7, grid.count)]) }
    return VStack(spacing: 2) {
      WorkSplitHeader(title: "Month", subtitle: WorkSplitCalendar.format(content.now, "MMMMy"))
      HStack(spacing: 2) {
        ForEach(Array(rows.first ?? []), id: \.self) { date in
          Text(WorkSplitCalendar.format(date, "EEEEE"))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
        }
      }
      ForEach(Array(rows.enumerated()), id: \.offset) { _, week in
        HStack(spacing: 2) {
          ForEach(week, id: \.self) { date in
            let key = WorkSplitCalendar.key(date)
            Link(destination: WorkSplitConstants.dayURL(key)) {
              MonthCell(
                date: date, day: content.day(key), isToday: key == content.todayKey,
                inMonth: WorkSplitCalendar.isSameMonth(date, content.now),
                snapshot: content.snapshot, maxDots: Self.maxDots)
            }
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }
}

private struct MonthCell: View {
  let date: Date
  let day: WorkSplitSnapshot.Day
  let isToday: Bool
  let inMonth: Bool
  let snapshot: WorkSplitSnapshot?
  let maxDots: Int

  var body: some View {
    let dots = Array(day.sessions.prefix(maxDots))
    let more = day.sessionCount - dots.count
    VStack(spacing: 2) {
      Text("\(WorkSplitCalendar.dayNumber(date))")
        .font(.caption2.weight(isToday ? .bold : .regular))
        .monospacedDigit()
        .foregroundStyle(isToday ? Color.white : (inMonth ? Color.primary : Color.secondary))
        .frame(width: 18, height: 18)
        .background(Circle().fill(isToday ? WorkSplitPalette.brand : Color.clear))
      HStack(spacing: 2) {
        ForEach(Array(dots.enumerated()), id: \.offset) { _, session in
          Circle()
            .fill(snapshot?.tint(forProject: session.projectId) ?? WorkSplitPalette.brand)
            .frame(width: 5, height: 5)
        }
      }
      .frame(height: 5)
      Text(more > 0 ? "+\(more)" : " ")
        .font(.system(size: 8))
        .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(
      RoundedRectangle(cornerRadius: 6)
        .fill(isToday ? WorkSplitPalette.brand.opacity(0.12) : Color.clear))
    .overlay(alignment: .topTrailing) {
      if day.hasDeadlines {
        // Outlined when every deadline that day is done.
        let allDone = day.deadlineCount == day.deadlines.count && day.deadlines.allSatisfy(\.done)
        Image(systemName: allDone ? "flag" : "flag.fill")
          .font(.system(size: 7))
          .foregroundStyle(WorkSplitPalette.deadline)
          .padding(1)
      }
    }
    .opacity(inMonth ? 1 : 0.5)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityText)
  }

  private var accessibilityText: String {
    var text = "\(WorkSplitCalendar.format(date, "EEEEdMMMM")): \(day.sessionCount) time blocks"
    if day.hasDeadlines { text += ", \(day.deadlineCount) deadlines" }
    if isToday { text = "Today, " + text }
    return text
  }
}

// MARK: Lock screen

/// `accessoryRectangular`: the current or next block today, then the one
/// after it (or the empty state).
struct WorkSplitLockScreenView: View {
  let content: WorkSplitContent
  let status: WorkSplitContent.Status

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      switch status {
      case .signedOut, .stale:
        Text("Work split").font(.headline)
        Text("Open Perseveo").font(.caption)
      case .ok:
        let day = content.day(content.todayKey)
        let nowMinutes = WorkSplitCalendar.minutesOfDay(content.now)
        let upcoming = day.sessions.filter { $0.endMinutes > nowMinutes }
        HStack(spacing: 4) {
          Image(systemName: "calendar")
          Text(day.sessionCount == 0 ? "Today" : "Today · \(day.sessionCount)")
          if day.hasDeadlines {
            Image(systemName: "flag.fill")
          }
        }
        .font(.headline)
        if day.sessionCount == 0 {
          Text("No time blocks today").font(.caption)
        } else if upcoming.isEmpty {
          Text("Done for today").font(.caption)
        } else {
          ForEach(Array(upcoming.prefix(2).enumerated()), id: \.offset) { _, session in
            HStack(spacing: 4) {
              Text(session.start).monospacedDigit()
              Text(content.snapshot?.title(for: session).inline ?? session.label).lineLimit(1)
              if session.attended { Image(systemName: "checkmark") }
            }
            .font(.caption)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

extension View {
  /// Lock-screen widgets: the required (clear) container background on
  /// iOS 17+, nothing below (no padding: the system lays them out).
  @ViewBuilder
  func workSplitAccessoryBackground() -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      containerBackground(for: .widget) { Color.clear }
    } else {
      self
    }
  }
}
