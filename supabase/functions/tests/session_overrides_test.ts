/** Session overrides (moved / shrunk / skipped sessions): validation, mapping, routing, account deletion. */
import { assert, assertEquals, assertThrows } from "jsr:@std/assert@1";
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { ApiError } from "../_shared/errors.ts";
import { withHttp } from "../_shared/http.ts";
import { handleResource, sessionOverridesSpec } from "../_shared/resource.ts";
import { rowToSessionOverride, sessionOverrideToRow } from "../_shared/projects_mapping.ts";
import { validateSessionOverride } from "../_shared/projects_validation.ts";
import { supabaseAccountDeleter, USER_TABLES } from "../_shared/supabase_account.ts";
import type { SessionOverride, TimeBlock } from "../_shared/types.ts";
import { MemoryStore, req } from "./fakes.ts";

const B = "5f3c1c2d-3e4f-4a5b-8c6d-7e8f9a0b1c2d";
const B2 = "5f3c1c2d-3e4f-4a5b-8c6d-000000000002";
const created = "2026-12-01T10:00:00.000Z";
const updated = "2026-12-01T10:05:00.000Z";
const later = "2026-12-01T11:00:00.000Z";
const ID = `${B}|2026-12-01`;

const skipped = (o: Record<string, unknown> = {}) => ({
  timeBlockId: B,
  date: "2026-12-01",
  kind: "skipped",
  newDate: null,
  startTime: null,
  endTime: null,
  updatedAt: updated,
  deletedAt: null,
  ...o,
});

const moved = (o: Record<string, unknown> = {}) =>
  skipped({
    kind: "moved",
    newDate: "2026-12-02",
    startTime: "14:00",
    endTime: "15:30",
    ...o,
  });

/** The response shape: the derived id first, then the body. */
const withId = (body: Record<string, unknown>, id = ID) => ({ id, ...body });

function rejects(fn: () => unknown, fragment?: string) {
  const err = assertThrows(fn, ApiError);
  assertEquals(err.status, 400);
  assertEquals(err.code, "invalid_input");
  if (fragment) assert(err.message.includes(fragment), err.message);
}

// Validation ---------------------------------------------------------------

Deno.test("validateSessionOverride: happy paths, derived id, normalisation", () => {
  assertEquals(validateSessionOverride(skipped()), withId(skipped()));
  assertEquals(validateSessionOverride(moved()), withId(moved()));
  const shrunk = skipped({ kind: "shrunk" });
  assertEquals(validateSessionOverride(shrunk), withId(shrunk));
  // Absent optional fields → null.
  const minimal = validateSessionOverride(
    skipped({ newDate: undefined, startTime: undefined, endTime: undefined, deletedAt: undefined }),
  );
  assertEquals(
    [minimal.newDate, minimal.startTime, minimal.endTime, minimal.deletedAt],
    [null, null, null, null],
  );
  // The client may send the id (allowed, checked, derived); path id; upper case.
  assertEquals(validateSessionOverride(skipped({ id: ID })).id, ID);
  assertEquals(validateSessionOverride(skipped(), `${B.toUpperCase()}|2026-12-01`).id, ID);
  const n = validateSessionOverride(
    moved({ timeBlockId: B.toUpperCase(), updatedAt: "2026-12-01T11:05:00.123456+01:00" }),
  );
  assertEquals([n.id, n.timeBlockId, n.updatedAt], [ID, B, "2026-12-01T10:05:00.123Z"]);
  // Moved to the same day (another time) is fine.
  assertEquals(validateSessionOverride(moved({ newDate: "2026-12-01" })).newDate, "2026-12-01");
  // Tombstones validate like live rows.
  assertEquals(validateSessionOverride(moved({ deletedAt: later })).deletedAt, later);
});

Deno.test("validateSessionOverride: key and field shapes", () => {
  rejects(() => validateSessionOverride([]), "SessionOverride");
  rejects(() => validateSessionOverride(skipped({ timeBlockId: "b1" })), "timeBlockId");
  rejects(() => validateSessionOverride(skipped({ timeBlockId: undefined })), "timeBlockId");
  rejects(() => validateSessionOverride(skipped({ date: "2026-02-30" })), "date");
  rejects(() => validateSessionOverride(skipped({ date: undefined })), "date");
  rejects(() => validateSessionOverride(skipped(), `${B}|2026-12-02`), "expected");
  rejects(() => validateSessionOverride(skipped({ id: `${B2}|2026-12-01` })), "expected");
  rejects(() => validateSessionOverride(skipped({ id: `${B}_2026-12-01` })), "timeBlockId");
  rejects(() => validateSessionOverride(skipped({ id: 7 })), "string");
  rejects(() => validateSessionOverride(skipped({ updatedAt: undefined })), "updatedAt");
  rejects(() => validateSessionOverride(skipped({ updatedAt: "2026-12-01" })), "updatedAt");
  rejects(() => validateSessionOverride(skipped({ deletedAt: 1 })), "deletedAt");
});

Deno.test("validateSessionOverride: kind", () => {
  rejects(() => validateSessionOverride(skipped({ kind: undefined })), "kind must be one of");
  rejects(() => validateSessionOverride(skipped({ kind: null })), "kind must be one of");
  rejects(() => validateSessionOverride(skipped({ kind: "cancelled" })), "kind must be one of");
  rejects(() => validateSessionOverride(skipped({ kind: "Moved" })), "kind must be one of");
  rejects(() => validateSessionOverride(skipped({ kind: 1 })), "kind must be one of");
});

Deno.test("validateSessionOverride: moved needs newDate and an HH:mm window", () => {
  rejects(() => validateSessionOverride(moved({ newDate: null })), "newDate");
  rejects(() => validateSessionOverride(moved({ newDate: undefined })), "newDate");
  rejects(() => validateSessionOverride(moved({ newDate: "2026-12-32" })), "newDate");
  rejects(() => validateSessionOverride(moved({ startTime: null })), "startTime");
  rejects(() => validateSessionOverride(moved({ startTime: "9:00" })), "startTime");
  rejects(() => validateSessionOverride(moved({ startTime: "24:00" })), "startTime");
  rejects(() => validateSessionOverride(moved({ endTime: undefined })), "endTime");
  rejects(() => validateSessionOverride(moved({ endTime: "15:60" })), "endTime");
  rejects(
    () => validateSessionOverride(moved({ endTime: "14:00" })),
    "endTime must be after startTime",
  );
  rejects(
    () => validateSessionOverride(moved({ startTime: "23:00", endTime: "01:00" })),
    "endTime must be after startTime",
  );
  assertEquals(
    validateSessionOverride(moved({ startTime: "00:00", endTime: "23:59" })).endTime,
    "23:59",
  );
});

Deno.test("validateSessionOverride: shrunk / skipped carry no move fields", () => {
  for (const kind of ["shrunk", "skipped"]) {
    rejects(
      () => validateSessionOverride(skipped({ kind, newDate: "2026-12-02" })),
      "newDate must be null",
    );
    rejects(
      () => validateSessionOverride(skipped({ kind, startTime: "14:00" })),
      "startTime must be null",
    );
    rejects(
      () => validateSessionOverride(skipped({ kind, endTime: "15:00" })),
      "endTime must be null",
    );
  }
});

// Mapping ------------------------------------------------------------------

Deno.test("mapping: session override row (to_jsonb) ↔ contract JSON", () => {
  const pg = (t: string) => t.replace(".000Z", "+00:00");
  assertEquals(
    rowToSessionOverride({
      user_id: "u",
      time_block_id: B,
      date: "2026-12-01",
      kind: "moved",
      new_date: "2026-12-02",
      start_time: "14:00",
      end_time: "15:30",
      updated_at: "2026-12-01T10:05:00.123456+00:00",
      deleted_at: null,
      server_updated_at: pg(updated),
    }),
    withId(moved({ updatedAt: "2026-12-01T10:05:00.123Z" })),
  );
  assertEquals(
    rowToSessionOverride({
      time_block_id: B,
      date: "2026-12-01",
      kind: "skipped",
      new_date: null,
      start_time: null,
      end_time: null,
      updated_at: pg(updated),
      deleted_at: pg(later),
    }),
    withId(skipped({ deletedAt: later })),
  );

  const m = validateSessionOverride(moved());
  assertEquals(sessionOverrideToRow(m), {
    time_block_id: B,
    date: "2026-12-01",
    kind: "moved",
    new_date: "2026-12-02",
    start_time: "14:00",
    end_time: "15:30",
    updated_at: updated,
    deleted_at: null,
  });
  assertEquals(rowToSessionOverride(sessionOverrideToRow(m)), m);
  const s = validateSessionOverride(skipped({ kind: "shrunk", deletedAt: later }));
  assertEquals(rowToSessionOverride(sessionOverrideToRow(s)), s);
});

// Routing ------------------------------------------------------------------

function setup() {
  const blocks = new MemoryStore<TimeBlock>();
  const overrides = new MemoryStore<SessionOverride>(
    (o) => {
      if (!blocks.rows.has(o.timeBlockId)) {
        throw new ApiError(409, "parent_not_found", "time block missing");
      }
    },
    (o) => o.timeBlockId,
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
  return { overrides, f: withHttp((r) => handleResource(r, sessionOverridesSpec, overrides)) };
}

Deno.test("session-overrides: composite id in the path, LWW, soft delete", async () => {
  const { f, overrides } = setup();
  const path = `session-overrides/${encodeURIComponent(ID)}`;
  let res = await f(req("PUT", path, moved()));
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { item: withId(moved()), applied: true });
  assert(overrides.rows.has(ID));

  // A newer write wins (moved → skipped clears the move fields).
  res = await f(req("PUT", `session-overrides/${B}%7C2026-12-01`, skipped({ updatedAt: later })));
  assertEquals(await res.json(), { item: withId(skipped({ updatedAt: later })), applied: true });
  // An older write from another device does not win.
  res = await f(req("PUT", path, moved({ updatedAt: updated })));
  let body = await res.json();
  assertEquals([body.applied, body.item.kind, body.item.newDate], [false, "skipped", null]);
  // Equal updatedAt is a no-op.
  res = await f(req("PUT", path, skipped({ kind: "shrunk", updatedAt: later })));
  assertEquals((await res.json()).applied, false);

  res = await f(req("GET", `session-overrides/${B.toUpperCase()}%7C2026-12-01`));
  assertEquals((await res.json()).kind, "skipped");
  assertEquals((await f(req("GET", `session-overrides/${B}%7C2026-12-09`))).status, 404);
  assertEquals((await f(req("GET", `session-overrides/${B}_2026-12-01`))).status, 400);

  const at = "2026-12-01T12:00:00.000Z";
  res = await f(req("DELETE", `${path}?updatedAt=${at}`));
  body = await res.json();
  assertEquals(
    [body.applied, body.item.id, body.item.deletedAt, body.item.updatedAt],
    [true, ID, at, at],
  );
  res = await f(req("DELETE", `${path}?updatedAt=${later}`));
  assertEquals((await res.json()).applied, false);
  assertEquals((await f(req("DELETE", `session-overrides/${B}%7C2026-12-09`))).status, 404);
  res = await f(req("GET", path));
  assertEquals((await res.json()).deletedAt, at); // tombstones are returned
});

Deno.test("session-overrides: invalid input, parent first, path/body id", async () => {
  const { f, overrides } = setup();
  const path = `session-overrides/${encodeURIComponent(ID)}`;
  let res = await f(req("PUT", path, moved({ endTime: "13:00" })));
  assertEquals([res.status, (await res.json()).error.code], [400, "invalid_input"]);
  res = await f(req("PUT", path, skipped({ startTime: "10:00" })));
  assertEquals([res.status, (await res.json()).error.code], [400, "invalid_input"]);
  res = await f(req("PUT", `session-overrides/${B}%7C2026-12-02`, skipped()));
  assertEquals(res.status, 400); // path id ≠ body key
  const unknownBlock = "5f3c1c2d-3e4f-4a5b-8c6d-000000000009";
  res = await f(req("POST", "session-overrides", skipped({ timeBlockId: unknownBlock })));
  assertEquals([res.status, (await res.json()).error.code], [409, "parent_not_found"]);
  assertEquals(overrides.rows.size, 0);
  assertEquals((await f(req("PATCH", path, skipped()))).status, 405);
});

Deno.test("session-overrides: batch (all-or-nothing), delta pull, timeBlockId filter", async () => {
  const { f, overrides } = setup();
  let res = await f(req("POST", "session-overrides/batch", {
    items: [skipped(), moved({ date: "2026-12-08", newDate: null })],
  }));
  assertEquals(res.status, 400);
  assert((await res.json()).error.message.startsWith("items[1]"));
  assertEquals(overrides.rows.size, 0);

  res = await f(req("POST", "session-overrides/batch", {
    items: [skipped(), moved({ timeBlockId: B2 })],
  }));
  const { results } = await res.json();
  const id2 = `${B2}|2026-12-01`;
  assertEquals(results.map((r: { id: string; applied: boolean }) => [r.id, r.applied]), [
    [ID, true],
    [id2, true],
  ]);
  assertEquals(results[1].item, withId(moved({ timeBlockId: B2 }), id2));

  const cursor = new Date(overrides.clock).toISOString();
  await f(req("PUT", `session-overrides/${encodeURIComponent(ID)}`, {
    ...skipped({ kind: "shrunk", updatedAt: later }),
  }));
  res = await f(req("GET", `session-overrides?since=${encodeURIComponent(cursor)}`));
  const delta = await res.json();
  assertEquals(delta.items.map((i: SessionOverride) => [i.id, i.kind]), [[ID, "shrunk"]]);
  assertEquals(typeof delta.serverTime, "string");

  res = await f(req("GET", `session-overrides?timeBlockId=${B2.toUpperCase()}`));
  assertEquals((await res.json()).items.map((i: SessionOverride) => i.id), [id2]);
  res = await f(req("GET", "session-overrides"));
  assertEquals((await res.json()).items.length, 2);
  assertEquals((await f(req("GET", "session-overrides?timeBlockId=x"))).status, 400);
});

// Account deletion -----------------------------------------------------------

Deno.test("account deletion empties session_overrides before time_blocks", async () => {
  const tables = USER_TABLES.map((t) => t.table);
  const i = tables.indexOf("session_overrides");
  assert(i >= 0, "session_overrides is deleted");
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
  assert(deleted.includes("session_overrides.user_id=user-1"));
  assertEquals(deleted, USER_TABLES.map((t) => `${t.table}.${t.column}=user-1`));
});
