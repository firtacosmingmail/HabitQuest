-- Onboarding (Projects): public.goal_profiles, the onboarding wizard's
-- answers about one goal (what usually gets in the way, what would help),
-- with RLS and the last-write-wins (LWW) functions used by the
-- `goal-profiles` Edge Function. Same rules as the other Projects tables
-- (20261114120000_projects.sql, 20261127120000_goals_time_blocks.sql); apply
-- it after 20261127120000_goals_time_blocks.sql.
--
-- This migration only ADDS objects. It reuses (does not change) the helpers
-- public.set_server_updated_at() and public.sync_cursor_now().
--
-- Personal data: every row belongs to its user (user_id = auth.uid(), RLS),
-- is deleted with the auth user (on delete cascade) and is emptied by the
-- account-delete function (USER_TABLES). A profile references its goal per
-- user with a composite foreign key (on delete cascade): it can only be
-- written once the goal exists on the server (tombstoned goals count). The
-- app tombstones a goal's profile in the same write as the goal.
--
-- The answers are option ids (e.g. "no_time"), not free text; only
-- obstacle_note is free text (optional, at most 500 characters). The list of
-- option ids is an app concern and is NOT checked here (an id is a short
-- snake_case word), so a newer app can add options without a migration.
--
-- admin_stats is unchanged.

-- ---------------------------------------------------------------------------
-- goal_profiles
-- ---------------------------------------------------------------------------

create table public.goal_profiles (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  id uuid not null,
  goal_id uuid not null,
  goal_type text check (goal_type is null or goal_type ~ '^[a-z][a-z0-9_]{0,39}$'),
  obstacles text[] not null default '{}',
  obstacle_note text check (
    obstacle_note is null or (btrim(obstacle_note) <> '' and char_length(obstacle_note) <= 500)
  ),
  helps text[] not null default '{}',
  created_at timestamptz not null,
  updated_at timestamptz not null,
  deleted_at timestamptz,
  server_updated_at timestamptz not null default now(),
  primary key (user_id, id),
  constraint goal_profiles_obstacles_check check (cardinality(obstacles) <= 12),
  constraint goal_profiles_helps_check check (cardinality(helps) <= 12),
  constraint goal_profiles_goal_fk foreign key (user_id, goal_id)
    references public.goals (user_id, id) on delete cascade
);

create index goal_profiles_user_server_updated_at_idx
  on public.goal_profiles (user_id, server_updated_at);

create index goal_profiles_user_goal_idx
  on public.goal_profiles (user_id, goal_id);

create trigger goal_profiles_set_server_updated_at
  before insert or update on public.goal_profiles
  for each row execute function public.set_server_updated_at();

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------

alter table public.goal_profiles enable row level security;

create policy "goal_profiles_select_own" on public.goal_profiles
  for select to authenticated using (user_id = (select auth.uid()));
create policy "goal_profiles_insert_own" on public.goal_profiles
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy "goal_profiles_update_own" on public.goal_profiles
  for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "goal_profiles_delete_own" on public.goal_profiles
  for delete to authenticated using (user_id = (select auth.uid()));

revoke all on public.goal_profiles from anon;
grant select, insert, update, delete on public.goal_profiles to authenticated;

-- ---------------------------------------------------------------------------
-- LWW functions. SECURITY INVOKER (RLS applies, auth.uid() is the caller).
-- A write is applied only if nothing is stored or the incoming updated_at is
-- strictly greater than the stored one. Inputs are snake_case JSON objects
-- already validated by the Edge Function (_shared/projects_validation.ts).
-- ---------------------------------------------------------------------------

create or replace function public.upsert_goal_profile(p_item jsonb)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_row public.goal_profiles;
  v_applied boolean := false;
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;

  insert into public.goal_profiles as g (
    user_id, id, goal_id, goal_type, obstacles, obstacle_note, helps,
    created_at, updated_at, deleted_at
  ) values (
    auth.uid(),
    (p_item ->> 'id')::uuid,
    (p_item ->> 'goal_id')::uuid,
    p_item ->> 'goal_type',
    array(select jsonb_array_elements_text(coalesce(p_item -> 'obstacles', '[]'::jsonb))),
    p_item ->> 'obstacle_note',
    array(select jsonb_array_elements_text(coalesce(p_item -> 'helps', '[]'::jsonb))),
    (p_item ->> 'created_at')::timestamptz,
    (p_item ->> 'updated_at')::timestamptz,
    (p_item ->> 'deleted_at')::timestamptz
  )
  on conflict (user_id, id) do update set
    goal_id = excluded.goal_id,
    goal_type = excluded.goal_type,
    obstacles = excluded.obstacles,
    obstacle_note = excluded.obstacle_note,
    helps = excluded.helps,
    created_at = excluded.created_at,
    updated_at = excluded.updated_at,
    deleted_at = excluded.deleted_at
  where g.updated_at < excluded.updated_at
  returning * into v_row;

  if found then
    v_applied := true;
  else
    select * into v_row from public.goal_profiles
    where user_id = auth.uid() and id = (p_item ->> 'id')::uuid;
  end if;

  return jsonb_build_object('applied', v_applied, 'item', to_jsonb(v_row));
end;
$$;

create or replace function public.upsert_goal_profiles(p_items jsonb)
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
      jsonb_build_object('id', v_item ->> 'id') || public.upsert_goal_profile(v_item)
    );
  end loop;
  return v_results;
end;
$$;

create or replace function public.soft_delete_goal_profile(p_id uuid, p_updated_at timestamptz default null)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_row public.goal_profiles;
  v_at timestamptz := coalesce(p_updated_at, now());
begin
  update public.goal_profiles g
     set deleted_at = v_at, updated_at = v_at
   where g.user_id = auth.uid() and g.id = p_id and g.updated_at < v_at
  returning * into v_row;

  if found then
    return jsonb_build_object('applied', true, 'item', to_jsonb(v_row));
  end if;

  select * into v_row from public.goal_profiles where user_id = auth.uid() and id = p_id;
  if not found then
    return null;
  end if;
  return jsonb_build_object('applied', false, 'item', to_jsonb(v_row));
end;
$$;

create or replace function public.pull_goal_profiles(p_since timestamptz default null, p_goal_id uuid default null)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select jsonb_build_object(
    'items', coalesce((
      select jsonb_agg(to_jsonb(g) order by g.server_updated_at, g.id)
      from public.goal_profiles g
      where g.user_id = auth.uid()
        and (p_since is null or g.server_updated_at > p_since)
        and (p_goal_id is null or g.goal_id = p_goal_id)
    ), '[]'::jsonb),
    'server_time', public.sync_cursor_now()
  );
$$;

-- ---------------------------------------------------------------------------
-- Permissions: only signed-in users may call these.
-- ---------------------------------------------------------------------------

revoke all on function public.upsert_goal_profile(jsonb) from public, anon;
revoke all on function public.upsert_goal_profiles(jsonb) from public, anon;
revoke all on function public.soft_delete_goal_profile(uuid, timestamptz) from public, anon;
revoke all on function public.pull_goal_profiles(timestamptz, uuid) from public, anon;

grant execute on function public.upsert_goal_profile(jsonb) to authenticated;
grant execute on function public.upsert_goal_profiles(jsonb) to authenticated;
grant execute on function public.soft_delete_goal_profile(uuid, timestamptz) to authenticated;
grant execute on function public.pull_goal_profiles(timestamptz, uuid) to authenticated;
