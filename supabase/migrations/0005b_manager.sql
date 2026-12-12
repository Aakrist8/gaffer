-- Gaffer · migration 0005b — bench-aware auto-pick + XI selection
-- Run after 0005a. Safe to re-run.

-- Timeout resolution, bench-aware: fills formation slots first, then
-- bench slots (BENCHn-POS) in a sensible position order.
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

-- Save (and optionally lock) the starting XI chosen in the manager phase.
create or replace function public.set_xi(p_room_id uuid, p_xi jsonb, p_lock boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_room public.rooms;
  v_slots text[];
  v_distinct int;
  e record;
  v_player public.players;
  v_position text;
begin
  if v_user is null then raise exception 'not_signed_in'; end if;

  select * into v_room from public.rooms where id = p_room_id for update;
  if not found then raise exception 'room_not_found'; end if;
  if v_room.status <> 'manager' then raise exception 'manager_phase_over'; end if;
  if jsonb_typeof(p_xi) <> 'object' then raise exception 'invalid_xi'; end if;

  v_slots := public._formation_slots(v_room.formation_id);
  if (select count(*) from jsonb_object_keys(p_xi)) <> coalesce(array_length(v_slots, 1), 0) then
    raise exception 'invalid_xi';
  end if;
  select count(distinct value)::int into v_distinct from jsonb_each_text(p_xi);
  if v_distinct <> coalesce(array_length(v_slots, 1), 0) then
    raise exception 'invalid_xi';
  end if;

  for e in select * from jsonb_each_text(p_xi) loop
    if not (e.key = any(v_slots)) then raise exception 'invalid_slot'; end if;
    v_position := public._formation_position(v_room.formation_id, e.key);
    select * into v_player from public.players where id = e.value;
    if not found then raise exception 'player_not_found'; end if;
    if not exists (
      select 1 from public.picks
      where room_id = p_room_id and user_id = v_user and player_id = e.value
    ) then
      raise exception 'player_not_drafted';
    end if;
    if not (v_player.pos = v_position or v_player.alt_pos @> array[v_position]) then
      raise exception 'wrong_position';
    end if;
  end loop;

  update public.room_members
  set xi_selection = p_xi, xi_locked = coalesce(p_lock, false)
  where room_id = p_room_id and user_id = v_user;

  if not found then raise exception 'not_a_member'; end if;
end;
$$;

-- Host opens the tournament once every XI is locked.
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

  update public.rooms
  set status = 'tournament', updated_at = now()
  where id = p_room_id
  returning * into v_room;

  return v_room;
end;
$$;

grant execute on function public.auto_pick(uuid) to authenticated;
grant execute on function public.set_xi(uuid, jsonb, boolean) to authenticated;
grant execute on function public.start_tournament(uuid) to authenticated;
