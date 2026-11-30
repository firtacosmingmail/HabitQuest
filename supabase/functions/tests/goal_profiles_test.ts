/** Goal profiles (onboarding answers): validation, mapping, routing, account deletion. */
import { assert, assertEquals, assertThrows } from "jsr:@std/assert@1";
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { ApiError } from "../_shared/errors.ts";
import { withHttp } from "../_shared/http.ts";
import { goalProfilesSpec, handleResource } from "../_shared/resource.ts";
import { goalProfileToRow, rowToGoalProfile } from "../_shared/projects_mapping.ts";
import { validateGoalProfile } from "../_shared/projects_validation.ts";
import { supabaseAccountDeleter, USER_TABLES } from "../_shared/supabase_account.ts";
import type { Goal, GoalProfile } from "../_shared/types.ts";
import { MemoryStore, req } from "./fakes.ts";

const P = "a0c5e1c2-3e4f-4a5b-8c6d-7e8f9a0b1c2d";
const P2 = "a0c5e1c2-3e4f-4a5b-8c6d-000000000002";
const G = "6a3c1c2d-3e4f-4a5b-8c6d-7e8f9a0b1c2d";
const G2 = "6a3c1c2d-3e4f-4a5b-8c6d-000000000002";
const created = "2026-12-03T10:00:00.000Z";
const updated = "2026-12-03T10:05:00.000Z";
const later = "2026-12-03T11:00:00.000Z";

const body = (o: Record<string, unknown> = {}) => ({
  id: P,
  goalId: G,
  goalType: "creative",
  obstacles: ["no_time", "distractions"],
  obstacleNote: "Evenings with the kids",
  helps: ["shorter_blocks"],
  createdAt: created,
  updatedAt: updated,
  deletedAt: null,
  ...o,
});

function rejects(fn: () => unknown, fragment?: string) {
  const err = assertThrows(fn, ApiError);
  assertEquals(err.status, 400);
  assertEquals(err.code, "invalid_input");
  if (fragment) assert(err.message.includes(fragment), err.message);
}

// Validation ---------------------------------------------------------------

Deno.test("validateGoalProfile: happy path, defaults, normalisation", () => {
  assertEquals(validateGoalProfile(body()), body());
  // Everything optional absent → null / [].
  const minimal = validateGoalProfile(
    body({
      goalType: undefined,
      obstacles: undefined,
      obstacleNote: undefined,
      helps: undefined,
      deletedAt: undefined,
    }),
  );
  assertEquals(
    [minimal.goalType, minimal.obstacles, minimal.obstacleNote, minimal.helps, minimal.deletedAt],
    [null, [], null, [], null],
  );
  assertEquals(validateGoalProfile(body({ obstacles: null, helps: [] })).obstacles, []);
  // Unknown (newer) option ids are accepted if well-formed.
  assertEquals(validateGoalProfile(body({ helps: ["body_doubling"] })).helps, ["body_doubling"]);
  // Ids lower-cased, timestamps normalised, path id.
  const n = validateGoalProfile(
    body({ id: P.toUpperCase(), goalId: G.toUpperCase(), updatedAt: "2026-12-03T11:05:00+01:00" }),
  );
  assertEquals([n.id, n.goalId, n.updatedAt], [P, G, updated]);
  assertEquals(validateGoalProfile(body({ id: undefined }), P.toUpperCase()).id, P);
});

Deno.test("validateGoalProfile: field shapes", () => {
  rejects(() => validateGoalProfile([]), "GoalProfile");
  rejects(() => validateGoalProfile(body({ id: "p1" })), "UUID");
  rejects(() => validateGoalProfile(body(), P2), "does not match");
  rejects(() => validateGoalProfile(body({ goalId: undefined })), "goalId");
  rejects(() => validateGoalProfile(body({ goalType: "Creative" })), "goalType");
  rejects(() => validateGoalProfile(body({ goalType: 3 })), "goalType");
  rejects(() => validateGoalProfile(body({ obstacles: "no_time" })), "obstacles");
  rejects(() => validateGoalProfile(body({ obstacles: ["no time"] })), "obstacles");
  rejects(() => validateGoalProfile(body({ obstacles: [1] })), "obstacles");
  rejects(() => validateGoalProfile(body({ helps: ["a".repeat(41)] })), "helps");
  rejects(() => validateGoalProfile(body({ helps: ["x", "x"] })), "must not repeat");
  rejects(
    () => validateGoalProfile(body({ helps: Array.from({ length: 13 }, (_, i) => `h${i}`) })),
    "at most 12",
  );
  rejects(() => validateGoalProfile(body({ obstacleNote: "  " })), "obstacleNote");
  rejects(() => validateGoalProfile(body({ obstacleNote: "x".repeat(501) })), "obstacleNote");
  rejects(() => validateGoalProfile(body({ obstacleNote: 5 })), "obstacleNote");
  rejects(() => validateGoalProfile(body({ createdAt: undefined })), "createdAt");
  rejects(() => validateGoalProfile(body({ updatedAt: "2026-12-03" })), "updatedAt");
  rejects(() => validateGoalProfile(body({ deletedAt: 1 })), "deletedAt");
  assertEquals(
    validateGoalProfile(body({ obstacleNote: "x".repeat(500) })).obstacleNote?.length,
    500,
  );
});

// Mapping ------------------------------------------------------------------

Deno.test("mapping: goal profile row (to_jsonb) ↔ contract JSON", () => {
  const pg = (t: string) => t.replace(".000Z", "+00:00");
  const row = {
    user_id: "u",
    id: P,
    goal_id: G,
    goal_type: null,
    obstacles: ["tired"],
    obstacle_note: null,
    helps: [],
    created_at: pg(created),
    updated_at: "2026-12-03T10:05:00.123456+00:00",
    deleted_at: null,
    server_updated_at: pg(updated),
  };
  assertEquals(
    rowToGoalProfile(row),
    body({
      goalType: null,
      obstacles: ["tired"],
      obstacleNote: null,
      helps: [],
      updatedAt: "2026-12-03T10:05:00.123Z",
    }),
  );
  const g = validateGoalProfile(body());
  assertEquals(goalProfileToRow(g), {
    id: P,
    goal_id: G,
    goal_type: "creative",
    obstacles: ["no_time", "distractions"],
    obstacle_note: "Evenings with the kids",
    helps: ["shorter_blocks"],
    created_at: created,
    updated_at: updated,
    deleted_at: null,
  });
  assertEquals(rowToGoalProfile(goalProfileToRow(g)), g);
  const d = validateGoalProfile(body({ deletedAt: later }));
  assertEquals(rowToGoalProfile(goalProfileToRow(d)), d);
});

// Routing ------------------------------------------------------------------

function setup() {
  const goals = new MemoryStore<Goal>();
  const profiles = new MemoryStore<GoalProfile>(
    (p) => {
      if (!goals.rows.has(p.goalId)) {
        throw new ApiError(409, "parent_not_found", "goal missing");
      }
    },
    (p) => p.goalId,
  );
  for (const id of [G, G2]) {
    goals.rows.set(id, {
      item: {
        id,
        projectId: "7b0e1c2d-3e4f-4a5b-8c6d-7e8f9a0b1c2d",
        title: "Novel",
        deadline: "2027-01-31",
        status: "notStarted",
        createdAt: created,
        updatedAt: created,
        deletedAt: null,
      },
      serverUpdatedAt: 0,
    });
  }
  return { profiles, f: withHttp((r) => handleResource(r, goalProfilesSpec, profiles)) };
}

Deno.test("goal-profiles: PUT, GET, LWW keeps newer, soft delete", async () => {
  const { f } = setup();
  let res = await f(req("PUT", `goal-profiles/${P}`, body()));
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { item: body(), applied: true });

  res = await f(req("PUT", `goal-profiles/${P}`, body({ helps: [], updatedAt: later })));
  assertEquals((await res.json()).item.helps, []);
  // Older write from another device loses; equal updatedAt is a no-op.
  res = await f(req("PUT", `goal-profiles/${P}`, body({ helps: ["reminders"] })));
  let out = await res.json();
  assertEquals([out.applied, out.item.helps], [false, []]);
  res = await f(req("PUT", `goal-profiles/${P}`, body({ helps: ["reminders"], updatedAt: later })));
  assertEquals((await res.json()).applied, false);

  res = await f(req("GET", `goal-profiles/${P.toUpperCase()}`));
  assertEquals((await res.json()).goalType, "creative");
  assertEquals((await f(req("GET", `goal-profiles/${P2}`))).status, 404);
  assertEquals((await f(req("GET", "goal-profiles/nope"))).status, 400);

  const at = "2026-12-03T12:00:00.000Z";
  res = await f(req("DELETE", `goal-profiles/${P}?updatedAt=${at}`));
  out = await res.json();
  assertEquals([out.applied, out.item.deletedAt, out.item.updatedAt], [true, at, at]);
  assertEquals((await f(req("DELETE", `goal-profiles/${P2}`))).status, 404);
  res = await f(req("GET", `goal-profiles/${P}`));
  assertEquals((await res.json()).deletedAt, at); // tombstones are returned
});

Deno.test("goal-profiles: invalid input, parent first, path/body id", async () => {
  const { f, profiles } = setup();
  let res = await f(req("PUT", `goal-profiles/${P}`, body({ obstacles: ["Bad Id"] })));
  assertEquals([res.status, (await res.json()).error.code], [400, "invalid_input"]);
  res = await f(req("PUT", `goal-profiles/${P2}`, body()));
  assertEquals(res.status, 400);
  const unknownGoal = "6a3c1c2d-3e4f-4a5b-8c6d-000000000009";
  res = await f(req("POST", "goal-profiles", body({ goalId: unknownGoal })));
  assertEquals([res.status, (await res.json()).error.code], [409, "parent_not_found"]);
  assertEquals(profiles.rows.size, 0);
  assertEquals((await f(req("PATCH", `goal-profiles/${P}`, body()))).status, 405);
});

Deno.test("goal-profiles: batch (all-or-nothing), delta pull, goalId filter", async () => {
  const { f, profiles } = setup();
  let res = await f(req("POST", "goal-profiles/batch", {
    items: [body(), body({ id: P2, helps: "x" })],
  }));
  assertEquals(res.status, 400);
  assert((await res.json()).error.message.startsWith("items[1]"));
  assertEquals(profiles.rows.size, 0);

  res = await f(req("POST", "goal-profiles/batch", {
    items: [body(), body({ id: P2, goalId: G2 })],
  }));
  const { results } = await res.json();
  assertEquals(results.map((r: { id: string; applied: boolean }) => [r.id, r.applied]), [
    [P, true],
    [P2, true],
  ]);

  const cursor = new Date(profiles.clock).toISOString();
  await f(req("PUT", `goal-profiles/${P}`, body({ obstacles: [], updatedAt: later })));
  res = await f(req("GET", `goal-profiles?since=${encodeURIComponent(cursor)}`));
  const delta = await res.json();
  assertEquals(delta.items.map((i: GoalProfile) => [i.id, i.obstacles]), [[P, []]]);

  res = await f(req("GET", `goal-profiles?goalId=${G2.toUpperCase()}`));
  assertEquals((await res.json()).items.map((i: GoalProfile) => i.id), [P2]);
  assertEquals((await f(req("GET", "goal-profiles?goalId=x"))).status, 400);
});

// Account deletion -----------------------------------------------------------

Deno.test("account deletion empties goal_profiles before goals", async () => {
  const tables = USER_TABLES.map((t) => t.table);
  const i = tables.indexOf("goal_profiles");
  assert(i >= 0, "goal_profiles is deleted");
  assert(i < tables.indexOf("goals"), "children before their goal");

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
  assert(deleted.includes("goal_profiles.user_id=user-1"));
  assertEquals(deleted, USER_TABLES.map((t) => `${t.table}.${t.column}=user-1`));
});
