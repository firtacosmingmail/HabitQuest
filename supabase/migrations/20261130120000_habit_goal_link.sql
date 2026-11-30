-- Phase 4, "Habits linked to goals": a habit may serve a goal.
-- Apply after 20261127120000_goals_time_blocks.sql. Additive only: no
-- existing row changes, and app versions from before this migration keep
-- syncing unchanged.
--
-- 1. public.habits.goal_id: nullable uuid, the Goal id the habit serves
--    (null = not linked to a goal; such habits stay first-class).
--    Deliberately NO foreign key to public.goals: the sync engine may push a
--    habit before its goal, goals are soft-deleted (tombstones) and the app
--    archives a goal's habits itself. Indexed per user for "habits of a goal".
-- 2. public.upsert_habit: writes goal_id ONLY when the item has a "goal_id"
--    key. Older apps never send it, so an edit from an old app keeps the
--    stored link instead of clearing it; new apps always send it (null
--    clears the link). to_jsonb(row) returns it, so pull / GET / write
--    results carry "goalId" (old apps ignore unknown fields).
--    upsert_habits, soft_delete_habit and pull_habits are unchanged (they
--    call upsert_habit / return whole rows).
--
-- The consistent_actions table and the consistent-actions function stay for
-- older apps. New apps convert a goal's consistent actions into habits with
-- the same ids (local migration, lib/features/projects/data/goal_habits_migration.dart)
-- and stop writing them. They are retired in a later migration once no
-- supported app version uses them (docs/PROJECTS.md, "Habits for a goal").

alter table public.habits add column goal_id uuid;

create index habits_user_goal_idx on public.habits (user_id, goal_id)
  where goal_id is not null;

create or replace function public.upsert_habit(p_item jsonb)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_row public.habits;
  v_applied boolean := false;
  v_has_goal boolean := p_item ? 'goal_id';
begin
  if auth.uid() is null then
    raise exception 'not authenticated' using errcode = '42501';
  end if;

  insert into public.habits as h (
    user_id, id, name, emoji, color, schedule, reminder_time,
    created_at, archived, updated_at, deleted_at, goal_id
  ) values (
    auth.uid(),
    p_item ->> 'id',
    p_item ->> 'name',
    coalesce(p_item ->> 'emoji', ''),
    (p_item ->> 'color')::bigint,
    p_item -> 'schedule',
    p_item ->> 'reminder_time',
    (p_item ->> 'created_at')::timestamptz,
    coalesce((p_item ->> 'archived')::boolean, false),
    (p_item ->> 'updated_at')::timestamptz,
    (p_item ->> 'deleted_at')::timestamptz,
    (p_item ->> 'goal_id')::uuid
  )
  on conflict (user_id, id) do update set
    name = excluded.name,
    emoji = excluded.emoji,
    color = excluded.color,
    schedule = excluded.schedule,
    reminder_time = excluded.reminder_time,
    created_at = excluded.created_at,
    archived = excluded.archived,
    updated_at = excluded.updated_at,
    deleted_at = excluded.deleted_at,
    goal_id = case when v_has_goal then excluded.goal_id else h.goal_id end
  where h.updated_at < excluded.updated_at
  returning * into v_row;

  if found then
    v_applied := true;
  else
    select * into v_row from public.habits
    where user_id = auth.uid() and id = p_item ->> 'id';
  end if;

  return jsonb_build_object('applied', v_applied, 'item', to_jsonb(v_row));
end;
$$;

revoke all on function public.upsert_habit(jsonb) from public, anon;
grant execute on function public.upsert_habit(jsonb) to authenticated;
