-- Run in order: 0001a -> 0001b -> 0001c -> seed.sql
-- Gaffer Â· migration 0001 â€” rooms, lobby, draft state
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

