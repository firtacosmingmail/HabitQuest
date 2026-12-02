# Projects: data model, contract and rules

The data layer of the Projects feature (`lib/features/projects/`). The UI,
backend/sync, notifications, calendar and XP build on this document, the
models and the providers listed below. Treat the field names, JSON shapes
and rules here as the **contract**: change them only together with every
consumer (the app, `supabase/functions`, `supabase/API.md`).

A user has any number of **projects**. A project has **goals** and **time
blocks**.

* A **goal** has a title, a deadline, a manual status, a **plan** (tasks)
  and **consistent actions** (plain text items: what you keep doing to get
  there).
* A **time block** is a recurring block of work of the project (start and
  end time, days of the week or days of the month, optional start date,
  optional end date, optional label). Its occurrences are **sessions**; the
  user can mark a session attended.

Example: project "Content business" → goal "5 videos", deadline 30 Nov,
plan "5 scripts", "5 recordings", "5 edits", habits for the goal "Post one
short a day", "Reply to comments" (consistent actions before Release A);
time block "Editing", Mon–Fri 10:00–13:00, ongoing.

> **Release A** (local main d94aea2). Every Phase 0–4 flag is **on by
> default** (`FeatureFlags.releaseA`; README "Feature flags"), so the
> sections below marked `FF_…` describe what users get: the focus timer
> and its reminders ([FOCUS.md](FOCUS.md)), the missed-block path, the
> onboarding wizard and goal profiles, and habits linked to goals (which
> replace consistent actions in the UI). The UI is the **Goals** tab
> (`/projects`), the **Week** tab (`/week`, the work split) and the
> **Today** tab (`/today`: the next block, tasks due, today's habits of the
> active goals). Export: [EXPORT.md](EXPORT.md). The backend for the new
> records (`focus_sessions`, `session_overrides`, `goal_profiles`,
> `habits.goal_id`) is code only until the Release A deploy.

> **History.** Until the rework of November 2026 goals were called
> **targets**, and "consistent actions" were the recurring time blocks of a
> target (cut off at its deadline). Ids were kept: a goal has its old target
> id and a time block its old consistent-action id. See "Local data
> migration" and "XP ledger keys".

## Folder

```
lib/features/projects/
  models/
    project.dart            Project
    goal.dart               Goal, GoalStatus
    plan_task.dart          PlanTask
    consistent_action.dart  ConsistentAction (text item of a goal)
    time_block.dart         TimeBlock, sealed BlockRecurrence (WeeklyRecurrence, MonthlyRecurrence)
    clock_time.dart         ClockTime (local wall-clock "HH:mm")
    session_mark.dart       SessionMark (the stored "attended" mark)
    session_override.dart   SessionOverride, SessionOverrideKind (moved / shrunk / skipped session)
    session.dart            Session (computed occurrence, never stored)
    projects_data.dart      ProjectsData (immutable snapshot of visible records)
  domain/
    sessions.dart           sessionDates, hasSessionOn, expandSessions, sessionsInRange, compareSessions
    overlap.dart            timesOverlap, firstOverlapDate, firstCommonDay, findTimeBlockClashes,
                            TimeBlockClash, TimeBlockOverlapException, describeRecurrence, ordinal,
                            findSessionClashes, SessionOverlapException (moves)
    missed_block.dart       isMissedSession, recentMissedSessions, freeSlotsThisWeek, SessionSlot
    project_events.dart     ProjectChangeEvent, ProjectChangeType, SessionAttendanceEvent
    project_service.dart    ProjectService (every mutation + event streams)
  data/
    project_repository.dart ProjectRepository, CachedProjectRepository, InMemoryProjectRepository,
                            ProjectRecords, ProjectEntityKind
    hive_project_repository.dart HiveProjectRepository
    projects_storage_migration.dart migrateProjectsStorage, migrateHiveProjectsStorage (v1 → v2)
    missed_block_prompt_store.dart MissedBlockPromptStore (sessions already offered on app open)
  ui/
    missed_block_sheet.dart MissedBlockSheet, showMissedBlockSheet, offerMissedBlocks
  projects_providers.dart   Riverpod providers
```

`domain/` and `models/` are pure Dart (no Flutter imports).

## Data model

Common to every record (same rules as the synced habit entities):

| Field | Type | Notes |
|---|---|---|
| `id` | UUID v4 string | Generated on the device (`ProjectService`). Not on `SessionMark` (see below). |
| `createdAt` | UTC timestamp | Not on `SessionMark`. |
| `updatedAt` | UTC timestamp | Last local or remote change. **Last-write-wins** key. Every local write stamps a strictly newer value (`nextStamp`). Defaults to `createdAt` when missing. |
| `deletedAt` | UTC timestamp or `null` | Soft delete (tombstone). Tombstones are kept for sync and hidden everywhere else. |

The tree:

```
Project ─┬─ Goal ─┬─ PlanTask
         │        ├─ ConsistentAction
         │        └─ GoalProfile        (onboarding answers)
         └─ TimeBlock ── SessionMark
```

Deleting a parent tombstones its children in the same write (project →
goals → plan tasks + consistent actions + goal profiles; project → time
blocks). Visibility
also cascades on read: a record whose parent (or grand-parent) is deleted or
unknown is hidden even if its own `deletedAt` is `null` (so a remote parent
tombstone that arrives before its children is enough). Session marks are
never tombstoned locally; they are hidden with their time block.

### Project

| Field | Type | Notes |
|---|---|---|
| `name` | string | Non-empty (trimmed). |
| `archived` | bool | Default `false`. Archived projects stay visible to the data layer (filter in the UI); their time blocks still have sessions and still count for overlaps. |

### Goal

| Field | Type | Notes |
|---|---|---|
| `projectId` | UUID | Owning project. Cannot change. |
| `title` | string | Non-empty (trimmed). |
| `deadline` | date `yyyy-MM-dd` | Local calendar day. For display and reminders; it does **not** cut off the project's time blocks. |
| `status` | `"notStarted"` \| `"inProgress"` \| `"done"` | **Set by the user only.** The app never derives or changes it. Unknown values read as `notStarted`. |

### PlanTask

| Field | Type | Notes |
|---|---|---|
| `goalId` | UUID | Owning goal. Cannot change. |
| `title` | string | Non-empty (trimmed). |
| `deliveryDate` | date `yyyy-MM-dd` or `null` | Optional. |
| `done` | bool | Checked off by the user. |
| `position` | int | Sort order within the plan (ascending, ties by `createdAt`, `id`). New tasks are appended (`last + 1`). |

Plan progress (`done / total`) is for display only.

### ConsistentAction (text item of a goal)

| Field | Type | Notes |
|---|---|---|
| `goalId` | UUID | Owning goal. Cannot change. |
| `text` | string | Non-empty (trimmed by the app; the server accepts ≤ 500 characters). |
| `sortOrder` | int (32-bit) | Sort order within the goal (ascending, ties by `createdAt`, `id`). New items are appended (`last + 1`); `reorderConsistentActions` renumbers `0…n-1`. Missing → `0`. |

No time, no tick-off, no XP.

**Being retired (Phase 4).** With `FeatureFlags.goalHabits` on, a goal's
consistent actions become habits linked to the goal; see "Habits for a
goal" below. The model, the Hive box, the sync kind, the server table and
the `consistent-actions` function all stay for app versions from before
Phase 4, and are retired in a later release.

### TimeBlock (of a project)

| Field | Type | Notes |
|---|---|---|
| `projectId` | UUID | Owning project. Cannot change. |
| `label` | string or `null` | Optional (e.g. "Editing"). Trimmed; blank → `null`. Shown with (or instead of) the project name. Server: ≤ 200 characters. |
| `startTime` | `"HH:mm"` | Local wall-clock time, 24 h. |
| `endTime` | `"HH:mm"` | Must be **after** `startTime` (strictly). No blocks across midnight: split them into two blocks. |
| `recurrence` | object | `{"type": "weekly", "weekdays": [1,2,3,4,5]}` (ISO 1 = Mon … 7 = Sun) **or** `{"type": "monthly", "monthDays": [1, 15]}` (1 … 31). Non-empty, sorted ascending, no duplicates. Unknown `type` is a format error. |
| `startDate` | date `yyyy-MM-dd` or `null` | Optional first day. `null` = the local calendar day of `createdAt`. |
| `endDate` | date `yyyy-MM-dd` or `null` | Optional last day (inclusive). `null` = **open-ended** (ongoing). Must not be before `startDate` when both are set (`ArgumentError` / server `400`). |

### SessionMark

The user's "attended" mark on one session. Identified by
**`(timeBlockId, date)`**, not by a UUID (like habit check-ins: two devices
marking the same session converge on one record). Local key and sync queue
id: `"<timeBlockId>|yyyy-MM-dd"`.

| Field | Type | Notes |
|---|---|---|
| `timeBlockId` | UUID | The time block. |
| `date` | date `yyyy-MM-dd` | The session's day. |
| `attended` | bool | Un-marking keeps the record with `attended: false` and a fresh `updatedAt`, so the un-mark syncs. |
| `updatedAt` | UTC timestamp | LWW. |
| `deletedAt` | UTC timestamp or `null` | Only from the server. |

Only dates on which the block has a session, and not in the future, can be
marked (`ProjectService.setSessionAttended`).

### FocusSession (focus timer)

A focus timer run on one session, stored as timestamps (`timeBlockId`,
`date`, `startedAt`, `plannedEnd`, `pausedAt`, `pausedSeconds`, `endedAt`,
`outcome` and the LWW fields), plus its synced work / break plan
(`workMinutes`, `breakMinutes`, `skippedBreaks`; all `null` = no plan, a
plain timer; records and older apps without the keys stay valid). Behind
`FeatureFlags.focusTimer` (on in Release A). Written
only by `FocusService`; finishing one that meets the attended rule calls
`setSessionAttended`. Full contract, service API, routes and events:
[docs/FOCUS.md](FOCUS.md).

### GoalProfile (onboarding answers)

The onboarding wizard's answers about one goal (steps 3 and 4). Personal
data; see "Onboarding" below for what is stored and why. Model:
`lib/features/onboarding/models/goal_profile.dart`.

| Field | Type | Notes |
|---|---|---|
| `goalId` | UUID | The goal. Tombstoned with it (`deleteGoal`, `deleteProject`). |
| `goalType` | option id or `null` | Step 1's kind of goal (`creative`, `learning`, …). |
| `obstacles` | option ids | Step 3, "What usually gets in the way?" (any number). |
| `obstacleNote` | string or `null` | Step 3's optional free text, trimmed, max 500. |
| `helps` | option ids | Step 4, "What would help?" (any number). |

Option ids are stable snake_case words (`onboarding_options.dart`), never
the label; unknown ids (a newer app's) are kept. Written only by
`ProjectService.createPlanFromWizard`; read with `goalProfileOf(goalId)`.
Not part of `ProjectsData` (no screen shows it yet; the later review will).

### SessionOverride (the missed-block path)

A change to ONE session, behind `FeatureFlags.missedBlock` (on in Release
A). Identified like
`SessionMark` by **`(timeBlockId, date)`** where `date` is the session's
ORIGINAL day; local key and sync queue id `"<timeBlockId>|yyyy-MM-dd"`.
One override per session: moving again, or letting a moved session go,
replaces it (LWW).

| Field | Type | Notes |
|---|---|---|
| `timeBlockId` | UUID | The time block. |
| `date` | date `yyyy-MM-dd` | The session's original day (its identity). |
| `kind` | `moved` \| `shrunk` \| `skipped` | What the user chose on the sheet. |
| `newDate` | date or `null` | `moved` only: the day it now takes place. |
| `startTime` / `endTime` | `HH:mm` or `null` | `moved` only; end after start, same day. |
| `updatedAt` | UTC timestamp | LWW. |
| `deletedAt` | UTC timestamp or `null` | Tombstone (`clearSessionOverride`). |

Effect on sessions (`expandSessions` / `sessionsInRange`):

* **moved**: the session no longer appears on its original day and appears
  on `newDate` at `startTime`–`endTime`. It keeps its identity:
  `Session.originalDate` (= `date`) and `Session.key` are unchanged, so its
  attended mark, its focus sessions, its reminder key and the
  `perseveo://focus/start` date all use the original day. `Session.date`,
  `start` and `end` are where it now takes place; `Session.moved` is true.
* **skipped**: the session disappears (no tile, no reminder, no XP).
* **shrunk**: the session stays where it was; the user ran a 10-minute
  focus session on it instead (so it is no longer "missed").
* An override whose original day no longer has a session of the block (the
  schedule changed since) is ignored. Overrides are hidden with their block.

## Missed blocks (`FF_MISSED_BLOCK`)

**The missed rule** (`isMissedSession`, pure, the clock is a parameter): a
session is missed when its end (at its current place) is at or before
`now`, it is not marked attended, and no `FocusSession` exists on it
(`FocusService.hasFocusSession(timeBlockId, originalDate)`). Skipped
sessions never qualify; shrunk ones have their focus session.

**On app open** (`AppShell`: first frame and every resume),
`offerMissedBlocks` shows the `MissedBlockSheet` one after another for each
`recentMissedSessions` entry (sessions since the start of yesterday, of
non-archived projects, oldest first) that was not offered yet on this
device (`MissedBlockPromptStore`, Hive box `missed_block_prompts`, keys
pruned after 7 days, not synced). Closing the sheet without a choice does
not bring it back. Nothing is offered while a focus session runs.

**From the week view** (Week tab): the session sheet of a missed session has a "Plans
changed? Move it or let it go" button that opens the same sheet.

**The sheet** (never says "missed", "failed" or anything about streaks).
Its prompt: "Plans change. What would help with this block now?"

* **Move it**: up to three free slots this week (`freeSlotsThisWeek`):
  today through Sunday, same length as the session, on the half-hour grid,
  starting at or after now, between 08:00 and 22:00, overlapping no other
  session of any project (`findSessionClashes`, moved sessions included).
  The earliest free slot of each day comes first; when fewer than three
  days have room, later slots of those days fill in. Tapping one calls
  `ProjectService.moveSession` (which re-checks the overlap and throws
  `SessionOverlapException`). "No free time left this week." when none.
* **Do 10 minutes now** (with `FeatureFlags.focusTimer`): `FocusService.start
  (timeBlockId, originalDate, duration: 10 min)`, then
  `ProjectService.shrinkSession` and `/focus`.
* **Let it go**: `ProjectService.skipSession`.

**Reminders**: every override write emits a `ProjectChangeEvent` (kind
`sessionOverride`), which re-plans the notifications: a moved session gets
its start (and lead) reminder at the new time, a skipped one loses its
reminders. There is no notification for a missed block.

## JSON shape (storage and sync contract)

The local Hive JSON (`toJson()` / `fromJson()`) **is** the wire shape:
camelCase keys, timestamps as ISO-8601 UTC strings with `Z`
(`2026-11-01T08:00:00.000Z`), dates as `yyyy-MM-dd`, times as `HH:mm`.
`null` fields are sent as `null`. Readers must tolerate a missing
`updatedAt` (→ `createdAt`), `deletedAt` / `startDate` / `endDate` /
`label` / `deliveryDate` (→ `null`), `archived` / `done` (→ `false`),
`position` / `sortOrder` (→ `0`).

```jsonc
// Project
{ "id": "7b0e…", "name": "Content business", "archived": false,
  "createdAt": "2026-11-01T08:00:00.000Z", "updatedAt": "2026-11-01T08:00:00.000Z",
  "deletedAt": null }

// Goal
{ "id": "c41a…", "projectId": "7b0e…", "title": "5 videos",
  "deadline": "2026-11-30", "status": "inProgress",
  "createdAt": "…Z", "updatedAt": "…Z", "deletedAt": null }

// PlanTask
{ "id": "e9d2…", "goalId": "c41a…", "title": "5 scripts",
  "deliveryDate": "2026-11-10", "done": false, "position": 0,
  "createdAt": "…Z", "updatedAt": "…Z", "deletedAt": null }

// ConsistentAction
{ "id": "a71f…", "goalId": "c41a…", "text": "Post one short a day", "sortOrder": 0,
  "createdAt": "…Z", "updatedAt": "…Z", "deletedAt": null }

// TimeBlock
{ "id": "5f3c…", "projectId": "7b0e…", "label": "Editing",
  "startTime": "10:00", "endTime": "13:00",
  "recurrence": { "type": "weekly", "weekdays": [1, 2, 3, 4, 5] },
  "startDate": null, "endDate": null,
  "createdAt": "…Z", "updatedAt": "…Z", "deletedAt": null }

// SessionMark
{ "timeBlockId": "5f3c…", "date": "2026-11-16", "attended": true,
  "updatedAt": "…Z", "deletedAt": null }

// SessionOverride (moved; shrunk / skipped have null newDate / startTime / endTime)
{ "timeBlockId": "5f3c…", "date": "2026-11-16", "kind": "moved",
  "newDate": "2026-11-18", "startTime": "08:00", "endTime": "11:00",
  "updatedAt": "…Z", "deletedAt": null }

// GoalProfile
{ "id": "a0c5…", "goalId": "c41a…", "goalType": "creative",
  "obstacles": ["no_time"], "obstacleNote": null, "helps": ["shorter_blocks"],
  "createdAt": "…Z", "updatedAt": "…Z", "deletedAt": null }
```

Backend (`supabase/migrations/20261127120000_goals_time_blocks.sql`,
`supabase/API.md` "Projects"): rows are per user (RLS on `auth.uid()`);
tables `projects`, `goals`, `plan_tasks` (`goal_id`), `time_blocks`
(`project_id`, `label`, `end_date`), `consistent_actions` (`goal_id`,
`text`, `sort_order`) and `session_marks` (composite primary key
`(user_id, time_block_id, date)`). The server resolves conflicts by
`updatedAt` (newer wins) and validates `recurrence`. It does **not** enforce
the overlap rule (a client save rule; merged data from two offline devices
may contain a clash, which the client tolerates: see "Overlap").

Edge Functions, in parent-first push order: `projects`, `goals`
(`?projectId=`), `time-blocks` (`?projectId=`), `plan-tasks` (`?goalId=`),
`consistent-actions` (`?goalId=`), `session-marks` (`?timeBlockId=`, path id
`<timeBlockId>|<date>`), `focus-sessions`, `session-overrides`
(`?timeBlockId=`, path id `<timeBlockId>|<date>`; table `session_overrides`,
migration `20261202093000_session_overrides.sql`, composite primary key
`(user_id, time_block_id, date)`, deleted with its time block and with the
account), `goal-profiles` (`?goalId=`, table `goal_profiles`, migration
`20261203120000_goal_profiles.sql`, deleted with its goal and with the
account). Backend code only until the Release A deploy. The old `targets`
function is removed.

## Recurrence rules (sessions)

`domain/sessions.dart`. A time block has a session on calendar day `d` iff

1. `block.effectiveStartDate <= d` and (`endDate == null` or
   `d <= endDate`) (inclusive; `effectiveStartDate` = `startDate`, else the
   local day of `createdAt`),
2. weekly: `d.weekday ∈ weekdays`; monthly: `d.day ∈ monthDays`.

* **Open-ended**: a block without an end date has sessions forever; every
  caller passes a bounded `[from, to]` range (the calendar week, the
  notification window, the details screen's recent / upcoming days).
* **Missing month days**: a month without the day has **no session** for
  it that month (the 31st in April, June, September, November; the 29th
  and 30th in February, the 29th only exists in leap years). No shifting
  to the last day of the month.
* **Wall-clock times**: a session is `startTime`–`endTime` on its day, in
  local time. Days are iterated with `addDays` (calendar days), so DST
  changes never move, drop or duplicate a session. `Session.start` /
  `Session.end` build `DateTime(y, m, d, h, min)`; on a "spring forward"
  day a time inside the skipped hour is moved forward by the platform.
* **No midnight crossing**: `endTime > startTime` is enforced by the
  `TimeBlock` constructor (`ArgumentError`).
* Goal deadlines and statuses do not affect sessions. Archived projects
  still have sessions (filter with `includeArchivedProjects: false`).

```dart
List<DateTime> sessionDates(TimeBlock b, {required DateTime from, required DateTime to})
bool hasSessionOn(TimeBlock b, {required DateTime date})
List<Session> expandSessions(TimeBlock b, {required DateTime from, required DateTime to, bool Function(String timeBlockId, DateTime date)? attended})
List<Session> sessionsInRange(ProjectsData data, {required DateTime from, required DateTime to, bool includeArchivedProjects = true})
class Session { String timeBlockId; String projectId; String? label; DateTime date; ClockTime startTime, endTime; bool attended; }
```

`from` / `to` are inclusive and normalised to dates. Results are sorted by
date, start time, end time, block id.

## Overlap rule

`domain/overlap.dart`. Two time blocks **overlap** iff there is a calendar
day on which **both** have a session (rules above) **and** their wall-clock
intervals intersect: `aStart < bEnd && bStart < aEnd` (half-open
`[start, end)`). Touching ends (10:00–13:00 and 13:00–15:00) do **not**
overlap. **All** time blocks of **all** projects count, including the same
project and archived projects. Ignored: the block itself (same `id`),
deleted blocks and blocks of deleted projects.

**Open-ended blocks are checked exactly**, by periodicity, never with a
short look-ahead (`firstCommonDay`):

* weekly × weekly repeats every 7 days, so the 7 days from the common start
  decide (disjoint weekdays → never);
* monthly × monthly: the shared month days are checked month by month
  (shared days only in short months, e.g. the 31st, are found in the next
  month that has them; no shared day → never);
* weekly × monthly: month by month, each candidate month day is matched
  against its weekday;
* the month scan stops at the common end date, or after one full Gregorian
  cycle (400 years = 146 097 days = 20 871 weeks, after which weekdays and
  month days repeat exactly), so "never" is a proven answer, not a guess.
  In practice the first clash is found within a few months.

A randomized test compares it against a day-by-day reference scan.

```dart
bool timesOverlap(ClockTime aStart, ClockTime aEnd, ClockTime bStart, ClockTime bEnd)
DateTime? firstOverlapDate(TimeBlock a, TimeBlock b)
DateTime? firstCommonDay(BlockRecurrence a, BlockRecurrence b, {required DateTime from, DateTime? to})
List<TimeBlockClash> findTimeBlockClashes(TimeBlock candidate, ProjectsData data)
class TimeBlockClash { TimeBlock block; Project? project; DateTime firstDate; String describe(); }
class TimeBlockOverlapException { TimeBlock block; List<TimeBlockClash> clashes; String get message; }
```

`findTimeBlockClashes` returns every clashing block with its project and
**first clash date**, sorted by that date, then project name.

**Saving is blocked**: `createTimeBlock` / `updateTimeBlock` throw
`TimeBlockOverlapException` when the block clashes with anything; nothing
is written, no event. Goal changes never clash (goals have no times).

`TimeBlockOverlapException.message` is a ready English message naming the
project, the label and the times, e.g.
`This time block (Tue, Thu 12:30–13:30) overlaps "Content business" (Editing), Mon–Fri 10:00–13:00, first on 2026-11-17`
(without a label: `… overlaps "Fitness", Mon 10:00–13:00, first on …`).
The UI can build its own copy from `clashes` (`project?.name`,
`block.label`, `describeRecurrence(block.recurrence)`,
`block.startTime`–`block.endTime`, `firstDate`). For live form validation
call `ProjectService.clashesFor(block)`. Since every clash blocks the save
(same project or another one), the time block form shows any live clash in
red ("Time clash") and disables Save; there is no warn-only case.

## ProjectService

Use it (via `projectServiceProvider`) for **every** mutation.

```dart
// Projects
Future<Project> createProject({required String name})
Future<Project> updateProject(Project edited)          // emits updated / archived / unarchived
Future<Project> renameProject(String id, String name)
Future<Project> archiveProject(String id, {bool archived = true})
Future<void>    deleteProject(String id)               // cascades: goals (+ plan, actions), time blocks
// Goals
Future<Goal> createGoal({required String projectId, required String title, required DateTime deadline, GoalStatus status = GoalStatus.notStarted})
Future<Goal> createGoalWithChildren({required String projectId, required String title, required DateTime deadline, List<({String title, DateTime? deliveryDate})> planTasks = const [], List<String> consistentActions = const []})
                                                       // new-goal wizard: one repository write (goal + tasks + actions), status notStarted,
                                                       // positions / sortOrders 0…n-1, then one `created` event each (goal first)
Future<Goal> updateGoal(Goal edited)
Future<Goal> setGoalStatus(String id, GoalStatus status)
Future<void> deleteGoal(String id)                     // cascades: plan tasks, consistent actions
// Plan
Future<PlanTask> addPlanTask({required String goalId, required String title, DateTime? deliveryDate})
Future<PlanTask> updatePlanTask(PlanTask edited)
Future<PlanTask> setPlanTaskDone(String id, bool done)
Future<void>     reorderPlanTasks(String goalId, List<String> orderedIds)
Future<void>     deletePlanTask(String id)
// Consistent actions (text items of a goal)
Future<ConsistentAction> addConsistentAction({required String goalId, required String text})
Future<ConsistentAction> updateConsistentAction(ConsistentAction edited)
Future<ConsistentAction> editConsistentAction(String id, String text)
Future<void>             reorderConsistentActions(String goalId, List<String> orderedIds)
Future<void>             deleteConsistentAction(String id)
// Time blocks (of a project)
List<TimeBlockClash> clashesFor(TimeBlock block)
Future<TimeBlock>    createTimeBlock({required String projectId, String? label, required ClockTime startTime, required ClockTime endTime, required BlockRecurrence recurrence, DateTime? startDate, DateTime? endDate})
Future<TimeBlock>    updateTimeBlock(TimeBlock edited)
Future<void>         deleteTimeBlock(String id)
// Session overrides (missed-block path; date = the session's original day)
SessionOverride?        sessionOverride(String timeBlockId, DateTime date)
Future<SessionOverride> moveSession(String timeBlockId, DateTime date, {required DateTime newDate, required ClockTime startTime, required ClockTime endTime})
                                                       // overlap-checked (SessionOverlapException), newDate not before today
Future<SessionOverride> shrinkSession(String timeBlockId, DateTime date)
Future<SessionOverride> skipSession(String timeBlockId, DateTime date)
Future<void>            clearSessionOverride(String timeBlockId, DateTime date)
// Sessions
bool         isAttended(String timeBlockId, DateTime date)
Future<void> setSessionAttended(String timeBlockId, DateTime date, bool attended)
Future<bool> toggleSessionAttended(String timeBlockId, DateTime date)
// Sync / maintenance
Future<void> applyRemote(ProjectRecords records)       // no local events, no attendance events
Future<void> clearLocalData()                          // announced on remoteChanges as deletions
ProjectsData get data;  DateTime get today;
Stream<ProjectChangeEvent>     changes           // local
Stream<ProjectChangeEvent>     remoteChanges     // sync / wipe
Stream<SessionAttendanceEvent> attendanceEvents  // user marks (XP)
```

* Unknown or deleted ids → `StateError`. Empty names/titles/texts, an end
  not after the start, an end date before the start date, a future or
  non-session date to mark, a changed parent id, a reorder list that is not
  exactly the goal's ids → `ArgumentError`. Clashes →
  `TimeBlockOverlapException`.
* Events fire **after** the write; nothing changed → no event. A reorder
  stamps and emits only the items whose order changed.
* `ProjectChangeEvent {type, kind, record, previous}`: `kind` is a
  `ProjectEntityKind` (`project`, `goal`, `planTask`, `timeBlock`,
  `consistentAction`, `sessionOverride`; `sessionMark` and `focusSession`
  only on `remoteChanges`), `record` the saved record (typed getters
  `project`, `goal`, `planTask`, `timeBlock`, `consistentAction`,
  `sessionOverride`, and `id`, the override's key). A cascade delete emits one `deleted` event
  per record, children first (time blocks, consistent actions, plan tasks,
  goals, project).
* `SessionAttendanceEvent {timeBlockId, projectId, date, attended}` for XP
  (like `CompletionEvent`). Never emitted for synced data.

## XP ledger keys

The `GameEngine` listens to `changes` (plan task `done`, goal `status`,
deletions; compares `previous` with `record`) and `attendanceEvents`.
Amounts are unchanged (README "Game rules" → Projects XP): plan task done
10, session attended 15 (project time blocks), goal done 50. Keys in
`GameState.projectLedger`:

| Grant | Key | Note |
|---|---|---|
| Plan task done | `task:<planTaskId>` | unchanged |
| Session attended | `session:<timeBlockId>\|yyyy-MM-dd` | a time block keeps its old consistent-action id, so old keys still match |
| Goal done | `target:<goalId>` (`GameState.goalKey`) | **legacy prefix kept on purpose**: goal ids are the old target ids, so ledgers written before the rework (locally and in the synced `game_state`) stay valid without a migration |

The achievement ids `first_target_done` and `targets_5` are kept for the
same reason (`AchievementIds.firstGoalDone` / `goals5`). Deleting a time
block (or its project) takes back the XP of its sessions; deleting a goal
takes back its plan task and goal grants. The sync engine passes the pulled
records to `GameEngine.reconcileSynced(appliedProjects: …)` (README "How XP
stays consistent").

## Providers (`projects_providers.dart`)

| Provider | Type |
|---|---|
| `projectRepositoryProvider` | `Provider<ProjectRepository>`: **must be overridden** (`main.dart`: `HiveProjectRepository`; tests: `InMemoryProjectRepository`, done by `pumpHabitQuestApp` / `wrapForTest`, param `projectRepository:`) |
| `projectServiceProvider` | `Provider<ProjectService>` (uses `clockProvider`) |
| `projectsDataProvider` | `StreamProvider<ProjectsData>` |
| `projectsProvider` / `activeProjectsProvider` / `archivedProjectsProvider` | `Provider<AsyncValue<List<Project>>>` |
| `projectByIdProvider(id)` | `Provider<AsyncValue<Project?>>` |
| `goalsOfProjectProvider(projectId)` | `Provider<AsyncValue<List<Goal>>>` |
| `goalByIdProvider(id)` | `Provider<AsyncValue<Goal?>>` |
| `planTasksOfGoalProvider(goalId)` | `Provider<AsyncValue<List<PlanTask>>>` |
| `planProgressProvider(goalId)` | `Provider<({int done, int total})>` (display only) |
| `consistentActionsOfGoalProvider(goalId)` | `Provider<AsyncValue<List<ConsistentAction>>>` (by `sortOrder`) |
| `timeBlocksOfProjectProvider(projectId)` | `Provider<AsyncValue<List<TimeBlock>>>` |
| `timeBlockByIdProvider(id)` | `Provider<AsyncValue<TimeBlock?>>` |
| `sessionsProvider((from:, to:, projectId:, timeBlockId:))` | `Provider<AsyncValue<List<Session>>>`: pass `dateOnly` bounds; `projectId` / `timeBlockId` may be `null` |
| `todaySessionsProvider` | `Provider<AsyncValue<List<Session>>>` |
| `projectChangesProvider` / `remoteProjectChangesProvider` | `Provider<Stream<ProjectChangeEvent>>` |
| `sessionAttendanceEventsProvider` | `Provider<Stream<SessionAttendanceEvent>>` |

## Storage

`HiveProjectRepository`: one `Box<String>` of JSON per kind, no adapters.

| Box | Key | Value |
|---|---|---|
| `projects` | `id` | `Project` |
| `project_goals` | `id` | `Goal` |
| `project_plan_tasks` | `id` | `PlanTask` |
| `project_time_blocks` | `id` | `TimeBlock` |
| `project_consistent_actions` | `id` | `ConsistentAction` |
| `project_session_marks` | `timeBlockId\|yyyy-MM-dd` | `SessionMark` |
| `focus_sessions` | `id` | `FocusSession` (docs/FOCUS.md) |
| `project_session_overrides` | `timeBlockId\|yyyy-MM-dd` | `SessionOverride` |
| `goal_profiles` | `id` | `GoalProfile` |
| `projects_meta` | `schemaVersion` | `"2"` (local schema marker) |

Tombstones are stored. Unreadable entries are skipped (logged). All
records are cached in memory; `watchData()` emits the current snapshot on
listen, then once per write batch.

## Local data migration (schema v1 → v2)

`data/projects_storage_migration.dart`, run by `main.dart`
(`migrateHiveProjectsStorage`) **before** the sync queue and the repository
load. It works on raw JSON through `StringStore`s (tested in memory and
with Hive):

1. `project_targets` → `project_goals` (same JSON, same ids).
2. `project_actions` (consistent actions of a target) →
   `project_time_blocks`: `projectId` = the target's project, `label` = the
   target's title, `endDate` = `null` (open-ended; no more deadline
   cut-off). A block whose target was deleted inherits the target's
   `deletedAt` (it would otherwise come back to life now that it hangs off
   the project). `updatedAt` is kept, so the result equals the server
   migration's and sync sees no conflict. Blocks of unknown targets are
   dropped (they were already hidden).
3. `project_plan_tasks`: `targetId` → `goalId`; `project_session_marks`:
   `actionId` → `timeBlockId` (keys unchanged, so attended marks and their
   XP stay attached).
4. `sync_queue`: pending `target:<id>` entries become `goal:<id>`,
   `consistentAction:<id>` (old meaning) become `timeBlock:<id>`.
5. `sync_meta`: every Projects pull cursor is deleted (all users on the
   device), so the next sync is a full pull of the renamed resources.
6. The old boxes are emptied and deleted; `projects_meta.schemaVersion` =
   `2` is written **last**.

Idempotent: the marker skips it afterwards (which also keeps new-meaning
`consistentAction` queue entries from being renamed), and every step is
safe to re-run after a crash before the marker (copies are written before
the old entries are removed).

## Sync

Wired like habits (README "Sync"):

* `main.dart` opens `HiveProjectRepository.open(recorder: queue)`, so every
  local write is queued (ids; session marks and session overrides by key
  `timeBlockId|yyyy-MM-dd`).
* `SyncEngine` pushes the kinds parent-first (`ProjectResource` order:
  projects → goals, time blocks → plan tasks, consistent actions, session
  marks, focus sessions, session overrides, goal profiles) through the Projects Edge Functions (`HabitQuestApi.*ProjectRecord*`),
  pulls each since its own cursor (`<function>Cursor:<userId>` in
  `sync_meta`), resolves LWW against `get*Record()` and applies the winners
  with `ProjectService.applyRemote(ProjectRecords(...))`, which announces
  them on `remoteChanges` (UI, notifications, calendar). The pulled records
  go to `GameEngine.reconcileSynced(appliedProjects: …)`.
* First sign-in claim records every `getAll*Records()` entry; an account
  switch and account deletion (`LocalDataWiper`) call
  `ProjectService.clearLocalData()`.

## Onboarding (Phase 3, `FF_ONBOARDING`)

`lib/features/onboarding/`, route `/welcome`. A new user answers a few
questions and leaves with one project, one goal, its first tasks and a
booked first week. Every user gets it, free. On by default in Release A.

| Step | Question | Becomes |
|---|---|---|
| 1 | What do you want to finish? (kind of goal, the goal, optional project name) | Project name and goal title |
| 2 | By when? (2 weeks / 1, 3, 6 months, or a date) | Goal deadline |
| 3 | What usually gets in the way? (fixed choices, optional free text) | `GoalProfile.obstacles` / `obstacleNote` |
| 4 | What would help? (fixed choices) | `GoalProfile.helps`; "Shorter sessions" makes 25 minutes the default length |
| 5 | Which days, what part of the day, how long? | Weekly time blocks |
| 6 | Your first steps (edit or accept) | Plan tasks |
| 7 | Your first week | Confirmation, reminders permission, what Pro will add; then the project screen |

* **When it opens.** After sign-in, `AppShell` opens it when
  `onboardingNeededProvider` is true: the flag is on, the account has synced
  at least once on this device (so an existing account on a new phone pulls
  its projects first), it has never had a project (tombstones count) and it
  has not finished the wizard on this device. Existing users with projects
  never see it. "Finish later" closes it for this app run and keeps the
  draft. "New project" (Goals tab) offers it first ("Guided setup
  (recommended)") and the name-only dialog second ("Just a name"); the
  guided one opens `/welcome?from=new`.
* **Draft.** `OnboardingDraft` lives in `onboardingDraftProvider` (a Riverpod
  notifier) and is saved to the hive box `onboarding` (key
  `draft:<userId>`) on every change, so leaving the app mid-wizard loses
  nothing. Device-local, never synced; deleted once the plan is written
  (`done:<userId>` is then set).
* **Step 5** proposes blocks with `proposeBlocks` (`domain/block_proposal.dart`),
  which runs every candidate through `findTimeBlockClashes`, the same
  overlap check as `ProjectService`: each day starts at the part of the
  day's usual time (morning 08:00, afternoon 14:00, evening 19:00) or the
  nearest free start inside that part (15-minute steps, later first). A day
  with no free start is shown with what is in the way, and Next stays off
  until the user changes the days, part of the day or length.
* **Step 6** (no AI in this phase): three starter tasks from
  `starterTaskTemplates`, chosen by the kind of goal, all editable. Phase 6
  will add one free AI breakdown and keep these as the offline fallback.
* **The write.** Everything goes through
  `ProjectService.createPlanFromWizard` in ONE repository write (project,
  goal, tasks, blocks, goal profile), checked for clashes first (with the
  existing blocks and between the new ones), then one `created` event per
  record, so sync, notifications and the game engine behave as for records
  made by hand.
* **Notification permission.** The last step explains the two reminders (15
  minutes before a block; at its start with "Start focus") and asks for the
  permission there. Once asked (granted or "Not now"), the hive key
  `permissionHandled` stops `ProjectNotificationsController` from asking on
  its own. Accounts that never went through the wizard keep the old path:
  asked when the first reminder is scheduled.
* **Pro.** The last step shows a "✨ Coming with Pro" card (a one-tap
  breakdown of any goal, a weekly review) and "Everything you set up today
  stays free." No price and no payment step, and it is not behind a flag:
  nothing Pro or AI exists in Release A.

### What is stored (privacy)

The answers of steps 3 and 4 are personal. They are offered as fixed
choices first; the only free text (step 3's "Anything else?") is optional.
Stored, on the device and in the user's account (`goal_profiles`, synced,
RLS per user): the kind of goal, the chosen obstacle and help option ids,
and the optional note. Used only to set up the plan now and, later, by the
review. Deleted with the goal (tombstone) and by account deletion. The draft
(all the wizard's answers before the plan is created) stays on the device.
The store drafts (`docs/store/play-data-safety.md`,
`docs/store/app-store-privacy.md`) and the privacy policy draft
(`confirm-pages/privacy.html`) list it.

## Habits for a goal (Phase 4, `FF_GOAL_HABITS`)

A `Habit` has an optional `goalId` (the `Goal.id` it serves; `null` = not
linked). It is a normal habit in every other way: `HabitService`, check-ins,
streaks, XP and reminders are unchanged. Code: `lib/features/goal_habits/`.

* **Data, whatever the flag says.** `Habit.goalId` is stored in the `habits`
  box (`goalId` key, absent when `null`, so older data reads as unlinked)
  and synced as `goalId` by the `habits` function (supabase/API.md). An
  older app that edits a linked habit does not send `goalId` and the server
  keeps the link (`20261130120000_habit_goal_link.sql`).
* **Local migration** (`data/goal_habits_migration.dart`, run in `main.dart`
  only when the flag is on, before the habit repository and sync queue
  load): each live consistent action becomes a daily habit with the SAME id,
  `name` = its text (cut to 200 characters), `goalId`, no reminder, emoji 🎯,
  `startDate` = the day of the migration, the action's `createdAt` /
  `updatedAt`; archived when its goal is done or deleted. Existing habits
  with that id (also tombstones) are never touched. New habits are queued
  for sync. Marker `goalHabitsVersion` in `projects_meta`; idempotent and
  safe to re-run after a crash. The consistent actions themselves are left
  as they are. Limitation: consistent actions that an OLDER app version adds
  after the migration ran are not converted (they stay visible in that old
  app).
* **UI (flag on).** The goal editor and the new-goal wizard show "Habits for
  this goal" instead of "Consistent actions"; both use the habit form
  (`HabitFormScreen`, `/habits/new?goal=<id>`, or `HabitFormScreen.draft` in
  the wizard, created with the goal at the end). The habit form has a "Goal"
  picker, including "Not linked to a goal". The Today tab and the All
  habits list (`/habits`) group habits by goal, "Not linked to a goal"
  last, but only when at least one habit is linked. All habits never hides
  any; Today lists today's due habits of the active goals (live, not done,
  project not archived) plus the unlinked ones (`todayHabits`), which is
  also what the Today's habits widget shows.
* **A goal ends.** Deleting a goal (alone or with its project) or marking it
  done archives its active habits (`GoalHabitsArchiver`, local events only;
  started by `GoalHabitsBootstrap`). They are never deleted, and reopening
  the goal does not unarchive them.

## Notifications and calendar (data side)

* Work split notifications fire at the start of each session of every
  (non-archived) project's time blocks, open-ended ones included, within the
  rolling window; the copy uses the block label, else the project name.
  With the focus timer (on in Release A) a lead reminder fires 15 minutes
  before, and the start reminder carries a **Start focus** action that
  opens `/focus/start` for that session. Moved sessions are reminded at
  their new time; skipped ones are not reminded. On Android both use exact
  alarms when "Alarms & reminders" is allowed (README "Projects
  notifications").
  Goal deadline reminders (3 days, 1 day, morning) and plan task deliveries
  skip goals marked done.
* The Week tab (work split) shows every block's sessions coloured per
  project and labelled with the block label (else the project name), moved
  sessions at their new place; goal deadlines are flags. Tapping a block
  opens the session sheet (mark attended, open the project, and for a
  missed session "Plans changed? Move it or let it go").
* The Today tab shows the next block session (`nextBlockSession`, skipping
  sessions already focused on) with **Start focus** on its day.
