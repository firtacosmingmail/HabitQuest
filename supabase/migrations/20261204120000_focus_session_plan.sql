-- Focus timer: sync each session's work / break plan (pomodoro) with the
-- session. Apply it after 20261201120000_focus_sessions.sql (and after
-- 20261203120000_goal_profiles.sql, the previous migration).
--
-- ADDITIVE and backward compatible:
-- * Three NULLABLE columns on public.focus_sessions. NULL work_minutes means
--   "no plan": a plain timer (sessions created before this change, or by an
--   app version that does not know the plan).
-- * public.upsert_focus_session is replaced (same signature) so it reads the
--   new fields. A write that OMITS all three keys (an older app) keeps the
--   stored plan, so an older device pausing or finishing a session does not
--   wipe the plan another device wrote. A write that sends them (even as
--   null) sets them.
-- * pull / soft delete / batch upsert are unchanged: they return to_jsonb of
--   the row, which now carries the new columns (older apps ignore them).
--
-- Every constraint is NAMED explicitly (focus_sessions_plan_*), never
-- auto-generated, so no name can clash with an existing one.
--
-- The plan (docs/FOCUS.md "Work and break phases"):
--   work_minutes    integer  the work phase length captured at start (> 0)
--   break_minutes   integer  the break length captured at start (0 = no breaks)
--   skipped_breaks  integer[] focused seconds (since the start, pauses
--                   excluded) at which "Skip break" cut a break short,
--                   ascending, each >= 0. NULL or empty: none.
-- The app keeps work 10–120 and break 0–30; the checks are wider on purpose
-- (a newer app may widen its settings without a migration).

-- ---------------------------------------------------------------------------
-- Columns and checks
-- ---------------------------------------------------------------------------

alter table public.focus_sessions
  add column work_minutes integer,
  add column break_minutes integer,
  add column skipped_breaks integer[];

alter table public.focus_sessions
  add constraint focus_sessions_plan_work_minutes_check
    check (work_minutes is null or (work_minutes between 1 and 1440)),
  add constraint focus_sessions_plan_break_minutes_check
    check (break_minutes is null or (break_minutes between 0 and 1440)),
  -- Work and break come together: both set (a plan) or both null (none).
  add constraint focus_sessions_plan_pair_check
    check ((work_minutes is null) = (break_minutes is null)),
  -- Skips only with a plan; non-negative, no null element, bounded count.
  add constraint focus_sessions_plan_skipped_breaks_check
    check (
      skipped_breaks is null or (
        work_minutes is not null
        and cardinality(skipped_breaks) <= 1440
        and array_position(skipped_breaks, null) is null
        and 0 <= all (skipped_breaks)
      )
    );

-- ---------------------------------------------------------------------------
-- LWW upsert, now with the plan. SECURITY INVOKER (RLS applies). Same
-- signature, grants unchanged (create or replace keeps them).
-- ---------------------------------------------------------------------------

create or replace function public.upsert_focus_session(p_item jsonb)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_row public.focus_sessions;
  v_applied boolean := false;
  -- An older app omits every plan key: keep the stored plan then.
  v_has_plan boolean := p_item ? 'work_minutes'
    or p_item ? 'break_minutes'
    or p_item ? 'skipped_breaks';
  v_skipped integer[] := case
    when jsonb_typeof(p_item -> 'skipped_breaks') = 'array' then
      array(select (jsonb_array_elements_text(p_item -> 'skipped_breaks'))::integer)
    else null
  end;
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;

  insert into public.focus_sessions as f (
    user_id, id, time_block_id, date, started_at, planned_end, paused_at,
    paused_seconds, ended_at, outcome, work_minutes, break_minutes,
    skipped_breaks, created_at, updated_at, deleted_at
  ) values (
    auth.uid(),
    (p_item ->> 'id')::uuid,
    (p_item ->> 'time_block_id')::uuid,
    (p_item ->> 'date')::date,
    (p_item ->> 'started_at')::timestamptz,
    (p_item ->> 'planned_end')::timestamptz,
    (p_item ->> 'paused_at')::timestamptz,
    coalesce((p_item ->> 'paused_seconds')::integer, 0),
    (p_item ->> 'ended_at')::timestamptz,
    p_item ->> 'outcome',
    (p_item ->> 'work_minutes')::integer,
    (p_item ->> 'break_minutes')::integer,
    v_skipped,
    (p_item ->> 'created_at')::timestamptz,
    (p_item ->> 'updated_at')::timestamptz,
    (p_item ->> 'deleted_at')::timestamptz
  )
  on conflict (user_id, id) do update set
    time_block_id = excluded.time_block_id,
    date = excluded.date,
    started_at = excluded.started_at,
    planned_end = excluded.planned_end,
    paused_at = excluded.paused_at,
    paused_seconds = excluded.paused_seconds,
    ended_at = excluded.ended_at,
    outcome = excluded.outcome,
    work_minutes = case when v_has_plan then excluded.work_minutes else f.work_minutes end,
    break_minutes = case when v_has_plan then excluded.break_minutes else f.break_minutes end,
    skipped_breaks = case when v_has_plan then excluded.skipped_breaks else f.skipped_breaks end,
    created_at = excluded.created_at,
    updated_at = excluded.updated_at,
    deleted_at = excluded.deleted_at
  where f.updated_at < excluded.updated_at
  returning * into v_row;

  if found then
    v_applied := true;
  else
    select * into v_row from public.focus_sessions
    where user_id = auth.uid() and id = (p_item ->> 'id')::uuid;
  end if;

  return jsonb_build_object('applied', v_applied, 'item', to_jsonb(v_row));
end;
$$;

revoke all on function public.upsert_focus_session(jsonb) from public, anon;
grant execute on function public.upsert_focus_session(jsonb) to authenticated;
