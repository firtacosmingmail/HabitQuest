/**
 * Validation of the Projects resources (docs/PROJECTS.md, supabase/API.md
 * "Projects"). Same conventions as the habit/check-in validators in
 * validation.ts: camelCase bodies, timestamps normalised to UTC milliseconds,
 * `yyyy-MM-dd` dates, `400 invalid_input` on any problem.
 *
 * Ids are UUIDs, accepted in any case and lower-cased (Postgres `uuid`
 * returns them lower case). The overlap rule between time blocks is an app
 * rule and is NOT checked here.
 */
import { invalidInput } from "./errors.ts";
import type {
  BlockRecurrence,
  ConsistentAction,
  FocusOutcome,
  FocusSession,
  Goal,
  GoalProfile,
  GoalStatus,
  JsonObject,
  PlanTask,
  Project,
  SessionMark,
  SessionOverride,
  SessionOverrideKind,
  TimeBlock,
} from "./types.ts";
import {
  isDate,
  isIsoTimestamp,
  isPlainObject,
  isReminderTime,
  isUuid,
  MAX_NAME_LENGTH,
  timestampMillis,
  toIsoMillis,
} from "./validation.ts";

export const GOAL_STATUSES: readonly GoalStatus[] = ["notStarted", "inProgress", "done"];
export const FOCUS_OUTCOMES: readonly FocusOutcome[] = ["finished", "abandoned"];
export const SESSION_OVERRIDE_KINDS: readonly SessionOverrideKind[] = [
  "moved",
  "shrunk",
  "skipped",
];
/** Postgres `integer` range (plan task positions, consistent action sort orders). */
export const MIN_POSITION = -2147483648;
export const MAX_POSITION = 2147483647;
/** Max length of a time block label (like names and titles). */
export const MAX_LABEL_LENGTH = MAX_NAME_LENGTH;
/** Max length of a consistent action's text. */
export const MAX_ACTION_TEXT_LENGTH = 500;
/** Goal profiles: answers per list, free-text length, option id shape. */
export const MAX_GOAL_PROFILE_ANSWERS = 12;
export const MAX_OBSTACLE_NOTE_LENGTH = 500;
const ANSWER_ID = /^[a-z][a-z0-9_]{0,39}$/;

function timestamp(body: JsonObject, field: string): string {
  const v = body[field];
  if (!isIsoTimestamp(v)) {
    throw invalidInput(`${field} must be an ISO-8601 timestamp with a time zone`);
  }
  return toIsoMillis(v);
}

function optionalTimestamp(body: JsonObject, field: string): string | null {
  const v = body[field];
  return v === undefined || v === null ? null : timestamp(body, field);
}

function bool(body: JsonObject, field: string, fallback?: boolean): boolean {
  const v = body[field];
  if (v === undefined && fallback !== undefined) return fallback;
  if (typeof v !== "boolean") throw invalidInput(`${field} must be a boolean`);
  return v;
}

function date(body: JsonObject, field: string): string {
  const v = body[field];
  if (!isDate(v)) throw invalidInput(`${field} must be a date "yyyy-MM-dd"`);
  return v;
}

function optionalDate(body: JsonObject, field: string): string | null {
  const v = body[field];
  if (v === undefined || v === null) return null;
  if (!isDate(v)) throw invalidInput(`${field} must be a date "yyyy-MM-dd" or null`);
  return v;
}

/** Non-blank string, at most [max] characters (stored as sent). */
function text(body: JsonObject, field: string, max = MAX_NAME_LENGTH): string {
  const v = body[field];
  if (typeof v !== "string") throw invalidInput(`${field} must be a string`);
  if (v.trim() === "") throw invalidInput(`${field} must not be blank`);
  if ([...v].length > max) {
    throw invalidInput(`${field} must be at most ${max} characters`);
  }
  return v;
}

/** null when absent or null, else a non-blank string of at most [max] characters. */
function optionalText(body: JsonObject, field: string, max: number): string | null {
  const v = body[field];
  if (v === undefined || v === null) return null;
  if (typeof v !== "string") throw invalidInput(`${field} must be a string or null`);
  return text(body, field, max);
}

/** A 32-bit integer (Postgres `integer`), [fallback] when absent. */
function int32(body: JsonObject, field: string, fallback: number): number {
  const v = body[field] ?? fallback;
  if (
    typeof v !== "number" || !Number.isInteger(v) || v < MIN_POSITION || v > MAX_POSITION
  ) {
    throw invalidInput(`${field} must be a 32-bit integer`);
  }
  return v;
}

function uuidField(body: JsonObject, field: string): string {
  const v = body[field];
  if (!isUuid(v)) throw invalidInput(`${field} must be a UUID`);
  return v.toLowerCase();
}

/** A UUID path segment (lower-cased) or 400. */
export function parseUuidId(id: string): string {
  if (!isUuid(id)) throw invalidInput("id must be a UUID");
  return id.toLowerCase();
}

/** Resolves the uuid id from the body and/or the path (case-insensitive match). */
function resolveUuid(body: JsonObject, pathId: string | undefined): string {
  const bodyId = body.id;
  if (bodyId !== undefined && !isUuid(bodyId)) throw invalidInput("id must be a UUID");
  const path = pathId === undefined ? undefined : parseUuidId(pathId);
  const fromBody = bodyId === undefined ? undefined : (bodyId as string).toLowerCase();
  if (path !== undefined && fromBody !== undefined && path !== fromBody) {
    throw invalidInput("id in the body does not match the id in the path");
  }
  const id = path ?? fromBody;
  if (id === undefined) throw invalidInput("id is required");
  return id;
}

function requireObject(body: unknown, what: string): JsonObject {
  if (!isPlainObject(body)) throw invalidInput(`${what} must be a JSON object`);
  return body;
}

export function validateProject(body: unknown, pathId?: string): Project {
  const b = requireObject(body, "Project");
  return {
    id: resolveUuid(b, pathId),
    name: text(b, "name"),
    archived: bool(b, "archived", false),
    createdAt: timestamp(b, "createdAt"),
    updatedAt: timestamp(b, "updatedAt"),
    deletedAt: optionalTimestamp(b, "deletedAt"),
  };
}

export function validateGoal(body: unknown, pathId?: string): Goal {
  const b = requireObject(body, "Goal");
  const status = b.status ?? "notStarted";
  if (!GOAL_STATUSES.includes(status as GoalStatus)) {
    throw invalidInput(`status must be one of ${GOAL_STATUSES.join(", ")}`);
  }
  return {
    id: resolveUuid(b, pathId),
    projectId: uuidField(b, "projectId"),
    title: text(b, "title"),
    deadline: date(b, "deadline"),
    status: status as GoalStatus,
    createdAt: timestamp(b, "createdAt"),
    updatedAt: timestamp(b, "updatedAt"),
    deletedAt: optionalTimestamp(b, "deletedAt"),
  };
}

export function validatePlanTask(body: unknown, pathId?: string): PlanTask {
  const b = requireObject(body, "PlanTask");
  const position = int32(b, "position", 0);
  return {
    id: resolveUuid(b, pathId),
    goalId: uuidField(b, "goalId"),
    title: text(b, "title"),
    deliveryDate: optionalDate(b, "deliveryDate"),
    done: bool(b, "done", false),
    position,
    createdAt: timestamp(b, "createdAt"),
    updatedAt: timestamp(b, "updatedAt"),
    deletedAt: optionalTimestamp(b, "deletedAt"),
  };
}

/** Non-empty, strictly ascending integers in [min, max]. */
function dayList(v: unknown, field: string, min: number, max: number): number[] {
  if (!Array.isArray(v) || v.length === 0) {
    throw invalidInput(`recurrence.${field} must be a non-empty array`);
  }
  v.forEach((n, i) => {
    if (typeof n !== "number" || !Number.isInteger(n) || n < min || n > max) {
      throw invalidInput(`recurrence.${field} must contain integers ${min}..${max}`);
    }
    if (i > 0 && n <= v[i - 1]) {
      throw invalidInput(`recurrence.${field} must be sorted ascending without duplicates`);
    }
  });
  return [...v] as number[];
}

/**
 * `{"type":"weekly","weekdays":[1..7]}` (ISO, 1 = Monday) or
 * `{"type":"monthly","monthDays":[1..31]}`. Stored normalised (other keys
 * dropped).
 */
export function validateRecurrence(v: unknown): BlockRecurrence {
  if (!isPlainObject(v)) throw invalidInput("recurrence must be a JSON object");
  switch (v.type) {
    case "weekly":
      return { type: "weekly", weekdays: dayList(v.weekdays, "weekdays", 1, 7) };
    case "monthly":
      return { type: "monthly", monthDays: dayList(v.monthDays, "monthDays", 1, 31) };
    default:
      throw invalidInput('recurrence.type must be "weekly" or "monthly"');
  }
}

export function validateTimeBlock(body: unknown, pathId?: string): TimeBlock {
  const b = requireObject(body, "TimeBlock");
  const { startTime, endTime } = b;
  if (!isReminderTime(startTime)) throw invalidInput('startTime must be "HH:mm"');
  if (!isReminderTime(endTime)) throw invalidInput('endTime must be "HH:mm"');
  if (endTime <= startTime) {
    throw invalidInput("endTime must be after startTime (no block across midnight)");
  }
  const startDate = optionalDate(b, "startDate");
  const endDate = optionalDate(b, "endDate");
  if (startDate !== null && endDate !== null && endDate < startDate) {
    throw invalidInput("endDate must not be before startDate");
  }
  return {
    id: resolveUuid(b, pathId),
    projectId: uuidField(b, "projectId"),
    label: optionalText(b, "label", MAX_LABEL_LENGTH),
    startTime,
    endTime,
    recurrence: validateRecurrence(b.recurrence),
    startDate,
    endDate,
    createdAt: timestamp(b, "createdAt"),
    updatedAt: timestamp(b, "updatedAt"),
    deletedAt: optionalTimestamp(b, "deletedAt"),
  };
}

export function validateConsistentAction(body: unknown, pathId?: string): ConsistentAction {
  const b = requireObject(body, "ConsistentAction");
  return {
    id: resolveUuid(b, pathId),
    goalId: uuidField(b, "goalId"),
    text: text(b, "text", MAX_ACTION_TEXT_LENGTH),
    sortOrder: int32(b, "sortOrder", 0),
    createdAt: timestamp(b, "createdAt"),
    updatedAt: timestamp(b, "updatedAt"),
    deletedAt: optionalTimestamp(b, "deletedAt"),
  };
}

/** The key of a session mark: `<timeBlockId>|<yyyy-MM-dd>` (lower-case uuid). */
export function sessionMarkId(timeBlockId: string, date: string): string {
  return `${timeBlockId.toLowerCase()}|${date}`;
}

/** Splits `<timeBlockId>|<yyyy-MM-dd>` or throws 400. */
export function parseSessionMarkId(id: string): { timeBlockId: string; date: string } {
  const i = id.lastIndexOf("|");
  const timeBlockId = i < 0 ? "" : id.slice(0, i);
  const d = i < 0 ? "" : id.slice(i + 1);
  if (!isUuid(timeBlockId) || !isDate(d)) {
    throw invalidInput('id must be "<timeBlockId>|<yyyy-MM-dd>"');
  }
  return { timeBlockId: timeBlockId.toLowerCase(), date: d };
}

/**
 * The derived `<timeBlockId>|<date>` id of a session mark or session override;
 * checks an optional body id and path id against it.
 */
function resolveSessionKey(
  b: JsonObject,
  pathId: string | undefined,
): { id: string; timeBlockId: string; date: string } {
  const timeBlockId = uuidField(b, "timeBlockId");
  const d = date(b, "date");
  const expected = sessionMarkId(timeBlockId, d);
  for (const given of [b.id, pathId]) {
    if (given === undefined) continue;
    if (typeof given !== "string") throw invalidInput("id must be a string");
    const key = parseSessionMarkId(given);
    if (sessionMarkId(key.timeBlockId, key.date) !== expected) {
      throw invalidInput(`id must be "<timeBlockId>|<date>" (expected "${expected}")`);
    }
  }
  return { id: expected, timeBlockId, date: d };
}

export function validateSessionMark(body: unknown, pathId?: string): SessionMark {
  const b = requireObject(body, "SessionMark");
  const { id: expected, timeBlockId, date: d } = resolveSessionKey(b, pathId);
  return {
    id: expected,
    timeBlockId,
    date: d,
    attended: bool(b, "attended"),
    updatedAt: timestamp(b, "updatedAt"),
    deletedAt: optionalTimestamp(b, "deletedAt"),
  };
}

/** Focus plan bounds (mirror the focus_sessions_plan_* checks). */
export const MAX_PLAN_MINUTES = 1440;
export const MAX_SKIPPED_BREAKS = 1440;

type FocusPlanFields = Pick<FocusSession, "workMinutes" | "breakMinutes" | "skippedBreaks">;

/**
 * The work / break plan of a focus session. All three keys absent (an older
 * app): `{}`, so the server keeps the stored plan. Otherwise `workMinutes`
 * (1–1440) and `breakMinutes` (0–1440) are both numbers or both null (no
 * plan, a plain timer); `skippedBreaks` (focused seconds, ≥ 0, sorted) needs
 * a plan, and defaults to `[]` with one, `null` without.
 */
function focusPlan(b: JsonObject): FocusPlanFields {
  const work = b.workMinutes;
  const rest = b.breakMinutes;
  const skips = b.skippedBreaks;
  if (work === undefined && rest === undefined && skips === undefined) return {};
  const minutes = (v: unknown, field: string, min: number): number | null => {
    if (v === undefined || v === null) return null;
    if (typeof v !== "number" || !Number.isInteger(v) || v < min || v > MAX_PLAN_MINUTES) {
      throw invalidInput(`${field} must be an integer from ${min} to ${MAX_PLAN_MINUTES} or null`);
    }
    return v;
  };
  const workMinutes = minutes(work, "workMinutes", 1);
  const breakMinutes = minutes(rest, "breakMinutes", 0);
  if ((workMinutes === null) !== (breakMinutes === null)) {
    throw invalidInput("workMinutes and breakMinutes must both be set or both be null");
  }
  if (skips !== undefined && skips !== null) {
    if (!Array.isArray(skips) || skips.length > MAX_SKIPPED_BREAKS) {
      throw invalidInput(
        `skippedBreaks must be an array of at most ${MAX_SKIPPED_BREAKS} integers or null`,
      );
    }
    for (const s of skips) {
      if (typeof s !== "number" || !Number.isInteger(s) || s < 0 || s > MAX_POSITION) {
        throw invalidInput("skippedBreaks must hold non-negative 32-bit integers");
      }
    }
    if (workMinutes === null && skips.length > 0) {
      throw invalidInput("skippedBreaks needs workMinutes and breakMinutes");
    }
  }
  if (workMinutes === null) {
    return { workMinutes: null, breakMinutes: null, skippedBreaks: null };
  }
  const list = Array.isArray(skips) ? [...(skips as number[])].sort((x, y) => x - y) : [];
  return { workMinutes, breakMinutes, skippedBreaks: list };
}

/**
 * Mirrors the checks of public.focus_sessions: plannedEnd after startedAt;
 * endedAt (when set) not before startedAt; an outcome exactly when ended; a
 * pause only on a running session, not before it started. "One active
 * session per account" is an app rule (not checked here).
 */
export function validateFocusSession(body: unknown, pathId?: string): FocusSession {
  const b = requireObject(body, "FocusSession");
  const startedAt = timestamp(b, "startedAt");
  const plannedEnd = timestamp(b, "plannedEnd");
  const pausedAt = optionalTimestamp(b, "pausedAt");
  const endedAt = optionalTimestamp(b, "endedAt");
  const outcome = b.outcome ?? null;
  if (outcome !== null && !FOCUS_OUTCOMES.includes(outcome as FocusOutcome)) {
    throw invalidInput(`outcome must be one of ${FOCUS_OUTCOMES.join(", ")} or null`);
  }
  const pausedSeconds = int32(b, "pausedSeconds", 0);
  if (pausedSeconds < 0) throw invalidInput("pausedSeconds must not be negative");
  const ms = timestampMillis;
  if (ms(plannedEnd) <= ms(startedAt)) {
    throw invalidInput("plannedEnd must be after startedAt");
  }
  if (endedAt !== null && ms(endedAt) < ms(startedAt)) {
    throw invalidInput("endedAt must not be before startedAt");
  }
  if ((outcome === null) !== (endedAt === null)) {
    throw invalidInput("outcome must be set exactly when endedAt is set");
  }
  if (pausedAt !== null) {
    if (ms(pausedAt) < ms(startedAt)) {
      throw invalidInput("pausedAt must not be before startedAt");
    }
    if (endedAt !== null) throw invalidInput("pausedAt must be null once the session ended");
  }
  return {
    id: resolveUuid(b, pathId),
    timeBlockId: uuidField(b, "timeBlockId"),
    date: date(b, "date"),
    startedAt,
    plannedEnd,
    pausedAt,
    pausedSeconds,
    endedAt,
    outcome: outcome as FocusOutcome | null,
    ...focusPlan(b),
    createdAt: timestamp(b, "createdAt"),
    updatedAt: timestamp(b, "updatedAt"),
    deletedAt: optionalTimestamp(b, "deletedAt"),
  };
}

/**
 * Mirrors the checks of public.session_overrides: `kind` is one of
 * SESSION_OVERRIDE_KINDS; a "moved" override needs `newDate` and an "HH:mm"
 * `startTime` < `endTime` (same format and rule as time blocks, no move
 * across midnight); "shrunk" and "skipped" must not carry them (null or
 * absent). `date` is the ORIGINAL day of the session (the key, with
 * `timeBlockId`); the id is derived like session marks.
 */
export function validateSessionOverride(body: unknown, pathId?: string): SessionOverride {
  const b = requireObject(body, "SessionOverride");
  const key = resolveSessionKey(b, pathId);
  const kind = b.kind;
  if (!SESSION_OVERRIDE_KINDS.includes(kind as SessionOverrideKind)) {
    throw invalidInput(`kind must be one of ${SESSION_OVERRIDE_KINDS.join(", ")}`);
  }
  let newDate: string | null = null;
  let startTime: string | null = null;
  let endTime: string | null = null;
  if (kind === "moved") {
    newDate = date(b, "newDate");
    const { startTime: s, endTime: e } = b;
    if (!isReminderTime(s)) throw invalidInput('startTime must be "HH:mm"');
    if (!isReminderTime(e)) throw invalidInput('endTime must be "HH:mm"');
    if (e <= s) throw invalidInput("endTime must be after startTime (no move across midnight)");
    startTime = s;
    endTime = e;
  } else {
    for (const field of ["newDate", "startTime", "endTime"]) {
      if (b[field] !== undefined && b[field] !== null) {
        throw invalidInput(`${field} must be null unless kind is moved`);
      }
    }
  }
  return {
    id: key.id,
    timeBlockId: key.timeBlockId,
    date: key.date,
    kind: kind as SessionOverrideKind,
    newDate,
    startTime,
    endTime,
    updatedAt: timestamp(b, "updatedAt"),
    deletedAt: optionalTimestamp(b, "deletedAt"),
  };
}

/** An option id (`no_time`), or null when absent / null. */
function optionalAnswerId(body: JsonObject, field: string): string | null {
  const v = body[field];
  if (v === undefined || v === null) return null;
  if (typeof v !== "string" || !ANSWER_ID.test(v)) {
    throw invalidInput(`${field} must be an option id (snake_case, at most 40 characters) or null`);
  }
  return v;
}

/** A list of distinct option ids ([] when absent). */
function answerIds(body: JsonObject, field: string): string[] {
  const v = body[field];
  if (v === undefined || v === null) return [];
  if (!Array.isArray(v)) throw invalidInput(`${field} must be an array of option ids`);
  if (v.length > MAX_GOAL_PROFILE_ANSWERS) {
    throw invalidInput(`${field} must have at most ${MAX_GOAL_PROFILE_ANSWERS} items`);
  }
  for (const a of v) {
    if (typeof a !== "string" || !ANSWER_ID.test(a)) {
      throw invalidInput(`${field} must contain option ids (snake_case, at most 40 characters)`);
    }
  }
  if (new Set(v).size !== v.length) throw invalidInput(`${field} must not repeat an option`);
  return v as string[];
}

/**
 * A goal's onboarding answers. The option ids are NOT checked against a
 * list (the app owns it), only their shape.
 */
export function validateGoalProfile(body: unknown, pathId?: string): GoalProfile {
  const b = requireObject(body, "GoalProfile");
  return {
    id: resolveUuid(b, pathId),
    goalId: uuidField(b, "goalId"),
    goalType: optionalAnswerId(b, "goalType"),
    obstacles: answerIds(b, "obstacles"),
    obstacleNote: optionalText(b, "obstacleNote", MAX_OBSTACLE_NOTE_LENGTH),
    helps: answerIds(b, "helps"),
    createdAt: timestamp(b, "createdAt"),
    updatedAt: timestamp(b, "updatedAt"),
    deletedAt: optionalTimestamp(b, "deletedAt"),
  };
}
