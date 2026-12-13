// Generates migrations 0009a/0009b (game modes) by transforming the
// current deployed functions (0001 create_room, 0002a _spin_club,
// 0002b make_pick, 0005a start_draft, 0005b auto_pick) rather than
// hand-copying them. Usage: node tools/make_0009_modes.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const mig = (name) => fs.readFileSync(path.join(root, 'supabase', 'migrations', name), 'utf8');

function extract(src, marker) {
  const start = src.indexOf(marker);
  if (start < 0) throw new Error(`marker not found: ${marker}`);
  const end = src.indexOf('\n$$;\n', start);
  if (end < 0) throw new Error(`unterminated function: ${marker}`);
  return src.slice(start, end + 5); // include $$;
}

function mustReplace(src, from, to, label) {
  if (!src.includes(from)) throw new Error(`anchor not found for ${label}`);
  return src.replace(from, to);
}

// ---- _spin_club: add room-mode candidate filter -------------------------
let spin = extract(mig('0002a_draft_helpers.sql'), 'create or replace function public._spin_club(');
spin = mustReplace(
  spin,
  'declare\n  v_club text;\nbegin',
  "declare\n  v_club text;\n  v_mode text;\nbegin\n  select mode into v_mode from public.rooms where id = p_room_id;",
  'spin mode lookup',
);
spin = mustReplace(
  spin,
  'and not exists (',
  "and ((v_mode = 'present' and p.era = '2020s') or (v_mode = 'legends' and p.is_legend))\n          and not exists (",
  'spin mode filter',
);

// ---- make_pick: add mode validation --------------------------------------
let makePick = extract(mig('0002b_draft_rpcs.sql'), 'create or replace function public.make_pick(');
makePick = mustReplace(
  makePick,
  "  if exists (\n    select 1 from public.picks\n    where room_id = p_room_id and user_id = v_user and slot_id = p_slot_id\n  ) then",
  "  if (v_room.mode = 'present' and v_player.era <> '2020s')\n     or (v_room.mode = 'legends' and not v_player.is_legend) then\n    raise exception 'wrong_mode';\n  end if;\n  if exists (\n    select 1 from public.picks\n    where room_id = p_room_id and user_id = v_user and slot_id = p_slot_id\n  ) then",
  'make_pick mode check',
);

// ---- start_draft: mode-filtered pool count -------------------------------
let startDraft = extract(mig('0005a_roster.sql'), 'create or replace function public.start_draft(');
startDraft = mustReplace(
  startDraft,
  'select count(*)::int into v_pool from public.players;',
  "select count(*)::int into v_pool from public.players\n  where (v_room.mode = 'present' and era = '2020s')\n     or (v_room.mode = 'legends' and is_legend);",
  'start_draft pool count',
);

// ---- auto_pick: mode-filtered best-player queries ------------------------
let autoPick = extract(mig('0005b_manager.sql'), 'create or replace function public.auto_pick(');
const autoAnchor = "and (p.pos = v_position or p.alt_pos @> array[v_position])";
if (!autoPick.includes(autoAnchor)) throw new Error('auto_pick anchor not found');
autoPick = autoPick.split(autoAnchor).join(
  autoAnchor +
    "\n      and ((v_room.mode = 'present' and p.era = '2020s') or (v_room.mode = 'legends' and p.is_legend))",
);

const createRoom = `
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
`;

const headerA = `-- Gaffer · migration 0009a — game modes (create_room, spin, make_pick)
-- Run after 0008. Paste-safe split: run 0009a then 0009b.

alter table public.rooms
  add column if not exists mode text not null default 'present'
    check (mode in ('present', 'legends'));

drop function if exists public.create_room(int, text, text);
`;

const headerB = `-- Gaffer · migration 0009b — game modes (start_draft roster, auto_pick)
-- Run after 0009a.
`;

fs.writeFileSync(
  path.join(root, 'supabase', 'migrations', '0009a_modes.sql'),
  headerA + createRoom + '\n' + spin + '\n' + makePick + '\n',
);
fs.writeFileSync(
  path.join(root, 'supabase', 'migrations', '0009b_modes.sql'),
  headerB + startDraft + '\n' + autoPick + '\n',
);
console.log('wrote 0009a_modes.sql and 0009b_modes.sql');
