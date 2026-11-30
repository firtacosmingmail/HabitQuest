-- Session overrides (Projects): public.session_overrides, one row per changed
-- occurrence of a time block (moved to another day/time, shrunk or skipped),
-- with RLS and the last-write-wins (LWW) functions used by the
-- `session-overrides` Edge Function. Same rules as the other Projects tables
-- (20261114120000_projects.sql, 20261127120000_goals_time_blocks.sql); apply
-- it after 20261201120000_focus_sessions.sql.
--
-- This migration only ADDS objects. It reuses (does not change) the helpers
-- public.set_server_updated_at() and public.sync_cursor_now().
--
-- Keyed like session marks: (user_id, time_block_id, date), where date is the
-- ORIGINAL day of the session; the API id is "<timeBlockId>|<yyyy-MM-dd>"
-- (derived, not stored). Every row belongs to its user (user_id = auth.uid(),
-- RLS) and is deleted with the auth user (on delete cascade). An override
-- references its time block per user with a composite foreign key (on delete
-- cascade, like session marks): it can only be written once the block exists
-- on the server (tombstoned blocks count).
--
-- kind = 'moved' carries the new day and "HH:mm" start/end (same text format
-- and checks as time_blocks.start_time / end_time, no move across midnight);
-- 'shrunk' and 'skipped' carry none of them.
--
-- admin_stats is unchanged (no session override counts).

-- ---------------------------------------------------------------------------
-- session_overrides
-- ---------------------------------------------------------------------------

create table public.session_overrides (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  time_block_id uuid not null,
  date date not null,
  kind text not null check (kind in ('moved', 'shrunk', 'skipped')),
  new_date date,
  start_time text check (start_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  end_time text check (end_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  updated_at timestamptz not null,
  deleted_at timestamptz,
  server_updated_at timestamptz not null default now(),
  primary key (user_id, time_block_id, date),
  -- A move has a new day and an "HH:mm" window ("HH:mm" strings compare in
  -- time order, no move across midnight); the other kinds have none.
  constraint session_overrides_kind_fields_check check (
    case kind
      when 'moved' then new_date is not null and start_time is not null
        and end_time is not null and end_time > start_time
      else new_date is null and start_time is null and end_time is null
    end
  ),
  constraint session_overrides_time_block_fk foreign key (user_id, time_block_id)
    references public.time_blocks (user_id, id) on delete cascade
);

create index session_overrides_user_server_updated_at_idx
  on public.session_overrides (user_id, server_updated_at);

create trigger session_overrides_set_server_updated_at
  before insert or update on public.session_overrides
  for each row execute function public.set_server_updated_at();

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------

alter table public.session_overrides enable row level security;

create policy "session_overrides_select_own" on public.session_overrides
  for select to authenticated using (user_id = (select auth.uid()));
create policy "session_overrides_insert_own" on public.session_overrides
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy "session_overrides_update_own" on public.session_overrides
  for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "session_overrides_delete_own" on public.session_overrides
  for delete to authenticated using (user_id = (select auth.uid()));

revoke all on public.session_overrides from anon;
grant select, insert, update, delete on public.session_overrides to authenticated;

-- ---------------------------------------------------------------------------
-- LWW functions. SECURITY INVOKER (RLS applies, auth.uid() is the caller).
-- A write is applied only if nothing is stored or the incoming updated_at is
-- strictly greater than the stored one. Inputs are snake_case JSON objects
-- already validated by the Edge Function (_shared/projects_validation.ts).
-- Key: time_block_id + date (like session_marks).
-- ---------------------------------------------------------------------------

create or replace function public.upsert_session_override(p_item jsonb)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_row public.session_overrides;
  v_applied boolean := false;
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;

  insert into public.session_overrides as o (
    user_id, time_block_id, date, kind, new_date, start_time, end_time,
    updated_at, deleted_at
  ) values (
    auth.uid(),
    (p_item ->> 'time_block_id')::uuid,
    (p_item ->> 'date')::date,
    p_item ->> 'kind',
    (p_item ->> 'new_date')::date,
    p_item ->> 'start_time',
    p_item ->> 'end_time',
    (p_item ->> 'updated_at')::timestamptz,
    (p_item ->> 'deleted_at')::timestamptz
  )
  on conflict (user_id, time_block_id, date) do update set
    kind = excluded.kind,
    new_date = excluded.new_date,
    start_time = excluded.start_time,
    end_time = excluded.end_time,
    updated_at = excluded.updated_at,
    deleted_at = excluded.deleted_at
  where o.updated_at < excluded.updated_at
  returning * into v_row;

  if found then
    v_applied := true;
  else
    select * into v_row from public.session_overrides
    where user_id = auth.uid()
      and time_block_id = (p_item ->> 'time_block_id')::uuid
      and date = (p_item ->> 'date')::date;
  end if;

  return jsonb_build_object('applied', v_applied, 'item', to_jsonb(v_row));
end;
$$;

-- Results carry "id" = "<timeBlockId>|<yyyy-MM-dd>" (the sync queue key).
create or replace function public.upsert_session_overrides(p_items jsonb)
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
      jsonb_build_object('id', (v_item ->> 'time_block_id') || '|' || (v_item ->> 'date'))
        || public.upsert_session_override(v_item)
    );
  end loop;
  return v_results;
end;
$$;

create or replace function public.soft_delete_session_override(
  p_time_block_id uuid,
  p_date date,
  p_updated_at timestamptz default null
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_row public.session_overrides;
  v_at timestamptz := coalesce(p_updated_at, now());
begin
  update public.session_overrides o
     set deleted_at = v_at, updated_at = v_at
   where o.user_id = auth.uid() and o.time_block_id = p_time_block_id and o.date = p_date
     and o.updated_at < v_at
  returning * into v_row;

  if found then
    return jsonb_build_object('applied', true, 'item', to_jsonb(v_row));
  end if;

  select * into v_row from public.session_overrides
  where user_id = auth.uid() and time_block_id = p_time_block_id and date = p_date;
  if not found then
    return null;
  end if;
  return jsonb_build_object('applied', false, 'item', to_jsonb(v_row));
end;
$$;

create or replace function public.pull_session_overrides(p_since timestamptz default null, p_time_block_id uuid default null)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select jsonb_build_object(
    'items', coalesce((
      select jsonb_agg(to_jsonb(o) order by o.server_updated_at, o.time_block_id, o.date)
      from public.session_overrides o
      where o.user_id = auth.uid()
        and (p_since is null or o.server_updated_at > p_since)
        and (p_time_block_id is null or o.time_block_id = p_time_block_id)
    ), '[]'::jsonb),
    'server_time', public.sync_cursor_now()
  );
$$;

-- ---------------------------------------------------------------------------
-- Permissions: only signed-in users may call these.
-- ---------------------------------------------------------------------------

revoke all on function public.upsert_session_override(jsonb) from public, anon;
revoke all on function public.upsert_session_overrides(jsonb) from public, anon;
revoke all on function public.soft_delete_session_override(uuid, date, timestamptz) from public, anon;
revoke all on function public.pull_session_overrides(timestamptz, uuid) from public, anon;

grant execute on function public.upsert_session_override(jsonb) to authenticated;
grant execute on function public.upsert_session_overrides(jsonb) to authenticated;
grant execute on function public.soft_delete_session_override(uuid, date, timestamptz) to authenticated;
grant execute on function public.pull_session_overrides(timestamptz, uuid) to authenticated;
