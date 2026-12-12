-- Gaffer · migration 0002b — draft turn RPCs
-- Run AFTER 0002a. Safe to re-run. All mutations lock the room row.

-- Current owner picks a slot; server spins the club for that position.
create or replace function public.start_turn(p_room_id uuid, p_slot_id text)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_room public.rooms;
  v_position text;
  v_club text;
begin
  if v_user is null then raise exception 'not_signed_in'; end if;

  select * into v_room from public.rooms where id = p_room_id for update;
  if not found then raise exception 'room_not_found'; end if;
  if v_room.status <> 'drafting' then raise exception 'draft_not_in_progress'; end if;
  if public._turn_owner(v_room.draft_order, v_room.pick_number) <> v_user then
    raise exception 'not_your_turn';
  end if;
  if v_room.turn_deadline is not null and now() > v_room.turn_deadline then
    raise exception 'turn_expired';
  end if;

  v_position := public._formation_position(v_room.formation_id, p_slot_id);
  if v_position is null then raise exception 'invalid_slot'; end if;

  if exists (
    select 1 from public.picks
    where room_id = p_room_id and user_id = v_user and slot_id = p_slot_id
  ) then
    raise exception 'slot_filled';
  end if;

  -- Idempotent: same slot spun again -> return current state untouched.
  if v_room.spun_club_id is not null then
    if v_room.spun_position = v_position then
      return v_room;
    end if;
    raise exception 'already_spun';
  end if;

  v_club := public._spin_club(p_room_id, v_position);
  if v_club is null then raise exception 'no_club_available'; end if;

  update public.rooms
  set spun_club_id = v_club,
      spun_position = v_position,
      rerolls_used = 0,
      updated_at = now()
  where id = p_room_id
  returning * into v_room;

  return v_room;
end;
$$;

-- One reroll per turn: spin a different club for the same position.
create or replace function public.reroll_club(p_room_id uuid)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_room public.rooms;
  v_club text;
  v_others int;
begin
  if v_user is null then raise exception 'not_signed_in'; end if;

  select * into v_room from public.rooms where id = p_room_id for update;
  if not found then raise exception 'room_not_found'; end if;
  if v_room.status <> 'drafting' then raise exception 'draft_not_in_progress'; end if;
  if public._turn_owner(v_room.draft_order, v_room.pick_number) <> v_user then
    raise exception 'not_your_turn';
  end if;
  if v_room.turn_deadline is not null and now() > v_room.turn_deadline then
    raise exception 'turn_expired';
  end if;
  if v_room.spun_club_id is null then raise exception 'spin_first'; end if;
  if v_room.rerolls_used >= 1 then raise exception 'no_rerolls_left'; end if;

  select count(distinct c.id)::int into v_others
  from public.clubs c
  where c.id <> v_room.spun_club_id
    and exists (
      select 1 from public.players p
      where p.club_id = c.id
        and (p.pos = v_room.spun_position or p.alt_pos @> array[v_room.spun_position])
        and not exists (
          select 1 from public.picks pk
          where pk.room_id = p_room_id and pk.player_id = p.id
        )
    );
  if v_others = 0 then raise exception 'no_other_club'; end if;

  v_club := public._spin_club(p_room_id, v_room.spun_position, v_room.spun_club_id);
  if v_club is null then raise exception 'no_other_club'; end if;

  update public.rooms
  set spun_club_id = v_club,
      rerolls_used = rerolls_used + 1,
      updated_at = now()
  where id = p_room_id
  returning * into v_room;

  return v_room;
end;
$$;

-- Validates and commits the current owner's pick, then advances (snake).
create or replace function public.make_pick(
  p_room_id uuid, p_player_id text, p_slot_id text
)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_room public.rooms;
  v_player public.players;
  v_position text;
begin
  if v_user is null then raise exception 'not_signed_in'; end if;

  select * into v_room from public.rooms where id = p_room_id for update;
  if not found then raise exception 'room_not_found'; end if;
  if v_room.status <> 'drafting' then raise exception 'draft_not_in_progress'; end if;
  if public._turn_owner(v_room.draft_order, v_room.pick_number) <> v_user then
    raise exception 'not_your_turn';
  end if;
  if v_room.turn_deadline is not null and now() > v_room.turn_deadline then
    raise exception 'turn_expired';
  end if;
  if v_room.spun_club_id is null then raise exception 'spin_first'; end if;

  v_position := public._formation_position(v_room.formation_id, p_slot_id);
  if v_position is null or v_position <> v_room.spun_position then
    raise exception 'slot_mismatch';
  end if;

  select * into v_player from public.players where id = p_player_id;
  if not found then raise exception 'player_not_found'; end if;
  if v_player.club_id <> v_room.spun_club_id then raise exception 'wrong_club'; end if;
  if not (v_player.pos = v_position or v_player.alt_pos @> array[v_position]) then
    raise exception 'wrong_position';
  end if;
  if exists (
    select 1 from public.picks
    where room_id = p_room_id and user_id = v_user and slot_id = p_slot_id
  ) then
    raise exception 'slot_filled';
  end if;
  -- The unique index on (room_id, player_id) is the final guard.

  return public._complete_pick(p_room_id, v_user, p_player_id, p_slot_id, v_room.spun_club_id);
end;
$$;

-- Idempotent timeout resolution: anyone may call once the deadline has
-- passed. Fills the owner's highest-priority open slot from a spun club
-- with their best available player there.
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
begin
  select * into v_room from public.rooms where id = p_room_id for update;
  if not found then raise exception 'room_not_found'; end if;
  if v_room.status <> 'drafting' then return v_room; end if;
  if v_room.turn_deadline is null or now() <= v_room.turn_deadline then
    raise exception 'turn_not_expired';
  end if;

  v_owner := public._turn_owner(v_room.draft_order, v_room.pick_number);

  -- If the owner already spun a club, auto-pick honours that spin and
  -- fills the first open slot at the spun position.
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
    raise exception 'no_open_slot';
  end if;

  v_position := public._formation_position(v_room.formation_id, v_slot);
  v_club := case
    when v_room.spun_club_id is not null and v_room.spun_position = v_position
    then v_room.spun_club_id
    else public._spin_club(p_room_id, v_position)
  end;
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

  -- Spun club got picked dry in a race: spin once more rather than stall.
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

grant execute on function public.start_turn(uuid, text) to authenticated;
grant execute on function public.reroll_club(uuid) to authenticated;
grant execute on function public.make_pick(uuid, text, text) to authenticated;
grant execute on function public.auto_pick(uuid) to authenticated;
