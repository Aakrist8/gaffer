-- Gaffer · migration 0005a — 15-man rosters
-- Run after 0004. Safe to re-run.

alter table public.rooms
  add column if not exists roster_size int not null default 11;

alter table public.room_members
  add column if not exists xi_selection jsonb,
  add column if not exists xi_locked boolean not null default false;

alter table public.rooms drop constraint if exists rooms_status_check;
alter table public.rooms add constraint rooms_status_check
  check (status in ('lobby', 'drafting', 'manager', 'xi_ready', 'tournament', 'done'));

-- Bench slots encode their position: 'BENCH1-ST' -> 'ST'.
create or replace function public._formation_position(p_formation text, p_slot text)
returns text
language sql
immutable
as $$
  select case
    when p_slot like 'BENCH%-%' then split_part(p_slot, '-', 2)
    else case p_formation
      when '433' then case p_slot
        when 'GK' then 'GK' when 'LB' then 'LB' when 'LCB' then 'CB'
        when 'RCB' then 'CB' when 'RB' then 'RB' when 'DM' then 'CDM'
        when 'LCM' then 'CM' when 'RCM' then 'CM' when 'LW' then 'LW'
        when 'ST' then 'ST' when 'RW' then 'RW' end
      when '442' then case p_slot
        when 'GK' then 'GK' when 'LB' then 'LB' when 'LCB' then 'CB'
        when 'RCB' then 'CB' when 'RB' then 'RB' when 'LM' then 'LW'
        when 'LCM' then 'CM' when 'RCM' then 'CM' when 'RM' then 'RW'
        when 'LST' then 'ST' when 'RST' then 'ST' end
      when '352' then case p_slot
        when 'GK' then 'GK' when 'LCB' then 'CB' when 'CCB' then 'CB'
        when 'RCB' then 'CB' when 'LWB' then 'LB' when 'DM' then 'CDM'
        when 'LCM' then 'CM' when 'RCM' then 'CM' when 'RWB' then 'RB'
        when 'LST' then 'ST' when 'RST' then 'ST' end
    end
  end;
$$;

-- Inserts a validated pick and advances the turn (or ends the draft).
-- Caller MUST hold the room row lock (SELECT ... FOR UPDATE).
create or replace function public._complete_pick(
  p_room_id uuid, p_user uuid, p_player_id text, p_slot_id text, p_club_spun text
)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_room public.rooms;
  v_n int;
  v_next int;
  v_total int;
  v_roster int;
  v_position text;
  v_round int;
begin
  select * into v_room from public.rooms where id = p_room_id;
  select count(*)::int into v_n from public.room_members where room_id = p_room_id;
  v_roster := coalesce(nullif(v_room.roster_size, 0), 11);
  v_position := public._formation_position(v_room.formation_id, p_slot_id);
  v_round := v_room.pick_number / v_n + 1;

  insert into public.picks (room_id, user_id, player_id, slot_id, club_spun, position, round, pick_number)
  values (p_room_id, p_user, p_player_id, p_slot_id, p_club_spun, v_position, v_round, v_room.pick_number);

  v_next := v_room.pick_number + 1;
  v_total := v_n * v_roster;

  if v_next >= v_total then
    update public.rooms
    set status = case when v_roster > 11 then 'manager' else 'xi_ready' end,
        pick_number = v_next,
        spun_club_id = null,
        spun_position = null,
        rerolls_used = 0,
        turn_deadline = null,
        turn_started_at = null,
        updated_at = now()
    where id = p_room_id
    returning * into v_room;
  else
    update public.rooms
    set pick_number = v_next,
        spun_club_id = null,
        spun_position = null,
        rerolls_used = 0,
        turn_started_at = now(),
        turn_deadline = now() + interval '45 seconds',
        updated_at = now()
    where id = p_room_id
    returning * into v_room;
  end if;

  return v_room;
end;
$$;

-- Host starts the draft: server shuffles the order, issues the seed,
-- sizes the roster (15, or fewer if the pool cannot cover everyone),
-- and opens turn 1. Requires >= 2 members and everybody ready.
create or replace function public.start_draft(p_room_id uuid)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_room public.rooms;
  v_count int;
  v_not_ready int;
  v_roster int;
  v_pool int;
begin
  select * into v_room from public.rooms where id = p_room_id for update;
  if not found then
    raise exception 'room_not_found';
  end if;
  if v_room.host_id <> v_user then
    raise exception 'only_host_can_start';
  end if;
  if v_room.status <> 'lobby' then
    raise exception 'already_started';
  end if;

  select count(*)::int, count(*) filter (where not is_ready)
  into v_count, v_not_ready
  from public.room_members
  where room_id = p_room_id;

  if v_count < 2 then
    raise exception 'need_at_least_2_players';
  end if;
  if v_not_ready > 0 then
    raise exception 'waiting_for_ready';
  end if;

  select count(*)::int into v_pool from public.players;
  v_roster := least(15, floor(v_pool::numeric / v_count)::int);
  if v_roster < 11 then v_roster := 11; end if;

  update public.rooms
  set status = 'drafting',
      roster_size = v_roster,
      draft_order = (
        select jsonb_agg(user_id order by random())
        from public.room_members
        where room_id = p_room_id
      ),
      current_turn = 0,
      round = 1,
      pick_number = 0,
      seed = floor(random() * 2147483647)::bigint,
      turn_deadline = now() + interval '45 seconds',
      updated_at = now()
  where id = p_room_id
  returning * into v_room;

  return v_room;
end;
$$;
