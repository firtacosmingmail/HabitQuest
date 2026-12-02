/** JSON shapes of the API contract (supabase/API.md). */

export type JsonObject = Record<string, unknown>;

export interface Habit {
  id: string;
  name: string;
  emoji: string;
  color: number;
  schedule: JsonObject;
  reminderTime: string | null;
  createdAt: string;
  archived: boolean;
  updatedAt: string;
  deletedAt: string | null;
  /**
   * The goal this habit serves (a Goal id, lower-case UUID) or null.
   * `undefined` only on input: the body had no `goalId` (an app version from
   * before habits could be linked to goals), and the stored value is kept.
   */
  goalId?: string | null;
}

export interface CheckIn {
  id: string;
  habitId: string;
  date: string;
  completed: boolean;
  updatedAt: string;
  deletedAt: string | null;
}

// Projects (docs/PROJECTS.md) -------------------------------------------------

export interface Project {
  id: string;
  name: string;
  archived: boolean;
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
}

export type GoalStatus = "notStarted" | "inProgress" | "done";

export interface Goal {
  id: string;
  projectId: string;
  title: string;
  deadline: string;
  status: GoalStatus;
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
}

export interface PlanTask {
  id: string;
  goalId: string;
  title: string;
  deliveryDate: string | null;
  done: boolean;
  position: number;
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
}

export type BlockRecurrence =
  | { type: "weekly"; weekdays: number[] }
  | { type: "monthly"; monthDays: number[] };

/** A recurring block of time of a project (open-ended when endDate is null). */
export interface TimeBlock {
  id: string;
  projectId: string;
  label: string | null;
  startTime: string;
  endTime: string;
  recurrence: BlockRecurrence;
  startDate: string | null;
  endDate: string | null;
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
}

/** A text item of a goal (what to do consistently). */
export interface ConsistentAction {
  id: string;
  goalId: string;
  text: string;
  sortOrder: number;
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
}

/**
 * Keyed by (timeBlockId, date). `id` = "<timeBlockId>|<yyyy-MM-dd>" is derived
 * (the app's sync queue key); it is added to responses and optional in requests.
 */
export interface SessionMark {
  id: string;
  timeBlockId: string;
  date: string;
  attended: boolean;
  updatedAt: string;
  deletedAt: string | null;
}

export type SessionOverrideKind = "moved" | "shrunk" | "skipped";

/**
 * A change to one occurrence of a time block, keyed by (timeBlockId, date)
 * where `date` is the ORIGINAL day of the session. `id` =
 * "<timeBlockId>|<yyyy-MM-dd>" is derived like session marks. `newDate`,
 * `startTime` and `endTime` are set exactly when `kind` is "moved".
 */
export interface SessionOverride {
  id: string;
  timeBlockId: string;
  date: string;
  kind: SessionOverrideKind;
  newDate: string | null;
  startTime: string | null;
  endTime: string | null;
  updatedAt: string;
  deletedAt: string | null;
}

export type FocusOutcome = "finished" | "abandoned";

/**
 * A focus timer session run on a time block. Running while `endedAt` is null
 * (paused when `pausedAt` is set); ended sessions carry an `outcome`.
 */
export interface FocusSession {
  id: string;
  timeBlockId: string;
  date: string;
  startedAt: string;
  plannedEnd: string;
  pausedAt: string | null;
  pausedSeconds: number;
  endedAt: string | null;
  outcome: FocusOutcome | null;
  /**
   * The work / break plan (pomodoro), captured at start. `null`: no plan (a
   * plain timer). ABSENT (`undefined`, an older app that does not send the
   * plan keys): the server keeps the stored plan. Responses always carry
   * the three fields.
   */
  workMinutes?: number | null;
  breakMinutes?: number | null;
  /** Focused seconds at which "Skip break" cut a break short, ascending. */
  skippedBreaks?: number[] | null;
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
}

/**
 * The onboarding answers about one goal (wizard steps 3 and 4). Personal
 * data. The answers are option ids (short snake_case words); only
 * `obstacleNote` is free text.
 */
export interface GoalProfile {
  id: string;
  goalId: string;
  goalType: string | null;
  obstacles: string[];
  obstacleNote: string | null;
  helps: string[];
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
}

export interface GameState {
  state: JsonObject;
  updatedAt: string;
}

export interface Session {
  accessToken: string;
  refreshToken: string;
  expiresAt: number;
  user: { id: string; email: string | null };
}

/** Result of a last-write-wins write. */
export interface WriteResult<T> {
  item: T;
  applied: boolean;
}

export interface BatchResult<T> extends WriteResult<T> {
  id: string;
}
