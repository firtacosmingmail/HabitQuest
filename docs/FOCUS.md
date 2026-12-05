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
  data/focus_local_store.dart FocusLocalStore (device-local: work/break settings; legacy per-session plans, read-only fallback)
  domain/focus_phases.dart    FocusTimerSettings, FocusPlan, focusPhases, focusPhaseAt, focusWallTime (pure)
  domain/focus_rules.dart     FocusAttendedRule (the attended rule), focusNotificationTime, formatClock, formatCountdown
  domain/focus_events.dart    FocusEvent, FocusEventType, FocusSessionActiveException
  domain/focus_service.dart   FocusService, kFocusNotificationId, kFocusPayloadPrefix
  focus_providers.dart        focusServiceProvider, focusLocalStoreProvider, focusTimerSettingsProvider, activeFocusSessionProvider, focusEventsProvider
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
| `workMinutes` | int or `null` | The work phase length captured at start (synced plan, see "Work and break phases"). `null`: no synced plan. |
| `breakMinutes` | int or `null` | The break length captured at start (0 = no breaks); `null` exactly when `workMinutes` is. |
| `skippedBreaks` | int list or `null` | Focused seconds at which "Skip break" cut a break short, ascending; `null` without a plan (`[]` with one). |
| `createdAt`, `updatedAt`, `deletedAt` | UTC timestamps | LWW fields, like the projects records. |

States: **running** (`endedAt == null && pausedAt == null`), **paused**
(`pausedAt != null`), **ended** (`endedAt != null`, with an `outcome`).

Derived (pure, take a `now`): `remainingAt(now)` (frozen while paused),
`focusedAt(now)` (pauses excluded, never past the end), `plannedLength`
(`plannedEnd − startedAt − pausedSeconds`), `isDueAt(now)`.

**Widget / countdown tip:** while running, count down to `plannedEnd` (or,
with phases, to the current phase's end: snapshot v3 `phaseEndsAt` /
`phases`); while paused show `plannedEnd − pausedAt` (or
`phaseRemainingSeconds`) frozen.

## Work and break phases (pomodoro, 2026-12-02)

A session runs its block as **cycles of work then break**, starting with
work, until the block's planned end; the last phase is **cut at the block
end** (a 60-minute block at 50 / 10 is work 50 + break 10; a 90-minute one
is work 50, break 10, work 30).

**Settings** (Settings › Focus timer, behind the flag): **Work** 10–120 min
and **Break** 0–30 min, 5-minute steps, defaults **50 / 10**. Break **0 =
no breaks**: one work phase, the plain timer as before. Stored **on the
device** (`FocusLocalStore`, hive box `focus_local`, key `settings`), like
the notification toggles: the settings are not synced (each session's plan
is, below).

**Where the config is captured (synced, 2026-12-04):** `FocusService.start`
writes the `FocusPlan` (the work / break minutes of Settings at that
moment) **into the session itself**: `workMinutes`, `breakMinutes`,
`skippedBreaks: []`. The session syncs like any other write, so every
device runs the same phases. A settings change mid-session does not touch
it; the next session uses the new values. **"Skip break"** appends the skip
moment to `skippedBreaks` and saves the session with a newer `updatedAt`
(LWW), so the other devices shift their phases too.

**Which plan a session uses** (`FocusService.planOf`):

1. the plan synced on the session (`workMinutes != null`);
2. else the device-local plan `plan:<sessionId>` in the `focus_local` box,
   for a session started **before** this change (those were only stored
   there);
3. else `FocusPlan.plain` (one work phase): e.g. a session started by an
   older app version on another device.

The local plans are **no longer written** (only read as that fallback).
"Skip break" on such an older session moves its local plan onto the synced
session. They are still deleted on finish / abandon, and `refresh()` prunes
the plans of sessions that are no longer active.

**Older app versions** keep syncing: they neither send nor read the plan
keys. The server keeps the stored plan when a write omits all three keys
(`supabase/API.md` "FocusSession"), and the app does the same when it pulls
a session without a plan while its local copy has one
(`ProjectService.applyRemote`): a plan is never removed by sync. On an
older app the session is a plain timer, as before.

**Remote changes** (a start, a pause, a Skip break on another device)
arrive through `ProjectService.remoteChanges`; `FocusService` turns them
into a `synced` event and reschedules the phase notifications and "Block
done", `/focus` rebuilds (it watches `activeFocusSessionProvider`) and the
widget bridge rebuilds the snapshot (it listens to `service.events`).

**How phases are computed** (`focus_phases.dart`, pure, no ticking
counter): from the session's **focused time** `focusedAt(now)` (elapsed
minus pauses, frozen while paused, capped at the end) and its
`plannedLength`:

1. `focusPhases(plan, plannedLength)` lays out work `[0, W)`, break
   `[W, W+B)`, work … in focused time, cut at `plannedLength`. A skipped
   break ends at the skip (a skip right at a break's start drops it) and the
   later phases move earlier; the block end never moves.
2. `focusPhaseAt(session, plan, now)`: the phase whose end is after the
   focused time, the time left in it, the next phase and the cycle ("2 of
   3" = the current work cycle of the number of work phases).
3. `focusWallTime(session, offset) = plannedEnd − (plannedLength − offset)`
   turns a phase boundary into a wall-clock instant while running
   (`plannedEnd` already contains every past pause). A pause therefore
   shifts every later phase by its length, like `plannedEnd`.

So the phases survive the app being killed, a pause, a resume, and a clock
that jumps (the data are only `startedAt`, `pausedSeconds`, `pausedAt`,
`plannedEnd` and the plan).

**A session started on another device** carries its plan and shows the
same phases here. Only a session without a synced plan (started by an older
app, or before this change on another device) runs as a plain timer; its
"Block done" time and the attended rule are the same everywhere.

## The attended rule

`FocusAttendedRule` in `focus_rules.dart` is the one place it lives (the
default until Cosmin decides otherwise):

> Finishing a session that was focused for at least **half** its planned
> length **and** at least **10 minutes** marks the session attended.

`fraction = 0.5`, `minimum = 10 min`. **Unchanged by phases:** the
focused time is elapsed session time minus pauses, **breaks included** (a
break is part of the block, a pause is not). The planned length is the block's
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
| `Future<FocusSession> abandon()` | Ends with `abandoned`; never attended. Deletes the session's local plan. |
| `Future<FocusSession> skipBreak()` | During a break (running or paused): the next work phase starts now (the skip is appended to the session's synced `skippedBreaks`, `updatedAt` bumped); `StateError` otherwise. Event `breakSkipped`; notifications rescheduled. |
| `FocusPlan planOf(session)` | The plan synced on the session, else the legacy local plan, else `FocusPlan.plain`. |
| `FocusPhaseState? phaseOf(session, [at])` | The phase now (or at `at`). |
| `Future<FocusEvent?> refresh()` | Finishes the active session if `plannedEnd` passed (app was closed), else re-syncs the notification. Called on app resume and on the screen's 1 s tick. |
| `Future<void> init()` | Idempotent: listens to synced sessions, initialises the scheduler, `refresh()`. Called by `NotificationsBootstrap` when the flag is on. |

### Events (`FocusEvent`)

| `type` | When |
|---|---|
| `started` | `start()` |
| `paused` / `resumed` | `pause()` / `resume()` |
| `finished` | `finish()` or `refresh()` at the planned end. `attended`: the rule was met. `reachedEnd`: it ran to `plannedEnd`. |
| `abandoned` | `abandon()` |
| `breakSkipped` | `skipBreak()` (the session record now carries the skip in `skippedBreaks`). |
| `synced` | A session arrived through sync, or a local wipe. Re-read `active`. |

The **Timer widget** refreshes its snapshot on every event
(`service.events`); see `docs/WIDGETS.md` › Focus widget.

## Notifications

**Phase changes:** one notification at the start of every coming phase
after the first, while running: **"Break time — 10 min"** (the length of
that break, rounded up; body "Step away for a moment. Back to work at
HH:mm.", or "… <label> ends at HH:mm." when the block ends in it) and
**"Back to work"** (body "<label> · cycle 2 of 3."). Ids
`kFocusPhaseNotificationIdBase − i` (`−0x464F44` downwards), payload
`focus:<sessionId>` (tap → `/focus`), times rounded up to the second like
"Block done". At most **`kFocusPhaseNotificationCap` = 8** pending (the
nearest; iOS keeps 64 per app, shared with habit reminders and ≤ 32
Projects notifications); later ones are scheduled by the next refresh
(app resume, `/focus` open, any focus event). Same lifecycle as "Block
done": scheduled while running, all cancelled on pause / finish / abandon,
rescheduled on resume, skip break, `init()` and synced changes. The shared
mobile scheduler uses **exact alarms** on Android when "Alarms & reminders"
is allowed (Settings asks for it), like the session start reminder.
Pure planner: `focusPhaseRequests(session, plan, now:, label:)`.

**Block done:** one local notification, `kFocusNotificationId` (`-0x464F43`, negative: outside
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
* Backend: `supabase/migrations/20261201120000_focus_sessions.sql` (table,
  RLS, LWW functions, cascade with the time block and the auth user),
  `supabase/migrations/20261204120000_focus_session_plan.sql` (the nullable
  plan columns `work_minutes`, `break_minutes`, `skipped_breaks`, named
  checks `focus_sessions_plan_*`, and the upsert that keeps the stored plan
  when an older app omits the keys; **deployed, live since 2026-12-03**) and
  `supabase/functions/focus-sessions/`. The account-delete function removes
  `focus_sessions` first. Contract: `supabase/API.md` "focus-sessions".
* One active session per account is an **app** rule; the server accepts two
  (offline devices); the client shows the newest as `active`.

## Copy

Calm, no streak or failure language: "Work" / "Break", "Cycle 2 of 3",
"Rest your eyes. Work picks up again on its own.", "Skip break",
"34:00 left in the block", "Until 11:00", "Paused",
"Counts as attended after 30 min of focus.", "Finish early",
"Stop without counting it"; after: "Block done" / "Nicely done … Marked as
attended." / "Saved … A short session still moves things along." /
"Stopped. That's okay. The block will be there next time."

## Tests

`test/features/focus/`: `focus_phases_test.dart` (pure phase maths with a
fake clock: cycles, cut at the block end, pause / resume, skip, break 0,
settings clamping, the local store), rules and model (pure), `FocusService` with a fake
clock and `FakeNotificationScheduler` (start / pause / resume / finish /
abandon, the attended rule, surviving a restart, sync queueing, synced
events, wipe; phases: plan capture, phase notifications, the cap, skip,
a mid-session settings change), and widget tests for the screen (phase,
countdown, cycle, block left, skip break, pause) and the project button;
`test/features/settings/settings_screen_test.dart` covers the Focus timer
lengths.
`test/features/sync/projects_sync_test.dart` covers the two-device sync,
the synced plan (a Skip break on device A shifts the phases and the phase
notifications on device B) and an older app's write without the plan keys.
Plan sync elsewhere: the model JSON (`focus_rules_test.dart`), Hive
round trip and pre-change records (`project_repository_test.dart`), the
local-plan fallback and its move onto the session (`focus_service_test.dart`),
the export (`plan_export_test.dart`), and the backend
(`supabase/functions/tests/focus_sessions_test.ts`).
