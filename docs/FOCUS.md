# Focus timer (implementation plan, phase 1)

A timer the user runs on one **session** (a project's time block on a
calendar day). Behind `FeatureFlags.focusTimer` (`--dart-define=FF_FOCUS_TIMER=true`).
With the flag off, nothing is created or scheduled: the bootstrap never
starts `FocusService`, the project screen shows no button and `/focus`
shows a placeholder.

This page is the contract for the work that builds on it: **Reminders**
(the "Start focus" notification action), the **Timer widget** and the
**Missed-block** path.

## Folder

```
lib/features/focus/
  models/focus_session.dart   FocusSession, FocusOutcome
  domain/focus_rules.dart     FocusAttendedRule (the attended rule), focusNotificationTime, formatCountdown
  domain/focus_events.dart    FocusEvent, FocusEventType, FocusSessionActiveException
  domain/focus_service.dart   FocusService, kFocusNotificationId, kFocusPayloadPrefix
  focus_providers.dart        focusServiceProvider, activeFocusSessionProvider, focusEventsProvider
  ui/focus_screen.dart        FocusScreen (/focus, /focus/start)
```

## FocusSession (stored as timestamps)

State is **timestamps, never a ticking counter**, so a session survives
the app being killed: remaining time, focused time and paused-or-not are
derived from the fields and a clock.

| Field | Type | Notes |
|---|---|---|
| `id` | UUID | |
| `timeBlockId` | UUID | The time block (parent, like session marks). |
| `date` | `yyyy-MM-dd` | The session's day (today, or a past day for the missed path). For a moved session, its ORIGINAL day (`Session.originalDate`, docs/PROJECTS.md "SessionOverride"). |
| `startedAt` | UTC timestamp | |
| `plannedEnd` | UTC timestamp | When it ends **if it keeps running**. A resume pushes it back by the pause. |
| `pausedAt` | UTC timestamp or `null` | Set while paused. |
| `pausedSeconds` | int ≥ 0 | Pauses that are over (the current one excluded). |
| `endedAt` | UTC timestamp or `null` | Set when finished / abandoned (capped at `plannedEnd`). |
| `outcome` | `"finished"` \| `"abandoned"` \| `null` | `null` while active. |
| `createdAt`, `updatedAt`, `deletedAt` | UTC timestamps | LWW fields, like the projects records. |

States: **running** (`endedAt == null && pausedAt == null`), **paused**
(`pausedAt != null`), **ended** (`endedAt != null`, with an `outcome`).

Derived (pure, take a `now`): `remainingAt(now)` (frozen while paused),
`focusedAt(now)` (pauses excluded, never past the end), `plannedLength`
(`plannedEnd − startedAt − pausedSeconds`), `isDueAt(now)`.

**Widget / countdown tip:** while running, count down to `plannedEnd`; while
paused show `plannedEnd − pausedAt` frozen.

## The attended rule

`FocusAttendedRule` in `focus_rules.dart` is the one place it lives (the
default until Cosmin decides otherwise):

> Finishing a session that was focused for at least **half** its planned
> length **and** at least **10 minutes** marks the session attended.

`fraction = 0.5`, `minimum = 10 min`. The planned length is the block's
length unless the session was started with a custom `duration` (the
missed-block "shrink" uses 10 minutes, so it counts once fully done).
Attended goes through `ProjectService.setSessionAttended`, which grants the
XP (no XP code in the focus feature). Abandoning never marks attended.

## FocusService (public API)

Get it with `ref.read(focusServiceProvider)`. Mirrors `ProjectService`:
events fire after the write; unknown ids / wrong state throw `StateError`;
bad input throws `ArgumentError`.

| Member | What it does |
|---|---|
| `FocusSession? active` | The running or paused session, `null` when none (the newest if sync ever brings two; sessions of a deleted block are ignored). |
| `Stream<FocusSession?> watchActive()` | `active` now and after every event. |
| `Stream<FocusEvent> events` | Every change (local and synced). |
| `FocusSession? session(id)` | One session (not deleted). |
| `List<FocusSession> sessionsFor(timeBlockId, date)` | Every session run on that block session, oldest first. |
| `bool hasFocusSession(timeBlockId, date)` | Whether any was run (the missed rule: "no attended mark and no FocusSession"). |
| `String labelOf(timeBlockId)` | Block label, else project name. |
| `static Duration blockLength(TimeBlock)` | The block's length. |
| `Future<FocusSession> start({timeBlockId, date, Duration? duration})` | Starts now for `duration` (default: the block length). Throws `FocusSessionActiveException` while one is active (**one active session per account**), `StateError` for an unknown block, `ArgumentError` for a future date, a day without a session of that block, or a non-positive duration. Schedules "Block done". Asks for notification permission once. |
| `Future<FocusSession> pause()` | Freezes the countdown, cancels the notification. |
| `Future<FocusSession> resume()` | Moves `plannedEnd` by the pause, adds it to `pausedSeconds`, reschedules. |
| `Future<FocusEvent> finish()` | Ends with `finished`; applies the attended rule (see `event.attended`). |
| `Future<FocusSession> abandon()` | Ends with `abandoned`; never attended. |
| `Future<FocusEvent?> refresh()` | Finishes the active session if `plannedEnd` passed (app was closed), else re-syncs the notification. Called on app resume and on the screen's 1 s tick. |
| `Future<void> init()` | Idempotent: listens to synced sessions, initialises the scheduler, `refresh()`. Called by `NotificationsBootstrap` when the flag is on. |

### Events (`FocusEvent`)

| `type` | When |
|---|---|
| `started` | `start()` |
| `paused` / `resumed` | `pause()` / `resume()` |
| `finished` | `finish()` or `refresh()` at the planned end. `attended`: the rule was met. `reachedEnd`: it ran to `plannedEnd`. |
| `abandoned` | `abandon()` |
| `synced` | A session arrived through sync, or a local wipe. Re-read `active`. |

The **Timer widget** refreshes its snapshot on every event
(`service.events`); see `docs/WIDGETS.md` › Focus widget.

## Notification

One local notification, `kFocusNotificationId` (`-0x464F43`, negative: outside
both the habit range `[0, 2^30)` and the Projects range `[2^30, 2^31)`, so
neither controller cancels it as stale). Title **"Block done"**, body
`"<label> is done. Take a breath."`, at `plannedEnd` rounded **up** to the
minute (schedulers drop seconds). Payload `focus:<sessionId>`
(`kFocusPayloadPrefix`): a tap opens `/focus` (`notificationTapLocation`
in `lib/features/notifications/notification_taps.dart`, README "Projects
notifications"). Uses the shared `NotificationScheduler`
(`FakeNotificationScheduler` in tests). Scheduled while running; cancelled
on pause, finish and abandon; rescheduled on resume, on `init()` / resume
of the app and when a synced change arrives.

## Routes

| Route | Screen |
|---|---|
| `/focus` (`AppRoutes.focus`) | `FocusScreen`: the running / paused session, or a calm empty state. |
| `/focus/start?block=<timeBlockId>&date=<yyyy-MM-dd>` (`AppRoutes.focusStart(blockId, date)`) | Starts a session on that block session (date defaults to today), then shows it. If another block is running it shows that one with a note; if the same one runs it just shows it. |

Both are top-level (full screen, above the tabs). Deep links:
`perseveo://focus` → `/focus` and `perseveo://focus/start?block=…&date=…` →
`AppRoutes.focusStart(...)` (`widget_links.dart`, `kFocusLinkHost`, used by
the router redirect). The session start reminder's tap and its **Start
focus** action open `/focus/start` for that block and date.

The project screen shows **Start focus** on today's sessions
(`start-focus-<timeBlockId>|<date>`; "Focus running" when that session's
timer runs, opening `/focus`). No notification is involved in that path.

## Storage and sync

* Box **`focus_sessions`** (key `id`, value `FocusSession.toJson()`), opened by
  `HiveProjectRepository` with the projects boxes (`ProjectEntityKind.focusSession`).
  Read through `ProjectRepository.getAllFocusSessionRecords()` /
  `getFocusSessionRecord(id)`; write only through `FocusService`.
* Sync type `SyncEntityType.focusSession`, resource
  `ProjectResource.focusSessions` (Edge Function **`focus-sessions`**, child
  of time blocks, pushed after them). Pulled sessions go through
  `ProjectService.applyRemote(ProjectRecords(focusSessions: …))`, announced
  on `remoteChanges` (kind `focusSession`), which `FocusService` turns into
  `synced` events. Local focus writes never appear on `ProjectService.changes`.
* Backend (code only, **not deployed**):
  `supabase/migrations/20261201120000_focus_sessions.sql` (table, RLS, LWW
  functions, cascade with the time block and the auth user) and
  `supabase/functions/focus-sessions/`. The account-delete function removes
  `focus_sessions` first. Contract: `supabase/API.md` "focus-sessions".
* One active session per account is an **app** rule; the server accepts two
  (offline devices); the client shows the newest as `active`.

## Copy

Calm, no streak or failure language: "Until 11:00", "Paused",
"Counts as attended after 30 min of focus.", "Finish early",
"Stop without counting it"; after: "Block done" / "Nicely done … Marked as
attended." / "Saved … A short session still moves things along." /
"Stopped. That's okay. The block will be there next time."

## Tests

`test/features/focus/`: rules and model (pure), `FocusService` with a fake
clock and `FakeNotificationScheduler` (start / pause / resume / finish /
abandon, the attended rule, surviving a restart, sync queueing, synced
events, wipe), and widget tests for the screen and the project button.
`test/features/sync/projects_sync_test.dart` covers the two-device sync.
