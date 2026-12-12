-- Gaffer · migration 0003 — league + manager
-- Run after 0002c. Adds club leagues (chemistry) + per-member chosen manager.

alter table public.clubs
  add column if not exists league text not null default '';

update public.clubs
set league = case id
  when 'bar' then 'La Liga'
  when 'rma' then 'La Liga'
  when 'mun' then 'Premier League'
  when 'mci' then 'Premier League'
  when 'liv' then 'Premier League'
  when 'int' then 'Serie A'
  when 'mil' then 'Serie A'
  when 'bay' then 'Bundesliga'
  else league
end
where league = '';

alter table public.room_members
  add column if not exists manager_id text;

create or replace function public.set_manager(p_room_id uuid, p_manager_id text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_manager_id is not null and p_manager_id not in (
    'pep', 'ancelotti', 'ferguson', 'paisley', 'cruyff',
    'mourinho', 'hitzfeld', 'capello', 'sacchi', 'delbosque'
  ) then
    raise exception 'invalid_manager';
  end if;

  update public.room_members
  set manager_id = nullif(trim(p_manager_id), '')
  where room_id = p_room_id and user_id = auth.uid();

  if not found then
    raise exception 'not_a_member';
  end if;
end;
$$;

grant execute on function public.set_manager(uuid, text) to authenticated;
