-- Gaffer · migration 0006 — tournament bracket + matches
-- Run after 0005c. Safe to re-run (start_tournament only runs from
-- manager/xi_ready; re-running this file replaces the functions).

alter table public.rooms
  add column if not exists champion_id uuid references public.profiles (id);

create table if not exists public.matches (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms (id) on delete cascade,
  round int not null,
  match_number int not null,
  team1_user_id uuid references public.profiles (id) on delete set null,
  team2_user_id uuid references public.profiles (id) on delete set null,
  status text not null default 'pending'
    check (status in ('pending', 'played', 'bye')),
  score1 int,
  score2 int,
  winner_id uuid references public.profiles (id) on delete set null,
  result_json jsonb,
  result_hash text,
  engine_version text,
  seed bigint,
  played_at timestamptz,
  created_at timestamptz not null default now(),
  unique (room_id, round, match_number)
);

create index if not exists matches_room_idx on public.matches (room_id, round, match_number);

alter table public.matches enable row level security;

drop policy if exists matches_select_own_room on public.matches;
create policy matches_select_own_room on public.matches
  for select to authenticated
  using (public.is_room_member(room_id));

do $$
begin
  alter publication supabase_realtime add table public.matches;
exception when duplicate_object then null;
end $$;

-- Standard seeded bracket order: size 2 -> [1,2], 4 -> [1,4,2,3],
-- 8 -> [1,8,4,5,2,7,3,6], ...
create or replace function public._seed_order(p_size int)
returns int[]
language plpgsql
immutable
as $$
declare
  v_order int[] := array[1, 2];
  v_next int[];
  v_i int;
  v_s int;
begin
  while cardinality(v_order) < p_size loop
    v_next := array[]::int[];
    for v_i in 1..cardinality(v_order) loop
      v_s := v_order[v_i];
      v_next := v_next || v_s || (2 * cardinality(v_order) + 1 - v_s);
    end loop;
    v_order := v_next;
  end loop;
  return v_order;
end;
$$;

-- Host opens the tournament: builds round 1 (with byes as pre-decided
-- matches) from the locked XIs.
create or replace function public.start_tournament(p_room_id uuid)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_room public.rooms;
  v_unlocked int;
  v_seed_ids uuid[];
  v_n int;
  v_size int;
  v_order int[];
  v_i int;
  v_seed1 int;
  v_seed2 int;
  v_team1 uuid;
  v_team2 uuid;
  v_match_no int := 0;
begin
  select * into v_room from public.rooms where id = p_room_id for update;
  if not found then raise exception 'room_not_found'; end if;
  if v_room.host_id <> v_user then raise exception 'only_host_can_start'; end if;
  if v_room.status not in ('manager', 'xi_ready') then
    raise exception 'draft_not_in_progress';
  end if;

  select count(*)::int into v_unlocked
  from public.room_members
  where room_id = p_room_id and not xi_locked;
  if v_room.status = 'manager' and v_unlocked > 0 then
    raise exception 'waiting_for_locks';
  end if;

  -- Seeds: draft order first, falling back to lobby slot order.
  if jsonb_array_length(coalesce(v_room.draft_order, '[]'::jsonb)) > 0 then
    select array_agg(value::uuid order by ordinality) into v_seed_ids
    from jsonb_array_elements_text(v_room.draft_order)
      with ordinality as t(value, ordinality);
  else
    select array_agg(user_id order by slot) into v_seed_ids
    from public.room_members where room_id = p_room_id;
  end if;

  v_n := cardinality(v_seed_ids);
  if v_n < 2 then raise exception 'need_at_least_2_players'; end if;

  v_size := 2;
  while v_size < v_n loop v_size := v_size * 2; end loop;
  v_order := public._seed_order(v_size);

  for v_i in 1..(v_size / 2) loop
    v_match_no := v_match_no + 1;
    v_seed1 := v_order[2 * v_i - 1];
    v_seed2 := v_order[2 * v_i];
    v_team1 := case when v_seed1 <= v_n then v_seed_ids[v_seed1] end;
    v_team2 := case when v_seed2 <= v_n then v_seed_ids[v_seed2] end;

    insert into public.matches
      (room_id, round, match_number, team1_user_id, team2_user_id, status, winner_id, played_at)
    values (
      p_room_id, 1, v_match_no, v_team1, v_team2,
      case when v_team1 is null or v_team2 is null then 'bye' else 'pending' end,
      case
        when v_team1 is not null and v_team2 is null then v_team1
        when v_team2 is not null and v_team1 is null then v_team2
      end,
      case when v_team1 is null or v_team2 is null then now() end
    )
    on conflict (room_id, round, match_number) do nothing;
  end loop;

  update public.rooms
  set status = 'tournament', updated_at = now()
  where id = p_room_id
  returning * into v_room;

  return v_room;
end;
$$;

-- Advances the bracket when a round is fully decided. Idempotent:
-- safe for any client / the Edge Function to call repeatedly.
create or replace function public.advance_tournament(p_room_id uuid)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_room public.rooms;
  v_pending int;
  v_round int;
  v_next_exists boolean;
  v_winners uuid[];
  v_i int;
  v_match_count int;
begin
  select * into v_room from public.rooms where id = p_room_id for update;
  if not found then raise exception 'room_not_found'; end if;
  if v_room.status <> 'tournament' then return v_room; end if;

  select count(*)::int into v_pending
  from public.matches
  where room_id = p_room_id and status = 'pending';
  if v_pending > 0 then return v_room; end if;

  select max(round) into v_round from public.matches where room_id = p_room_id;
  if v_round is null then return v_room; end if;

  select exists (
    select 1 from public.matches where room_id = p_room_id and round = v_round + 1
  ) into v_next_exists;
  if v_next_exists then return v_room; end if;

  select array_agg(winner_id order by match_number), count(*)::int
  into v_winners, v_match_count
  from public.matches
  where room_id = p_room_id and round = v_round;

  if v_match_count = 1 then
    update public.rooms
    set status = 'done', champion_id = v_winners[1], updated_at = now()
    where id = p_room_id
    returning * into v_room;
    return v_room;
  end if;

  for v_i in 1..(v_match_count / 2) loop
    insert into public.matches (room_id, round, match_number, team1_user_id, team2_user_id)
    values (p_room_id, v_round + 1, v_i, v_winners[2 * v_i - 1], v_winners[2 * v_i])
    on conflict (room_id, round, match_number) do nothing;
  end loop;

  return v_room;
end;
$$;

grant execute on function public.start_tournament(uuid) to authenticated;
grant execute on function public.advance_tournament(uuid) to authenticated;
