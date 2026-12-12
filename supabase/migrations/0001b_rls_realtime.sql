-- Run in order: 0001a -> 0001b -> 0001c -> seed.sql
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

