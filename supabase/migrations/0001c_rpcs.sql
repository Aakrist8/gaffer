-- Run in order: 0001a -> 0001b -> 0001c -> seed.sql
-- ---------------------------------------------------------------------
-- RPC helpers
-- ---------------------------------------------------------------------
create or replace function public.ensure_profile(p_display_name text)
returns public.profiles
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_profile public.profiles;
begin
  if v_user is null then
    raise exception 'not_signed_in';
  end if;

  insert into public.profiles (id, display_name)
  values (v_user, nullif(trim(p_display_name), ''))
  on conflict (id) do update
    set display_name = coalesce(nullif(trim(p_display_name), ''), profiles.display_name)
  returning * into v_profile;

  return v_profile;
end;
$$;

create or replace function public._new_room_code()
returns text
language plpgsql
volatile
as $$
declare
  v_chars constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_code text;
  v_ok boolean;
  v_i int;
begin
  loop
    v_code := '';
    for v_i in 1..6 loop
      v_code := v_code || substr(v_chars, 1 + floor(random() * length(v_chars))::int, 1);
    end loop;
    select not exists (select 1 from public.rooms where code = v_code) into v_ok;
    exit when v_ok;
  end loop;
  return v_code;
end;
$$;

-- ---------------------------------------------------------------------
-- RPCs: rooms lifecycle
-- ---------------------------------------------------------------------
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

create or replace function public.leave_room(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_room public.rooms;
  v_next_host uuid;
  v_remaining int;
begin
  if v_user is null then
    raise exception 'not_signed_in';
  end if;

  select * into v_room from public.rooms where id = p_room_id for update;
  if not found then
    return;
  end if;

  delete from public.room_members
  where room_id = p_room_id and user_id = v_user;

  select count(*)::int into v_remaining
  from public.room_members where room_id = p_room_id;

  if v_remaining = 0 then
    delete from public.rooms where id = p_room_id;
    return;
  end if;

  update public.rooms
  set player_count = v_remaining,
      host_id = case
        when host_id = v_user then (
          select user_id from public.room_members
          where room_id = p_room_id
          order by slot asc
          limit 1
        )
        else host_id
      end,
      updated_at = now()
  where id = p_room_id;
end;
$$;

create or replace function public.set_ready(p_room_id uuid, p_ready boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.room_members
  set is_ready = p_ready, last_seen_at = now()
  where room_id = p_room_id and user_id = auth.uid();

  if not found then
    raise exception 'not_a_member';
  end if;
end;
$$;

create or replace function public.heartbeat(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.room_members
  set last_seen_at = now()
  where room_id = p_room_id and user_id = auth.uid();
end;
$$;

-- Host starts the draft: server shuffles the order, issues the seed and
-- opens turn 1. Requires >= 2 members and everybody ready.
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

  update public.rooms
  set status = 'drafting',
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

grant execute on function public.ensure_profile(text) to authenticated;
grant execute on function public.create_room(int, text, text) to authenticated;
grant execute on function public.join_room(text, text) to authenticated;
grant execute on function public.leave_room(uuid) to authenticated;
grant execute on function public.set_ready(uuid, boolean) to authenticated;
grant execute on function public.heartbeat(uuid) to authenticated;
grant execute on function public.start_draft(uuid) to authenticated;
