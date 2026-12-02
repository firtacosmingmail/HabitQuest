/// Every name shared between the Dart widget bridge and the native
/// home-screen widgets (Android: `android/`, iOS: the WidgetKit extension).
///
/// The native code must use exactly these values; see `docs/WIDGETS.md` for
/// the snapshot schema and the interaction contract.
library;

abstract final class WidgetConstants {
  // Storage ------------------------------------------------------------------

  /// iOS App Group shared by Runner and the widget extension. On Android
  /// home_widget stores everything in the `HomeWidgetPreferences`
  /// SharedPreferences file instead (no group needed).
  static const appGroupId = 'group.ro.csm.perseveo';

  /// Android SharedPreferences file home_widget writes to (read it with
  /// `HomeWidgetPlugin.getData(context)` or this name).
  static const androidPreferencesName = 'HomeWidgetPreferences';

  /// Key of the snapshot: ONE JSON string (schema in `docs/WIDGETS.md`).
  static const snapshotKey = 'hq_widget_snapshot';

  /// Key of the queued widget check-offs: a JSON list written by the
  /// background callback and applied by the app (see `docs/WIDGETS.md`).
  /// Native code never needs to touch it.
  static const toggleQueueKey = 'hq_widget_toggle_queue';

  /// Version of the snapshot JSON. Bumped on breaking schema changes.
  /// 2: the `focus` object (Focus widget) was added. 3: the focus
  /// session's work / break phases (`phased`, `phase`, `phaseEndsAt`,
  /// `phases`, …), backward compatible. Readers accept any version and
  /// ignore unknown fields.
  static const snapshotSchemaVersion = 3;

  /// Key of the Work split widget snapshot: ONE JSON string (schema in
  /// `docs/WIDGETS.md`, "Work split widget"). Separate from [snapshotKey]
  /// so either can change without rewriting the other.
  static const workSplitSnapshotKey = 'hq_widget_worksplit_v1';

  /// Version of the work split JSON (`version` field). A breaking change
  /// gets a new key (`hq_widget_worksplit_v2`) as well.
  static const workSplitSchemaVersion = 1;

  // Snapshot states ------------------------------------------------------------

  /// Signed in, at least one habit due today.
  static const stateOk = 'ok';

  /// Signed out: show an "Open Perseveo" prompt.
  static const stateSignedOut = 'signedOut';

  /// Signed in but nothing is due today: show an "Open Perseveo" prompt.
  static const stateNoHabits = 'noHabits';

  // Android ------------------------------------------------------------------

  /// Fully qualified class names of the Android `AppWidgetProvider`s (e.g.
  /// Glance `GlanceAppWidgetReceiver` subclasses) the app refreshes.
  static const androidTodayHabitsProvider =
      'ro.csm.perseveo.widgets.TodayHabitsWidgetReceiver';
  static const androidDailyQuoteProvider =
      'ro.csm.perseveo.widgets.DailyQuoteWidgetReceiver';

  static const androidProviders = [
    androidTodayHabitsProvider,
    androidDailyQuoteProvider,
  ];

  /// The Focus widget (reads the `focus` object of [snapshotKey]). Refreshed
  /// only when that object changes.
  static const androidFocusProvider =
      'ro.csm.perseveo.widgets.FocusWidgetReceiver';

  /// The Work split widget (Today / Week / Month). Refreshed separately
  /// from [androidProviders] when the work split snapshot changes.
  static const androidWorkSplitProvider =
      'ro.csm.perseveo.widgets.WorkSplitWidgetReceiver';

  // iOS ------------------------------------------------------------------------

  /// WidgetKit `kind` strings of the iOS widgets the app reloads.
  static const iosTodayHabitsKind = 'TodayHabitsWidget';
  static const iosDailyQuoteKind = 'DailyQuoteWidget';

  static const iosKinds = [iosTodayHabitsKind, iosDailyQuoteKind];

  /// WidgetKit `kind` of the Work split widget.
  static const iosWorkSplitKind = 'WorkSplitWidget';

  /// WidgetKit `kind` of the Focus widget.
  static const iosFocusKind = 'FocusWidget';

  // URIs -----------------------------------------------------------------------

  static const urlScheme = 'perseveo';

  /// Host of every widget interaction URI.
  static const widgetHost = 'widget';

  /// Path of the check-off action under [widgetHost].
  static const togglePath = '/toggle';

  /// Query parameter carrying the habit id.
  static const habitIdParam = 'habitId';

  /// Interactive check-off (background callback; also accepted when it
  /// opens the app). Append the habit id (URI-encoded).
  static const toggleUriPrefix = 'perseveo://widget/toggle?habitId=';

  /// The retired Daily quote widget's old link (still sent by widgets
  /// placed before the retirement): opens the Today tab, like [openUri].
  static const quotesUri = 'perseveo://quotes';

  /// Opens the app on the Today tab.
  static const openUri = 'perseveo://open';

  /// Host of [quotesUri].
  static const quotesHost = 'quotes';

  /// Host of [openUri].
  static const openHost = 'open';

  /// Host of the calendar deep link: `perseveo://calendar/work-split?date=yyyy-MM-dd`
  /// opens the Calendar tab on the Work split view, on the week of `date`
  /// (today when missing or invalid).
  static const calendarHost = 'calendar';

  /// Path of the Work split view under [calendarHost].
  static const workSplitPath = '/work-split';

  /// Query parameter carrying the day (`yyyy-MM-dd`).
  static const dateParam = 'date';

  /// Host of the project deep link: `perseveo://projects/<projectId>` opens
  /// the project details (unknown id: the "not found" view of that screen).
  static const projectsHost = 'projects';

  /// Host of the focus link: `perseveo://focus` opens the focus timer
  /// (`/focus`). Tapping the Focus widget sends it.
  static const focusHost = 'focus';

  /// Opens the focus timer screen.
  static const focusUri = 'perseveo://focus';

  /// The calendar Work split link for [day] (`yyyy-MM-dd`).
  static String workSplitUri(String day) =>
      'perseveo://$calendarHost$workSplitPath?$dateParam=${Uri.encodeQueryComponent(day)}';

  /// The project link for [projectId].
  static String projectUri(String projectId) =>
      'perseveo://$projectsHost/${Uri.encodeComponent(projectId)}';

  /// The toggle URI for [habitId].
  static String toggleUri(String habitId) =>
      '$toggleUriPrefix${Uri.encodeQueryComponent(habitId)}';

  // In-process signal ---------------------------------------------------------

  /// `IsolateNameServer` port the app registers so a background check-off
  /// can ask the running app to apply the queue at once.
  static const appPortName = 'perseveo.widget_bridge';

  /// Message (first element of a `[refreshSignal, SendPort]` list) the
  /// background refresh sends on [appPortName]: "the app is alive, refresh
  /// the snapshot yourself". The app answers `true` on the SendPort.
  static const refreshSignal = 'refresh';

  // Background refresh ---------------------------------------------------------

  /// Path of the daily refresh under [widgetHost]. Android's
  /// `WidgetRefreshWorker` (WorkManager) sends [refreshUri] through
  /// home_widget's background receiver; the Dart interactive callback then
  /// rolls the snapshot over and fetches today's quote. It never opens the
  /// app.
  static const refreshPath = '/refresh';

  static const refreshUri = 'perseveo://widget/refresh';

  /// Query parameter of [refreshUri]: the worker's request id, echoed in
  /// [refreshStatusKey] so the worker knows the outcome (and can retry).
  static const refreshIdParam = 'id';

  /// Key where Dart writes `{"id": ..., "outcome": ...}` when a background
  /// refresh finished (`WidgetRefreshOutcome.name`, or `delegated` when the
  /// running app took over). Native code only reads it.
  static const refreshStatusKey = 'hq_widget_refresh_status';
}
