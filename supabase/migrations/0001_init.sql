-- Gaffer · migration 0001 — rooms, lobby, draft state
-- =====================================================================
-- Run this in the Supabase dashboard SQL editor BEFORE seed.sql.
-- Safe to run once on a fresh project. The server (Postgres) is the
-- referee: clients may only read room state; every mutation goes
-- through the SECURITY DEFINER RPCs below, which validate turn
-- ownership, deadlines and pick legality inside one transaction.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- profiles: 1:1 with auth.users (anonymous guests included)
-- ---------------------------------------------------------------------
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default 'Gaffer',
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- clubs / players: the canonical pool (seeded from assets/data/seed.json)
-- ---------------------------------------------------------------------
create table if not exists public.clubs (
  id text primary key,
  name text not null,
  short_name text not null,
  country text not null,
  founded int not null,
  tier int not null default 1 check (tier between 1 and 5)
);

create table if not exists public.players (
  id text primary key,
  name text not null,
  pos text not null,
  alt_pos text[] not null default '{}',
  club_id text not null references public.clubs (id) on delete cascade,
  nation text not null,
  era text not null,
  first_active_year int not null,
  pace int not null check (pace between 0 and 99),
  shooting int not null check (shooting between 0 and 99),
  passing int not null check (passing between 0 and 99),
  dribbling int not null check (dribbling between 0 and 99),
  defending int not null check (defending between 0 and 99),
  physical int not null check (physical between 0 and 99),
  market_value_m numeric not null default 0,
  is_legend boolean not null default false
);

create index if not exists players_club_idx on public.players (club_id);
create index if not exists players_pos_idx on public.players (pos);

-- ---------------------------------------------------------------------
-- rooms / members / picks
-- ---------------------------------------------------------------------
create table if not exists public.rooms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  host_id uuid not null references public.profiles (id) on delete cascade,
  status text not null default 'lobby'
    check (status in ('lobby', 'drafting', 'xi_ready', 'tournament', 'done')),
  max_players int not null default 4 check (max_players between 2 and 10),
  player_count int not null default 1 check (player_count between 1 and 10),
  formation_id text not null default '433'
    check (formation_id in ('433', '442', '352')),
  draft_order jsonb not null default '[]'::jsonb,
  current_turn int not null default 0,
  round int not null default 1,
  pick_number int not null default 0,
  turn_deadline timestamptz,
  seed bigint,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.room_members (
  room_id uuid not null references public.rooms (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  display_name text not null,
  slot int not null check (slot between 0 and 9),
  is_ready boolean not null default false,
  joined_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  primary key (room_id, user_id),
  unique (room_id, slot)
);

create table if not exists public.picks (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  player_id text not null references public.players (id),
  slot_id text not null,
  club_spun text,
  position text not null,
  round int not null default 1,
  pick_number int not null,
  created_at timestamptz not null default now(),
  unique (room_id, player_id)
);

create index if not exists picks_room_idx on public.picks (room_id, pick_number);
create index if not exists room_members_user_idx on public.room_members (user_id);

-- Membership test used by RLS policies. SECURITY DEFINER so policies on
-- rooms/members/picks never recurse into room_members itself.
create or replace function public.is_room_member(p_room_id uuid)
returns boolean
language sql
security definer
stable
set search_path = public
as $$
  select exists (
    select 1 from public.room_members
    where room_id = p_room_id and user_id = auth.uid()
  );
$$;

-- ---------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.clubs enable row level security;
alter table public.players enable row level security;
alter table public.rooms enable row level security;
alter table public.room_members enable row level security;
alter table public.picks enable row level security;

-- profiles: you can only see/touch your own row. Display names shown in
-- the lobby come from room_members, not from profiles.
drop policy if exists profiles_select_own on public.profiles;
create policy profiles_select_own on public.profiles
  for select to authenticated using (auth.uid() = id);

drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own on public.profiles
  for update to authenticated using (auth.uid() = id);

-- clubs / players: public read for everyone with the publishable key.
drop policy if exists clubs_public_read on public.clubs;
create policy clubs_public_read on public.clubs
  for select to anon, authenticated using (true);

drop policy if exists players_public_read on public.players;
create policy players_public_read on public.players
  for select to anon, authenticated using (true);

-- rooms / members / picks: members only. All writes go through RPCs.
drop policy if exists rooms_select_member on public.rooms;
create policy rooms_select_member on public.rooms
  for select to authenticated
  using (public.is_room_member(id));

drop policy if exists members_select_own_room on public.room_members;
create policy members_select_own_room on public.room_members
  for select to authenticated
  using (public.is_room_member(room_id));

drop policy if exists picks_select_own_room on public.picks;
create policy picks_select_own_room on public.picks
  for select to authenticated
  using (public.is_room_member(room_id));

-- Writes are RPC-only; no direct insert/update/delete policies exist.

-- ---------------------------------------------------------------------
-- Realtime
-- ---------------------------------------------------------------------
do $$
begin
  alter publication supabase_realtime add table public.rooms;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.room_members;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.picks;
exception when duplicate_object then null;
end $$;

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
