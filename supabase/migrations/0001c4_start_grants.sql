-- Gaffer 0001c slice: run c1 -> c2 -> c3 -> c4, then seed.sql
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
