-- Focus timer (Projects): public.focus_sessions, one row per focus session run
-- on a time block, with RLS and the last-write-wins (LWW) functions used by
-- the `focus-sessions` Edge Function. Same rules as the other Projects tables
-- (20261114120000_projects.sql, 20261127120000_goals_time_blocks.sql); apply
-- it after 20261127120000_goals_time_blocks.sql.
--
-- This migration only ADDS objects. It reuses (does not change) the helpers
-- public.set_server_updated_at() and public.sync_cursor_now().
--
-- Every row belongs to its user (user_id = auth.uid(), RLS) and is deleted
-- with the auth user (on delete cascade). A session references its time block
-- per user with a composite foreign key (on delete cascade, like session
-- marks): it can only be written once the block exists on the server
-- (tombstoned blocks count).
--
-- "One active session per account" is an app rule and is NOT enforced here:
-- two offline devices may each sync an active session (the client shows the
-- newest).
--
-- admin_stats is unchanged (no focus session counts yet).

-- ---------------------------------------------------------------------------
-- focus_sessions
-- ---------------------------------------------------------------------------

create table public.focus_sessions (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id uuid not null,
  time_block_id uuid not null,
  date date not null,
  started_at timestamptz not null,
  planned_end timestamptz not null,
  paused_at timestamptz,
  paused_seconds integer not null default 0 check (paused_seconds >= 0),
  ended_at timestamptz,
  outcome text check (outcome in ('finished', 'abandoned')),
  created_at timestamptz not null,
  updated_at timestamptz not null,
  deleted_at timestamptz,
  server_updated_at timestamptz not null default now(),
  primary key (user_id, id),
  constraint focus_sessions_planned_end_check check (planned_end > started_at),
  constraint focus_sessions_ended_at_check check (ended_at is null or ended_at >= started_at),
  -- An ended session has an outcome, a running one has none.
  constraint focus_sessions_outcome_ended_check check ((outcome is null) = (ended_at is null)),
  -- Only a running session can be paused, never before it started.
  constraint focus_sessions_paused_at_check
    check (paused_at is null or (paused_at >= started_at and ended_at is null)),
  constraint focus_sessions_time_block_fk foreign key (user_id, time_block_id)
    references public.time_blocks (user_id, id) on delete cascade
);

create index focus_sessions_user_server_updated_at_idx
  on public.focus_sessions (user_id, server_updated_at);

create index focus_sessions_user_time_block_idx
  on public.focus_sessions (user_id, time_block_id);

create trigger focus_sessions_set_server_updated_at
  before insert or update on public.focus_sessions
  for each row execute function public.set_server_updated_at();

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------

alter table public.focus_sessions enable row level security;

create policy "focus_sessions_select_own" on public.focus_sessions
  for select to authenticated using (user_id = (select auth.uid()));
create policy "focus_sessions_insert_own" on public.focus_sessions
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy "focus_sessions_update_own" on public.focus_sessions
  for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "focus_sessions_delete_own" on public.focus_sessions
  for delete to authenticated using (user_id = (select auth.uid()));

revoke all on public.focus_sessions from anon;
grant select, insert, update, delete on public.focus_sessions to authenticated;

-- ---------------------------------------------------------------------------
-- LWW functions. SECURITY INVOKER (RLS applies, auth.uid() is the caller).
-- A write is applied only if nothing is stored or the incoming updated_at is
-- strictly greater than the stored one. Inputs are snake_case JSON objects
-- already validated by the Edge Function (_shared/projects_validation.ts).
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
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;

  insert into public.focus_sessions as f (
    user_id, id, time_block_id, date, started_at, planned_end, paused_at,
    paused_seconds, ended_at, outcome, created_at, updated_at, deleted_at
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

create or replace function public.upsert_focus_sessions(p_items jsonb)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_item jsonb;
  v_results jsonb := '[]'::jsonb;
begin
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_results := v_results || jsonb_build_array(
      jsonb_build_object('id', v_item ->> 'id') || public.upsert_focus_session(v_item)
    );
  end loop;
  return v_results;
end;
$$;

create or replace function public.soft_delete_focus_session(p_id uuid, p_updated_at timestamptz default null)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_row public.focus_sessions;
  v_at timestamptz := coalesce(p_updated_at, now());
begin
  update public.focus_sessions f
     set deleted_at = v_at, updated_at = v_at
   where f.user_id = auth.uid() and f.id = p_id and f.updated_at < v_at
  returning * into v_row;

  if found then
    return jsonb_build_object('applied', true, 'item', to_jsonb(v_row));
  end if;

  select * into v_row from public.focus_sessions where user_id = auth.uid() and id = p_id;
  if not found then
    return null;
  end if;
  return jsonb_build_object('applied', false, 'item', to_jsonb(v_row));
end;
$$;

create or replace function public.pull_focus_sessions(p_since timestamptz default null, p_time_block_id uuid default null)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select jsonb_build_object(
    'items', coalesce((
      select jsonb_agg(to_jsonb(f) order by f.server_updated_at, f.id)
      from public.focus_sessions f
      where f.user_id = auth.uid()
        and (p_since is null or f.server_updated_at > p_since)
        and (p_time_block_id is null or f.time_block_id = p_time_block_id)
    ), '[]'::jsonb),
    'server_time', public.sync_cursor_now()
  );
$$;

-- ---------------------------------------------------------------------------
-- Permissions: only signed-in users may call these.
-- ---------------------------------------------------------------------------

revoke all on function public.upsert_focus_session(jsonb) from public, anon;
revoke all on function public.upsert_focus_sessions(jsonb) from public, anon;
revoke all on function public.soft_delete_focus_session(uuid, timestamptz) from public, anon;
revoke all on function public.pull_focus_sessions(timestamptz, uuid) from public, anon;

grant execute on function public.upsert_focus_session(jsonb) to authenticated;
grant execute on function public.upsert_focus_sessions(jsonb) to authenticated;
grant execute on function public.soft_delete_focus_session(uuid, timestamptz) to authenticated;
grant execute on function public.pull_focus_sessions(timestamptz, uuid) to authenticated;
