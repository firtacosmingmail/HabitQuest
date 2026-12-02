/** Focus sessions (focus timer): validation, mapping, routing, account deletion. */
import { assert, assertEquals, assertThrows } from "jsr:@std/assert@1";
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { ApiError } from "../_shared/errors.ts";
import { withHttp } from "../_shared/http.ts";
import { focusSessionsSpec, handleResource } from "../_shared/resource.ts";
import { focusSessionToRow, rowToFocusSession } from "../_shared/projects_mapping.ts";
import { validateFocusSession } from "../_shared/projects_validation.ts";
import { supabaseAccountDeleter, USER_TABLES } from "../_shared/supabase_account.ts";
import type { FocusSession, TimeBlock } from "../_shared/types.ts";
import { MemoryStore, req } from "./fakes.ts";

const F = "f0c5e1c2-3e4f-4a5b-8c6d-7e8f9a0b1c2d";
const F2 = "f0c5e1c2-3e4f-4a5b-8c6d-000000000002";
const B = "5f3c1c2d-3e4f-4a5b-8c6d-7e8f9a0b1c2d";
const B2 = "5f3c1c2d-3e4f-4a5b-8c6d-000000000002";
const created = "2026-12-01T10:00:00.000Z";
const updated = "2026-12-01T10:05:00.000Z";
const later = "2026-12-01T11:00:00.000Z";

const focusBody = (o: Record<string, unknown> = {}) => ({
  id: F,
  timeBlockId: B,
  date: "2026-12-01",
  startedAt: "2026-12-01T10:00:00.000Z",
  plannedEnd: "2026-12-01T10:50:00.000Z",
  pausedAt: null,
  pausedSeconds: 0,
  endedAt: null,
  outcome: null,
  createdAt: created,
  updatedAt: updated,
  deletedAt: null,
  ...o,
});

const plan = { workMinutes: 50, breakMinutes: 10, skippedBreaks: [3000, 6600] };
const noPlan = { workMinutes: null, breakMinutes: null, skippedBreaks: null };

/**
 * Like upsert_focus_session (20261204120000_focus_session_plan.sql): what
 * the database stores and returns. A write without the plan keys keeps the
 * stored plan; a row always carries the three plan fields.
 */
function sqlLike(item: FocusSession, stored: FocusSession | undefined): FocusSession {
  if (item.workMinutes !== undefined) return item;
  return {
    ...item,
    workMinutes: stored?.workMinutes ?? null,
    breakMinutes: stored?.breakMinutes ?? null,
    skippedBreaks: stored?.skippedBreaks ?? null,
  };
}

const ended = (o: Record<string, unknown> = {}) =>
  focusBody({ endedAt: "2026-12-01T10:50:00.000Z", outcome: "finished", ...o });

function rejects(fn: () => unknown, fragment?: string) {
  const err = assertThrows(fn, ApiError);
  assertEquals(err.status, 400);
  assertEquals(err.code, "invalid_input");
  if (fragment) assert(err.message.includes(fragment), err.message);
}

// Validation ---------------------------------------------------------------

Deno.test("validateFocusSession: happy paths, defaults, normalisation", () => {
  assertEquals(validateFocusSession(focusBody()), focusBody());
  assertEquals(validateFocusSession(ended()), ended());
  assertEquals(
    validateFocusSession(ended({ outcome: "abandoned", endedAt: "2026-12-01T10:00:00.000Z" }))
      .outcome,
    "abandoned",
  );
  const paused = focusBody({ pausedAt: "2026-12-01T10:20:00.000Z", pausedSeconds: 90 });
  assertEquals(validateFocusSession(paused), paused);
  // Absent optional fields → null / 0.
  const minimal = validateFocusSession(
    focusBody({
      pausedAt: undefined,
      pausedSeconds: undefined,
      endedAt: undefined,
      outcome: undefined,
      deletedAt: undefined,
    }),
  );
  assertEquals(
    [minimal.pausedAt, minimal.pausedSeconds, minimal.endedAt, minimal.outcome, minimal.deletedAt],
    [null, 0, null, null, null],
  );
  // Ids lower-cased, timestamps normalised to UTC milliseconds, path id.
  const n = validateFocusSession(
    focusBody({
      id: F.toUpperCase(),
      timeBlockId: B.toUpperCase(),
      startedAt: "2026-12-01T11:00:00+01:00",
      plannedEnd: "2026-12-01T10:50:00.123456Z",
    }),
  );
  assertEquals([n.id, n.timeBlockId], [F, B]);
  assertEquals([n.startedAt, n.plannedEnd], [
    "2026-12-01T10:00:00.000Z",
    "2026-12-01T10:50:00.123Z",
  ]);
  assertEquals(validateFocusSession(focusBody({ id: undefined }), F.toUpperCase()).id, F);
});

Deno.test("validateFocusSession: field shapes", () => {
  rejects(() => validateFocusSession([]), "FocusSession");
  rejects(() => validateFocusSession(focusBody({ id: "f1" })), "UUID");
  rejects(() => validateFocusSession(focusBody({ id: undefined })), "id is required");
  rejects(() => validateFocusSession(focusBody(), F2), "does not match");
  rejects(() => validateFocusSession(focusBody({ timeBlockId: "b1" })), "timeBlockId");
  rejects(() => validateFocusSession(focusBody({ timeBlockId: undefined })), "timeBlockId");
  rejects(() => validateFocusSession(focusBody({ date: "2026-02-30" })), "date");
  rejects(() => validateFocusSession(focusBody({ date: undefined })), "date");
  rejects(() => validateFocusSession(focusBody({ startedAt: undefined })), "startedAt");
  rejects(() => validateFocusSession(focusBody({ startedAt: "2026-12-01" })), "startedAt");
  rejects(() => validateFocusSession(focusBody({ plannedEnd: null })), "plannedEnd");
  rejects(() => validateFocusSession(focusBody({ pausedAt: 5 })), "pausedAt");
  rejects(() => validateFocusSession(focusBody({ endedAt: "soon" })), "endedAt");
  rejects(() => validateFocusSession(focusBody({ createdAt: undefined })), "createdAt");
  rejects(() => validateFocusSession(focusBody({ updatedAt: undefined })), "updatedAt");
  rejects(() => validateFocusSession(focusBody({ deletedAt: 1 })), "deletedAt");
});

Deno.test("validateFocusSession: pausedSeconds is a non-negative integer", () => {
  assertEquals(
    validateFocusSession(focusBody({ pausedSeconds: 2 ** 31 - 1 })).pausedSeconds,
    2 ** 31 - 1,
  );
  rejects(() => validateFocusSession(focusBody({ pausedSeconds: -1 })), "pausedSeconds");
  rejects(() => validateFocusSession(focusBody({ pausedSeconds: 1.5 })), "pausedSeconds");
  rejects(() => validateFocusSession(focusBody({ pausedSeconds: "3" })), "pausedSeconds");
  rejects(() => validateFocusSession(focusBody({ pausedSeconds: 2 ** 31 })), "pausedSeconds");
});

Deno.test("validateFocusSession: plannedEnd after startedAt", () => {
  rejects(
    () => validateFocusSession(focusBody({ plannedEnd: "2026-12-01T10:00:00.000Z" })),
    "plannedEnd must be after startedAt",
  );
  rejects(
    () => validateFocusSession(focusBody({ plannedEnd: "2026-12-01T09:00:00.000Z" })),
    "plannedEnd must be after startedAt",
  );
});

Deno.test("validateFocusSession: endedAt not before startedAt", () => {
  rejects(
    () => validateFocusSession(ended({ endedAt: "2026-12-01T09:59:59.999Z" })),
    "endedAt must not be before startedAt",
  );
  // Ending after the planned end is fine (overrun).
  assertEquals(
    validateFocusSession(ended({ endedAt: "2026-12-01T12:00:00.000Z" })).endedAt,
    "2026-12-01T12:00:00.000Z",
  );
});

Deno.test("validateFocusSession: outcome exactly when ended", () => {
  rejects(() => validateFocusSession(focusBody({ outcome: "finished" })), "outcome");
  rejects(() => validateFocusSession(ended({ outcome: null })), "outcome");
  rejects(() => validateFocusSession(ended({ outcome: undefined })), "outcome");
  rejects(() => validateFocusSession(ended({ outcome: "done" })), "outcome must be one of");
  rejects(() => validateFocusSession(ended({ outcome: 1 })), "outcome must be one of");
});

Deno.test("validateFocusSession: pause only while running, not before start", () => {
  rejects(
    () => validateFocusSession(focusBody({ pausedAt: "2026-12-01T09:00:00.000Z" })),
    "pausedAt must not be before startedAt",
  );
  rejects(
    () => validateFocusSession(ended({ pausedAt: "2026-12-01T10:20:00.000Z" })),
    "pausedAt must be null once the session ended",
  );
  assertEquals(
    validateFocusSession(focusBody({ pausedAt: "2026-12-01T10:00:00.000Z" })).pausedAt,
    "2026-12-01T10:00:00.000Z",
  );
});

// Mapping ------------------------------------------------------------------

Deno.test("mapping: focus session row (to_jsonb) ↔ contract JSON", () => {
  const pg = (t: string) => t.replace(".000Z", "+00:00");
  const row = {
    user_id: "u",
    id: F,
    time_block_id: B,
    date: "2026-12-01",
    started_at: pg("2026-12-01T10:00:00.000Z"),
    planned_end: pg("2026-12-01T10:50:00.000Z"),
    paused_at: null,
    paused_seconds: 30,
    ended_at: "2026-12-01T10:50:00.123456+00:00",
    outcome: "finished",
    created_at: pg(created),
    updated_at: pg(updated),
    deleted_at: null,
    server_updated_at: pg(updated),
  };
  // A row without a plan (created before the plan columns, or by an older
  // app) answers with explicit nulls.
  assertEquals(
    rowToFocusSession(row),
    ended({ endedAt: "2026-12-01T10:50:00.123Z", pausedSeconds: 30, ...noPlan }),
  );
  assertEquals(
    rowToFocusSession({ ...row, work_minutes: null, break_minutes: null, skipped_breaks: null }),
    ended({ endedAt: "2026-12-01T10:50:00.123Z", pausedSeconds: 30, ...noPlan }),
  );
  // With a plan (skipped_breaks null with a plan reads as []).
  assertEquals(
    rowToFocusSession({ ...row, work_minutes: 50, break_minutes: 10, skipped_breaks: [3300] })
      .skippedBreaks,
    [3300],
  );
  assertEquals(
    rowToFocusSession({ ...row, work_minutes: 50, break_minutes: 0, skipped_breaks: null }),
    ended({
      endedAt: "2026-12-01T10:50:00.123Z",
      pausedSeconds: 30,
      workMinutes: 50,
      breakMinutes: 0,
      skippedBreaks: [],
    }),
  );

  const f = validateFocusSession(focusBody({ pausedAt: "2026-12-01T10:20:00.000Z" }));
  assertEquals(focusSessionToRow(f), {
    id: F,
    time_block_id: B,
    date: "2026-12-01",
    started_at: "2026-12-01T10:00:00.000Z",
    planned_end: "2026-12-01T10:50:00.000Z",
    paused_at: "2026-12-01T10:20:00.000Z",
    paused_seconds: 0,
    ended_at: null,
    outcome: null,
    created_at: created,
    updated_at: updated,
    deleted_at: null,
  });
  // No plan keys sent (older app): none in the row either (keep stored).
  assertEquals(rowToFocusSession(focusSessionToRow(f)), { ...f, ...noPlan });
  const e = validateFocusSession(ended({ outcome: "abandoned", deletedAt: later }));
  assertEquals(rowToFocusSession(focusSessionToRow(e)), { ...e, ...noPlan });

  // Plan keys sent: all three columns, round trip.
  const p = validateFocusSession(focusBody(plan));
  const row2 = focusSessionToRow(p);
  assertEquals(
    [row2.work_minutes, row2.break_minutes, row2.skipped_breaks],
    [50, 10, [3000, 6600]],
  );
  assertEquals(rowToFocusSession(row2), p);
  const cleared = focusSessionToRow(validateFocusSession(focusBody(noPlan)));
  assertEquals(
    [cleared.work_minutes, cleared.break_minutes, cleared.skipped_breaks],
    [null, null, null],
  );
});

// Plan (work / break) --------------------------------------------------------

Deno.test("validateFocusSession: plan fields", () => {
  // Absent (older app): no plan keys at all.
  const old = validateFocusSession(focusBody());
  assert(!("workMinutes" in old) && !("breakMinutes" in old) && !("skippedBreaks" in old));
  // Full plan; skips sorted.
  assertEquals(
    validateFocusSession(focusBody({ ...plan, skippedBreaks: [6600, 3000] })),
    focusBody(plan),
  );
  // Plan without skips → []; break 0 (no breaks) is a plan.
  assertEquals(
    validateFocusSession(focusBody({ workMinutes: 25, breakMinutes: 0 })).skippedBreaks,
    [],
  );
  assertEquals(
    validateFocusSession(focusBody({ workMinutes: 25, breakMinutes: 5, skippedBreaks: null }))
      .skippedBreaks,
    [],
  );
  // Explicit no plan → three nulls (an empty skip list is fine).
  assertEquals(validateFocusSession(focusBody(noPlan)), focusBody(noPlan));
  assertEquals(
    validateFocusSession(focusBody({ workMinutes: null, breakMinutes: null, skippedBreaks: [] })),
    focusBody(noPlan),
  );
  assertEquals(validateFocusSession(focusBody({ skippedBreaks: null })), focusBody(noPlan));
  // Bounds.
  assertEquals(
    validateFocusSession(focusBody({ workMinutes: 1440, breakMinutes: 1440 })).workMinutes,
    1440,
  );
  rejects(() => validateFocusSession(focusBody({ ...plan, workMinutes: 0 })), "workMinutes");
  rejects(() => validateFocusSession(focusBody({ ...plan, workMinutes: 1441 })), "workMinutes");
  rejects(() => validateFocusSession(focusBody({ ...plan, workMinutes: 2.5 })), "workMinutes");
  rejects(() => validateFocusSession(focusBody({ ...plan, workMinutes: "50" })), "workMinutes");
  rejects(() => validateFocusSession(focusBody({ ...plan, breakMinutes: -1 })), "breakMinutes");
  rejects(() => validateFocusSession(focusBody({ ...plan, breakMinutes: 1441 })), "breakMinutes");
  // Both or neither.
  rejects(() => validateFocusSession(focusBody({ workMinutes: 50 })), "both");
  rejects(() => validateFocusSession(focusBody({ breakMinutes: 10 })), "both");
  rejects(
    () => validateFocusSession(focusBody({ workMinutes: null, breakMinutes: 10 })),
    "both",
  );
  // Skips.
  rejects(() => validateFocusSession(focusBody({ ...plan, skippedBreaks: 5 })), "skippedBreaks");
  rejects(
    () => validateFocusSession(focusBody({ ...plan, skippedBreaks: [-1] })),
    "skippedBreaks",
  );
  rejects(
    () => validateFocusSession(focusBody({ ...plan, skippedBreaks: [1.5] })),
    "skippedBreaks",
  );
  rejects(
    () => validateFocusSession(focusBody({ ...plan, skippedBreaks: ["60"] })),
    "skippedBreaks",
  );
  rejects(
    () => validateFocusSession(focusBody({ ...plan, skippedBreaks: new Array(1441).fill(1) })),
    "skippedBreaks",
  );
  rejects(() => validateFocusSession(focusBody({ skippedBreaks: [60] })), "needs workMinutes");
});

Deno.test("focus-sessions: plan sync; an older app's write keeps the stored plan", async () => {
  const { f } = setup();
  // New app starts with a plan.
  let res = await f(req("PUT", `focus-sessions/${F}`, focusBody(plan)));
  assertEquals(await res.json(), { item: focusBody(plan), applied: true });

  // New app skips a break on another device (newer updatedAt).
  const t2 = "2026-12-01T10:10:00.000Z";
  const skipped = { ...plan, skippedBreaks: [3000, 6600, 9000] };
  res = await f(req("PUT", `focus-sessions/${F}`, focusBody({ ...skipped, updatedAt: t2 })));
  assertEquals((await res.json()).item.skippedBreaks, [3000, 6600, 9000]);

  // An older app (no plan keys) pauses: the plan stays.
  const t3 = "2026-12-01T10:20:00.000Z";
  res = await f(
    req("PUT", `focus-sessions/${F}`, focusBody({ pausedAt: t3, updatedAt: t3 })),
  );
  let body = await res.json();
  assertEquals(body.applied, true);
  assertEquals(body.item, focusBody({ ...skipped, pausedAt: t3, updatedAt: t3 }));
  res = await f(req("GET", `focus-sessions/${F}`));
  assertEquals((await res.json()).workMinutes, 50);

  // A new app that explicitly sends null clears it (plain timer).
  res = await f(req("PUT", `focus-sessions/${F}`, focusBody({ ...noPlan, updatedAt: later })));
  body = await res.json();
  assertEquals([body.item.workMinutes, body.item.skippedBreaks], [null, null]);

  // An older app's new session: no plan.
  res = await f(req("PUT", `focus-sessions/${F2}`, focusBody({ id: F2 })));
  assertEquals((await res.json()).item, focusBody({ id: F2, ...noPlan }));
});

// Routing ------------------------------------------------------------------

function setup() {
  const blocks = new MemoryStore<TimeBlock>();
  const sessions = new MemoryStore<FocusSession>(
    (f) => {
      if (!blocks.rows.has(f.timeBlockId)) {
        throw new ApiError(409, "parent_not_found", "time block missing");
      }
    },
    (f) => f.timeBlockId,
    sqlLike,
  );
  for (const id of [B, B2]) {
    blocks.rows.set(id, {
      item: {
        id,
        projectId: "7b0e1c2d-3e4f-4a5b-8c6d-7e8f9a0b1c2d",
        label: null,
        startTime: "10:00",
        endTime: "11:00",
        recurrence: { type: "weekly", weekdays: [1] },
        startDate: null,
        endDate: null,
        createdAt: created,
        updatedAt: created,
        deletedAt: null,
      },
      serverUpdatedAt: 0,
    });
  }
  return { sessions, f: withHttp((r) => handleResource(r, focusSessionsSpec, sessions)) };
}

Deno.test("focus-sessions: PUT, GET, LWW keeps newer, soft delete", async () => {
  const { f } = setup();
  let res = await f(req("PUT", `focus-sessions/${F}`, focusBody()));
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { item: focusBody(noPlan), applied: true });

  // Finish it (newer write wins).
  res = await f(req("PUT", `focus-sessions/${F}`, ended({ updatedAt: later })));
  assertEquals(await res.json(), {
    item: ended({ updatedAt: later, ...noPlan }),
    applied: true,
  });
  // An older pause from another device does not win.
  res = await f(req(
    "PUT",
    `focus-sessions/${F}`,
    focusBody({ pausedAt: "2026-12-01T10:20:00.000Z", updatedAt: updated }),
  ));
  let body = await res.json();
  assertEquals([body.applied, body.item.outcome, body.item.pausedAt], [false, "finished", null]);
  // Equal updatedAt is a no-op.
  res = await f(
    req("PUT", `focus-sessions/${F}`, ended({ outcome: "abandoned", updatedAt: later })),
  );
  assertEquals((await res.json()).applied, false);

  res = await f(req("GET", `focus-sessions/${F.toUpperCase()}`));
  assertEquals((await res.json()).outcome, "finished");
  assertEquals((await f(req("GET", `focus-sessions/${F2}`))).status, 404);
  assertEquals((await f(req("GET", "focus-sessions/not-a-uuid"))).status, 400);

  const at = "2026-12-01T12:00:00.000Z";
  res = await f(req("DELETE", `focus-sessions/${F}?updatedAt=${at}`));
  body = await res.json();
  assertEquals([body.applied, body.item.deletedAt, body.item.updatedAt], [true, at, at]);
  res = await f(req("DELETE", `focus-sessions/${F}?updatedAt=${later}`));
  assertEquals((await res.json()).applied, false);
  assertEquals((await f(req("DELETE", `focus-sessions/${F2}`))).status, 404);
  res = await f(req("GET", `focus-sessions/${F}`));
  assertEquals((await res.json()).deletedAt, at); // tombstones are returned
});

Deno.test("focus-sessions: invalid input, parent first, path/body id", async () => {
  const { f, sessions } = setup();
  let res = await f(
    req("PUT", `focus-sessions/${F}`, focusBody({ plannedEnd: "2026-12-01T09:00:00.000Z" })),
  );
  assertEquals([res.status, (await res.json()).error.code], [400, "invalid_input"]);
  res = await f(req("PUT", `focus-sessions/${F2}`, focusBody()));
  assertEquals(res.status, 400); // body id ≠ path id
  const unknownBlock = "5f3c1c2d-3e4f-4a5b-8c6d-000000000009";
  res = await f(req("POST", "focus-sessions", focusBody({ timeBlockId: unknownBlock })));
  assertEquals([res.status, (await res.json()).error.code], [409, "parent_not_found"]);
  assertEquals(sessions.rows.size, 0);
  assertEquals((await f(req("PATCH", `focus-sessions/${F}`, focusBody()))).status, 405);
});

Deno.test("focus-sessions: batch (all-or-nothing), delta pull, timeBlockId filter", async () => {
  const { f, sessions } = setup();
  let res = await f(req("POST", "focus-sessions/batch", {
    items: [focusBody(), focusBody({ id: F2, outcome: "finished" })],
  }));
  assertEquals(res.status, 400);
  assert((await res.json()).error.message.startsWith("items[1]"));
  assertEquals(sessions.rows.size, 0);

  res = await f(req("POST", "focus-sessions/batch", {
    items: [focusBody(), ended({ id: F2, timeBlockId: B2 })],
  }));
  const { results } = await res.json();
  assertEquals(results.map((r: { id: string; applied: boolean }) => [r.id, r.applied]), [
    [F, true],
    [F2, true],
  ]);
  assertEquals(results[1].item, ended({ id: F2, timeBlockId: B2, ...noPlan }));

  const cursor = new Date(sessions.clock).toISOString();
  await f(req("PUT", `focus-sessions/${F}`, focusBody({ pausedSeconds: 60, updatedAt: later })));
  res = await f(req("GET", `focus-sessions?since=${encodeURIComponent(cursor)}`));
  const delta = await res.json();
  assertEquals(delta.items.map((i: FocusSession) => [i.id, i.pausedSeconds]), [[F, 60]]);
  assertEquals(typeof delta.serverTime, "string");

  res = await f(req("GET", `focus-sessions?timeBlockId=${B2.toUpperCase()}`));
  assertEquals((await res.json()).items.map((i: FocusSession) => i.id), [F2]);
  res = await f(req("GET", "focus-sessions"));
  assertEquals((await res.json()).items.length, 2);
  assertEquals((await f(req("GET", "focus-sessions?timeBlockId=x"))).status, 400);
});

// Account deletion -----------------------------------------------------------

Deno.test("account deletion empties focus_sessions before time_blocks", async () => {
  const tables = USER_TABLES.map((t) => t.table);
  const i = tables.indexOf("focus_sessions");
  assert(i >= 0, "focus_sessions is deleted");
  assert(i < tables.indexOf("time_blocks"), "children before their time block");

  const deleted: string[] = [];
  const fakeClient = {
    from(table: string) {
      return {
        delete: () => ({
          eq(column: string, value: string) {
            deleted.push(`${table}.${column}=${value}`);
            return Promise.resolve({ error: null });
          },
        }),
      };
    },
  } as unknown as SupabaseClient;
  const deleter = supabaseAccountDeleter({ url: "http://x", anonKey: "k" }, fakeClient);
  await deleter.deleteData("user-1");
  assertEquals(deleted[0], "focus_sessions.user_id=user-1");
  assertEquals(deleted, USER_TABLES.map((t) => `${t.table}.${t.column}=user-1`));
});
