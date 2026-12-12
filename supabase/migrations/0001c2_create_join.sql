-- Gaffer 0001c slice: run c1 -> c2 -> c3 -> c4, then seed.sql
create or replace function public.create_room(
  p_max_players int,
  p_formation_id text,
  p_display_name text
)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_room public.rooms;
begin
  if v_user is null then
    raise exception 'not_signed_in';
  end if;
  if p_max_players is null or p_max_players < 2 or p_max_players > 10 then
    raise exception 'invalid_player_count';
  end if;
  if p_formation_id not in ('433', '442', '352') then
    raise exception 'invalid_formation';
  end if;

  perform public.ensure_profile(p_display_name);

  insert into public.rooms (code, host_id, max_players, player_count, formation_id)
  values (public._new_room_code(), v_user, p_max_players, 1, p_formation_id)
  returning * into v_room;

  insert into public.room_members (room_id, user_id, display_name, slot, is_ready)
  values (
    v_room.id,
    v_user,
    (select display_name from public.profiles where id = v_user),
    0,
    true
  );

  return v_room;
end;
$$;

create or replace function public.join_room(
  p_code text,
  p_display_name text
)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_room public.rooms;
  v_slot int;
begin
  if v_user is null then
    raise exception 'not_signed_in';
  end if;

  perform public.ensure_profile(p_display_name);

  select * into v_room
  from public.rooms
  where code = upper(trim(p_code))
  for update;

  if not found then
    raise exception 'room_not_found';
  end if;
  if v_room.status <> 'lobby' then
    raise exception 'room_already_started';
  end if;

  -- Idempotent rejoin: already a member? Just touch presence.
  if exists (
    select 1 from public.room_members
    where room_id = v_room.id and user_id = v_user
  ) then
    update public.room_members
    set last_seen_at = now()
    where room_id = v_room.id and user_id = v_user;
    return v_room;
  end if;

  if v_room.player_count >= v_room.max_players then
    raise exception 'room_full';
  end if;

  select count(*)::int into v_slot
  from public.room_members
  where room_id = v_room.id;

  insert into public.room_members (room_id, user_id, display_name, slot)
  values (
    v_room.id,
    v_user,
    (select display_name from public.profiles where id = v_user),
    v_slot
  );

  update public.rooms
  set player_count = v_slot + 1, updated_at = now()
  where id = v_room.id
  returning * into v_room;

  return v_room;
end;
$$;

