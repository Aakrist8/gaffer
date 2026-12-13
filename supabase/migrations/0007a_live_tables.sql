-- Gaffer 0007 slice: run 0007a -> 0007b -> 0007c -> 0007d in order.
-- Gaffer Â· migration 0007 â€” live matches (Session 5b)
-- Run after 0006. The live tick engine runs entirely in Postgres:
--   start_live_match(match)     -> pending -> live, snapshots strengths
--   advance_live_minute(match)  -> one game-minute per call (server-gated
--                                  to real time: 1 minute per second)
-- Outcomes are deterministic per (match, minute) via md5-seeded rolls.
-- Clients only render match_events; they cannot influence outcomes.

alter table public.matches drop constraint if exists matches_status_check;
alter table public.matches add constraint matches_status_check
  check (status in ('pending', 'live', 'played', 'bye'));

alter table public.matches
  add column if not exists started_at timestamptz,
  add column if not exists clock_minute int not null default 0,
  add column if not exists live_strengths jsonb;

create table if not exists public.match_events (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches (id) on delete cascade,
  room_id uuid not null references public.rooms (id) on delete cascade,
  minute int not null,
  type text not null check (type in ('goal', 'save', 'miss', 'yellow_card', 'red_card', 'pen_scored', 'pen_missed')),
  team_user_id uuid,
  player_id text,
  assist_id text,
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists match_events_match_idx
  on public.match_events (match_id, minute);

alter table public.match_events enable row level security;

drop policy if exists match_events_select_own_room on public.match_events;
create policy match_events_select_own_room on public.match_events
  for select to authenticated
  using (public.is_room_member(room_id));

do $$
begin
  alter publication supabase_realtime add table public.match_events;
exception when duplicate_object then null;
end $$;

-- Deterministic roll in [0,1) for (match, minute, stream).
create or replace function public._rng01(p_match uuid, p_minute int, p_stream text)
returns double precision
language sql
immutable
as $$
  select ((hashtext(md5(p_match::text || ':' || p_minute || ':' || p_stream)) & 2147483647)::double precision
          / 2147483647.0);
$$;

create or replace function public._formation_links(p_formation text)
returns table(a text, b text)
language plpgsql
immutable
as $$
begin
  if p_formation = '442' then
    return query values
      ('GK','LCB'),('GK','RCB'),('LB','LCB'),('LCB','RCB'),('RCB','RB'),
      ('LB','LM'),('LCB','LCM'),('RCB','RCM'),('RB','RM'),
      ('LM','LCM'),('LCM','RCM'),('RCM','RM'),('LM','LST'),('LCM','LST'),
      ('RCM','RST'),('RM','RST'),('LST','RST');
  elsif p_formation = '352' then
    return query values
      ('GK','LCB'),('GK','CCB'),('GK','RCB'),('LCB','CCB'),('CCB','RCB'),
      ('LCB','LWB'),('LCB','LCM'),('CCB','DM'),('RCB','RWB'),('RCB','RCM'),
      ('LWB','LCM'),('DM','LCM'),('DM','RCM'),('LCM','RCM'),('RCM','RWB'),
      ('LCM','LST'),('RCM','RST'),('LST','RST');
  else
    return query values
      ('GK','LCB'),('GK','RCB'),('LB','LCB'),('LCB','RCB'),('RCB','RB'),
      ('LB','LCM'),('LCB','DM'),('RCB','DM'),('RB','RCM'),
      ('DM','LCM'),('DM','RCM'),('LCM','LW'),('LW','ST'),('ST','RW'),
      ('RCM','RW');
  end if;
end;
$$;

create or replace function public._match_xi(p_room_id uuid, p_user_id uuid)
returns table(slot_id text, player_id text)
language plpgsql
stable
as $$
declare
  v_xi jsonb;
  v_formation text;
begin
  select formation_id into v_formation from public.rooms where id = p_room_id;
  select xi_selection into v_xi
  from public.room_members
  where room_id = p_room_id and user_id = p_user_id;

  if v_xi is not null and jsonb_typeof(v_xi) = 'object' then
    return query select key, value from jsonb_each_text(v_xi);
  else
    return query
      select p.slot_id, p.player_id
      from public.picks p
      where p.room_id = p_room_id and p.user_id = p_user_id
        and p.slot_id = any(public._formation_slots(v_formation));
  end if;
end;
$$;

create or replace function public._manager_bonus_for(p_room_id uuid, p_user_id uuid)
returns int
language plpgsql
stable
as $$
declare
  v_manager_id text;
  v_nation text;
  v_main text;
  v_former text[];
  v_leagues text[];
  v_main_pool int := 0;
  v_mid_pool int := 0;
  v_nat_pool int := 0;
  r record;
  v_league text;
  v_club_id text;
  v_p_nation text;
begin
  select manager_id into v_manager_id
  from public.room_members
  where room_id = p_room_id and user_id = p_user_id;
  if v_manager_id is null then return 0; end if;

  case v_manager_id
    when 'pep' then v_nation := 'Spain'; v_main := 'mci'; v_former := array['bar','bay']; v_leagues := array['Premier League','La Liga','Bundesliga'];
    when 'ancelotti' then v_nation := 'Italy'; v_main := 'rma'; v_former := array['mil']; v_leagues := array['La Liga','Serie A'];
    when 'ferguson' then v_nation := 'Scotland'; v_main := 'mun'; v_former := array[]::text[]; v_leagues := array['Premier League'];
    when 'paisley' then v_nation := 'England'; v_main := 'liv'; v_former := array[]::text[]; v_leagues := array['Premier League'];
    when 'cruyff' then v_nation := 'Netherlands'; v_main := 'bar'; v_former := array[]::text[]; v_leagues := array['La Liga'];
    when 'mourinho' then v_nation := 'Portugal'; v_main := 'int'; v_former := array['rma','mun']; v_leagues := array['Serie A','La Liga','Premier League'];
    when 'hitzfeld' then v_nation := 'Germany'; v_main := 'bay'; v_former := array[]::text[]; v_leagues := array['Bundesliga'];
    when 'capello' then v_nation := 'Italy'; v_main := 'mil'; v_former := array['rma']; v_leagues := array['Serie A','La Liga'];
    when 'sacchi' then v_nation := 'Italy'; v_main := 'mil'; v_former := array[]::text[]; v_leagues := array['Serie A'];
    when 'delbosque' then v_nation := 'Spain'; v_main := 'rma'; v_former := array[]::text[]; v_leagues := array['La Liga'];
    else return 0;
  end case;

  for r in select * from public._match_xi(p_room_id, p_user_id) loop
    select coalesce(nullif(c.league, ''), case p.club_id
      when 'bar' then 'La Liga' when 'rma' then 'La Liga'
      when 'mun' then 'Premier League' when 'mci' then 'Premier League'
      when 'liv' then 'Premier League' when 'int' then 'Serie A'
      when 'mil' then 'Serie A' when 'bay' then 'Bundesliga' else '' end),
      p.club_id, p.nation
    into v_league, v_club_id, v_p_nation
    from public.players p
    left join public.clubs c on c.id = p.club_id
    where p.id = r.player_id;

    if v_club_id = v_main then
      v_main_pool := v_main_pool + 2;
    elsif v_club_id = any(v_former) or v_league = any(v_leagues) then
      v_mid_pool := v_mid_pool + 1;
    elsif v_p_nation = v_nation then
      v_nat_pool := v_nat_pool + 1;
    end if;
  end loop;

  return least(v_main_pool, 8) + least(v_mid_pool, 4) + least(v_nat_pool, 3);
end;
$$;

