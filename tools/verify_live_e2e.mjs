// End-to-end LIVE match verification (2 players).
// Requires migration 0007 applied. Drafts 15-man squads via the real RPCs,
// locks XIs, starts the tournament, then plays the final minute-by-minute
// through advance_live_minute (server-gated to 1 minute per real second,
// so this takes ~90-140 seconds) until champion is decided.
// Usage: node tools/verify_live_e2e.mjs
import fs from 'node:fs';

const defines = JSON.parse(fs.readFileSync('D:/Football/dart_defines.json', 'utf8'));
const BASE = defines.SUPABASE_URL;
const KEY = defines.SUPABASE_ANON_KEY;

const SLOTS = [
  ['GK', 'GK'], ['LB', 'LB'], ['LCB', 'CB'], ['RCB', 'CB'], ['RB', 'RB'],
  ['DM', 'CDM'], ['LCM', 'CM'], ['RCM', 'CM'], ['LW', 'LW'], ['ST', 'ST'], ['RW', 'RW'],
];
const slotPos = Object.fromEntries(SLOTS);
const WEIGHTS = {
  GK: [.05,0,.15,.05,.55,.2], RB: [.18,.02,.16,.12,.38,.14], CB: [.08,.02,.12,.04,.56,.18],
  LB: [.18,.02,.16,.12,.38,.14], CDM: [.08,.08,.24,.12,.36,.12], CM: [.12,.12,.3,.18,.16,.12],
  CAM: [.14,.16,.3,.28,.06,.06], LW: [.28,.18,.16,.26,.03,.09], ST: [.2,.36,.1,.18,.02,.14],
  RW: [.28,.18,.16,.26,.03,.09],
};
const overall = (pos, p) => {
  const w = WEIGHTS[pos] ?? WEIGHTS.CM;
  const v = [p.pace, p.shooting, p.passing, p.dribbling, p.defending, p.physical];
  return Math.round(w.reduce((s, x, i) => s + x * v[i], 0));
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
function assert(cond, msg) {
  if (!cond) throw new Error(`ASSERT FAILED: ${msg}`);
  console.log(`  ok — ${msg}`);
}

async function signup() {
  const res = await fetch(`${BASE}/auth/v1/signup`, {
    method: 'POST',
    headers: { apikey: KEY, Authorization: `Bearer ${KEY}`, 'Content-Type': 'application/json' },
    body: '{}',
  });
  if (!res.ok) throw new Error(`signup ${res.status}: ${await res.text()}`);
  return res.json();
}
async function rpc(token, fn, body) {
  const res = await fetch(`${BASE}/rest/v1/rpc/${fn}`, {
    method: 'POST',
    headers: { apikey: KEY, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const text = await res.text();
  let json; try { json = JSON.parse(text); } catch { json = text; }
  return { ok: res.ok, status: res.status, body: json, text };
}
async function rpcOk(token, fn, body, label, quiet = false) {
  const r = await rpc(token, fn, body);
  if (!quiet) assert(r.ok, `${label} (${fn} -> ${r.status})${r.ok ? '' : ' BODY: ' + r.text.slice(0, 250)}`);
  else if (!r.ok) throw new Error(`${label} failed: ${r.text.slice(0, 250)}`);
  return r.body;
}
async function get(token, table, query) {
  const res = await fetch(`${BASE}/rest/v1/${table}?${query}`, {
    headers: { apikey: KEY, Authorization: `Bearer ${token}` },
  });
  if (!res.ok) throw new Error(`GET ${table} ${res.status}: ${await res.text()}`);
  return res.json();
}
const ownerForPick = (order, pick) => {
  const n = order.length; const round = Math.floor(pick / n); const idx = pick % n;
  return order[round % 2 === 0 ? idx : n - 1 - idx];
};

async function main() {
  console.log('== Live match E2E verification (2 players) ==');
  const host = await signup();
  const guest = await signup();
  const tokens = { [host.user.id]: host.access_token, [guest.user.id]: guest.access_token };
  const names = { [host.user.id]: 'LiveHost', [guest.user.id]: 'LiveGuest' };

  const players = await get(host.access_token, 'players', 'select=*&limit=500');

  let room = await rpcOk(host.access_token, 'create_room', {
    p_max_players: 2, p_formation_id: '433', p_display_name: 'LiveHost',
  }, 'host creates room');
  await rpcOk(guest.access_token, 'join_room', { p_code: room.code, p_display_name: 'LiveGuest' }, 'guest joins');
  await rpcOk(guest.access_token, 'set_ready', { p_room_id: room.id, p_ready: true }, 'guest ready');
  room = await rpcOk(host.access_token, 'start_draft', { p_room_id: room.id }, 'host starts draft');
  assert(room.roster_size === 15, `roster 15 (got ${room.roster_size})`);

  // Fast draft (no live pacing needed yet).
  const picked = new Set();
  const filled = { [host.user.id]: new Set(), [guest.user.id]: new Set() };
  for (let pick = 0; pick < 30; pick++) {
    const ownerId = ownerForPick(room.draft_order, pick);
    const token = tokens[ownerId];
    const open = SLOTS.find(([id]) => !filled[ownerId].has(id));
    let slotId;
    if (open) slotId = open[0];
    else {
      const benchCount = [...filled[ownerId]].filter((s) => s.startsWith('BENCH')).length;
      slotId = `BENCH${benchCount + 1}-${['ST', 'CB', 'CM', 'GK'][benchCount % 4]}`;
    }
    room = await rpcOk(token, 'start_turn', { p_room_id: room.id, p_slot_id: slotId }, `pick ${pick + 1} spin`, true);
    const pos = room.spun_position;
    const choice = players
      .filter((p) => p.club_id === room.spun_club_id && (p.pos === pos || (p.alt_pos ?? []).includes(pos)) && !picked.has(p.id))
      .sort((a, b) => overall(pos, b) - overall(pos, a))[0];
    assert(choice, `pick ${pick + 1} legal player`);
    room = await rpcOk(token, 'make_pick', { p_room_id: room.id, p_player_id: choice.id, p_slot_id: slotId }, `pick ${pick + 1} ${choice.name}`, true);
    picked.add(choice.id);
    filled[ownerId].add(slotId);
  }
  assert(room.status === 'manager', `draft complete -> manager (got ${room.status})`);

  const allPicks = await get(host.access_token, 'picks', `select=*&room_id=eq.${room.id}&limit=500`);
  for (const u of [host, guest]) {
    const xi = {};
    for (const row of allPicks.filter((p) => p.user_id === u.user.id)) {
      if (SLOTS.some(([id]) => id === row.slot_id)) xi[row.slot_id] = row.player_id;
    }
    await rpcOk(u.access_token, 'set_xi', { p_room_id: room.id, p_xi: xi, p_lock: true }, `${names[u.user.id]} locks XI`);
  }

  room = await rpcOk(host.access_token, 'start_tournament', { p_room_id: room.id }, 'host starts tournament');
  let matches = await get(host.access_token, 'matches', `select=*&room_id=eq.${room.id}&limit=10`);
  let match = matches.find((m) => m.status === 'pending');
  assert(match, 'final match pending');

  match = await rpcOk(host.access_token, 'start_live_match', { p_match_id: match.id }, 'kick off live');
  assert(match.status === 'live' && match.clock_minute === 0, 'match live at minute 0');
  console.log('  …playing live at 1 minute/second (this takes ~90-140s)…');

  let guard = 0;
  while (match.status === 'live' && guard++ < 4000) {
    const r = await rpc(tokens[match.team1_user_id], 'advance_live_minute', { p_match_id: match.id });
    if (r.ok) {
      match = r.body;
      if (match.clock_minute % 15 === 0) {
        console.log(`  ${match.clock_minute}' score ${match.score1}-${match.score2} status=${match.status}`);
      }
    } else if (r.text.includes('too_early')) {
      await sleep(200);
    } else {
      throw new Error(`advance failed: ${r.text.slice(0, 300)}`);
    }
  }
  assert(match.status === 'played', `match finished (got ${match.status} at ${match.clock_minute}')`);
  assert(match.result_json?.engineVersion === 'sql-live-1', 'SQL live engine result stored');

  const events = await get(host.access_token, 'match_events', `select=*&match_id=eq.${match.id}&order=minute.asc&limit=500`);
  const goalEvents = events.filter((e) => e.type === 'goal');
  assert(
    goalEvents.length === match.score1 + match.score2,
    `goal events (${goalEvents.length}) match scoreline ${match.score1}-${match.score2}`,
  );
  const pens = events.filter((e) => e.type === 'pen_scored' || e.type === 'pen_missed');
  console.log(`  events: ${events.length} total, ${goalEvents.length} goals, ${pens.length} penalty kicks`);
  for (const e of events.filter((x) => x.type === 'goal')) {
    console.log(`    ${e.minute}' GOAL ${e.player_id}${e.assist_id ? ' (assist ' + e.assist_id + ')' : ''}`);
  }

  const finalRoom = (await get(host.access_token, 'rooms', `select=*&id=eq.${room.id}`))[0];
  assert(finalRoom.status === 'done' && finalRoom.champion_id === match.winner_id, 'champion recorded, room done');
  console.log(`CHAMPION: ${names[match.winner_id]}`);
  console.log('== LIVE E2E PASSED ==');
}

main().catch((e) => { console.error(e.message ?? e); process.exit(1); });
