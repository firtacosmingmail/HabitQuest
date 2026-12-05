# habit-quest API (Supabase Edge Functions)

This file is the shared contract between the Supabase backend (`supabase/`) and
the Flutter API client. The app never queries tables directly: every call goes
to an Edge Function.

Base URL: `{SUPABASE_URL}/functions/v1/<name>`
(project `fwikodmrfoorbstmkedx` → `https://fwikodmrfoorbstmkedx.supabase.co`).

## General rules

- Every request sends the header `apikey: <anon key>`.
- Data endpoints (`habits`, `check-ins`, `game-state`, `projects`, `goals`,
  `time-blocks`, `plan-tasks`, `consistent-actions`, `session-marks`,
  `focus-sessions`, `session-overrides`, `quotes`,
  `quote-loves`,
  `admin-quotes`, `admin-stats`)
  and `auth-logout` also
  send `Authorization: Bearer <accessToken>`. Exception: `GET /quotes` also
  works signed out, with no `Authorization` header at all (see
  [Signed-out reads](#signed-out-reads-no-authorization-header)).
- Request and response bodies are JSON (`content-type: application/json`).
- Errors: an HTTP 4xx/5xx status with body

  ```json
  { "error": { "code": "<snake_case>", "message": "human readable" } }
  ```

  `401` with code `unauthorized` when the token is missing, invalid or
  expired. Other common codes: `invalid_input` (400), `not_found` (404),
  `method_not_allowed` (405), `internal_error` (500).
- CORS: every function answers `OPTIONS` preflight with `200` and allows any
  origin, the methods `GET, POST, PUT, DELETE, OPTIONS` and the headers
  `authorization, apikey, content-type, x-client-info`.
- Timestamps are ISO-8601 UTC strings with milliseconds, e.g.
  `2026-10-07T09:15:00.000Z`. The server always answers in this exact format;
  it accepts any ISO-8601 string with a time zone.
- Dates are `yyyy-MM-dd`.

## Session

```json
{
  "accessToken": "eyJ...",
  "refreshToken": "abc123",
  "expiresAt": 1791364500,
  "user": { "id": "uuid", "email": "a@b.c" }
}
```

`expiresAt` is an integer number of epoch seconds.

## Auth

All auth endpoints are `POST`.

### `auth-register`

Body: `{ "email": string, "password": string, "displayName"?: string }`

- `200 { "session": Session }`
- `200 { "session": null, "needsConfirmation": true }` when email
  confirmation is enabled in the project and no session is returned.
- `409 email_taken`
- `400 invalid_input` (missing/invalid email or password, displayName not a
  string or longer than 100 characters) or `400 weak_password`.
- `403 signup_disabled` when sign-ups are turned off in the project.

The confirmation email redirects to the hosted "email confirmed" page
(`emailRedirectTo` = `CONFIRM_SUCCESS_URL`). See README "Email confirmation".

### `auth-confirm` (GET, browser link)

Not called by the app. The confirmation email links here (custom template):
`GET auth-confirm?token_hash=...&type=signup|email|email_change|recovery|invite`
(type defaults to `signup`). It verifies the token with `verifyOtp` and answers:

- `303` → `CONFIRM_SUCCESS_URL` on success.
- `303` → `CONFIRM_ERROR_URL?reason=expired|invalid|missing` on failure
  (`otp_expired` → `expired`, which Supabase also returns for unknown or used
  tokens; missing `token_hash` → `missing`; anything else → `invalid`).
- Plain-text `200`/`400` if the URL secrets are unset; `405` for other methods.

### `auth-login`

Body: `{ "email": string, "password": string }`

- `200 { "session": Session }`
- `401 invalid_credentials`
- `403 email_not_confirmed` (account exists but its email is not confirmed)
- `400 invalid_input`

### `auth-oauth`

Sign in (or sign up) with Google or Apple. The app gets an ID token from the
native SDK and sends it here; the function calls
`supabase.auth.signInWithIdToken` on an anon client.

Body: `{ "provider": "google" | "apple", "idToken": string, "nonce"?: string }`

- `nonce` is the **raw** nonce (Apple: the app sends its SHA-256 to Apple and
  the raw value here; Supabase hashes it and compares with the token).
- `200 { "session": Session }`. A first sign-in creates the user; the signup
  trigger creates the `profiles` row with the provider's name
  (`full_name` / `name` metadata) as `displayName`, or `null`.
- `400 invalid_input` (unknown provider, missing/empty `idToken`, non-string
  `nonce`).
- `401 invalid_token`: Supabase rejected the token (bad signature, wrong
  audience / client ID not authorized, expired, nonce mismatch).
- `400 provider_disabled`: the provider is not enabled in Supabase Auth.
- `403 signup_disabled`, `429 rate_limited`, `500 internal_error`.

### `auth-refresh`

Body: `{ "refreshToken": string }`

- `200 { "session": Session }`
- `401 invalid_refresh_token`
- `400 invalid_input`

### `auth-logout`

Header `Authorization: Bearer <accessToken>`, no body.

- `204` (no body). Revokes the refresh tokens of the session.
- `401 unauthorized`

## Resources

### Habit

```json
{
  "id": "client-generated string",
  "name": "Drink water",
  "emoji": "💧",
  "color": 4283215696,
  "schedule": { "type": "daily" },
  "reminderTime": "08:30",
  "createdAt": "2026-10-01T08:00:00.000Z",
  "archived": false,
  "updatedAt": "2026-10-07T09:15:00.000Z",
  "deletedAt": null,
  "goalId": null
}
```

- `id`: non-empty string, max 200 characters.
- `name`: non-empty string, max 200 characters. `emoji`: string (may be
  empty), max 32 characters.
- `color`: integer ARGB, `0 ≤ color ≤ 4294967295`.
- `schedule`: any JSON object, stored as `jsonb` and returned unchanged (the
  server does not interpret it).
- `reminderTime`: `"HH:mm"` (24 h) or `null`.
- `archived`: boolean.
- `updatedAt`: timestamp, required on writes; drives last-write-wins.
- `deletedAt`: `null` or timestamp (tombstone).
- `goalId` (since `20261130120000_habit_goal_link.sql`): the `Goal` id (UUID,
  lower-cased) the habit serves, or `null` for a habit not linked to a goal.
  OPTIONAL on writes: when the key is **absent** (app versions from before
  habits could be linked to goals), the stored value is **kept**, so an edit
  from an old app never unlinks a habit; `null` clears the link. Not a UUID
  → `400 invalid_input`. There is no foreign key: a habit may arrive before
  its goal, and a deleted goal does not delete its habits (the app archives
  them). Always returned (`null` when unlinked); old apps ignore it.

### CheckIn

```json
{
  "id": "<habitId>_<yyyy-MM-dd>",
  "habitId": "habit-1",
  "date": "2026-10-07",
  "completed": true,
  "updatedAt": "2026-10-07T09:15:00.000Z",
  "deletedAt": null
}
```

`id` must equal `habitId + "_" + date` (otherwise `400 invalid_input`). The
habit must already exist on the server for this user (push habits before their
check-ins); otherwise `409 habit_not_found`.

### GameState

```json
{ "state": { "...": "opaque JSON object" }, "updatedAt": "2026-10-07T09:15:00.000Z" }
```

One per user. `state` is any JSON object, stored and returned unchanged.

## Last-write-wins (LWW)

A write (upsert or soft delete) is **applied** only if there is no stored row
or the incoming `updatedAt` is strictly greater than the stored `updatedAt`.
Otherwise nothing changes and the response has `"applied": false` with the
stored row in `item`, so the client can adopt the server version. Equal
timestamps are not applied (the write is idempotent).

Every table also has a server-only column `server_updated_at`, set by a trigger
to the database time on every insert/update. It is not part of the JSON.

## Delta pull and cursors

`GET /habits?since=<iso>` (and the same on `check-ins` and on the
[Projects](#projects) functions) returns every row
whose `server_updated_at > since`, tombstones included, ordered by
`server_updated_at`. Without `since` it returns all rows of the user.

The response contains `serverTime`; the client stores it and sends it as
`since` on its next pull. `serverTime` is the database time of the query minus
a small safety overlap (5 seconds), so writes that were committing while the
pull ran are never skipped. As a consequence a pull can return rows the client
has already seen: apply them idempotently with LWW (equal `updatedAt` = no-op).

## Function `habits`

| Method & path | Body | Response |
|---|---|---|
| `GET /habits?since=<iso>` | – | `200 { "items": [Habit...], "serverTime": iso }` |
| `GET /habits/<id>` | – | `200 Habit` (tombstones included) or `404 not_found` |
| `PUT /habits/<id>` | Habit | `200 { "item": Habit, "applied": bool }` |
| `POST /habits` | Habit (with `id`) | same as PUT, id taken from the body |
| `DELETE /habits/<id>?updatedAt=<iso>` | – | `200 { "item": Habit, "applied": bool }` or `404 not_found` |
| `POST /habits/batch` | `{ "items": [Habit...] }` | `200 { "results": [{ "id", "applied", "item" }] }` |

- PUT: if the body contains an `id` it must equal the path id
  (`400 invalid_input`); if it is missing the path id is used.
- DELETE is a soft delete: sets `deletedAt` and `updatedAt` to the `updatedAt`
  query parameter (defaults to the server's current time when omitted), with
  LWW. The row stays, as a tombstone, so other devices learn about it.
  Deleting an unknown id returns `404 not_found`.
- To undelete, PUT the habit with `deletedAt: null` and a newer `updatedAt`.
- `item` is always the row as stored after the operation.
- Batch: max 500 items per request. The whole batch is validated first; any
  invalid item → `400 invalid_input` and nothing is written (the message names
  the index). Items are applied in order, each with LWW; `results` has the same
  order as `items`.

## Function `check-ins`

Same semantics as `habits`, with CheckIn bodies:

- `GET /check-ins?since=<iso>&habitId=<habitId>` (both optional).
- `GET /check-ins/<id>`, `PUT /check-ins/<id>`, `POST /check-ins`,
  `DELETE /check-ins/<id>?updatedAt=<iso>`, `POST /check-ins/batch`.
- A batch whose check-in refers to a habit that does not exist on the server
  → `409 habit_not_found` (the batch is applied in one transaction, so nothing
  is written).

## Function `game-state`

| Method | Body | Response |
|---|---|---|
| `GET /game-state` | – | `200 { "item": GameState or null, "serverTime": iso }` |
| `PUT /game-state` | GameState | `200 { "item": GameState, "applied": bool }` |
| `DELETE /game-state` | – | `204` (row removed: reset) |

PUT uses LWW on `updatedAt` like the other resources.

## Account

All three functions need `Authorization: Bearer <accessToken>` (checked in
code with `auth.getUser`; `401 unauthorized` otherwise). The user is always
the token's user: nothing in the body can name another account.

### `profile`

`GET /profile` →

```json
{
  "id": "uuid",
  "email": "a@b.c",
  "displayName": "Quest Hero",
  "createdAt": "2026-10-01T08:00:00.000Z",
  "providers": ["email"],
  "hasPassword": true
}
```

- `displayName` is `null` when unset. `createdAt` is the auth user's creation
  time ("member since").
- `providers` lists the sign-in methods from the user's identities
  (`email`, `google`, `apple`, ...). `hasPassword` is `true` when they include
  `email`.

`PUT /profile` with `{ "displayName": string }` → `200` with the same body.
The name is trimmed and must be 1–50 characters (`400 invalid_input`
otherwise). Written to `profiles` with the caller's JWT (RLS).

### `auth-change-password` (POST)

Body: `{ "currentPassword": string, "newPassword": string }`

- `204` (no body). The current password is checked with
  `signInWithPassword` on a separate anon client, then the new one is set with
  `auth.updateUser` on that session (which is then signed out).
- `400 invalid_input` (a field missing), `400 weak_password` (fewer than 6
  or more than 72 characters, or refused by Supabase), `400 same_password`.
- `401 invalid_credentials`: the current password is wrong.
- `409 no_password`: the account has no email identity (Google/Apple).

Supabase Auth revokes the user's other sessions when the password changes
(verified live: the old access and refresh tokens stop working), so the app
signs in again with the new password right after the `204`.

### `account-delete` (POST)

Body: `{ "confirm": "DELETE" }` (exactly; anything else → `400 invalid_input`).

- `204`: the caller's `focus_sessions`, `session_overrides`, `goal_profiles`, `session_marks`,
  `plan_tasks`, `consistent_actions`,
  `time_blocks`, `goals`, `projects`, `check_ins`, `habits`, `game_state` and
  `profiles`
  rows are deleted (with their JWT, RLS, children first), then the auth user with
  `auth.admin.deleteUser`. That admin call uses a service-role client built
  from `SUPABASE_SERVICE_ROLE_KEY`, which Supabase provides to deployed
  functions; it never leaves the server. Every user table also references
  `auth.users` with `on delete cascade`, so deleting the auth user removes
  any row the explicit deletes missed.
- `401 unauthorized`, `500 internal_error`.

## Projects

The Projects feature (`docs/PROJECTS.md` is the data contract: field
meanings, recurrence and overlap rules). Eight functions, one per entity,
with **exactly the semantics of `habits` / `check-ins`**: same routes, LWW,
tombstones, batch, delta pull and cursor, CORS, error shape and `401
unauthorized` contract (JWT checked in code with `auth.getUser`). Tables:
`projects`, `goals`, `time_blocks`, `plan_tasks`, `consistent_actions`,
`session_marks`, `focus_sessions`, `session_overrides`, `goal_profiles`
(`migrations/20261114120000_projects.sql`,
reworked by `migrations/20261127120000_goals_time_blocks.sql`;
`focus_sessions` from `migrations/20261201120000_focus_sessions.sql`;
`session_overrides` from `migrations/20261202093000_session_overrides.sql`;
`goal_profiles` from `migrations/20261203120000_goal_profiles.sql`), RLS per `auth.uid()`, LWW
SQL functions `upsert_<entity>`, `upsert_<entities>`, `soft_delete_<entity>`,
`pull_<entities>` (SECURITY INVOKER).

```
Project ─┬─ Goal ─┬─ PlanTask
         │        ├─ ConsistentAction   (text items)
         │        └─ GoalProfile        (onboarding answers)
         └─ TimeBlock ─┬─ SessionMark      (recurring blocks of time)
                       ├─ FocusSession     (focus timer runs)
                       └─ SessionOverride  (moved / shrunk / skipped sessions)
```

| Function | Resource | Id | List filter |
|---|---|---|---|
| `projects` | Project | UUID | – |
| `goals` | Goal | UUID | `?projectId=<uuid>` |
| `time-blocks` | TimeBlock | UUID | `?projectId=<uuid>` |
| `plan-tasks` | PlanTask | UUID | `?goalId=<uuid>` |
| `consistent-actions` | ConsistentAction | UUID | `?goalId=<uuid>` |
| `session-marks` | SessionMark | `<timeBlockId>\|<yyyy-MM-dd>` | `?timeBlockId=<uuid>` |
| `focus-sessions` | FocusSession | UUID | `?timeBlockId=<uuid>` |
| `session-overrides` | SessionOverride | `<timeBlockId>\|<yyyy-MM-dd>` | `?timeBlockId=<uuid>` |
| `goal-profiles` | GoalProfile | UUID | `?goalId=<uuid>` |

**Rework of 2026-11-27 (breaking).** `targets` was renamed `goals` (the
function `/targets` is **removed**: old app builds calling it get `404`);
the recurring blocks ("consistent actions" of a target) moved to the
project as **time blocks** (`/time-blocks`, with an optional `label` and
`endDate`); `/consistent-actions` now serves the NEW consistent actions,
plain text items of a goal; plan tasks reference `goalId` and session marks
`timeBlockId`. Ids did not change (goal id = old target id, time block id =
old consistent action id). Existing rows were migrated on the server: each
block got its goal's project and the goal title as `label`; blocks of a
deleted target were tombstoned with the target's `deletedAt` (their
`updatedAt` is unchanged). The migration bumps `server_updated_at` of every
time block; the app resets its cursors with this release.

Routes, for each function `<f>` (see [Function `habits`](#function-habits)):

| Method & path | Body | Response |
|---|---|---|
| `GET /<f>?since=<iso>&<filter>=<id>` | – | `200 { "items": [...], "serverTime": iso }` |
| `GET /<f>/<id>` | – | `200 item` (tombstones included) or `404 not_found` |
| `PUT /<f>/<id>` | item | `200 { "item", "applied": bool }` |
| `POST /<f>` | item (with its id / key fields) | same as PUT |
| `DELETE /<f>/<id>?updatedAt=<iso>` | – | `200 { "item", "applied": bool }` or `404 not_found` |
| `POST /<f>/batch` | `{ "items": [...] }` (max 500) | `200 { "results": [{ "id", "applied", "item" }] }` |

### Common rules

- Ids are UUID strings generated on the device. They are accepted in any
  case and **returned in lower case** (stored as Postgres `uuid`); a
  malformed id in the path, the body or a filter → `400 invalid_input`.
  The body id must equal the path id on PUT.
- `createdAt` and `updatedAt` are required on writes; `deletedAt` is `null`
  or a timestamp (soft delete). LWW on `updatedAt` exactly as for habits;
  undelete by writing `deletedAt: null` with a newer `updatedAt`.
- Responses carry exactly the contract JSON of `docs/PROJECTS.md` (camelCase,
  UTC timestamps with milliseconds, `yyyy-MM-dd` dates, `HH:mm` times,
  `null` fields sent as `null`), plus the derived `id` on session marks and
  session overrides.
- **Parent before child.** A goal or a time block needs its project on the
  server, a plan task, consistent action or goal profile its goal, a session mark, focus
  session or session override its time block (a tombstoned parent counts). Otherwise `409 parent_not_found`, with
  a message such as "The project of this time block does not exist on the
  server; push the project first" (a batch is one transaction: nothing is
  written). Push projects → goals and time blocks → plan tasks, consistent
  actions, session marks, focus sessions, session overrides and goal profiles. A focus
  session or session override needs its time block, a goal profile its goal.
- The server does **not** cascade soft deletes: the app tombstones the
  children itself (`docs/PROJECTS.md`) and pushes every tombstone. Hard
  deletes (account deletion only) cascade through the foreign keys.
- The server does not prevent changing a child's parent id (`projectId`,
  `goalId`, `timeBlockId`); the app never does (the contract says they
  cannot change).
- **Overlaps are not checked on the server.** Whether two time blocks clash
  in time is an app save rule (`docs/PROJECTS.md` "Overlap rule"); data
  merged from two offline devices may contain a clash, which the server
  stores and the client tolerates.

### Project

```json
{ "id": "7b0e…", "name": "Content business", "archived": false,
  "createdAt": "2026-11-01T08:00:00.000Z", "updatedAt": "2026-11-01T08:00:00.000Z",
  "deletedAt": null }
```

- `name`: string, not blank, max 200 characters (stored as sent).
- `archived`: boolean, default `false` when missing.

### Goal

```json
{ "id": "c41a…", "projectId": "7b0e…", "title": "5 videos",
  "deadline": "2026-11-30", "status": "inProgress",
  "createdAt": "…Z", "updatedAt": "…Z", "deletedAt": null }
```

- `title`: not blank, max 200 characters. `deadline`: `yyyy-MM-dd`, required.
- `status`: `"notStarted"` (default when missing) | `"inProgress"` | `"done"`;
  any other value → `400 invalid_input`.

### PlanTask

```json
{ "id": "e9d2…", "goalId": "c41a…", "title": "5 scripts",
  "deliveryDate": "2026-11-10", "done": false, "position": 0,
  "createdAt": "…Z", "updatedAt": "…Z", "deletedAt": null }
```

- `goalId`: UUID, required. `deliveryDate`: `yyyy-MM-dd` or `null`
  (default). `done`: boolean, default `false`. `position`: 32-bit integer,
  default `0`.

### TimeBlock

```json
{ "id": "5f3c…", "projectId": "7b0e…", "label": "Deep work",
  "startTime": "10:00", "endTime": "13:00",
  "recurrence": { "type": "weekly", "weekdays": [1, 2, 3, 4, 5] },
  "startDate": null, "endDate": null,
  "createdAt": "…Z", "updatedAt": "…Z", "deletedAt": null }
```

- `projectId`: UUID, required.
- `label`: `null` (default when missing) or a non-blank string of at most
  200 characters (stored as sent).
- `startTime`, `endTime`: `"HH:mm"` (24 h); `endTime` strictly after
  `startTime` (no block across midnight) → else `400 invalid_input`.
- `recurrence`: `{ "type": "weekly", "weekdays": [1..7] }` (ISO, 1 = Monday)
  or `{ "type": "monthly", "monthDays": [1..31] }`; the list non-empty,
  integers, sorted ascending, no duplicates. Unknown `type` → `400`. Stored
  as `jsonb` normalised to exactly these keys (others are dropped).
- `startDate`, `endDate`: `yyyy-MM-dd` or `null` (default). `endDate: null`
  means open-ended (no goal deadline cuts a block off any more). When both
  are set, `endDate` must not be before `startDate` → else `400 invalid_input`.

### ConsistentAction

```json
{ "id": "a11c…", "goalId": "c41a…", "text": "Write 500 words", "sortOrder": 0,
  "createdAt": "…Z", "updatedAt": "…Z", "deletedAt": null }
```

- A text item of a goal (what to do consistently); no schedule.
- **Being retired.** Since Phase 4 ("habits linked to goals") the app turns
  each consistent action into a daily `Habit` with the same id and
  `goalId` (a one-off local migration) and stops writing consistent actions.
  The table and this function stay, unchanged, for older app versions; they
  will be dropped in a later migration once no supported version uses them.
- `goalId`: UUID, required. `text`: not blank, max 500 characters (stored as
  sent). `sortOrder`: 32-bit integer, default `0`.

### SessionMark

```json
{ "id": "5f3c…|2026-11-16", "timeBlockId": "5f3c…", "date": "2026-11-16",
  "attended": true, "updatedAt": "…Z", "deletedAt": null }
```

- Keyed by `(timeBlockId, date)` like check-ins, no UUID: two devices
  marking the same session converge on one row. Table primary key
  `(user_id, time_block_id, date)`; no `createdAt`.
- `id` = `timeBlockId + "|" + date` (lower-case uuid), the app's sync queue
  key. It is **derived**: responses include it, requests may omit it; when
  sent (body or path) it must match `timeBlockId` and `date`
  (`400 invalid_input` otherwise). In a path, URL-encode the `|` as `%7C`:
  `PUT /session-marks/5f3c…%7C2026-11-16`. Batch `results[].id` is this key.
- Un-marking is a write with `attended: false` and a newer `updatedAt`.
  `DELETE` tombstones the mark (`deletedAt`), like check-ins.
- The server does not check that `date` is a session day of the time block
  or not in the future (app rules).

### FocusSession (`focus-sessions`)

One run of the focus timer on a time block. Routes as above
(`/focus-sessions`, `/focus-sessions/<uuid>`, `/focus-sessions/batch`), list
filter `?timeBlockId=<uuid>`. Table `focus_sessions` (primary key
`(user_id, id)`, foreign key `(user_id, time_block_id)` → `time_blocks`,
on delete cascade).

```json
{ "id": "f0c5…", "timeBlockId": "5f3c…", "date": "2026-12-01",
  "startedAt": "2026-12-01T10:00:00.000Z", "plannedEnd": "2026-12-01T10:50:00.000Z",
  "pausedAt": null, "pausedSeconds": 0, "endedAt": null, "outcome": null,
  "workMinutes": 50, "breakMinutes": 10, "skippedBreaks": [3300],
  "createdAt": "…Z", "updatedAt": "…Z", "deletedAt": null }
```

- `timeBlockId`: UUID, required (`409 parent_not_found` if the time block is
  not on the server). `date`: `yyyy-MM-dd`, required (the session day).
- `startedAt`, `plannedEnd`: timestamps, required; `plannedEnd` strictly
  after `startedAt`.
- `pausedAt`: timestamp or `null` (default when missing); set while the
  session is paused. Only a running session can be paused (`endedAt` must be
  `null`) and not before `startedAt`.
- `pausedSeconds`: integer `>= 0` (32-bit), default `0`: total paused time
  so far.
- `endedAt`: timestamp or `null` (default; `null` = running), not before
  `startedAt` (it may be after `plannedEnd`).
- `outcome`: `"finished"` | `"abandoned"` | `null` (default). It is set
  **exactly** when `endedAt` is set.
- **Work / break plan** (pomodoro, migration
  `20261204120000_focus_session_plan.sql`, additive): `workMinutes` integer
  1–1440, `breakMinutes` integer 0–1440 (0 = no breaks), both set or both
  `null`; `skippedBreaks` array of integers ≥ 0 (focused seconds since the
  start, pauses excluded, at which "Skip break" cut a break short; at most
  1440, returned sorted). `null` plan = a plain timer. With a plan, a missing
  or `null` `skippedBreaks` is stored as `[]`; without one it must be `null`,
  missing or `[]`.
  - **Responses always carry the three fields** (`null` when the session
    has no plan).
  - **Older apps** that do not send the keys keep working: a write with
    **none** of the three keys keeps the stored plan (it is not cleared), so
    an older device pausing or finishing a session does not wipe the plan
    another device wrote. Sending the keys (even `null`) sets them.
  - Table columns `work_minutes`, `break_minutes`, `skipped_breaks integer[]`
    (nullable), checks `focus_sessions_plan_work_minutes_check`,
    `focus_sessions_plan_break_minutes_check`,
    `focus_sessions_plan_pair_check`,
    `focus_sessions_plan_skipped_breaks_check`.
- Any violation → `400 invalid_input` (the table has the same checks).
- Pause, resume, finish, abandon and "Skip break" are plain writes of the
  whole session with a newer `updatedAt` (LWW); `DELETE` tombstones it.
- One active session per account is enforced by the app, not the server (two
  devices may sync two active sessions; the client shows the newest).

### SessionOverride (`session-overrides`)

A change to one occurrence (session) of a time block: moved to another day
and/or time, shrunk, or skipped. Routes as above (`/session-overrides`,
`/session-overrides/<timeBlockId>%7C<yyyy-MM-dd>`, `/session-overrides/batch`),
list filter `?timeBlockId=<uuid>`. Table `session_overrides` (primary key
`(user_id, time_block_id, date)`, foreign key `(user_id, time_block_id)` →
`time_blocks`, on delete cascade).

```json
{ "id": "5f3c…|2026-12-01", "timeBlockId": "5f3c…", "date": "2026-12-01",
  "kind": "moved", "newDate": "2026-12-02", "startTime": "14:00", "endTime": "15:30",
  "updatedAt": "…Z", "deletedAt": null }
```

- Keyed by `(timeBlockId, date)` exactly like session marks, where `date` is
  the **original** day of the session (not the day it moved to): two devices
  overriding the same session converge on one row. No `createdAt`.
- `id` = `timeBlockId + "|" + date` (lower-case uuid), **derived** as for
  session marks: responses include it, requests may omit it; when sent (body
  or path) it must match `timeBlockId` and `date` (`400 invalid_input`
  otherwise). URL-encode the `|` as `%7C` in a path. Batch `results[].id` is
  this key.
- `timeBlockId`: UUID, required (`409 parent_not_found` if the time block is
  not on the server). `date`: `yyyy-MM-dd`, required.
- `kind`: `"moved"` | `"shrunk"` | `"skipped"`, required.
- `kind: "moved"`: `newDate` (`yyyy-MM-dd`), `startTime` and `endTime`
  (`"HH:mm"`, 24 h, same format as time blocks) are all required, and
  `endTime` must be strictly after `startTime` (same day, no move across
  midnight).
- `kind: "shrunk"` / `"skipped"`: `newDate`, `startTime` and `endTime` must be
  `null` or absent (returned as `null`).
- Any violation → `400 invalid_input` (the table has the same checks).
- LWW on `updatedAt`: changing the kind (e.g. moved → skipped) is a write of
  the whole override with a newer `updatedAt`; `DELETE` tombstones it
  (`deletedAt`), which restores the original session in the app; undelete by
  writing `deletedAt: null` with a newer `updatedAt`.
- Hard-deleted with its time block (foreign key cascade) and with the account
  (`account-delete`).
- The server does not check that `date` is a session day of the time block,
  nor overlaps with other blocks (app rules).

### GoalProfile (`goal-profiles`)

The onboarding wizard's answers about one goal (steps 3 and 4: what usually
gets in the way, what would help). **Personal data**: only its owner can read
it (RLS), it is deleted by `account-delete` and with the auth user, and the
app tombstones it together with its goal. Routes as above
(`/goal-profiles`, `/goal-profiles/<uuid>`, `/goal-profiles/batch`), list
filter `?goalId=<uuid>`. Table `goal_profiles` (primary key `(user_id, id)`,
foreign key `(user_id, goal_id)` → `goals`, on delete cascade).

```json
{ "id": "a0c5…", "goalId": "c41a…", "goalType": "creative",
  "obstacles": ["no_time", "distractions"], "obstacleNote": "Evenings with the kids",
  "helps": ["shorter_blocks"],
  "createdAt": "…Z", "updatedAt": "…Z", "deletedAt": null }
```

- `goalId`: UUID, required (`409 parent_not_found` if the goal is not on the
  server).
- `goalType`: an option id or `null` (default when missing).
- `obstacles`, `helps`: arrays of option ids, `[]` when missing or `null`; at
  most 12 each, no repeats.
- An option id is a short snake_case word (`^[a-z][a-z0-9_]{0,39}$`). The
  server checks the shape only, not a fixed list: the app owns the list
  (`lib/features/onboarding/domain/onboarding_options.dart`), so newer apps
  can add options without a migration.
- `obstacleNote`: the only free text; `null` (default) or a non-blank string
  of at most 500 characters.
- Any violation → `400 invalid_input` (the table has the same checks).

## Quotes

A quote of the day, the history of past days, and each user's saved
("loved") quotes. Tables: `quotes` and `quote_loves`
(`migrations/20261016120000_quotes.sql`); 90 quotes are seeded, one per day
from 2026-10-16 to 2027-01-13. `quote-loves` and the `quotes` writes
(POST/PUT) need `Authorization: Bearer <accessToken>` (checked in code with
`auth.getUser`; `401 unauthorized` otherwise). `GET /quotes` (today and
history) also works **signed out**, see below.

### Signed-out reads (no `Authorization` header)

`GET /quotes` (both `?date=` and the history forms) answers callers that send
**no `Authorization` header at all**, so the app's public quote screen and the
home-screen widget can show the quote of the day without a session:

| Request | Result |
|---|---|
| GET, no `Authorization` header | `200`, same body shape as signed in, `loved: false` on every quote |
| GET, `Authorization: Bearer <valid token>` | unchanged: real `loved` for that user |
| GET, `Authorization` header present but the token is invalid, expired, malformed or empty | `401 unauthorized` (never downgraded to anonymous), so clients refresh the session and retry, or drop the header if they are signed out |
| POST / PUT without a token | `401 unauthorized`; with a non-admin token `403 forbidden` (unchanged) |
| `quote-loves`, any method, without a token | `401 unauthorized` (unchanged) |

Signed-out rules:

- **No future quotes.** History is capped at today (UTC) as for everyone.
  `?date=` is accepted up to **tomorrow (UTC)**, so clients ahead of UTC (up
  to UTC+14) can ask for their local day; a later date →
  `400 invalid_input`. The fallback is the same deterministic pick as signed
  in; in the one case where it would pick a quote scheduled after tomorrow
  (no quote is older than `date`, so it cycles over all quotes) a signed-out
  caller gets `404 not_found` instead.
- Successful signed-out responses carry `Cache-Control: public, max-age=300`
  (signed-in ones do not). All `GET /quotes` responses carry
  `Vary: Authorization`. CORS and the error format are as everywhere else.
- Server side, signed-out reads use the function's service-role client (the
  `quotes` table is readable only by signed-in users through RLS); the
  handler applies the rules above. Nothing is written.

### Quote

```json
{
  "id": "6f1c1c1e-1b7a-4f0e-9a43-3d2b9c0f5e11",
  "text": "Well done is better than well said.",
  "author": "Benjamin Franklin",
  "day": "2026-11-14",
  "createdAt": "2026-10-16T12:00:00.000Z",
  "updatedAt": "2026-10-16T12:00:00.000Z",
  "loved": false
}
```

- `id`: uuid (lower case).
- `text`: 1–500 characters, trimmed.
- `author`: 1–200 characters, or `null` for anonymous quotes and proverbs.
- `day`: the UTC calendar day the quote is scheduled for, or `null` when it is
  not scheduled. At most one quote per day.
- `loved`: whether the caller has loved (saved) this quote. Always `false`
  for the service role and for signed-out callers.

### Function `quotes`

#### `GET /quotes?date=yyyy-MM-dd` — quote of the day

`date` is optional; it defaults to today in UTC. The app should send its own
local calendar day. Signed in, any date is accepted, past or future; signed
out, up to tomorrow (UTC), see [Signed-out reads](#signed-out-reads-no-authorization-header).

`200`:

```json
{ "date": "2026-11-14", "fallback": false, "quote": { /* Quote */ } }
```

- When a quote is scheduled on `date`, it is returned with `fallback: false`.
- Otherwise `fallback: true` and the quote is picked deterministically, so
  every user gets the same quote for the same date: take the quotes with
  `day < date` (or all quotes, unscheduled ones included, if none are older),
  order them by `(day, id)` with `null` days last, and pick the one at index
  `daysSince1970(date) mod count`, where `daysSince1970("1970-01-01") = 0`.
  The pick for a date changes only when quotes are added or rescheduled.
- `400 invalid_input`: `date` is not a real `yyyy-MM-dd` date, or is combined
  with `from`/`to`/`past`.
- `404 not_found`: there are no quotes at all (signed out: also when the
  only possible pick is a future quote).
- `401 unauthorized`: an `Authorization` header was sent with an invalid or
  expired token (omit the header to read signed out).

#### `GET /quotes?from=yyyy-MM-dd&to=yyyy-MM-dd` or `GET /quotes?past=N` — history

Returns the quotes scheduled on the days of the range, **never future
ones**.

- `from`/`to`: both required, inclusive, `from <= to`, at most 366 days.
  `to` is capped at today (UTC); if `from` is after today the list is empty.
- `past=N` (integer 1–366): the `N` days before today (UTC), today excluded:
  `from = today − N`, `to = today − 1`. Fetch today with `?date=`.

`200`:

```json
{ "from": "2026-10-17", "to": "2026-10-19", "items": [ /* Quote, newest day first */ ] }
```

Only scheduled quotes are listed: a day without a scheduled quote has no
entry (no fallback is computed for history). `400 invalid_input` for a
missing, malformed or out-of-range parameter, or for mixing `past` with
`from`/`to`. Works signed out too (`loved: false`), with the same range
rules.

#### `POST /quotes` — create (admin only)

Body: `{ "text": string, "author"?: string | null, "day"?: "yyyy-MM-dd" | null }`
(`author` blank → `null`; strings are trimmed).

`201` with `{ "quote": { /* Quote */ } }`.

#### `PUT /quotes?id=<uuid>` — update (admin only)

Body: any non-empty subset of `{ "text", "author", "day" }` (same rules as
POST; send `null` to clear `author` or `day`). `200` with
`{ "quote": { /* Quote */ } }`.

Admins are the service role (`Authorization: Bearer <service role key>`) or
signed-in users whose email is listed in the `QUOTE_ADMINS` function secret
(comma-separated, case-insensitive). Writes use a service-role client on the
server, after this check. The same check (`_shared/admin.ts`) guards every
admin endpoint; see [Admin](#admin).

To **unschedule** a quote (keep it, free its day), send
`PUT /quotes?id=<uuid>` with `{ "day": null }`. To reschedule, send the new
`day`.

Errors for POST/PUT: `401 unauthorized` (no token, or an invalid one: POST
and PUT never run signed out); `403 forbidden` (not an admin);
`400 invalid_input` (bad body, bad or missing `id`, empty PUT body);
`404 not_found` (PUT: unknown id); `409 day_taken` (another quote is already
scheduled on `day`). Other methods → `405 method_not_allowed`.

### Function `quote-loves`

The caller's saved quotes. A signed-in user only, for every method (GET,
POST, DELETE): without a token, or with an invalid one, `401 unauthorized`;
the service role gets `403 forbidden`; a user only ever sees and changes their own loves (RLS).

#### `GET /quote-loves`

`200`:

```json
{ "items": [ { /* Quote, "loved": true */ "lovedAt": "2026-10-20T07:30:00.000Z" } ] }
```

Each item is a Quote (with `loved: true`) plus `lovedAt`, newest love first.

#### `POST /quote-loves`

Body: `{ "quoteId": "<uuid>" }`. Idempotent: loving an already loved quote
changes nothing and returns the original `lovedAt`.

`200` with the item (`Quote` + `loved: true` + `lovedAt`).
`400 invalid_input` (missing or malformed `quoteId`, body not JSON),
`404 not_found` (no such quote).

#### `DELETE /quote-loves?quoteId=<uuid>`

`204` (no body). Idempotent: also `204` when the quote was not loved or does
not exist. `400 invalid_input` for a missing or malformed `quoteId`.

## Admin

Endpoints for the admin web console (`admin/`). All of them need
`Authorization: Bearer <accessToken>` of an **admin**: the service role, or a
signed-in user whose email is in the `QUOTE_ADMINS` function secret
(comma/semicolon/whitespace separated, case-insensitive; one check in
`_shared/admin.ts`, shared with `POST`/`PUT /quotes`). Anyone else gets
`403 forbidden`; a missing or invalid token gets `401 unauthorized`.

On the server they read with a service-role client, created only after the
admin check, through SQL functions that only the service role may execute
(`migrations/20261017120000_admin_functions.sql`: `admin_list_quotes`,
`admin_stats`, both `SECURITY DEFINER`). The service-role key never leaves
the server.

### Function `admin-quotes`

#### `GET /admin-quotes` — every quote, with love counts

Unlike `GET /quotes`, this lists **all** quotes: past, today, scheduled for
the future and unscheduled.

Query (all optional):

| Param | Meaning |
|---|---|
| `q` | case-insensitive substring of `text` or `author` (trimmed, ≤ 200 chars; `%` and `_` are literal) |
| `from`, `to` | inclusive `yyyy-MM-dd` day range; either one set → scheduled quotes only |
| `scheduled` | `all` (default), `scheduled` or `unscheduled` (not combinable with `from`/`to`) |
| `limit` | 1–500, default 100 |
| `offset` | ≥ 0, default 0 |

Order: unscheduled quotes first, then `day` descending (furthest future
first), then `createdAt` descending.

`200`:

```json
{
  "total": 91,
  "limit": 100,
  "offset": 0,
  "items": [
    {
      "id": "uuid", "text": "…", "author": "…" , "day": "2027-01-13",
      "createdAt": "2026-10-16T12:00:00.000Z", "updatedAt": "2026-10-16T12:00:00.000Z",
      "loves": 3
    }
  ]
}
```

`total` counts every match (before paging). `loves` = how many users have the
quote saved. There is no `loved` field (the listing is not per-user).
`400 invalid_input` for a malformed date, `from > to`, an unknown
`scheduled`, an out-of-range `limit`/`offset` or a too long `q`.

#### `DELETE /admin-quotes?id=<uuid>` — delete

`204`. The quote is removed and its loves with it (`on delete cascade`).
`404 not_found` for an unknown id, `400 invalid_input` for a malformed one.
To keep a quote but free its day, unschedule it with
`PUT /quotes?id=` `{ "day": null }` instead.

Create, edit and reschedule stay on `POST /quotes` and `PUT /quotes?id=`.
Days without a scheduled quote fall back to the deterministic cycling
described under `GET /quotes?date=`. Other methods → `405`, sub-paths → `404`.

### Function `admin-stats` (read-only)

#### `GET /admin-stats/me` — admin check

`200 { "admin": true, "email": "a@b.c", "serviceRole": false }` for an admin,
`403 forbidden` otherwise. The console calls it right after sign-in.

#### `GET /admin-stats?from=yyyy-MM-dd&to=yyyy-MM-dd` — usage aggregates

`from`/`to` are optional, inclusive UTC days: `to` defaults to today (UTC),
`from` to `to − 29` (30 days). At most 366 days; `from <= to`; otherwise
`400 invalid_input`.

Aggregates only: counts, per-day/per-week series, histograms and the
most-loved quotes. No user id, email, display name, habit name, project name
or goal title is ever returned.

The SQL behind it is `public.admin_stats`, latest version in
`migrations/20261127120000_goals_time_blocks.sql` (it replaced
`20261114130000_admin_stats_projects.sql`, which replaced the first version
in `20261017120000_admin_functions.sql`). Since the 2026-11-27 rework the
totals report `goals` / `goalsDone` (formerly `targets` / `targetsDone`) and
the new `timeBlocks` and `consistentActions`. The Projects fields
below (`totals.xp`, `projectXp`, `projects`… , `range.projectsCreated`,
`sessionsAttended`, `daily[].sessionsAttended`, `projectXpBuckets`) are `0`
/ all-zero buckets while the database still runs the first version.

`200`:

```json
{
  "from": "2026-09-21", "to": "2026-10-20", "days": 30,
  "generatedAt": "2026-10-20T10:00:00.000Z",
  "totals": {
    "users": 120, "usersWithGameState": 95,
    "habits": 410, "activeHabits": 350, "completions": 9800,
    "quotes": 90, "scheduledQuotes": 90, "quoteLoves": 230,
    "xp": 187430, "projectXp": 21245,
    "projects": 51, "activeProjects": 43, "usersWithProjects": 26,
    "goals": 149, "goalsDone": 37, "planTasksDone": 612,
    "timeBlocks": 88, "consistentActions": 230, "sessionsAttended": 803
  },
  "range": {
    "signups": 14, "activeUsers": 61, "habitsCreated": 52,
    "completions": 1900, "quoteLoves": 75, "projectsCreated": 6,
    "sessionsAttended": 140, "averageDailyActiveUsers": 33.4
  },
  "daily": [
    { "date": "2026-09-21", "signups": 0, "activeUsers": 31, "habitsCreated": 2,
      "completions": 64, "quoteLoves": 3, "sessionsAttended": 5 }
  ],
  "weekly": [
    { "weekStart": "2026-09-21", "days": 7, "signups": 4, "completions": 450, "activeUsers": 48 }
  ],
  "xpBuckets": [ { "label": "100–499", "min": 100, "max": 499, "users": 40 } ],
  "projectXpBuckets": [ { "label": "1–99", "min": 1, "max": 99, "users": 9 } ],
  "bestStreakBuckets": [ { "label": "7–13", "min": 7, "max": 13, "users": 12 } ],
  "levels": [ { "level": 3, "users": 20 } ],
  "topQuotes": [ { "id": "uuid", "text": "…", "author": null, "day": "2026-10-20", "loves": 9 } ],
  "widgets": { "recorded": false, "note": "Widget usage is not recorded: …" }
}
```

What each figure means (and its limits):

| Field | Source | Exactness |
|---|---|---|
| `totals.users`, `daily[].signups`, `weekly[].signups` | `auth.users.created_at` (UTC day) | exact |
| `daily[].activeUsers` (DAU), `weekly[].activeUsers` (WAU), `range.activeUsers` | distinct users with ≥ 1 completed, non-deleted check-in **dated** that day/ISO week/range | approximation: users who open the app without checking anything off are not counted; a back-filled check-in counts on its habit day; only synced (signed-in) data exists on the server |
| `range.averageDailyActiveUsers` | mean of `daily[].activeUsers` | derived |
| `totals.habits`, `activeHabits` | non-deleted habits (`activeHabits`: also not archived) | exact (synced habits only) |
| `daily[].habitsCreated` | `habits.created_at` (the client's creation time, also counts habits deleted later) | exact for synced habits |
| `daily[].completions`, `weekly[].completions` | completed, non-deleted `check_ins` by `date` | exact (synced) |
| `xpBuckets`, `totals.xp` | per user (`totals.xp`: summed over users): sum of the numeric values of `game_state.state.checkIns` + `perfectDays` + `projects` (the app's three XP ledgers, = `GameState.xp`) | exact for users with a synced game state (`usersWithGameState`) |
| `projectXpBuckets`, `totals.projectXp` | the same, `state.projects` alone (keys `task:<id>` 10 XP, `session:<timeBlockId>\|<date>` 15 XP, `target:<goalId>` 50 XP, the `target:` prefix kept from before the rename; README "Game rules") | exact for users with a synced game state; users without project XP are in the `0` bucket |
| `totals.projects`, `activeProjects`, `usersWithProjects` | non-deleted `projects` (`activeProjects`: also not archived; `usersWithProjects`: distinct owners) | exact (synced projects only) |
| `totals.goals`, `goalsDone` | non-deleted `goals` of a non-deleted project (`goalsDone`: `status = 'done'`) | exact (synced) |
| `totals.planTasksDone` | non-deleted `plan_tasks` with `done`, of a live goal | exact (synced) |
| `totals.timeBlocks` | non-deleted `time_blocks` of a non-deleted project | exact (synced) |
| `totals.consistentActions` | non-deleted `consistent_actions` (text items) of a live goal | exact (synced) |
| `totals.sessionsAttended`, `range.sessionsAttended`, `daily[].sessionsAttended` | non-deleted `session_marks` with `attended`, of a non-deleted time block of a non-deleted project, by the session `date` | exact (synced); a back-filled session counts on its own day |
| `range.projectsCreated` | `projects.created_at` (the client's creation time, also counts projects deleted later) | exact for synced projects |
| `bestStreakBuckets` | `game_state.state.bestStreakEver` | **best** streak ever; current streaks are computed on the device and not stored |
| `levels` | `game_state.state.maxLevelReached` | highest level reached |
| `daily[].quoteLoves`, `totals.quoteLoves` | `quote_loves.created_at` | loves still present (an unlove deletes the row, so it is not counted) |
| `topQuotes` | the 10 quotes with the most loves, all time | exact |
| `widgets` | – | not recorded: nothing stores widget views or taps |

Buckets — XP (`xpBuckets` and `projectXpBuckets`): `0`, `1–99`, `100–499`, `500–999`, `1000–2499`, `2500–4999`,
`5000–9999`, `10000+`; best streak: `0`, `1–2`, `3–6`, `7–13`, `14–29`,
`30–59`, `60–99`, `100+`. `weekly` has one entry per ISO week (Monday)
overlapping the range; `days < 7` marks a partial edge week (its counts cover
only the days inside the range). Other methods → `405`, other sub-paths →
`404`.

## Status code summary

| Status | Codes |
|---|---|
| 400 | `invalid_input`, `weak_password`, `same_password`, `provider_disabled` |
| 401 | `unauthorized`, `invalid_credentials`, `invalid_refresh_token`, `invalid_token` |
| 403 | `email_not_confirmed`, `signup_disabled`, `forbidden` |
| 404 | `not_found` |
| 405 | `method_not_allowed` |
| 409 | `email_taken`, `habit_not_found`, `parent_not_found`, `no_password`, `day_taken` |
| 429 | `rate_limited` (Supabase Auth rate limit) |
| 500 | `internal_error` |
