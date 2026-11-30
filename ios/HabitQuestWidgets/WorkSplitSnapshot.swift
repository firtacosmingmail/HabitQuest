import Foundation
import SwiftUI
import WidgetKit

/// Names shared with the Dart bridge for the Work split widget. Keep in sync
/// with `lib/features/widgets_bridge/widget_constants.dart` (contract:
/// `docs/WIDGETS.md`, section "Work split widget").
enum WorkSplitConstants {
  static let snapshotKey = "hq_widget_worksplit_v1"
  static let kind = "WorkSplitWidget"
  static let stateOk = "ok"

  /// `perseveo://calendar/work-split?date=yyyy-MM-dd`: the calendar's Work
  /// split view on that day (a day, a column or the header).
  static func dayURL(_ dayKey: String) -> URL {
    URL(string: "perseveo://calendar/work-split?date=\(dayKey)") ?? WidgetConstants.openURL
  }

  /// `perseveo://projects/<id>`: the project's details (a session tap).
  static func projectURL(_ projectId: String) -> URL {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    let encoded = projectId.addingPercentEncoding(withAllowedCharacters: allowed) ?? projectId
    return URL(string: "perseveo://projects/\(encoded)") ?? WidgetConstants.openURL
  }
}

/// What the widget shows. Chosen per widget instance in the Edit menu on
/// iOS 17+ (`WorkSplitConfigurationIntent`); fixed per family below iOS 17.
enum WorkSplitDisplay: String, Hashable {
  case today
  case week
  case month

  /// The display actually drawn for [family]. The choice is per widget, but
  /// not every display fits every size, so the closest one is used:
  /// small and lock screen: Today; medium: Today or Week (Month → Week);
  /// large: Week or Month (Today → Week).
  func effective(for family: WidgetFamily) -> WorkSplitDisplay {
    switch family {
    case .systemSmall: return .today
    case .systemMedium: return self == .month ? .week : self
    case .systemLarge, .systemExtraLarge: return self == .today ? .week : self
    default: return .today
    }
  }
}

/// The Work split snapshot JSON (`version` 1) the app writes under
/// `hq_widget_worksplit_v1`. Only read here. Every field is decoded leniently
/// so that a newer app (extra fields) never breaks an older widget.
struct WorkSplitSnapshot: Decodable {
  struct Project: Decodable, Hashable {
    let name: String
    let color: Int64?
    let colorHex: String?

    enum CodingKeys: String, CodingKey { case name, color, colorHex }

    init(name: String, color: Int64?, colorHex: String?) {
      self.name = name
      self.color = color
      self.colorHex = colorHex
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
      color = try? c.decodeIfPresent(Int64.self, forKey: .color)
      colorHex = try? c.decodeIfPresent(String.self, forKey: .colorHex)
    }

    /// `color` is ARGB `0xAARRGGBB` (unsigned 32-bit), `colorHex` `#RRGGBB`.
    var tint: Color { Color(rgb: rgb) }

    /// The colour as `0xRRGGBB` (the brand colour when neither field is usable).
    var rgb: UInt32 {
      if let argb = color { return UInt32(truncatingIfNeeded: argb) & 0xFF_FFFF }
      if let hex = colorHex?.trimmingCharacters(in: CharacterSet(charactersIn: "#")),
        let value = UInt32(hex, radix: 16)
      {
        return value & 0xFF_FFFF
      }
      return WorkSplitPalette.brandRGB
    }
  }

  struct Session: Decodable, Hashable {
    let start: String
    let end: String
    let projectId: String
    let label: String
    let attended: Bool

    enum CodingKeys: String, CodingKey { case start, end, projectId, label, attended }

    init(start: String, end: String, projectId: String, label: String, attended: Bool) {
      self.start = start
      self.end = end
      self.projectId = projectId
      self.label = label
      self.attended = attended
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      start = (try? c.decodeIfPresent(String.self, forKey: .start)) ?? "00:00"
      end = (try? c.decodeIfPresent(String.self, forKey: .end)) ?? start
      projectId = (try? c.decodeIfPresent(String.self, forKey: .projectId)) ?? ""
      label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? ""
      attended = (try? c.decodeIfPresent(Bool.self, forKey: .attended)) ?? false
    }

    /// Wall-clock minutes since midnight (`hh*60+mm`); never through UTC.
    var startMinutes: Int { WorkSplitSnapshot.minutes(start) }
    var endMinutes: Int { max(WorkSplitSnapshot.minutes(end), startMinutes) }
  }

  struct Deadline: Decodable, Hashable {
    let goalId: String
    let projectId: String
    let title: String
    let done: Bool

    enum CodingKeys: String, CodingKey { case goalId, projectId, title, done }

    init(goalId: String, projectId: String, title: String, done: Bool) {
      self.goalId = goalId
      self.projectId = projectId
      self.title = title
      self.done = done
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      goalId = (try? c.decodeIfPresent(String.self, forKey: .goalId)) ?? ""
      projectId = (try? c.decodeIfPresent(String.self, forKey: .projectId)) ?? ""
      title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
      done = (try? c.decodeIfPresent(Bool.self, forKey: .done)) ?? false
    }
  }

  struct Day: Decodable, Hashable {
    let sessionCount: Int
    let sessions: [Session]
    let deadlineCount: Int
    let deadlines: [Deadline]

    enum CodingKeys: String, CodingKey { case sessionCount, sessions, deadlineCount, deadlines }

    static let empty = Day(sessionCount: 0, sessions: [], deadlineCount: 0, deadlines: [])

    init(sessionCount: Int, sessions: [Session], deadlineCount: Int, deadlines: [Deadline]) {
      self.sessionCount = max(sessionCount, sessions.count)
      self.sessions = sessions
      self.deadlineCount = max(deadlineCount, deadlines.count)
      self.deadlines = deadlines
    }

    init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      let sessions = (try? c.decodeIfPresent([Session].self, forKey: .sessions)) ?? []
      let deadlines = (try? c.decodeIfPresent([Deadline].self, forKey: .deadlines)) ?? []
      self.init(
        sessionCount: (try? c.decodeIfPresent(Int.self, forKey: .sessionCount)) ?? sessions.count,
        sessions: sessions,
        deadlineCount: (try? c.decodeIfPresent(Int.self, forKey: .deadlineCount))
          ?? deadlines.count,
        deadlines: deadlines)
    }

    /// Sessions not in `sessions` (the snapshot caps the list at 6).
    var hiddenSessions: Int { max(0, sessionCount - sessions.count) }
    var hasDeadlines: Bool { deadlineCount > 0 }
  }

  let version: Int?
  let state: String?
  let today: String?
  let rangeStart: String?
  let rangeEnd: String?
  let projects: [String: Project]
  let days: [String: Day]

  enum CodingKeys: String, CodingKey {
    case version, state, today, rangeStart, rangeEnd, projects, days
  }

  init(
    version: Int?, state: String?, today: String?, rangeStart: String?, rangeEnd: String?,
    projects: [String: Project], days: [String: Day]
  ) {
    self.version = version
    self.state = state
    self.today = today
    self.rangeStart = rangeStart
    self.rangeEnd = rangeEnd
    self.projects = projects
    self.days = days
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    version = try? c.decodeIfPresent(Int.self, forKey: .version)
    state = try? c.decodeIfPresent(String.self, forKey: .state)
    today = try? c.decodeIfPresent(String.self, forKey: .today)
    rangeStart = try? c.decodeIfPresent(String.self, forKey: .rangeStart)
    rangeEnd = try? c.decodeIfPresent(String.self, forKey: .rangeEnd)
    projects = (try? c.decodeIfPresent([String: Project].self, forKey: .projects)) ?? [:]
    days = (try? c.decodeIfPresent([String: Day].self, forKey: .days)) ?? [:]
  }

  /// `HH:mm` → minutes since midnight (0 when malformed).
  static func minutes(_ hhmm: String) -> Int {
    let parts = hhmm.split(separator: ":")
    guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return 0 }
    return min(max(h * 60 + m, 0), 24 * 60)
  }

  func project(_ id: String) -> Project? { projects[id] }

  func tint(forProject id: String) -> Color {
    projects[id]?.tint ?? WorkSplitPalette.brand
  }

  /// Light or dark text for a label drawn on the project's colour.
  func textColor(onProject id: String) -> Color {
    WorkSplitPalette.textColor(onRGB: projects[id]?.rgb ?? WorkSplitPalette.brandRGB)
  }

  /// The project name as the main text, the block's own label as detail.
  func title(for session: Session) -> WorkSplitSessionTitle {
    WorkSplitSessionTitle(projectName: projects[session.projectId]?.name, label: session.label)
  }
}

/// What a session shows as text: the [project] name as the main line and
/// the block's own label as [detail], only when it differs from the project
/// name (the snapshot's `label` falls back to the project name, so a block
/// without a label has no detail). A session whose project is missing shows
/// its label.
struct WorkSplitSessionTitle: Equatable {
  let project: String
  let detail: String?

  init(project: String, detail: String?) {
    self.project = project
    self.detail = detail
  }

  init(projectName: String?, label: String) {
    let name = (projectName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let own = label.trimmingCharacters(in: .whitespacesAndNewlines)
    if name.isEmpty {
      self.init(project: own, detail: nil)
    } else if own.isEmpty || own.caseInsensitiveCompare(name) == .orderedSame {
      self.init(project: name, detail: nil)
    } else {
      self.init(project: name, detail: own)
    }
  }

  /// One line, for tight space: "Project · label" (or just "Project").
  var inline: String { detail.map { "\(project) · \($0)" } ?? project }
}

/// The local-calendar arithmetic used by every display: ISO weeks (Monday
/// first), `yyyy-MM-dd` keys in the device's time zone.
enum WorkSplitCalendar {
  static var calendar: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = .current
    cal.locale = .current
    cal.firstWeekday = 2  // Monday
    cal.minimumDaysInFirstWeek = 4
    return cal
  }

  static func key(_ date: Date) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }

  static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

  static func addDays(_ n: Int, to date: Date) -> Date {
    calendar.date(byAdding: .day, value: n, to: date) ?? date.addingTimeInterval(Double(n) * 86_400)
  }

  /// The Monday of the ISO week holding [date] (start of day).
  static func monday(of date: Date) -> Date {
    let day = startOfDay(date)
    let weekday = calendar.component(.weekday, from: day)  // 1 = Sunday … 7 = Saturday
    return addDays(-((weekday + 5) % 7), to: day)
  }

  /// The 7 days of the week holding [date], Monday first.
  static func week(of date: Date) -> [Date] {
    let start = monday(of: date)
    return (0..<7).map { addDays($0, to: start) }
  }

  /// The first day of [date]'s month (start of day).
  static func firstOfMonth(_ date: Date) -> Date {
    let c = calendar.dateComponents([.year, .month], from: date)
    return calendar.date(from: c).map(startOfDay) ?? startOfDay(date)
  }

  /// The Monday-first grid of [date]'s month, leading and trailing days
  /// included (4 to 6 rows of 7).
  static func monthGrid(of date: Date) -> [Date] {
    let first = firstOfMonth(date)
    let nextFirst = calendar.date(byAdding: .month, value: 1, to: first) ?? addDays(31, to: first)
    let last = addDays(-1, to: nextFirst)
    let gridStart = monday(of: first)
    let gridEnd = addDays(6, to: monday(of: last))
    var days: [Date] = []
    var d = gridStart
    while d <= gridEnd && days.count < 42 {
      days.append(d)
      d = addDays(1, to: d)
    }
    return days
  }

  static func isSameMonth(_ a: Date, _ b: Date) -> Bool {
    let ca = calendar.dateComponents([.year, .month], from: a)
    let cb = calendar.dateComponents([.year, .month], from: b)
    return ca.year == cb.year && ca.month == cb.month
  }

  static func dayNumber(_ date: Date) -> Int { calendar.component(.day, from: date) }

  /// Minutes since local midnight of [date], wall clock.
  static func minutesOfDay(_ date: Date) -> Int {
    let c = calendar.dateComponents([.hour, .minute], from: date)
    return (c.hour ?? 0) * 60 + (c.minute ?? 0)
  }

  /// The instant [minutes] after local midnight of [day], or `nil` when that
  /// wall-clock time does not exist (DST gap).
  static func date(on day: Date, minutes: Int) -> Date? {
    var c = calendar.dateComponents([.year, .month, .day], from: day)
    c.hour = minutes / 60
    c.minute = minutes % 60
    return calendar.date(from: c)
  }

  static func format(_ date: Date, _ template: String) -> String {
    let f = DateFormatter()
    f.calendar = calendar
    f.timeZone = calendar.timeZone
    f.locale = .current
    f.setLocalizedDateFormatFromTemplate(template)
    return f.string(from: date)
  }
}

/// The snapshot interpreted for one moment: which days the display needs
/// and whether the data covers them.
struct WorkSplitContent {
  enum Status: Equatable {
    case ok
    /// No snapshot, `signedOut`, or an unknown state.
    case signedOut
    /// A needed day is outside `rangeStart…rangeEnd` (the app has not run
    /// for a long time): the data is unknown.
    case stale
  }

  let snapshot: WorkSplitSnapshot?
  /// The moment the entry is for; "today" is its local date, never the
  /// snapshot's `today`.
  let now: Date

  var todayKey: String { WorkSplitCalendar.key(now) }

  /// The day's data; a day inside the range that is not in `days` is empty.
  func day(_ key: String) -> WorkSplitSnapshot.Day {
    snapshot?.days[key] ?? .empty
  }

  func status(for display: WorkSplitDisplay) -> Status {
    guard let snapshot, snapshot.state == WorkSplitConstants.stateOk else { return .signedOut }
    guard let start = snapshot.rangeStart, let end = snapshot.rangeEnd,
      !start.isEmpty, !end.isEmpty
    else { return .stale }
    if todayKey > end { return .stale }
    for key in neededDays(for: display).map(WorkSplitCalendar.key) {
      if key < start || key > end { return .stale }
    }
    return .ok
  }

  func neededDays(for display: WorkSplitDisplay) -> [Date] {
    switch display {
    case .today: return [WorkSplitCalendar.startOfDay(now)]
    case .week: return WorkSplitCalendar.week(of: now)
    case .month: return WorkSplitCalendar.monthGrid(of: now)
    }
  }

  /// Sample data for the widget gallery and placeholders.
  static func sample(at now: Date) -> WorkSplitContent {
    let book = "sample-book"
    let gym = "sample-gym"
    let site = "sample-site"
    let projects: [String: WorkSplitSnapshot.Project] = [
      book: .init(name: "Book", color: 0xFF7C_4DFF, colorHex: nil),
      gym: .init(name: "Gym", color: 0xFF2E_C4B6, colorHex: nil),
      site: .init(name: "Website", color: 0xFFFF_8C42, colorHex: nil),
    ]
    func s(_ start: String, _ end: String, _ p: String, _ label: String, _ attended: Bool = false)
      -> WorkSplitSnapshot.Session
    {
      .init(start: start, end: end, projectId: p, label: label, attended: attended)
    }
    var days: [String: WorkSplitSnapshot.Day] = [:]
    let grid = WorkSplitCalendar.monthGrid(of: now)
    for (i, date) in grid.enumerated() {
      let weekday = (i % 7)  // 0 = Monday
      var sessions: [WorkSplitSnapshot.Session] = []
      if weekday < 5 { sessions.append(s("09:00", "11:00", book, "Draft chapter")) }
      if weekday % 2 == 0 { sessions.append(s("07:15", "08:00", gym, "Gym", true)) }
      if weekday == 1 || weekday == 3 { sessions.append(s("14:00", "16:30", site, "Landing page")) }
      sessions.sort { ($0.startMinutes, $0.endMinutes) < ($1.startMinutes, $1.endMinutes) }
      let deadlines: [WorkSplitSnapshot.Deadline] =
        i == 17 ? [.init(goalId: "g", projectId: book, title: "Ship v1", done: false)] : []
      days[WorkSplitCalendar.key(date)] = .init(
        sessionCount: sessions.count, sessions: sessions, deadlineCount: deadlines.count,
        deadlines: deadlines)
    }
    let snapshot = WorkSplitSnapshot(
      version: 1, state: WorkSplitConstants.stateOk, today: WorkSplitCalendar.key(now),
      rangeStart: grid.first.map(WorkSplitCalendar.key),
      rangeEnd: grid.last.map(WorkSplitCalendar.key), projects: projects, days: days)
    return WorkSplitContent(snapshot: snapshot, now: now)
  }
}

enum WorkSplitStore {
  /// The snapshot the app wrote, or `nil` (app never run, or undecodable).
  static func load() -> WorkSplitSnapshot? {
    guard
      let defaults = UserDefaults(suiteName: WidgetConstants.appGroupId),
      let json = defaults.string(forKey: WorkSplitConstants.snapshotKey),
      let data = json.data(using: .utf8)
    else { return nil }
    return try? JSONDecoder().decode(WorkSplitSnapshot.self, from: data)
  }
}

struct WorkSplitEntry: TimelineEntry {
  let date: Date
  let display: WorkSplitDisplay
  let content: WorkSplitContent
}

/// Builds the timeline shared by the iOS 17 (AppIntent) and the older
/// (static) providers.
enum WorkSplitTimeline {
  static func placeholder(display: WorkSplitDisplay) -> WorkSplitEntry {
    let now = Date()
    return WorkSplitEntry(date: now, display: display, content: .sample(at: now))
  }

  static func snapshotEntry(display: WorkSplitDisplay, isPreview: Bool) -> WorkSplitEntry {
    let now = Date()
    let snapshot = WorkSplitStore.load()
    // The widget gallery shows sample data until the app has written data.
    if isPreview && (snapshot == nil || snapshot?.state != WorkSplitConstants.stateOk) {
      return WorkSplitEntry(date: now, display: display, content: .sample(at: now))
    }
    return WorkSplitEntry(
      date: now, display: display, content: WorkSplitContent(snapshot: snapshot, now: now))
  }

  /// One entry now, one at every start and end of today's listed sessions
  /// still ahead (the Today display dims past blocks and highlights the
  /// current one), and one at the next local midnight. WidgetKit asks again
  /// after the last entry; the app also calls `reloadTimelines(ofKind:)`
  /// whenever it rewrites the snapshot.
  static func timeline(display: WorkSplitDisplay) -> Timeline<WorkSplitEntry> {
    let now = Date()
    let snapshot = WorkSplitStore.load()
    let midnight = Calendar.current.nextMidnight(after: now)
    var dates: [Date] = [now]
    if display == .today, let snapshot {
      let today = WorkSplitCalendar.startOfDay(now)
      let sessions = snapshot.days[WorkSplitCalendar.key(now)]?.sessions ?? []
      let times = Set(sessions.flatMap { [$0.startMinutes, $0.endMinutes] })
      for minutes in times.sorted() {
        guard let date = WorkSplitCalendar.date(on: today, minutes: minutes),
          date > now, date < midnight
        else { continue }
        dates.append(date)
      }
    }
    dates.append(midnight)
    let entries = dates.map {
      WorkSplitEntry(
        date: $0, display: display, content: WorkSplitContent(snapshot: snapshot, now: $0))
    }
    return Timeline(entries: entries, policy: .atEnd)
  }
}

/// The app palette (lib/core/theme/app_colors.dart), light and dark.
enum WorkSplitPalette {
  static let brandRGB: UInt32 = 0x7C4DFF
  static let brand = Color(rgb: brandRGB)  // grape
  /// Text on light project colours (near-black) and on dark ones.
  static let darkTextRGB: UInt32 = 0x1C1B1F
  static let lightTextRGB: UInt32 = 0xFFFFFF
  static let deadline = Color(rgb: 0xFF6B6B)  // coral
  static let attended = Color(rgb: 0x2EC4B6)  // mint
  static let background = dynamic(light: 0xFFF8F0, dark: 0x17142B)
  static let surface = dynamic(light: 0xFFFFFF, dark: 0x221E3D)
  static let grid = dynamic(light: 0xEDE6F7, dark: 0x2E2950)

  /// WCAG relative luminance (0...1) of `0xRRGGBB`.
  static func luminance(_ rgb: UInt32) -> Double {
    func channel(_ shift: UInt32) -> Double {
      let c = Double((rgb >> shift) & 0xFF) / 255
      return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
  }

  /// The text colour (`0xRRGGBB`) with the higher WCAG contrast on `rgb`.
  /// The block colour is the same in light and dark mode, so the choice is too.
  static func textRGB(onRGB rgb: UInt32) -> UInt32 {
    let bg = luminance(rgb)
    let withLight = (luminance(lightTextRGB) + 0.05) / (bg + 0.05)
    let withDark = (bg + 0.05) / (luminance(darkTextRGB) + 0.05)
    return withLight >= withDark ? lightTextRGB : darkTextRGB
  }

  static func textColor(onRGB rgb: UInt32) -> Color { Color(rgb: textRGB(onRGB: rgb)) }

  static func dynamic(light: UInt32, dark: UInt32) -> Color {
    Color(
      uiColor: UIColor { traits in
        UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
      })
  }
}

extension Color {
  /// An opaque sRGB colour from `0xRRGGBB` (any alpha byte is ignored).
  init(rgb: UInt32) {
    self.init(
      .sRGB,
      red: Double((rgb >> 16) & 0xFF) / 255,
      green: Double((rgb >> 8) & 0xFF) / 255,
      blue: Double(rgb & 0xFF) / 255,
      opacity: 1)
  }
}

extension UIColor {
  convenience init(rgb: UInt32) {
    self.init(
      red: CGFloat((rgb >> 16) & 0xFF) / 255,
      green: CGFloat((rgb >> 8) & 0xFF) / 255,
      blue: CGFloat(rgb & 0xFF) / 255,
      alpha: 1)
  }
}
