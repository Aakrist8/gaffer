// End-to-end tournament verification (3 players: bye, semi, final, champion).
// Requires migration 0006 applied AND the simulate-match Edge Function deployed.
// Usage: node tools/verify_tournament_e2e.mjs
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
const log = (...a) => console.log(...a);
function assert(cond, msg) {
  if (!cond) throw new Error(`ASSERT FAILED: ${msg}`);
  log(`  ok — ${msg}`);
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
async function rpcOk(token, fn, body, label) {
  const r = await rpc(token, fn, body);
  assert(r.ok, `${label} (${fn} -> ${r.status})${r.ok ? '' : ' BODY: ' + r.text.slice(0, 300)}`);
  return r.body;
}
async function get(token, table, query) {
  const res = await fetch(`${BASE}/rest/v1/${table}?${query}`, {
    headers: { apikey: KEY, Authorization: `Bearer ${token}` },
  });
  if (!res.ok) throw new Error(`GET ${table} ${res.status}: ${await res.text()}`);
  return res.json();
}
async function simulate(token, matchId, action) {
  const res = await fetch(`${BASE}/functions/v1/simulate-match`, {
    method: 'POST',
    headers: { apikey: KEY, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(action ? { match_id: matchId, action } : { match_id: matchId }),
  });
  const text = await res.text();
  let json; try { json = JSON.parse(text); } catch { json = text; }
  return { ok: res.ok, status: res.status, body: json, text };
}
const ownerForPick = (order, pick) => {
  const n = order.length; const round = Math.floor(pick / n); const idx = pick % n;
  return order[round % 2 === 0 ? idx : n - 1 - idx];
};

async function main() {
  log('== Tournament E2E verification (3 players) ==');
  const users = [];
  for (let i = 0; i < 3; i++) users.push(await signup());
  const tokens = Object.fromEntries(users.map((u) => [u.user.id, u.access_token]));
  const names = { [users[0].user.id]: 'T1-Host', [users[1].user.id]: 'T2', [users[2].user.id]: 'T3' };

  const host = users[0];
  let room = await rpcOk(host.access_token, 'create_room', {
    p_max_players: 3, p_formation_id: '433', p_display_name: 'T1-Host',
  }, 'host creates room');
  for (const u of users.slice(1)) {
    await rpcOk(u.access_token, 'join_room', { p_code: room.code, p_display_name: names[u.user.id] }, 'guest joins');
    await rpcOk(u.access_token, 'set_ready', { p_room_id: room.id, p_ready: true }, 'guest ready');
  }
  room = await rpcOk(host.access_token, 'start_draft', { p_room_id: room.id }, 'host starts draft');
  assert(room.roster_size === 15, `roster 15 (got ${room.roster_size})`);

  const players = await get(host.access_token, 'players', 'select=*&limit=500');
  const picked = new Set();
  const filled = Object.fromEntries(users.map((u) => [u.user.id, new Set()]));
  const totalPicks = 3 * room.roster_size;

  for (let pick = 0; pick < totalPicks; pick++) {
    const ownerId = ownerForPick(room.draft_order, pick);
    const token = tokens[ownerId];
    const myFilled = filled[ownerId];
    const open = SLOTS.find(([id]) => !myFilled.has(id));
    let slotId;
    if (open) slotId = open[0];
    else {
      const benchCount = [...myFilled].filter((s) => s.startsWith('BENCH')).length;
      slotId = `BENCH${benchCount + 1}-${['ST', 'CB', 'CM', 'GK'][benchCount % 4]}`;
    }
    room = await rpcOk(token, 'start_turn', { p_room_id: room.id, p_slot_id: slotId }, `pick ${pick + 1} spin`);
    const pos = room.spun_position;
    const choice = players
      .filter((p) => p.club_id === room.spun_club_id && (p.pos === pos || (p.alt_pos ?? []).includes(pos)) && !picked.has(p.id))
      .sort((a, b) => overall(pos, b) - overall(pos, a))[0];
    assert(choice, `pick ${pick + 1} legal player`);
    room = await rpcOk(token, 'make_pick', { p_room_id: room.id, p_player_id: choice.id, p_slot_id: slotId }, `pick ${pick + 1} ${choice.name}`);
    picked.add(choice.id);
    myFilled.add(slotId);
  }
  assert(room.status === 'manager', `draft complete -> manager (got ${room.status})`);

  const allPicks = await get(host.access_token, 'picks', `select=*&room_id=eq.${room.id}&limit=500`);
  for (const u of users) {
    const xi = {};
    for (const row of allPicks.filter((p) => p.user_id === u.user.id)) {
      if (SLOTS.some(([id]) => id === row.slot_id)) xi[row.slot_id] = row.player_id;
    }
    await rpcOk(u.access_token, 'set_xi', { p_room_id: room.id, p_xi: xi, p_lock: true }, `${names[u.user.id]} locks XI`);
  }

  room = await rpcOk(host.access_token, 'start_tournament', { p_room_id: room.id }, 'host starts tournament');
  let matches = await get(host.access_token, 'matches', `select=*&room_id=eq.${room.id}&order=round.asc,match_number.asc&limit=50`);
  const round1 = matches.filter((m) => m.round === 1);
  assert(round1.length === 2, `round 1 has 2 bracket matches (got ${round1.length})`);
  assert(round1.some((m) => m.status === 'bye'), 'seed 1 received a bye');
  assert(round1.some((m) => m.status === 'pending'), 'semi-final pending');

  // Simulate until champion decided.
  for (let iter = 0; iter < 12; iter++) {
    matches = await get(host.access_token, 'matches', `select=*&room_id=eq.${room.id}&order=round.asc,match_number.asc&limit=50`);
    const pending = matches.filter((m) => m.status === 'pending');
    if (!pending.length) break;
    for (const m of pending) {
      const r = await simulate(host.access_token, m.id);
      assert(r.ok, `simulate round ${m.round} match ${m.match_number} (${r.status})${r.ok ? '' : ' BODY: ' + r.text.slice(0, 300)}`);
      log(`  R${m.round}M${m.match_number}: ${r.body.team1?.goals}-${r.body.team2?.goals}${r.body.pens ? ` pens ${r.body.pens.team1}-${r.body.pens.team2}` : ''} winner=${names[r.body.winnerId]}`);
    }
    await rpcOk(host.access_token, 'advance_tournament', { p_room_id: room.id }, 'advance bracket');
  }

  const finalRoom = (await get(host.access_token, 'rooms', `select=*&id=eq.${room.id}`))[0];
  assert(finalRoom.status === 'done', `room done (got ${finalRoom.status})`);
  assert(finalRoom.champion_id, 'champion recorded');
  log(`CHAMPION: ${names[finalRoom.champion_id]}`);

  const finalMatch = (await get(host.access_token, 'matches', `select=*&room_id=eq.${room.id}&status=eq.played&order=round.desc&limit=1`))[0];
  const verify = await simulate(host.access_token, finalMatch.id, 'verify');
  assert(verify.ok && verify.body.verified === true, 'final result integrity verified');

  log('== TOURNAMENT E2E PASSED ==');
}

main().catch((e) => { console.error(e.message ?? e); process.exit(1); });
