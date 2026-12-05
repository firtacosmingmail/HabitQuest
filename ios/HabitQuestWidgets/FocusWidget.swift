import SwiftUI
import WidgetKit

// MARK: - Snapshot (`focus` object of hq_widget_snapshot, docs/WIDGETS.md)

enum FocusWidgetConstants {
  static let kind = "FocusWidget"
  static let focusURL = URL(string: "perseveo://focus")!
}

/// The `focus` object. Every field is optional so a newer app never breaks
/// an older widget; a snapshot without it (older app) shows the empty state.
struct FocusSnapshot: Decodable {
  struct Session: Decodable, Hashable {
    let label: String?
    let project: String?
    let color: Int64?
    let startedAt: Date?
    let plannedEnd: Date
    let paused: Bool?
    let pausedAt: Date?
    let remainingSeconds: Int?
    // Snapshot v3 (work / break phases); all missing in older snapshots.
    let phased: Bool?
    /// `work` or `break` at the write time (what a paused session shows).
    let phase: String?
    /// Paused: the frozen time left in `phase`.
    let phaseRemainingSeconds: Int?
    let cycles: Int?
    /// Running: the phases from the write time to the block's end.
    let phases: [Phase]?

    /// The phase at [date] (`nil` for a plain timer or past the last one).
    func phase(at date: Date) -> Phase? {
      guard phased == true else { return nil }
      return (phases ?? []).first { ($0.endsAt ?? .distantPast) > date && $0.startsAt != nil }
    }

    var isPhased: Bool { phased == true }
  }

  /// One work or break phase of the running session.
  struct Phase: Decodable, Hashable {
    let kind: String?
    let cycle: Int?
    let startsAt: Date?
    let endsAt: Date?

    var isBreak: Bool { kind == "break" }
  }

  struct Block: Decodable, Hashable {
    let label: String?
    let project: String?
    let color: Int64?
    let date: String?
    let start: String?
    let end: String?
    let startsAt: Date
    let endsAt: Date
  }

  let enabled: Bool?
  let session: Session?
  let next: [Block]?

  enum CodingKeys: String, CodingKey { case enabled, session, next }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    enabled = try? c.decodeIfPresent(Bool.self, forKey: .enabled)
    session = try? c.decodeIfPresent(Session.self, forKey: .session)
    // Skip entries that do not decode instead of dropping the whole list.
    next = (try? c.decodeIfPresent([Lenient<Block>].self, forKey: .next))?.compactMap(\.value)
  }
}

private struct Lenient<T: Decodable>: Decodable {
  let value: T?
  init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// Only what the Focus widget needs from the snapshot.
private struct FocusRootSnapshot: Decodable {
  let state: String?
  let focus: FocusSnapshot?
}

enum FocusSnapshotStore {
  static func decoder() -> JSONDecoder {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .custom { decoder in
      let raw = try decoder.singleValueContainer().decode(String.self)
      let withFraction = ISO8601DateFormatter()
      withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      if let date = withFraction.date(from: raw) ?? ISO8601DateFormatter().date(from: raw) {
        return date
      }
      throw DecodingError.dataCorrupted(
        .init(codingPath: decoder.codingPath, debugDescription: "Bad date \(raw)"))
    }
    return d
  }

  /// `nil` when there is no snapshot (the app never ran) or it is unreadable.
  fileprivate static func load() -> FocusRootSnapshot? {
    guard
      let defaults = UserDefaults(suiteName: WidgetConstants.appGroupId),
      let json = defaults.string(forKey: WidgetConstants.snapshotKey),
      let data = json.data(using: .utf8)
    else { return nil }
    return try? decoder().decode(FocusRootSnapshot.self, from: data)
  }
}

// MARK: - Content

/// What the widget shows at one moment.
enum FocusContent: Hashable {
  case signedOut
  /// Counting down to the current phase's end (`plannedEnd` for a plain
  /// timer, `phase == nil`).
  case running(FocusSnapshot.Session, phase: FocusSnapshot.Phase?)
  /// Frozen at `remaining` seconds.
  case paused(FocusSnapshot.Session, remaining: Int)
  /// No session: the next block (`inProgress` when it has started).
  case next(FocusSnapshot.Block, inProgress: Bool)
  /// No session and no block ahead (or the flag is off).
  case empty

  static let sample = FocusContent.running(
    .init(
      label: "Draft chapter", project: "Book", color: 0xFF7C_4DFF,
      startedAt: Date(), plannedEnd: Date().addingTimeInterval(25 * 60), paused: false,
      pausedAt: nil, remainingSeconds: nil, phased: nil, phase: nil, phaseRemainingSeconds: nil,
      cycles: nil, phases: nil),
    phase: nil)

  fileprivate static func from(_ root: FocusRootSnapshot?, at date: Date) -> FocusContent {
    guard let root, root.state == WidgetConstants.stateOk || root.state == WidgetConstants.stateNoHabits
    else { return .signedOut }
    guard let focus = root.focus, focus.enabled == true else { return .empty }
    if let s = focus.session {
      if s.paused == true || s.pausedAt != nil {
        let remaining =
          (s.isPhased ? s.phaseRemainingSeconds : nil)
          ?? s.remainingSeconds
          ?? max(0, Int(s.plannedEnd.timeIntervalSince(s.pausedAt ?? date)))
        return .paused(s, remaining: remaining)
      }
      // Past its planned end the app finishes it on its next run; show
      // what comes next meanwhile.
      if s.plannedEnd > date { return .running(s, phase: s.phase(at: date)) }
    }
    if let b = (focus.next ?? []).first(where: { $0.endsAt > date }) {
      return .next(b, inProgress: b.startsAt <= date)
    }
    return .empty
  }

  /// The moments after [date] when the content changes by itself.
  fileprivate static func changes(_ root: FocusRootSnapshot?, after date: Date) -> [Date] {
    guard let focus = root?.focus, focus.enabled == true else { return [] }
    var out: [Date] = []
    if let s = focus.session, s.paused != true, s.pausedAt == nil {
      out.append(s.plannedEnd)
      // Each phase end: a new entry counts down the next phase.
      if s.isPhased { out += (s.phases ?? []).compactMap(\.endsAt) }
    }
    for b in focus.next ?? [] {
      out.append(b.startsAt)
      out.append(b.endsAt)
    }
    return Array(Set(out.filter { $0 > date })).sorted().prefix(24).map { $0 }
  }
}

// MARK: - Timeline

struct FocusEntry: TimelineEntry {
  let date: Date
  let content: FocusContent
}

struct FocusProvider: TimelineProvider {
  func placeholder(in context: Context) -> FocusEntry {
    FocusEntry(date: Date(), content: .sample)
  }

  func getSnapshot(in context: Context, completion: @escaping (FocusEntry) -> Void) {
    let now = Date()
    let root = FocusSnapshotStore.load()
    if context.isPreview && root == nil {
      completion(FocusEntry(date: now, content: .sample))
      return
    }
    completion(FocusEntry(date: now, content: .from(root, at: now)))
  }

  /// Entries now, at the session's planned end and phase ends (work /
  /// break), at each next block's start
  /// and end, and at the next midnight (the day labels change). The app
  /// reloads this kind on every focus event.
  func getTimeline(in context: Context, completion: @escaping (Timeline<FocusEntry>) -> Void) {
    let now = Date()
    let root = FocusSnapshotStore.load()
    let midnight = Calendar.current.nextMidnight(after: now)
    let moments = Array(Set([now, midnight] + FocusContent.changes(root, after: now))).sorted()
    let entries = moments.map { FocusEntry(date: $0, content: .from(root, at: $0)) }
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}

// MARK: - Widget

/// "Focus": the running focus session counting down (`Text(timerInterval:)`,
/// so it ticks without the app), the paused one frozen, or the next block
/// and its start time. A tap opens the focus timer (`perseveo://focus`).
struct FocusWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: FocusWidgetConstants.kind, provider: FocusProvider()) { entry in
      FocusWidgetView(entry: entry)
    }
    .configurationDisplayName("Focus")
    .description("Your focus timer, or the next time block.")
    .supportedFamilies(Self.families)
  }

  /// Small and medium; the lock screen (`accessoryRectangular`) from iOS 16.
  private static var families: [WidgetFamily] {
    var families: [WidgetFamily] = [.systemSmall, .systemMedium]
    if #available(iOSApplicationExtension 16.0, *) {
      families.append(.accessoryRectangular)
    }
    return families
  }
}

private func focusTint(_ argb: Int64?) -> Color {
  guard let argb else { return WidgetPalette.brand }
  let v = UInt32(truncatingIfNeeded: argb)
  return Color(
    .sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
    blue: Double(v & 0xFF) / 255, opacity: 1)
}

private func clock(_ date: Date) -> String {
  let f = DateFormatter()
  f.dateStyle = .none
  f.timeStyle = .short
  return f.string(from: date)
}

/// "Today", "Tomorrow" or the weekday, for a block's day.
private func dayLabel(_ start: Date, now: Date) -> String {
  let cal = Calendar.current
  if cal.isDate(start, inSameDayAs: now) { return "Today" }
  if let tomorrow = cal.date(byAdding: .day, value: 1, to: now),
    cal.isDate(start, inSameDayAs: tomorrow)
  {
    return "Tomorrow"
  }
  let f = DateFormatter()
  f.setLocalizedDateFormatFromTemplate("EEE")
  return f.string(from: start)
}

private func frozen(_ seconds: Int) -> String {
  let h = seconds / 3600
  let m = (seconds % 3600) / 60
  let s = seconds % 60
  return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

struct FocusWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: FocusEntry

  private var small: Bool { family == .systemSmall }

  private var isAccessory: Bool {
    switch family {
    case .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge: return false
    default: return true
    }
  }

  private var url: URL {
    entry.content == .signedOut ? WidgetConstants.openURL : FocusWidgetConstants.focusURL
  }

  var body: some View {
    if isAccessory {
      lockScreen
        .widgetURL(url)
        .workSplitAccessoryBackground()
    } else {
      content
        .widgetURL(url)
        .widgetBackground(
          LinearGradient(
            colors: [accent.opacity(0.18), WidgetPalette.background],
            startPoint: .topLeading, endPoint: .bottomTrailing))
    }
  }

  private var accent: Color {
    switch entry.content {
    case .running(let s, _), .paused(let s, _): return focusTint(s.color)
    case .next(let b, _): return focusTint(b.color)
    default: return WidgetPalette.brand
    }
  }

  @ViewBuilder
  private var content: some View {
    switch entry.content {
    case .signedOut:
      OpenAppPrompt(title: "Open Perseveo", message: "Sign in to see your focus timer.")
    case .empty:
      VStack(alignment: .leading, spacing: 4) {
        header("Focus")
        Text("No next block")
          .font(.headline)
        Text(small ? "Plan a time block in a project." : "Plan a time block in a project to see it here.")
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(2)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    case .running(let s, let phase):
      sessionView(s, status: runningStatus(s, phase)) {
        countdown(to: phase?.endsAt ?? s.plannedEnd)
      }
    case .paused(let s, let remaining):
      sessionView(s, status: pausedStatus(s)) {
        Text(frozen(remaining))
      }
    case .next(let b, let inProgress):
      VStack(alignment: .leading, spacing: 3) {
        header(inProgress ? "Now" : "Next block")
        titles(label: b.label, project: b.project, color: b.color)
        if inProgress {
          Text("Until \(clock(b.endsAt))")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(focusTint(b.color))
        } else {
          Text("\(dayLabel(b.startsAt, now: entry.date)) · \(clock(b.startsAt))")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(focusTint(b.color))
          if !small {
            Text("\(clock(b.startsAt)) – \(clock(b.endsAt))")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
  }

  private func header(_ text: String) -> some View {
    HStack(spacing: 4) {
      Image(systemName: "timer")
      Text(text)
    }
    .font(.caption.weight(.bold))
    .foregroundStyle(WidgetPalette.brand)
  }

  @ViewBuilder
  private func titles(label: String?, project: String?, color: Int64?) -> some View {
    let main = (label?.isEmpty == false ? label : project) ?? "Focus"
    Text(main)
      .font(small ? .subheadline.weight(.semibold) : .headline)
      .lineLimit(small ? 2 : 1)
    if let project, !project.isEmpty, project.caseInsensitiveCompare(main) != .orderedSame {
      Text(project)
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
  }

  /// Small: one compact stack, vertically centred. Medium: the label and
  /// state on the left, the big countdown on the right, both centred, so the
  /// short, wide widget has no empty band.
  @ViewBuilder
  private func sessionView<Timer: View>(
    _ s: FocusSnapshot.Session, status: String, @ViewBuilder timer: () -> Timer
  ) -> some View {
    let styledTimer = timer()
      .font(.system(size: small ? 30 : 40, weight: .bold, design: .rounded).monospacedDigit())
      .foregroundStyle(focusTint(s.color))
      .lineLimit(1)
      .minimumScaleFactor(0.6)
    if small {
      VStack(alignment: .leading, spacing: 2) {
        header("Focus")
        titles(label: s.label, project: s.project, color: s.color)
        styledTimer
        Text(status)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    } else {
      HStack(alignment: .center, spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          header("Focus")
          titles(label: s.label, project: s.project, color: s.color)
          Text(status)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .layoutPriority(1)
        styledTimer
          .multilineTextAlignment(.trailing)
          .frame(maxWidth: 150, alignment: .trailing)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  /// Lock screen (`accessoryRectangular`, iOS 16+): three lines, monochrome.
  private var lockScreen: some View {
    VStack(alignment: .leading, spacing: 1) {
      switch entry.content {
      case .signedOut:
        Label("Focus", systemImage: "timer").font(.headline)
        Text("Open Perseveo").font(.caption)
      case .empty:
        Label("Focus", systemImage: "timer").font(.headline)
        Text("No next block").font(.caption)
      case .running(let s, let phase):
        Label(lockTitle(s.label, s.project), systemImage: "timer").font(.headline).lineLimit(1)
        countdown(to: phase?.endsAt ?? s.plannedEnd)
          .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
          .lineLimit(1)
        Text(runningStatus(s, phase)).font(.caption).lineLimit(1)
      case .paused(let s, let remaining):
        Label(lockTitle(s.label, s.project), systemImage: "timer").font(.headline).lineLimit(1)
        Text(frozen(remaining))
          .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
        Text(pausedStatus(s)).font(.caption)
      case .next(let b, let inProgress):
        Label(inProgress ? "Now" : "Next block", systemImage: "timer").font(.headline)
        Text(lockTitle(b.label, b.project)).font(.caption).lineLimit(1)
        Text(
          inProgress
            ? "Until \(clock(b.endsAt))" : "\(dayLabel(b.startsAt, now: entry.date)) · \(clock(b.startsAt))"
        )
        .font(.caption)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// "Until 10:30" for a plain timer; "Work 2/3 · until 10:50" or
  /// "Break · until 11:00" (the phase's end) with work / break phases.
  private func runningStatus(_ s: FocusSnapshot.Session, _ phase: FocusSnapshot.Phase?) -> String {
    guard let phase, let end = phase.endsAt else { return "Until \(clock(s.plannedEnd))" }
    if phase.isBreak { return "Break · until \(clock(end))" }
    return "Work \(phase.cycle ?? 1)/\(s.cycles ?? 1) · until \(clock(end))"
  }

  /// "Paused", or "Paused · Work" / "Paused · Break" with phases.
  private func pausedStatus(_ s: FocusSnapshot.Session) -> String {
    guard s.isPhased else { return "Paused" }
    return s.phase == "break" ? "Paused · Break" : "Paused · Work"
  }

  private func lockTitle(_ label: String?, _ project: String?) -> String {
    (label?.isEmpty == false ? label : project) ?? "Focus"
  }

  /// Counts down to [end] with the app closed. iOS 16+: stops at 0:00
  /// (`Text(timerInterval:)`); iOS 15: the `.timer` style (a timeline entry
  /// at [end] swaps the view anyway).
  @ViewBuilder
  private func countdown(to end: Date) -> some View {
    if #available(iOSApplicationExtension 16.0, *) {
      Text(timerInterval: entry.date...max(entry.date, end), countsDown: true)
    } else {
      Text(end, style: .timer)
    }
  }
}
