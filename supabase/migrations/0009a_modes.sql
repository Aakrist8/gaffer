-- Gaffer · migration 0009a — game modes (create_room, spin, make_pick)
-- Run after 0008. Paste-safe split: run 0009a then 0009b.

alter table public.rooms
  add column if not exists mode text not null default 'present'
    check (mode in ('present', 'legends'));

drop function if exists public.create_room(int, text, text);

create or replace function public.create_room(
  p_max_players int,
  p_formation_id text,
  p_display_name text,
  p_mode text default 'present'
)
returns public.rooms
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_room public.rooms;
  v_pool int;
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
  if coalesce(p_mode, 'present') not in ('present', 'legends') then
    raise exception 'invalid_mode';
  end if;

  select count(*)::int into v_pool from public.players
  where (coalesce(p_mode, 'present') = 'present' and era = '2020s')
     or (coalesce(p_mode, 'present') = 'legends' and is_legend);
  if floor(v_pool::numeric / p_max_players) < 11 then
    raise exception 'mode_pool_too_small';
  end if;

  perform public.ensure_profile(p_display_name);

  insert into public.rooms (code, host_id, max_players, player_count, formation_id, mode)
  values (public._new_room_code(), v_user, p_max_players, 1, p_formation_id, coalesce(p_mode, 'present'))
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
  v_mode text;
begin
  select mode into v_mode from public.rooms where id = p_room_id;
  with candidates as (
    select c.id,
           case c.tier when 1 then 10.0 when 2 then 6.0 when 3 then 3.0 else 1.0 end as w
    from public.clubs c
    where (p_exclude is null or c.id <> p_exclude)
      and exists (
        select 1 from public.players p
        where p.club_id = c.id
          and (p.pos = p_position or p.alt_pos @> array[p_position])
          and ((v_mode = 'present' and p.era = '2020s') or (v_mode = 'legends' and p.is_legend))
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
  if (v_room.mode = 'present' and v_player.era <> '2020s')
     or (v_room.mode = 'legends' and not v_player.is_legend) then
    raise exception 'wrong_mode';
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

