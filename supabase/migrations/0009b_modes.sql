-- Gaffer · migration 0009b — game modes (start_draft roster, auto_pick)
-- Run after 0009a.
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

  select count(*)::int into v_pool from public.players
  where (v_room.mode = 'present' and era = '2020s')
     or (v_room.mode = 'legends' and is_legend);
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

create or replace function public.auto_pick(p_room_id uuid)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_room public.rooms;
  v_owner uuid;
  v_slot text;
  v_position text;
  v_club text;
  v_player_id text;
  v_bench_no int;
  v_positions text[];
begin
  select * into v_room from public.rooms where id = p_room_id for update;
  if not found then raise exception 'room_not_found'; end if;
  if v_room.status <> 'drafting' then return v_room; end if;
  if v_room.turn_deadline is null or now() <= v_room.turn_deadline then
    raise exception 'turn_not_expired';
  end if;

  v_owner := public._turn_owner(v_room.draft_order, v_room.pick_number);

  -- If the owner already spun a club, honour that spin first.
  if v_room.spun_club_id is not null and v_room.spun_position is not null then
    for v_slot in select unnest(public._slot_priority(v_room.formation_id)) loop
      if public._formation_position(v_room.formation_id, v_slot) = v_room.spun_position
         and not exists (
           select 1 from public.picks
           where room_id = p_room_id and user_id = v_owner and slot_id = v_slot
         ) then
        exit;
      end if;
      v_slot := null;
    end loop;
  end if;

  if v_slot is null then
    for v_slot in select unnest(public._slot_priority(v_room.formation_id)) loop
      if not exists (
        select 1 from public.picks
        where room_id = p_room_id and user_id = v_owner and slot_id = v_slot
      ) then
        exit;
      end if;
    end loop;
  end if;

  if v_slot is null or exists (
    select 1 from public.picks
    where room_id = p_room_id and user_id = v_owner and slot_id = v_slot
  ) then
    -- Bench rounds: next bench number, best position with a live club.
    select (count(*) + 1)::int into v_bench_no
    from public.picks
    where room_id = p_room_id and user_id = v_owner and slot_id like 'BENCH%';

    v_club := null;
    v_positions := array['GK','CB','LB','RB','CDM','CM','LW','ST','RW'];
    foreach v_position in array v_positions loop
      v_club := public._spin_club(p_room_id, v_position);
      exit when v_club is not null;
    end loop;
    if v_club is null then raise exception 'no_club_available'; end if;
    v_slot := 'BENCH' || v_bench_no || '-' || v_position;
  else
    v_position := public._formation_position(v_room.formation_id, v_slot);
    v_club := case
      when v_room.spun_club_id is not null and v_room.spun_position = v_position
      then v_room.spun_club_id
      else public._spin_club(p_room_id, v_position)
    end;
    if v_club is null then raise exception 'no_club_available'; end if;
  end if;

  select p.id into v_player_id
  from public.players p
  where p.club_id = v_club
    and (p.pos = v_position or p.alt_pos @> array[v_position])
      and ((v_room.mode = 'present' and p.era = '2020s') or (v_room.mode = 'legends' and p.is_legend))
    and not exists (
      select 1 from public.picks pk
      where pk.room_id = p_room_id and pk.player_id = p.id
    )
  order by public.gaffer_overall(
    v_position, p.pace, p.shooting, p.passing, p.dribbling, p.defending, p.physical
  ) desc
  limit 1;

  if v_player_id is null then
    v_club := public._spin_club(p_room_id, v_position, v_club);
    if v_club is null then raise exception 'no_club_available'; end if;
    select p.id into v_player_id
    from public.players p
    where p.club_id = v_club
      and (p.pos = v_position or p.alt_pos @> array[v_position])
      and ((v_room.mode = 'present' and p.era = '2020s') or (v_room.mode = 'legends' and p.is_legend))
      and not exists (
        select 1 from public.picks pk
        where pk.room_id = p_room_id and pk.player_id = p.id
      )
    order by public.gaffer_overall(
      v_position, p.pace, p.shooting, p.passing, p.dribbling, p.defending, p.physical
    ) desc
    limit 1;
  end if;
  if v_player_id is null then raise exception 'no_player_available'; end if;

  return public._complete_pick(p_room_id, v_owner, v_player_id, v_slot, v_club);
end;
$$;

