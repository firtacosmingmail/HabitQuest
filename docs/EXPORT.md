# Export my plan

**Settings → Your data → Export my plan** writes two files with the
user's whole plan:

| File | What it is |
| --- | --- |
| `perseveo-plan-YYYY-MM-DD.json` | Every record, machine-readable and versioned (below). Keep this one. |
| `perseveo-plan-YYYY-MM-DD.md` | The same plan as readable Markdown. For reading only. |

The date in the name is the local day of the export.

* **Android / iOS** (and desktop): both files go to the system share sheet
  in one share (`share_plus`), so the user can save them to Files / Drive,
  mail them, and so on. On iPad the popover anchors to the Settings row.
* **Web**: the browser downloads both files.

Nothing is sent to the server: the export is built on the device from the
local data (`lib/features/export/`). It works signed out and offline.

Code: `PlanExport` (collect + JSON), `planExportToMarkdown`, `PlanExporter`
(delivery), `ExportPlanSection` (the Settings row). Tests:
`test/features/export/`.

## What is exported

What the user sees in the app, nothing else:

* deleted records (tombstones, `deletedAt` set) are left out, and so are
  records hidden because a parent is deleted (e.g. the goals of a deleted
  project, the focus sessions of a deleted time block);
* archived projects and archived habits ARE exported (with
  `archived: true`);
* only **done** habit check-ins are exported (un-checked days are not);
* app settings (notification toggles, feature flags), the game ledger and
  ad consent are not part of the plan and are not exported.

## JSON format, version 1

One UTF-8 JSON object, pretty-printed with a 2-space indent:

```json
{
  "format": "perseveo-plan-export",
  "version": 1,
  "exportedAt": "2026-11-30T14:05:00.000Z",
  "projects": [ ... ],
  "goals": [ ... ],
  "planTasks": [ ... ],
  "timeBlocks": [ ... ],
  "consistentActions": [ ... ],
  "sessionMarks": [ ... ],
  "sessionOverrides": [ ... ],
  "focusSessions": [ ... ],
  "goalProfiles": [ ... ],
  "habits": [ ... ]
}
```

| Field | Meaning |
| --- | --- |
| `format` | Always `"perseveo-plan-export"`. A reader rejects anything else. |
| `version` | Integer, currently `1`. See "Versioning". |
| `exportedAt` | When the export was made, ISO 8601 UTC. |
| the lists | One list per record kind (below). Always present when written; a reader treats a missing list as empty. |

Conventions (the same as the app's storage and sync contract,
docs/PROJECTS.md, docs/FOCUS.md and `supabase/API.md`):

* Timestamps (`createdAt`, `updatedAt`, `startedAt`, …) are ISO 8601 UTC
  strings, e.g. `"2026-11-06T09:45:00.000Z"`.
* Calendar days (`date`, `deadline`, `deliveryDate`, `startDate`, …) are
  `"yyyy-MM-dd"` in the user's local calendar.
* Clock times (`startTime`, `endTime`) are local `"HH:mm"`.
* Ids are UUID strings. Records link to each other by id
  (`goal.projectId`, `planTask.goalId`, `timeBlock.projectId`,
  `habit.goalId`, …).
* `deletedAt` is always `null` in an export (tombstones are left out) but
  the field is kept so a record has the same shape as everywhere else.

### Lists and their order

| List | Record | Order |
| --- | --- | --- |
| `projects` | `id`, `name`, `archived`, `createdAt`, `updatedAt`, `deletedAt` | by `createdAt` |
| `goals` | `id`, `projectId`, `title`, `deadline` (day), `status` (`notStarted` / `inProgress` / `done`), `createdAt`, `updatedAt`, `deletedAt` | by `createdAt` |
| `planTasks` | `id`, `goalId`, `title`, `deliveryDate` (day or `null`), `done`, `position`, `createdAt`, `updatedAt`, `deletedAt` | by `position` |
| `timeBlocks` | `id`, `projectId`, `label` (or `null`), `startTime`, `endTime`, `recurrence`, `startDate`, `endDate` (days or `null`), `createdAt`, `updatedAt`, `deletedAt` | by `createdAt` |
| `consistentActions` | `id`, `goalId`, `text`, `sortOrder`, `createdAt`, `updatedAt`, `deletedAt` | by `sortOrder` |
| `sessionMarks` | `timeBlockId`, `date`, `attended`, `updatedAt`, `deletedAt` | by `date`, then block |
| `sessionOverrides` | `timeBlockId`, `date` (the session's original day), `kind` (`moved` / `shrunk` / `skipped`), `newDate`, `startTime`, `endTime` (only for `moved`, else `null`), `updatedAt`, `deletedAt` | by `date`, then block |
| `focusSessions` | `id`, `timeBlockId`, `date`, `startedAt`, `plannedEnd`, `pausedAt`, `pausedSeconds`, `endedAt`, `outcome` (`finished` / `abandoned` / `null` while active), `workMinutes`, `breakMinutes`, `skippedBreaks` (the work / break plan; `null` = none, a plain timer; absent in exports made before 2026-12-04, which still read), `createdAt`, `updatedAt`, `deletedAt` | by `startedAt` |
| `goalProfiles` | `id`, `goalId`, `goalType`, `obstacles` (option ids), `obstacleNote`, `helps` (option ids), `createdAt`, `updatedAt`, `deletedAt` | in goal order |
| `habits` | the habit (below) plus `checkIns` | by `createdAt` |

`recurrence` is `{"type": "weekly", "weekdays": [1, 3, 5]}` (ISO weekdays,
1 = Monday) or `{"type": "monthly", "monthDays": [1, 15]}`.

The goal profile answers are stable option ids
(`lib/features/onboarding/domain/onboarding_options.dart`), e.g.
`"no_time"`; the Markdown file shows their labels.

### Habits and their check-ins

A habit record is the habit's own JSON with its check-ins nested in
`checkIns` (done days only, oldest first):

```json
{
  "id": "6f1c…",
  "name": "Film b-roll",
  "emoji": "🎬",
  "colorValue": 4286336511,
  "schedule": {"type": "weekdays", "days": [1, 3]},
  "reminderTime": {"hour": 8, "minute": 30},
  "createdAt": "2026-11-01T09:00:00.000Z",
  "startDate": "2026-11-01",
  "archived": false,
  "updatedAt": "2026-11-01T09:00:00.000Z",
  "deletedAt": null,
  "goalId": "0b9e…",
  "checkIns": [
    {
      "habitId": "6f1c…",
      "date": "2026-11-02",
      "completed": true,
      "updatedAt": "2026-11-02T18:10:00.000Z",
      "deletedAt": null
    }
  ]
}
```

* `schedule`: `{"type": "daily"}`, `{"type": "weekdays", "days": [...]}`,
  `{"type": "everyNDays", "n": 3}` or `{"type": "timesPerWeek", "times": 3}`.
* `reminderTime`: local time or `null`.
* `goalId` is left out when the habit is not linked to a goal.
* `colorValue` is an ARGB integer.

### Versioning

* `version` only changes on a **breaking** change: a field renamed or
  removed, a value whose meaning or type changes, or a different nesting.
  Bump `PlanExport.formatVersion`, describe the change in a new section
  here, and keep the reader able to read the older versions.
* **Adding** a field or a new list is not breaking and keeps the version:
  readers ignore unknown fields and treat missing lists as empty.
* A reader rejects a file whose `format` is not `perseveo-plan-export` or
  whose `version` is newer than it knows (`PlanExport.fromJson` throws a
  `FormatException`).

There is no import in the app yet; `PlanExport.parse` exists so the format
round-trips in tests and for a future import.

## Markdown

`perseveo-plan-YYYY-MM-DD.md` is the same data laid out for a person:

```markdown
# My plan

Exported from Perseveo on 2026-11-30 at 15:05. Format version 1.

## YouTube channel

### Goal: 5 videos

- Deadline: 2026-12-24
- Status: In progress

**Plan** (1 of 2 done)

- [x] Script video 1
- [ ] Edit video 1 (due 2026-12-03)

**Consistent actions**

- Publish on Fridays

**About this goal**

- Kind of goal: Make or write something
- What gets in the way: Not enough time, Waiting until it feels perfect
- Note: Evenings are busy
- What helps: A timer while I work

**Habits for this goal**

- 🎬 Film b-roll: Mon, Wed · reminder 08:30 · 3 check-ins, last 2026-11-05

### Time blocks

#### Editing

- When: Mon, Wed, Fri, 10:00–13:00
- Active: 2026-11-02 to no end date

Session log:

- 2026-11-04: attended
- 2026-11-06: attended; focused 45 min (finished)
- 2026-11-09: moved to 2026-11-10 14:00–17:00
- 2026-11-11: let go

## Habits not linked to a goal

- 💧 Drink water: every day · no check-ins yet
```

Its layout is not a contract: tools should read the JSON file.
