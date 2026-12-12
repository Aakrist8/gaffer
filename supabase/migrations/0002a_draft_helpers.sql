-- Gaffer · migration 0002a — draft helpers
-- Run AFTER 0001c1..c4, BEFORE 0002b. Safe to re-run.

alter table public.rooms
  add column if not exists spun_club_id text references public.clubs (id),
  add column if not exists spun_position text,
  add column if not exists rerolls_used int not null default 0,
  add column if not exists turn_started_at timestamptz;

-- Formation slot -> required position. Mirrors lib/features/squad/formation.dart
create or replace function public._formation_position(p_formation text, p_slot text)
returns text
language sql
immutable
as $$
  select case p_formation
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
  end;
$$;

create or replace function public._formation_slots(p_formation text)
returns text[]
language sql
immutable
as $$
  select case p_formation
    when '433' then array['GK','LB','LCB','RCB','RB','DM','LCM','RCM','LW','ST','RW']
    when '442' then array['GK','LB','LCB','RCB','RB','LM','LCM','RCM','RM','LST','RST']
    when '352' then array['GK','LCB','CCB','RCB','LWB','DM','LCM','RCM','RWB','LST','RST']
    else array[]::text[]
  end;
$$;

-- Auto-pick priority: scarce/settled lines first (GK, centre-backs, ...).
create or replace function public._slot_priority(p_formation text)
returns text[]
language sql
immutable
as $$
  select array(
    select t.s from unnest(array[
      'GK','LCB','CCB','RCB','LB','RB','LWB','RWB','DM','LCM','RCM','LM','RM','LW','RW','ST','LST','RST'
    ]) as t(s)
    where t.s = any(public._formation_slots(p_formation))
  );
$$;

-- Overall rating. Weights MUST match OverallWeights in
-- lib/data/models/player.dart (PAC SHO PAS DRI DEF PHY, each set sums to 1).
create or replace function public.gaffer_overall(
  p_pos text, p_pace int, p_shooting int, p_passing int,
  p_dribbling int, p_defending int, p_physical int
)
returns int
language plpgsql
immutable
as $$
declare
  v_weights double precision[];
  v_values int[] := array[p_pace, p_shooting, p_passing, p_dribbling, p_defending, p_physical];
  v_total double precision := 0;
  v_i int;
begin
  v_weights := case p_pos
    when 'GK'  then array[0.05, 0.00, 0.15, 0.05, 0.55, 0.20]
    when 'RB'  then array[0.18, 0.02, 0.16, 0.12, 0.38, 0.14]
    when 'CB'  then array[0.08, 0.02, 0.12, 0.04, 0.56, 0.18]
    when 'LB'  then array[0.18, 0.02, 0.16, 0.12, 0.38, 0.14]
    when 'CDM' then array[0.08, 0.08, 0.24, 0.12, 0.36, 0.12]
    when 'CM'  then array[0.12, 0.12, 0.30, 0.18, 0.16, 0.12]
    when 'CAM' then array[0.14, 0.16, 0.30, 0.28, 0.06, 0.06]
    when 'LW'  then array[0.28, 0.18, 0.16, 0.26, 0.03, 0.09]
    when 'ST'  then array[0.20, 0.36, 0.10, 0.18, 0.02, 0.14]
    when 'RW'  then array[0.28, 0.18, 0.16, 0.26, 0.03, 0.09]
    else array[0.12, 0.12, 0.30, 0.18, 0.16, 0.12]
  end;
  for v_i in 1..6 loop
    v_total := v_total + v_weights[v_i] * v_values[v_i];
  end loop;
  return round(v_total)::int;
end;
$$;

-- Snake turn order: round 1 forwards, round 2 reversed, alternating.
create or replace function public._turn_owner(p_order jsonb, p_pick int)
returns uuid
language plpgsql
immutable
as $$
declare
  v_n int := jsonb_array_length(p_order);
  v_round int;
  v_idx int;
  v_eff int;
begin
  if v_n = 0 then return null; end if;
  v_round := p_pick / v_n;
  v_idx := p_pick % v_n;
  v_eff := case when v_round % 2 = 0 then v_idx else v_n - 1 - v_idx end;
  return (p_order ->> v_eff)::uuid;
end;
$$;

-- Weighted club spin among clubs with an available player at this
-- position. Tier 1 clubs are upweighted (Efraimidis-Spirakis sampling).
create or replace function public._spin_club(
  p_room_id uuid, p_position text, p_exclude text default null
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_club text;
begin
  with candidates as (
    select c.id,
           case c.tier when 1 then 10.0 when 2 then 6.0 when 3 then 3.0 else 1.0 end as w
    from public.clubs c
    where (p_exclude is null or c.id <> p_exclude)
      and exists (
        select 1 from public.players p
        where p.club_id = c.id
          and (p.pos = p_position or p.alt_pos @> array[p_position])
          and not exists (
            select 1 from public.picks pk
            where pk.room_id = p_room_id and pk.player_id = p.id
          )
      )
  )
  select id into v_club
  from candidates
  order by power(random(), 1.0 / w) desc
  limit 1;

  return v_club;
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
  v_position text;
  v_round int;
begin
  select * into v_room from public.rooms where id = p_room_id;
  select count(*)::int into v_n from public.room_members where room_id = p_room_id;
  v_position := public._formation_position(v_room.formation_id, p_slot_id);
  v_round := v_room.pick_number / v_n + 1;

  insert into public.picks (room_id, user_id, player_id, slot_id, club_spun, position, round, pick_number)
  values (p_room_id, p_user, p_player_id, p_slot_id, p_club_spun, v_position, v_round, v_room.pick_number);

  v_next := v_room.pick_number + 1;
  v_total := v_n * 11;

  if v_next >= v_total then
    update public.rooms
    set status = 'xi_ready',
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
