-- Gaffer 0001c slice: run c1 -> c2 -> c3 -> c4, then seed.sql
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
