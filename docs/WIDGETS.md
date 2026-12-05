# Home-screen widgets — bridge contract

The Dart side (`lib/features/widgets_bridge/`) writes one JSON **snapshot**
into storage it shares with the native widgets, asks them to redraw, and
applies check-offs made on a widget. The Android (`android/`) and iOS
(WidgetKit extension) widgets read that snapshot and nothing else.

All names below are defined once in
[`lib/features/widgets_bridge/widget_constants.dart`](../lib/features/widgets_bridge/widget_constants.dart).
Native code must use exactly these values. The package is
[`home_widget` 0.10.0](https://pub.dev/packages/home_widget).

## Release A (implementation plan phase 4)

- **Today's habits** lists what the Today tab lists: today's habits of the
  active goals (live, not done, project not archived) plus the habits "Not
  linked to a goal" (`todayHabits` in `lib/features/today/today.dart`,
  applied by `WidgetBridge.buildCurrentSnapshot`; the upcoming days too).
- **Work split** is unchanged. **Focus** (new in Release A, phase 1) shows
  the running focus session's countdown or the next block; the focus timer
  flag is on by default, so the `focus` object is filled for every
  signed-in user.
- **Widgets users can add:** Today's habits, Work split, Focus. Tapping
  Focus opens `/focus`.
- **Daily quote is retired.** It stays registered so a widget already placed
  keeps rendering, but shows a static "This widget is retired" card that
  opens the app (`perseveo://open`) and reads no data. Android hides it from
  the picker (`android:widgetFeatures="hide_from_picker"`, no update period,
  no refresh work). WidgetKit cannot hide a kind, so on iOS it is listed as
  "Daily quote (retired)". The snapshot keeps its `quote` field for format
  compatibility. The older sections below describe the quote as it was.
- **Links:** `perseveo://open`, `perseveo://widget/toggle?...` and the old
  `perseveo://quotes` open the Today tab (`/today`);
  `perseveo://calendar/work-split?date=` opens the Week tab (`/week?date=`).
  Old in-app locations redirect: `/calendar` → `/week`, `/quest` and `/quote`
  → `/today`.

## Storage

| | iOS | Android |
|---|---|---|
| Container | App Group **`group.ro.csm.perseveo`** (`UserDefaults(suiteName:)`) | SharedPreferences file **`HomeWidgetPreferences`** (`HomeWidgetPlugin.getData(context)`) |
| Snapshot key | `hq_widget_snapshot` (String, JSON) | `hq_widget_snapshot` (String, JSON) |
| Work split snapshot key | `hq_widget_worksplit_v1` (String, JSON; see [Work split widget](#work-split-widget)) | `hq_widget_worksplit_v1` (String, JSON) |
| Toggle queue key | `hq_widget_toggle_queue` (internal, see below) | same |
| Refresh status key | – | `hq_widget_refresh_status` (internal: Dart reports a background refresh's outcome to `WidgetRefreshWorker`) |

Runner already has the App Group entitlement
(`ios/Runner/Runner.entitlements`). The widget extension needs the same group.

Native code only **reads** `hq_widget_snapshot`. It must never write either
key. Check-offs go through the interactive callback (see below).

## Snapshot JSON (`version` 3)

```json
{
  "version": 3,
  "date": "2026-10-17",
  "generatedAt": "2026-10-17T06:00:00.000Z",
  "state": "ok",
  "habits": [
    {
      "id": "6f1c…",
      "name": "Walk",
      "emoji": "🚶",
      "color": 4283222512,
      "colorHex": "#4CC9F0",
      "done": false,
      "toggleUri": "perseveo://widget/toggle?habitId=6f1c…"
    }
  ],
  "doneCount": 0,
  "totalCount": 1,
  "quote": {
    "text": "Keep going.",
    "author": "Ada",
    "attribution": "— Ada",
    "day": "2026-10-17"
  },
  "upcoming": [
    { "date": "2026-10-18", "habits": [ { "id": "6f1c…", "name": "Walk", "…": "…", "done": false } ] }
  ],
  "focus": {
    "enabled": true,
    "uri": "perseveo://focus",
    "session": null,
    "next": [
      { "timeBlockId": "3f6c…", "projectId": "9b2d…", "label": "Draft chapter", "project": "Book",
        "color": 4286336511, "colorHex": "#7C4DFF", "date": "2026-10-17", "start": "09:00", "end": "10:30",
        "startsAt": "2026-10-17T06:00:00.000Z", "endsAt": "2026-10-17T07:30:00.000Z" }
    ]
  }
}
```

| Field | Meaning |
|---|---|
| `version` | Schema version: **3** since the focus session's work / break phases (2026-12-02, backward compatible: only new optional fields in `focus.session`); **2** since the `focus` object (2026-11-30); 1 before. Readers must accept any version and ignore unknown fields (the iOS and Android widgets do; neither checks it). A snapshot rewritten by the background refresh or a widget check-off keeps the version it was read with. |
| `date` | The local calendar day (`yyyy-MM-dd`) that the habits and `done` flags belong to. If it is **before today** (the app has not run since midnight), show every habit as not done. A check-off still works and rolls the snapshot over. |
| `generatedAt` | When the snapshot was written (ISO-8601 UTC). Informational only. |
| `state` | `ok`: signed in with at least one habit due today. `signedOut`: show an **"Open Perseveo"** prompt (tap opens `perseveo://open`). `noHabits`: signed in but nothing is due today; show an "Open Perseveo" prompt too, e.g. "No habits today". An unknown or missing value counts as `signedOut`. |
| `habits` | Today's due habits in app order (empty unless `ok`). Archived and deleted habits are never included. |
| `habits[].color` | ARGB as an unsigned 32-bit integer (`0xAARRGGBB`), so read it as a 64-bit integer. `colorHex` is the same colour as `#RRGGBB`. |
| `habits[].toggleUri` | The check-off URI for that habit (see below). |
| `quote` | Today's quote, or `null` when there is none (not loaded yet, offline with no cache). **Also written when `state` is `signedOut`**: the quote of the day is public (`GET /quotes` without an `Authorization` header), so the Daily quote widget shows it without a session; only Today's habits shows "Open Perseveo". `author` is `null` for anonymous quotes; `attribution` is ready to display ("— Unknown" when anonymous). `day` is the local day it is the quote of (`null` in snapshots written before 2026-10-23); when it is before today the quote is yesterday's and the background refresh fetches a new one. Widgets keep showing it meanwhile. |
| `upcoming` | The due habits (same shape as `habits`, `done: false`) of the next 7 days after `date`, precomputed by the app from local data (habits, schedules, the completion log). When `date` is before today, a widget shows the entry for today if there is one (Android: `WidgetSnapshot.kt`), so Today's habits rolls over at midnight even before anything rewrote the snapshot. Empty when signed out. "N times per week" habits are computed with the check-ins known when the snapshot was written. |

| `focus` | The Focus widget's data, see [Focus widget](#focus-widget). `null` when signed out, and missing in version 1 snapshots (show the Focus widget's empty state). |

When no snapshot exists yet (the app has never run), treat it as `signedOut`.

## Widget names (the app refreshes these)

| Widget | Android provider (fully qualified class) | iOS WidgetKit `kind` |
|---|---|---|
| Today's habits | `ro.csm.perseveo.widgets.TodayHabitsWidgetReceiver` | `TodayHabitsWidget` |
| Daily quote | `ro.csm.perseveo.widgets.DailyQuoteWidgetReceiver` | `DailyQuoteWidget` |
| Work split | `ro.csm.perseveo.widgets.WorkSplitWidgetReceiver` | `WorkSplitWidget` |
| Focus | `ro.csm.perseveo.widgets.FocusWidgetReceiver` | `FocusWidget` |

The app calls `HomeWidget.updateWidget` for each pair. A widget that does not
exist yet is skipped silently. If you rename a class or kind, change
`widget_constants.dart` in the same commit.

## When the snapshot is rewritten

The app rewrites the snapshot, and then refreshes both widgets, in these
cases:

- on app start, after the queued check-offs are applied;
- on every `CompletionEvent` and `HabitChangeEvent` (local or remote/sync),
  and whenever the due-today list or the completion log changes;
- when today's quote loads;
- on sign-in and sign-out;
- when the app resumes;
- at local midnight while the app is running (a timer), and on any day change
  noticed on resume.

The bridge's triggers are `ref.listen`s inside `widgetBridgeProvider`, so
`WidgetBridgeBootstrap` must keep that provider **listened to**
(`listenManual`), not just `read` it: Riverpod 3 pauses a provider nobody
listens to, together with its own listeners. With a plain `read`, the work
split snapshot was never written while no screen watched the projects data
(found on a device, covered by a test in `widget_bridge_test.dart`).

Unchanged content is not rewritten. The widgets should still roll over at
midnight on their own: an Android update period or alarm, or an iOS timeline
entry at the next midnight. They do this by using today's `upcoming` entry
(or, without one, treating an older `date` as "all not done"). On Android a
background job also rewrites the snapshot with today's quote; see the next
section.

## Daily roll-over without the app (Android)

**Bug (reported 2026-10-23, Galaxy S24 Ultra):** the Daily quote widget kept
yesterday's quote until the app was opened and closed. **Root cause:** the
midnight alarm (`MidnightRefresh`, home_widget's `HomeWidgetScheduler`) and
`updatePeriodMillis` only made the Glance widgets *re-render the stored
snapshot*. Nothing rewrote that snapshot until the app ran: only the running
app fetched the quote (`GET /quotes` needs the user's bearer token, see
`supabase/API.md`), and its in-app midnight `Timer` does not run when the app
is not running, nor while the phone sleeps (Dart timers stop during deep
sleep). The habits widget had the same issue in a milder form: it showed
yesterday's list, unchecked, instead of today's due habits.

**Fix:** a background refresh that rolls the snapshot over and fetches today's
quote, with no new Flutter dependency:

1. **Scheduling, native (`widgets/WidgetRefresh.kt`).** Jetpack WorkManager
   (`androidx.work`, already in the APK: home_widget 0.10 runs its background
   callback on it) runs `WidgetRefreshWorker`:
   - a one-off **a minute after every local midnight** (unique name per night,
     no constraint, so the habits roll over offline too; each run arms the
     next night);
   - a **periodic safety net every 4 h**, network-constrained (with
     exponential backoff from 15 min), which also catches up after a reboot,
     Doze or a missed midnight;
   - after an offline midnight run, a network-constrained **catch-up** that
     runs as soon as there is a connection.

   The work is armed from the widget receivers' `onUpdate` (KEEP policy, so
   repeated calls are cheap) and cancelled when the last widget is removed:
   no widget, no background work.
2. **The worker wakes Dart** through home_widget's background callback with
   `perseveo://widget/refresh?id=<uuid>` (`HomeWidgetBackgroundWorker`, the
   same headless engine as widget check-offs). It waits up to 30 s for Dart to
   write `{"id", "outcome"}` under `hq_widget_refresh_status`, which keeps the
   process alive during the fetch and lets WorkManager retry: `retryLater`
   makes the periodic and catch-up runs retry with backoff.
3. **Dart does the work (`widget_background_refresh.dart`)**, reusing the app's
   code (no HTTP or auth in Kotlin):
   - If the app is alive in the same process (its `IsolateNameServer` port
     answers within 3 s), the app does it itself
     (`WidgetBridge.refreshFromBackground`: day roll-over, today's quote,
     snapshot write), because its isolate owns the session and the Hive boxes.
   - Otherwise the session is read from secure storage (a failing read is
     *not* treated as a sign-out). Habits roll over locally from `upcoming`
     (`WidgetSnapshot.rolledOverTo`) and are written at once. If `quote.day`
     is not today, the quote is fetched through the app's own
     `quotesApiProvider` → `AuthenticatedTransport` → `AuthController` in a
     short-lived `ProviderContainer`. An expired access token is refreshed
     first (and the new session stored), and a 401 is refreshed and retried
     once, exactly as in the app. The snapshot is re-read just before the
     quote is written, so a widget check-off made meanwhile is kept.
   - Hive is never opened in the background.

| Situation | Result |
|---|---|
| Online, signed in | Today's habits (not done) and today's quote; both widgets refreshed. |
| Snapshot already today's, with today's quote | Nothing written, **no network call** (the common periodic run). |
| Offline / server error | Habits roll over; yesterday's quote stays; retried (catch-up / backoff / next periodic run). The snapshot is never wiped. |
| No stored session | The `signedOut` snapshot (Today's habits: "Open Perseveo") **with today's quote**, fetched anonymously (no `Authorization` header) when the stored quote is not today's. 401 (public read not live yet) or 404: the old quote stays, outcome `signedOut`. Offline / 5xx: the old quote stays, `retryLater`. |
| Refresh token rejected | `AuthController` clears the session as the app would; then as "No stored session". |
| Session storage unreadable | Nothing changes; retried later. |
| Stored session, but no snapshot yet / snapshot says signed out | Left to the app (it has not caught up with the sign-in). |
| No quotes on the server (404) | The old quote is kept. |

**Token rotation across isolates.** If the background refresh rotates the
refresh token while the app process is starting, the app may still hold the
old token. When its refresh is then rejected, `AuthController` first re-reads
the stored session and adopts a newer one instead of signing out
(`auth_controller_test.dart`).

**Battery.** At most one run per night plus one every 4 h, and only while a
widget exists. Typical runs read SharedPreferences and exit without network.
No exact alarms or wake locks are added (the existing midnight re-render
alarm is unchanged), and WorkManager batches the runs into Doze maintenance
windows.

**Deep links are unaffected.** The refresh URI only ever goes to the
background receiver and never opens `MainActivity`. The "consumed once"
handling of widget links (3987db2) is unchanged.

> **Not yet verified on a device.** The daily roll-over fix was merged on the
> strength of `flutter analyze`, `flutter test` and `flutter build apk --debug`
> only; the phone was not connected. Use the steps below to check it.

**Check it on a device (debug build):**

```sh
adb -s <serial> shell run-as ro.csm.perseveo \
  cat shared_prefs/HomeWidgetPreferences.xml        # see hq_widget_snapshot
# Make the snapshot stale: copy the file out, change "date" and quote "day"
# to yesterday (and the quote text), push it back with run-as, then
# force-stop the app so the edited prefs are re-read.
adb -s <serial> shell am force-stop ro.csm.perseveo
adb -s <serial> shell dumpsys jobscheduler | grep -B2 -A10 ro.csm.perseveo  # find the WorkManager job id
adb -s <serial> shell cmd jobscheduler run -f ro.csm.perseveo <job id>
adb -s <serial> logcat -s HabitQuestWidgets WidgetBridge   # "Widget refresh (periodic): updated"
```

Tests: `test/features/widgets_bridge/widget_background_refresh_test.dart` (day
roll-over, offline, server error, signed out, token refresh, rejected refresh,
unreadable session, unchanged snapshot on failure) and
`widget_bridge_test.dart` (app-alive path).

## Signed out: the Daily quote widget still shows the quote

> **Not yet verified on a device, and needs the backend deployed.** Merged on
> the strength of `flutter analyze`, `flutter test` and `flutter build apk
> --debug` only. Until the public-read `quotes` function (a8ff71e) is deployed
> to the live project, signed-out users only see a quote already cached on the
> phone.

Since 2026-10-23 the quote of the day is public: `GET /quotes` (today and
history) answers callers with **no `Authorization` header** (`loved: false`;
see "Signed-out reads" in `supabase/API.md`). The anon key is sent as
`apikey` only, never as a bearer token (that gets 401).

- **App:** `AuthenticatedTransport.send(..., allowAnonymous: true)` (used by
  `HttpQuotesApi` for the `GET /quotes` reads) sends no token when signed
  out, or retries once without one when a rejected token cannot be
  refreshed. `todayQuoteProvider` then loads the quote signed out too,
  caches it in the `quotes_cache` box under an anonymous owner, and falls
  back to the last cached quote on 401/offline. The bridge writes it into
  the `signedOut` snapshot. `quote-loves` still needs a session.
- **Background refresh:** see the table above (anonymous fetch, old quote
  kept on failure). The midnight roll-over works in both states.
- **Android widget:** `WidgetSnapshot.kt` reads `quote` in every state, so
  the Daily quote widget shows it; Today's habits keeps "Open Perseveo".
- **Tap while signed out:** `perseveo://quotes` → `/habits/quotes` →
  the auth gate sends it to `/quote`, the **public quote screen**, the only
  route allowed signed out. Back (system or app bar) goes to `/login`. The
  heart remembers the quote and opens `/login?from=/habits/quotes`; after
  signing in the Quotes screen opens and completes the love. Signed in, the
  same link opens the Quotes screen above Habits as before (and `/quote`
  redirects there). Links are still consumed once (see Deep links).
- **Not deployed yet?** If the live `quotes` function still answers 401 to
  anonymous reads, the app and the widget keep the last cached quote (or
  show "Today's quote appears here." / an error with Retry on the public
  screen). Nothing crashes, and the background refresh does not retry in a
  loop (401 → `signedOut`, not `retryLater`).

### What the iOS widget would need for signed-out quotes (not done)

The Dart side already writes the quote into the `signedOut` snapshot on iOS
too (same bridge), so the iOS Daily quote widget shows it when the app has
run signed out. Not done here (ios/ not edited, and it cannot be built on
this Mac):

1. Rendering: by reading the code, `WidgetSnapshot.swift` already keeps
   `quote` for the `signedOut` state and `DailyQuoteWidget.swift` only shows
   its "Open Perseveo" prompt when there is no quote, so no change should
   be needed; confirm on a device. Optionally reword that prompt's
   signed-out message ("Sign in to get a quote every day."), which now only
   shows before the first quote was fetched.
2. The tap URL is unchanged (`perseveo://quotes`); the Dart router handles
   signed-out vs signed-in, so nothing to change there.
3. Without the app running, the iOS quote still does not roll over at
   midnight (see below); signed out, option 3 below gets simpler: the
   extension could call `GET /quotes?date=` itself with only the `apikey`
   header (no session, no keychain sharing), and fall back to the stored
   quote on any error.

## iOS: same problem, not fixed yet

The WidgetKit timeline (`ios/HabitQuestWidgets/WidgetSnapshot.swift`) has one
entry now and one at the next local midnight, both built from the *same*
stored snapshot. So the iOS Daily quote widget also shows yesterday's quote
until the app runs. iOS gives no reliable way to run Dart on a schedule:
`BGAppRefreshTask` runs when the system decides, and not at all after a
force-quit. What iOS would need (not done here: the iOS project cannot be
built on this Mac):

1. **Habits:** in `WidgetContent.from`, use the snapshot's `upcoming` entry
   for the entry's day when `date` is older (the Dart side already writes
   it), as `WidgetSnapshot.kt` does.
2. **Quote, offline-proof:** have the app also write the next few days'
   quotes. `GET /quotes?date=` accepts future dates, so this is a Dart-only
   change, e.g. an `upcomingQuotes: [{day, text, author}]` field. The timeline
   would then show the right quote in its midnight entry with no network.
   This also helps Android when the phone is offline at midnight. It was not
   done here because a quote edited or rescheduled later by an admin would
   only be picked up on the next fetch.
3. **Or fetch in the extension:** `getTimeline` may make a network request,
   but it needs the session. That means sharing it through a keychain access
   group (Runner and the extension) and re-implementing `auth-refresh` in
   Swift, i.e. duplicated auth logic. Option 2 is preferred.


## Deep links

| URI | Effect when it opens the app |
|---|---|
Release A targets (see [Release A](#release-a-implementation-plan-phase-4)
above; the paragraph after the table describes the older Habits/Quotes
stack):

| URI | Effect when it opens the app |
|---|---|
| `perseveo://open` | Today tab, `/today` (header taps, "Open Perseveo" state, the retired Daily quote widget) |
| `perseveo://quotes` | Today tab (the Quotes card and widget are retired) |
| `perseveo://calendar/work-split?date=yyyy-MM-dd` | Week tab on the work split, on the ISO week of `date` (Work split widget: a day or the header). Missing or invalid `date` (strict `yyyy-MM-dd`, e.g. `2026-02-30` is invalid): this week. In-app route: `/week?date=…`. |
| `perseveo://projects/<projectId>` | The project's details, stacked on the Goals list (Back returns to the list). Work split widget: a session tap. An unknown id shows the screen's "Project not found" state. `perseveo://projects` alone: the Goals list. |
| `perseveo://focus` | The focus timer, `/focus` (Focus widget tap): the running or paused session, or its calm empty state. |
| `perseveo://focus/start?block=<timeBlockId>&date=<yyyy-MM-dd>` | `/focus/start` for that block session (the same target as the start reminder's **Start focus** action). |
| `perseveo://widget/toggle?habitId=<id>` | Toggles today's check-in of `<id>` through `HabitService.toggleCompletion`, then shows the Today tab. Use this as the fallback on iOS < 17. Duplicate deliveries within 3 s are ignored. |

**Each link is consumed exactly once.** The app maps it to one navigation
that keeps the Habits tab underneath (`perseveo://quotes` → `/habits/quotes`,
i.e. Quotes stacked on Habits; `…/quotes/saved` → `/habits/quotes/saved`).
Back from Quotes therefore returns to Habits, and a later launcher start shows
Habits. (Bug fixed on 2026-10-18: the link used to replace the whole stack with
`/quotes`, so on Android 12+ Back moved the still-alive activity to the
background on Quotes, and every launcher start resumed it there until a force
stop. iOS had the same Dart-side stack: Quotes with no way back.) On Android,
`MainActivity` also replaces a widget link with a plain launcher intent when
the system replays it: when the activity is re-created with saved state after
process death, or when it is relaunched from Recents
(`FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY`). The Dart side does not read any
"initial launch" URI on resume (`HomeWidget.initiallyLaunchedFromHomeWidget`
is not used). Regression test: `test/features/widgets_bridge/widget_deep_link_test.dart`.

> **Not yet verified on a device.** This fix was merged on the strength of
> `flutter analyze`, `flutter test` and `flutter build apk --debug` only; the
> phone was not connected. To check it: tap the Daily quote widget (Quotes
> opens), press Back, then start the app from the launcher icon; it must open
> on Habits.

The `habitId` is URI-encoded (`Uri.encodeQueryComponent`); use the
`toggleUri` field as given. Both platforms already register the `perseveo`
scheme (Android intent filters for the hosts `open`, `quotes`, `widget`,
`calendar`, `projects` and `focus`, all also in `MainActivity.WIDGET_HOSTS` so a
replayed link is dropped; `CFBundleURLSchemes` on iOS covers every host).

## Work split widget

One home-screen widget with three displays, **Today**, **Week** and
**Month**, showing the projects' time-block sessions (the Calendar's
"Work split") and goal deadlines. The display is a per-widget-instance
setting owned by the native side (Android: configuration activity / header
toggle, stored per `appWidgetId`; iOS: AppIntent configuration). The app
writes one snapshot for all three.

### Names

| | Value |
|---|---|
| Snapshot key (App Group `group.ro.csm.perseveo` / `HomeWidgetPreferences`) | **`hq_widget_worksplit_v1`** (String, JSON) |
| Android receiver (fully qualified `GlanceAppWidgetReceiver` subclass) | **`ro.csm.perseveo.widgets.WorkSplitWidgetReceiver`** |
| iOS WidgetKit `kind` | **`WorkSplitWidget`** |
| Dart constants | `WidgetConstants.workSplitSnapshotKey`, `androidWorkSplitProvider`, `iosWorkSplitKind`, `workSplitUri(day)`, `projectUri(id)` |

Native code only **reads** the key. It is independent of `hq_widget_snapshot`
(the habit widgets): the app refreshes the Work split widget only when the
work split snapshot changes, and the habit widgets only when theirs does.

### JSON (`version` 1)

```json
{
  "version": 1,
  "state": "ok",
  "today": "2026-11-29",
  "generatedAt": "2026-11-29T08:00:00.000Z",
  "weekStart": "2026-11-23",
  "nextWeekStart": "2026-11-30",
  "monthStart": "2026-11-01",
  "nextMonthStart": "2026-12-01",
  "rangeStart": "2026-10-26",
  "rangeEnd": "2027-01-03",
  "projects": {
    "3f6c0e1a-…": { "name": "Book", "color": 4286336511, "colorHex": "#7C4DFF" },
    "9b2d47c0-…": { "name": "Gym", "color": 4281255094, "colorHex": "#2EC4B6" }
  },
  "days": {
    "2026-11-29": {
      "sessionCount": 2,
      "sessions": [
        { "start": "07:15", "end": "08:00", "projectId": "9b2d47c0-…", "label": "Gym", "attended": true },
        { "start": "09:00", "end": "10:30", "projectId": "3f6c0e1a-…", "label": "Draft chapter", "attended": false }
      ],
      "deadlineCount": 0,
      "deadlines": []
    },
    "2026-12-15": {
      "sessionCount": 0,
      "sessions": [],
      "deadlineCount": 1,
      "deadlines": [
        { "goalId": "c81e…", "projectId": "3f6c0e1a-…", "title": "Ship v1", "done": false }
      ]
    }
  }
}
```

| Field | Meaning |
|---|---|
| `version` | `1`. New fields may be added at any time (ignore unknown fields). A breaking change gets a **new key** (`hq_widget_worksplit_v2`), so a widget built for v1 never sees v2 JSON. |
| `state` | `ok`: signed in; `days` holds the data (it can be empty: no time blocks). `signedOut`: show an "Open Perseveo" prompt (tap: `perseveo://open`). Unknown or missing value, or no snapshot at all (app never run): treat as `signedOut`. |
| `today` | The local day (`yyyy-MM-dd`) the snapshot was built on. |
| `generatedAt` | When it was written (ISO-8601 UTC). Informational only. |
| `weekStart`, `nextWeekStart` | Mondays (`yyyy-MM-dd`) of the ISO week holding `today` and of the next week. |
| `monthStart`, `nextMonthStart` | The 1st of `today`'s month and of the next month. |
| `rangeStart`, `rangeEnd` | Inclusive range of days covered: from the Monday of the week holding `monthStart` to the Sunday of the week holding the last day of the **next** month. It therefore contains this and next week and the complete Monday-first grids (leading and trailing days) of this and next month. |
| `projects` | Map **project id → project** for every project referenced in `days` (and only those). `color` is ARGB as an unsigned 32-bit integer (`0xAARRGGBB`, opaque; read it as a 64-bit integer), `colorHex` the same colour as `#RRGGBB`. The colour is the app's `projectColor(id)` (stable per id, same on every device). `name` is cut to 40 characters (with `…`). |
| `days` | Map **`yyyy-MM-dd` → day**, only for days in the range that have at least one session or deadline, ascending. **A day inside the range that is not in `days` is empty** (no sessions, no deadlines). A day outside the range is unknown (see "Rendering rules"). |
| `days[].sessionCount` | The day's real number of sessions (before the cap). |
| `days[].sessions` | At most **6** sessions, sorted by start time, then end time (the earliest ones). Show "+N" with `N = sessionCount − sessions.length` when positive. |
| `sessions[].start`, `.end` | Local **wall-clock** `HH:mm` (24 h, zero-padded) on that day; `end` is always after `start` (sessions never cross midnight). Position blocks by these times; never convert them through UTC (see DST below). |
| `sessions[].projectId` | Key into `projects` (name and colour). Tap: `perseveo://projects/<projectId>`. |
| `sessions[].label` | Ready to display: the time block's label, or the project name when the block has none. Cut to 40 characters. |
| `sessions[].attended` | The user marked this session attended (show a tick). |
| `days[].deadlineCount` | The day's real number of goal deadlines. |
| `days[].deadlines` | At most **3** goals whose deadline is that day: `goalId`, `projectId` (key into `projects`), `title` (cut to 40 characters), `done` (the goal's status is Done; e.g. show the flag dimmed or ticked). Show "+N" with `deadlineCount − deadlines.length`. |

**What is included.** Every session of every time block of the
**non-archived** projects (same rule as the Calendar's Work split view), with
the attended marks; the deadlines of the non-archived projects' goals,
whatever their status. Deleted records never appear.

**Size.** At most 6 sessions and 3 deadlines per day, 40-character texts,
empty days omitted, and project names/colours stored once in `projects`.
The range is at most 10 weeks (70 days), so a very busy schedule (10
projects × 3 daily blocks) stays under 64 KB; a typical one is a few KB.

### Rendering rules (native)

- **Which day is today.** Use the device's local date, **not** `today`.
  After midnight (or a week/month boundary) the widget keeps working from
  the same snapshot: the next week and the next month are in the range.
  - Today display: `days[<local date>]`.
  - Week display: the 7 days from the Monday of the local date's week.
  - Month display: the Monday-first grid of the local date's month (leading
    and trailing days included).
- **Stale snapshot.** If the local date is after `rangeEnd` (the app has not
  run for more than a month), or a needed day is before `rangeStart`, the
  data is unknown: show an "Open Perseveo" prompt rather than an empty
  calendar. Within the range, a missing day means "nothing that day".
- **Session text: the project name first.** The main text of a session is
  `projects[projectId].name`. `label` is shown as a detail only when it
  differs from the name (trimmed, case-insensitive), never twice; when the
  project is missing from `projects`, `label` is the main text. No snapshot
  field was added for this (the name was already in `projects`).
  - **Today rows**: the project name (bold) with the time on the right, and
    the label as a smaller second line when it differs. Narrow widgets
    (Android under 180 dp, iOS small) show "Project · label" on one line
    and the time on the other. The iOS Lock Screen uses "Project · label".
  - **Week blocks**: the project name inside the coloured block (10 sp/pt,
    one line, cut with "…") when a readable line fits: at least 14 dp/pt
    tall (Android: `10sp × 1.25 × fontScale + 2 dp`) and wide enough for 3
    characters (Android estimates 0.5 em per character; iOS needs 18 pt and
    lets SwiftUI truncate). Shorter or narrower blocks stay colour-only.
    The text is white or near-black (`#1C1B1F`), whichever has the higher
    WCAG contrast ratio with the project colour. Project colours do not
    change with the theme, so the choice is the same in light and dark.
    Helpers: Android `WorkSplitText.kt` (unit-tested in
    `WorkSplitTextTest`), iOS `WorkSplitSessionTitle` and
    `WorkSplitPalette.textRGB(onRGB:)` in `WorkSplitSnapshot.swift`.
  - **Month**: unchanged (dots only).
- **Month cells** show coloured dots or bars from `sessions[].projectId`
  colours (first few) and "+N" from `sessionCount`, plus a deadline marker
  when `deadlineCount > 0`.
- **Taps.** A session: `perseveo://projects/<projectId>`. A day, a column
  or the header: `perseveo://calendar/work-split?date=<yyyy-MM-dd>` (the
  day tapped; the header uses the local date). Build them exactly like
  this; ids are UUIDs, so no escaping is needed in practice (URI-encode
  them anyway if you build them generically).
- **Midnight roll-over.** Android: re-render at local midnight (the existing
  `MidnightRefresh` alarm / `updatePeriodMillis`). iOS: a timeline entry at
  the next local midnight (and optionally at session starts).

### DST

Days are calendar days (`yyyy-MM-dd`) and times are wall-clock `HH:mm`, so a
DST change never moves, drops or duplicates a session: a 09:00 block is at
09:00 on the day the clocks change. Lay out by minutes since midnight
(`hh*60+mm`), not by elapsed time. On a "spring forward" day a session that
starts inside the skipped hour (e.g. 02:30 in Europe) is still listed at
02:30 (the in-app session sheet shows the platform's adjusted time).

### iOS (WidgetKit)

Files: `ios/HabitQuestWidgets/WorkSplitSnapshot.swift` (constants, lenient
`Decodable` model, ISO-week calendar helpers, `WorkSplitContent.status`,
timeline builder, palette) and `WorkSplitWidget.swift` (intent, providers,
widgets, views). Kind `WorkSplitWidget`, in the existing `HabitQuestWidgets`
extension; it reads `hq_widget_worksplit_v1` from
`UserDefaults(suiteName: "group.ro.csm.perseveo")`.

- **Configuration.** iOS 17+: `AppIntentConfiguration` with
  `WorkSplitConfigurationIntent` (*Display*: Today / Week / Month, default
  Today), families small, medium, large and `accessoryRectangular`. The
  drawn display is `WorkSplitDisplay.effective(for:)`: small and Lock Screen
  → Today; medium → Today or Week (Month → Week); large → Week or Month
  (Today → Week). iOS 15–16: `StaticConfiguration`, Today in small/medium
  (+ `accessoryRectangular` on 16), Month in large. **Why the split:** the
  deployment target is iOS 15 and AppIntent configurations need iOS 17;
  raising the extension's target would drop every Perseveo widget on iOS
  15–16, and a SiriKit `.intentdefinition` needs Xcode's code generation.
  `WidgetBundleBuilder` has no `else` for `if #available`, so
  `HabitQuestWidgetsMain` (`@main`) calls `HabitQuestWidgetsBundle.main()`
  on iOS 17+ and `HabitQuestWidgetsLegacyBundle.main()` below; both
  register the same kind, so `reloadTimelines(ofKind: "WorkSplitWidget")`
  reaches whichever is active.
- **Day selection and stale data.** "Today" is the entry date's local day;
  the snapshot's `today` is ignored. `status` is `signedOut` without a
  snapshot or when `state != "ok"`, and `stale` when the local date is after
  `rangeEnd` or any day the display needs (the day, the week, or the
  month grid) is outside `rangeStart…rangeEnd` (days after `rangeEnd` are
  unknown too, e.g. the January grid on 2 January with a range ending
  3 January). Both show an "Open Perseveo" prompt that opens
  `perseveo://open`; signed out it says "Sign in to see your work split".
- **Counts.** "+N" is always `sessionCount − shown` (Today: shown rows;
  Week: `sessions.length`; Month: the 3 dots), deadlines
  `deadlineCount − shown`.
- **Taps.** `widgetURL` = `perseveo://calendar/work-split?date=<local
  date>` (header and anywhere else; the only target in small and on the
  Lock Screen). Medium/large: `Link`s per session row
  (`perseveo://projects/<id>`), per week column and per month cell
  (`…work-split?date=<that day>`).
- **Timeline.** Entries now, at every future start and end of today's
  listed sessions (Today display: the current block is highlighted, past
  ones dimmed), and at the next local midnight; policy `.atEnd`. Layout uses
  `hh*60+mm`; session instants are only used to schedule entries (a time in
  a DST gap is skipped).
- **Gallery.** Without an `ok` snapshot the gallery preview shows sample
  data (`WorkSplitContent.sample`).

### When the app rewrites it

`WidgetBridge` (`widget_bridge.dart`) builds it with `buildWorkSplitSnapshot`
next to the habit snapshot, writes it only when its content (everything but
`generatedAt`) changed, then calls `HomeWidget.updateWidget` for
`WorkSplitWidgetReceiver` / `WorkSplitWidget` only:

- on app start and on every resume (forced write);
- on every change of the projects data (`projectsDataProvider`: projects,
  goals, time blocks and session marks, local or synced);
- on sign-in and sign-out (`authControllerProvider`; signed out writes the
  `signedOut` state);
- on day change: the midnight timer while the app runs, and a day change
  noticed on resume or on the next write (`todayProvider`).

It is not written while auth or the projects data are still loading. The
Android background refresh (`WidgetRefreshWorker`) does not rewrite it (it
never opens Hive); the next week and month in the snapshot cover
the time until the app runs again.

## Focus widget

The focus timer on the home screen (implementation plan phase 1, "Timer
widget"; focus timer contract: [`docs/FOCUS.md`](FOCUS.md)). It reads the
**`focus` object of `hq_widget_snapshot`** (no separate key: the existing
bridge, one more field). Tap anywhere: `perseveo://focus` → `/focus`
(signed out: `perseveo://open`).

### `focus` object

| Field | Meaning |
|---|---|
| `enabled` | `FeatureFlags.focusTimer` (on by default in Release A). `false`: `session` is `null` and `next` empty, so the widget shows its empty state ("No next block"). The widget is registered either way. |
| `uri` | `perseveo://focus`, the tap target. |
| `session` | The running or paused focus session (`FocusService.active`), or `null`. |
| `session.label` / `.project` | The block label (else the project name) / the project name, cut to 40 characters. `projectId`, `timeBlockId`, `date` (`yyyy-MM-dd`) and `id` identify it. |
| `session.color`, `.colorHex` | The project colour, as in the Work split snapshot. |
| `session.startedAt`, `.plannedEnd` | ISO-8601 UTC instants. **Running: count down to `plannedEnd`.** A resume moves `plannedEnd` (the app rewrites the snapshot on that event). |
| `session.paused`, `.pausedAt`, `.remainingSeconds` | Paused: `paused: true`, `pausedAt` set, and `remainingSeconds` the **frozen** time left (`plannedEnd − pausedAt`) to show without ticking. Running: `paused: false`, both `null` (a ticking value would rewrite the snapshot on every write). |
| `session.phased` | v3. `true` when the block has more than one work / break phase (docs/FOCUS.md "Work and break phases"); `false` for a plain timer (break 0, or a session started on another device). Missing in v2: treat as `false`. |
| `session.phase`, `.nextPhase` | v3. The phase at the write time, `work` or `break`, and the one after it (`null` when the block ends with it). |
| `session.phaseEndsAt` | v3. Running: when the current phase ends (UTC; `plannedEnd` for a plain timer). `null` while paused. |
| `session.phaseRemainingSeconds` | v3. Paused: the frozen time left in the current phase. `null` while running. |
| `session.cycle`, `.cycles` | v3. The current work cycle and the number of work cycles ("Work 2/3"). |
| `session.phases` | v3. Running: the phases from the current one to the block's end (at most 24), each `{ "kind": "work"|"break", "cycle", "startsAt", "endsAt" }` (UTC). **Count down to the end of the phase that contains `now`**, so the widget switches phase without the app. Empty while paused (a resume rewrites the snapshot). |
| `next` | At most **5** coming block sessions, soonest first: those of the non-archived projects from today to 7 days ahead whose end is after the write time, without the running session's one, sessions already marked attended and sessions already focused on. A block already in progress is included (it has not ended). |
| `next[].label`, `.project`, `.color`, `.colorHex` | As for `session`. |
| `next[].date`, `.start`, `.end` | The session's identity day (`yyyy-MM-dd`; for a session moved by the missed-block sheet, its ORIGINAL day, as used by `perseveo://focus/start`) and its wall-clock `HH:mm` at its current place. Show the day from `startsAt`, which is always where it now takes place. |
| `next[].startsAt`, `.endsAt` | The same start and end as UTC instants (for countdowns, timeline entries and alarms). |

### Rendering rules (both platforms)

At a moment `now` (the entry date / the render time):

1. Signed out (`state` not `ok`/`noHabits`, or no snapshot): "Open Perseveo".
2. No `focus`, or `enabled` false: the empty state, **"No next block"**.
3. A paused `session`: its label, the frozen `remainingSeconds`, "Paused"
   (with `phased`: the frozen `phaseRemainingSeconds`, "Paused · Work" /
   "Paused · Break").
4. A running `session` with `plannedEnd > now`: its label and a live
   countdown to `plannedEnd`, "Until HH:mm". With `phased` (v3): the
   countdown runs to the end of the `phases` entry containing `now`, and
   the state line reads "Work 2/3 · until HH:mm" or "Break · until HH:mm"
   (the phase's end). Past `plannedEnd` the app
   finishes it on its next run; the widget moves on to rule 5 meanwhile.
5. The first `next` entry with `endsAt > now`: "Now · Until <end>" when
   `startsAt <= now`, else "Next block", its label and "Today/Tomorrow/<weekday>
   · <start>" (medium: also "start – end").
6. Otherwise the empty state.

The widget re-renders by itself at `plannedEnd`, at each phase end, at each `next` start and
end, and at local midnight, so it moves along without the app. The project
name is shown under the label when it differs (like the Work split widget).
Light and dark follow the system on both platforms; the project colour is
the accent.

### iOS (`ios/HabitQuestWidgets/FocusWidget.swift`)

Kind `FocusWidget`, `StaticConfiguration`, families **small and medium**,
plus **`accessoryRectangular`** (lock screen) from iOS 16, in both bundles
(iOS 15+). Compact layouts (2026-12-02, after "too much empty space"
feedback): no `Spacer`s; small is one tight stack (header, label, countdown,
status) centred vertically; medium puts the header, label and status on the
left and the big countdown on the right, both centred, so the short, wide
widget has no empty band; the lock screen shows three lines (label,
countdown, "Until HH:mm" / "Work 2/3 · until HH:mm" / "Break · until HH:mm" /
"Paused" / the next block's time). The countdown is `Text(timerInterval:
now...end, countsDown: true)` (`end` = the current phase's end, else
`plannedEnd`) on iOS 16+ (it stops at 0:00) and
`Text(plannedEnd, style: .timer)` on iOS 15; it ticks without the app or a
timeline reload. Timeline: entries now, at the changes above (**including
every phase end**, so a new entry counts down the next phase) and at the
next midnight (at most 24 change entries), policy `.atEnd`. Dates are decoded as ISO-8601 with or without
fractional seconds. The gallery shows a sample running session until the app
has written a snapshot.

### Android (`widgets/FocusWidget.kt`, `widgets/FocusSnapshot.kt`)

`FocusWidgetReceiver` (Glance, like the other widgets), provider info
`res/xml/focus_widget_info.xml`: **one row by default** (target 4×1;
`minWidth` 250dp × `minHeight` 40dp before Android 12), resizable from 2×1
(`minResizeWidth` 110dp, `minResizeHeight` 40dp) up to 530×300dp; preview
layout `widget_focus_preview` and image `widget_focus_preview_image` show
the one-row layout. Before 2026-12-02 it was 2×2 (110×110dp minimum), which
left a lot of empty space.

`SizeMode.Responsive` with four sizes:

| Size | When | Layout |
| --- | --- | --- |
| `ROW_NARROW` 110×40dp | 1 row, 2 cells | Label over a short state line ("Until 10:30", "Paused", "Today · 10:00") on the left, the countdown (22sp) on the right. |
| `ROW` 180×40dp | 1 row, 3+ cells (default 4×1) | The same, the state line also names the project ("Until 10:30 · Book", "Next · Today · 10:00"), countdown 26sp. |
| `SMALL` 110×110dp | 2+ rows, narrow | The stacked layout: header, label, project, countdown (28sp), state. |
| `MEDIUM` 250×110dp | 2+ rows, wide | The stacked layout, countdown 34sp. |

The one-row layout has 4dp vertical padding and no header (the accent bar and
the countdown identify it); the empty and signed-out states are two lines
("No next block" + hint, "Open Perseveo" + "Sign in to see your focus
timer."). The countdown
is a **`Chronometer` in a RemoteViews** (`res/layout/widget_focus_chronometer.xml`,
or `widget_focus_chronometer_compact.xml` in one row: wrap width, no font
padding; `countDown`, embedded with Glance's `AndroidRemoteViews`): its base is
`elapsedRealtime() + (end − now)` (`end` = the current phase's end from
`phases`, else `plannedEnd`), so it ticks with no update. In
`onUpdate` the receiver arms home_widget's `HomeWidgetScheduler` for the
change moments (+1 s; **phase ends included**) and the next midnights, so
the view is replaced at each phase end and at `plannedEnd` before the
chronometer would go negative. The one-row layout keeps its shape: the
state line becomes "Work 2/3 · until 10:50 · Book" / "Break · until 11:00". Parsing and the
rules are pure (`FocusSnapshot.contentAt`, `changesAfter`) and unit-tested in
`FocusSnapshotTest`.

### When the app rewrites it

The `focus` object is part of the normal snapshot write (`WidgetBridge`),
so every trigger listed above applies, plus **every `FocusEvent`**
(`started`, `paused`, `resumed`, `breakSkipped`, `finished`, `abandoned`, `synced`; the bridge
listens to `FocusService.events` when the flag is on). The bridge refreshes
only the widgets whose part changed: a focus event redraws the Focus widget
(`FocusWidgetReceiver` / `FocusWidget`), a check-off the habit and quote
widgets. While the projects data are still loading it keeps the last
written `focus`. The Android background refresh and widget check-offs keep
the `focus` object as they found it.

> **Not yet verified on a device.** Built with `flutter build apk --debug`
> and `flutter build ios --debug --no-codesign`, tested with `flutter test`
> (`widget_focus_test.dart`, the "focus widget" group of
> `widget_bridge_test.dart`) and the Android unit tests; no phone or
> simulator was used. To check: place the widget, start a focus session in
> the app (the focus timer is on by default since Release A), leave the
> app; the countdown must tick, freeze on pause, and switch to the next
> block at the planned end. The Release A device checks (a separate task)
> cover this; update this note with their result. The compact one-row
> layout (2026-12-02) was also only built, not placed on a phone (the S24
> Ultra was not connected): check it fits one row at 4×1 and 2×1 and
> switches to the stacked layout when resized to two rows. The work / break
> phases (snapshot v3, 2026-12-02) were also only built and unit-tested
> (`FocusSnapshotTest`, `widget_focus_test.dart`), not placed on a phone
> (not connected): check the countdown switches from work to break and back
> at the phase ends with the app closed, on both platforms.

## Check-off from a widget (interactive, app not opened)

**Mechanism: the home_widget interactive background callback plus a
queue that the app applies.**

1. The widget fires `perseveo://widget/toggle?habitId=<id>` through
   home_widget's interactive callback:
   - **Android:** `HomeWidgetBackgroundIntent.getBroadcast(context, Uri.parse(toggleUri))`
     as the checkbox's click PendingIntent. The receiver
     `es.antonborri.home_widget.HomeWidgetBackgroundReceiver` is already
     declared in `AndroidManifest.xml`.
   - **iOS 17+:** an `AppIntent` whose `perform()` calls
     `await HomeWidgetBackgroundWorker.run(url: URL(string: toggleUri), appGroup: "group.ro.csm.perseveo")`.
     The intent file must be a member of **both** the Runner and widget
     targets. Runner's `AppDelegate` must also call
     `HomeWidgetBackgroundWorker.setPluginRegistrantCallback { registry in GeneratedPluginRegistrant.register(with: registry) }`
     so that the headless engine has the home_widget plugin. The iOS widget
     task adds this.
2. Dart's `widgetInteractivityCallback` runs in a headless background isolate.
   It flips that habit's `done` in the snapshot, appends the wanted state
   (`{id, habitId, date, done, at}`) to `hq_widget_toggle_queue`, and
   refreshes the widgets. **The widget therefore updates at once.** If the
   app is running, it also signals the app through an `IsolateNameServer`
   port.
3. The app applies the queue through `HabitService.setCompletion`, the call
   behind `toggleCompletion`, so XP, streaks, reminders and sync behave
   exactly like an in-app check-off. It does this right away if it is
   running, otherwise on its next start or resume. Entries carry the wanted
   state, not a flip, so applying them is idempotent. Repeated taps collapse
   to the last state. Entries for deleted habits or future days are dropped.
   An entry tapped before midnight applies to that day.

**Why not run `HabitService` in the background isolate?** Hive is not safe
across isolates. When the app is alive, its isolate keeps the boxes open
with in-memory copies, so a second writer would be overwritten or corrupt
the box. The sync/auth stack (network, token refresh) is also too heavy for
the short background window (iOS gives an AppIntent a few seconds). The
queue is small, durable in the shared store, and gives the same final result
through the real service.

**Trade-off:** until the app runs again, the check-off is visible only on the
widget. XP, streaks and the server catch up on the next start or resume.

## Web and desktop

The bridge is a no-op on web (home_widget is never imported, through a
conditional import) and on desktop (`widgetStoreProvider` is `null`).

## Code map

| File | Role |
|---|---|
| `widget_constants.dart` | Every shared name (keys, group, widget names, URIs). |
| `widget_snapshot.dart` | Snapshot model, JSON, and the pure `buildWidgetSnapshot`. |
| `widget_focus.dart` | The `focus` object (Focus widget) and the pure `buildWidgetFocus`. |
| `widget_toggle_queue.dart` | `recordWidgetToggle` (background) and `applyPendingToggles` (app). |
| `widget_bridge.dart` | Riverpod wiring: listeners, writes, midnight timer, link handler. |
| `widget_bridge_bootstrap.dart` | Starts the bridge in `main.dart`, handles resume and the background signal. |
| `widget_links.dart` | Parses widget URIs and maps them to routes (used by `app_router.dart`), including the Work split links. |
| `work_split_snapshot.dart` | Work split snapshot model, JSON, and the pure `buildWorkSplitSnapshot`. |
| `widget_background_refresh.dart` | The daily background refresh: local roll-over + today's quote through the app's auth/quotes stack. |
| `android/.../widgets/WidgetRefresh.kt` | WorkManager scheduling (midnight, periodic, catch-up) and the worker that wakes Dart. |
| `platform_widget_bridge*.dart` | The home_widget calls (io) and the web stub. |

Tests are in `test/features/widgets_bridge/` (Focus widget:
`widget_focus_test.dart` and the "focus widget" group of
`widget_bridge_test.dart`; Work split:
`work_split_snapshot_test.dart`, `work_split_links_test.dart`, and the
"work split snapshot" group of `widget_bridge_test.dart`).
