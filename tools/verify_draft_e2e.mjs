// End-to-end draft verification against the live Supabase project.
// Creates two anonymous guests, runs a full 2-player snake draft through
// the real RPCs (including wrong-turn / wrong-club / reroll / timeout
// auto-pick checks), then cleans the room up.
// Usage: node tools/verify_draft_e2e.mjs
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const defines = JSON.parse(
  fs.readFileSync(path.join(root, 'dart_defines.json'), 'utf8'),
);
const BASE = defines.SUPABASE_URL;
const KEY = defines.SUPABASE_ANON_KEY;

const SLOTS_433 = [
  ['GK', 'GK'], ['LB', 'LB'], ['LCB', 'CB'], ['RCB', 'CB'], ['RB', 'RB'],
  ['DM', 'CDM'], ['LCM', 'CM'], ['RCM', 'CM'], ['LW', 'LW'], ['ST', 'ST'],
  ['RW', 'RW'],
];
const slotPos = Object.fromEntries(SLOTS_433);

// Mirrors Dart OverallWeights (for choosing the "best" available player).
const WEIGHTS = {
  GK: [0.05, 0, 0.15, 0.05, 0.55, 0.2],
  RB: [0.18, 0.02, 0.16, 0.12, 0.38, 0.14],
  CB: [0.08, 0.02, 0.12, 0.04, 0.56, 0.18],
  LB: [0.18, 0.02, 0.16, 0.12, 0.38, 0.14],
  CDM: [0.08, 0.08, 0.24, 0.12, 0.36, 0.12],
  CM: [0.12, 0.12, 0.3, 0.18, 0.16, 0.12],
  CAM: [0.14, 0.16, 0.3, 0.28, 0.06, 0.06],
  LW: [0.28, 0.18, 0.16, 0.26, 0.03, 0.09],
  ST: [0.2, 0.36, 0.1, 0.18, 0.02, 0.14],
  RW: [0.28, 0.18, 0.16, 0.26, 0.03, 0.09],
};
const overall = (pos, p) => {
  const w = WEIGHTS[pos] ?? WEIGHTS.CM;
  const v = [p.pace, p.shooting, p.passing, p.dribbling, p.defending, p.physical];
  return Math.round(w.reduce((s, x, i) => s + x * v[i], 0));
};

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
  if (!res.ok) throw new Error(`signup failed ${res.status}: ${await res.text()}`);
  return res.json();
}

async function rpc(token, fn, body) {
  const res = await fetch(`${BASE}/rest/v1/rpc/${fn}`, {
    method: 'POST',
    headers: { apikey: KEY, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const text = await res.text();
  let json;
  try { json = JSON.parse(text); } catch { json = text; }
  return { status: res.status, ok: res.ok, body: json, text };
}

async function rpcOk(token, fn, body, label) {
  const r = await rpc(token, fn, body);
  assert(r.ok, `${label} (${fn} -> ${r.status})${r.ok ? '' : ' BODY: ' + r.text.slice(0, 300)}`);
  return r.body;
}

async function expectRpcError(token, fn, body, substr, label) {
  const r = await rpc(token, fn, body);
  assert(!r.ok && r.text.includes(substr), `${label} rejected with "${substr}" (got ${r.status})`);
}

async function getAll(token, table, query) {
  const res = await fetch(`${BASE}/rest/v1/${table}?${query}`, {
    headers: { apikey: KEY, Authorization: `Bearer ${token}` },
  });
  if (!res.ok) throw new Error(`GET ${table} failed ${res.status}: ${await res.text()}`);
  return res.json();
}

const ownerForPick = (order, pick) => {
  const n = order.length;
  const round = Math.floor(pick / n);
  const idx = pick % n;
  return order[round % 2 === 0 ? idx : n - 1 - idx];
};

let cleanupCtx = null;

async function main() {
  console.log('== Session 3 draft verification ==');

  const host = await signup();
  const guest = await signup();
  const tokens = { [host.user.id]: host.access_token, [guest.user.id]: guest.access_token };

  const allPlayers = await getAll(host.access_token, 'players', 'select=*&limit=500');
  assert(allPlayers.length === 187, `player pool loaded (${allPlayers.length})`);

  let room = await rpcOk(host.access_token, 'create_room', {
    p_max_players: 2, p_formation_id: '433', p_display_name: 'VerifyHost',
  }, 'host creates room');
  console.log(`  room ${room.code}`);

  await rpcOk(guest.access_token, 'join_room', {
    p_code: room.code, p_display_name: 'VerifyGuest',
  }, 'guest joins');
  await rpcOk(guest.access_token, 'set_ready', { p_room_id: room.id, p_ready: true }, 'guest ready');
  room = await rpcOk(host.access_token, 'start_draft', { p_room_id: room.id }, 'host starts draft');
  cleanupCtx = { roomId: room.id, hostToken: host.access_token, guestToken: guest.access_token };
  assert(room.status === 'drafting' && room.draft_order.length === 2, 'drafting with 2-player order');
  assert(room.roster_size === 15, `roster sized to 15 (got ${room.roster_size})`);
  const totalPicks = 2 * room.roster_size;

  const picked = new Set();
  const filledByUser = { [host.user.id]: new Set(), [guest.user.id]: new Set() };

  const refreshFromDb = async () => {
    const rows = await getAll(host.access_token, 'picks', `select=*&room_id=eq.${room.id}&order=pick_number.asc&limit=200`);
    picked.clear();
    for (const k of Object.keys(filledByUser)) filledByUser[k].clear();
    for (const row of rows) {
      picked.add(row.player_id);
      filledByUser[row.user_id]?.add(row.slot_id);
    }
    return rows;
  };

  const AUTO_PICK_AT = 10;
  let autoVerified = false;

  for (let pick = 0; pick < totalPicks; pick++) {
    const ownerId = ownerForPick(room.draft_order, pick);
    const token = tokens[ownerId];
    const otherToken = ownerId === host.user.id ? guest.access_token : host.access_token;
    console.log(`pick ${pick + 1}/${totalPicks} owner=${ownerId === host.user.id ? 'host' : 'guest'}`);

    if (pick === AUTO_PICK_AT) {
      console.log('  waiting for the 45s deadline to expire (real timeout test)…');
      const waitMs = new Date(room.turn_deadline).getTime() - Date.now() + 2000;
      if (waitMs > 0) await new Promise((r) => setTimeout(r, waitMs));
      const before = (await refreshFromDb()).length;
      const priority = ['GK', 'LCB', 'CCB', 'RCB', 'LB', 'RB', 'LWB', 'RWB', 'DM', 'LCM', 'RCM', 'LM', 'RM', 'LW', 'RW', 'ST', 'LST', 'RST'];
      const expectedSlot = priority
        .filter((s) => slotPos[s])
        .find((s) => !filledByUser[ownerId].has(s));
      // Poll: local clocks can skew from server time, so keep retrying
      // until the server agrees the deadline has passed.
      let autoRoom = null;
      let lastErr = '';
      for (let attempt = 0; attempt < 30 && !autoRoom; attempt++) {
        const r = await rpc(host.access_token, 'auto_pick', { p_room_id: room.id });
        if (r.ok) autoRoom = r.body;
        else {
          lastErr = r.text;
          await new Promise((res) => setTimeout(res, 4000));
        }
      }
      assert(autoRoom, `auto_pick after expiry BODY: ${lastErr.slice(0, 200)}`);
      room = autoRoom;
      const rows = await refreshFromDb();
      assert(room.pick_number === pick + 1 && rows.length === before + 1, 'auto_pick advanced the turn');
      const autoRow = rows.find((r) => r.pick_number === pick);
      assert(autoRow && autoRow.slot_id === expectedSlot, `auto_pick filled priority slot ${expectedSlot} (got ${autoRow?.slot_id})`);
      autoVerified = true;
      continue;
    }

    const openSlot = SLOTS_433.find(([id]) => !filledByUser[ownerId].has(id));
    let slotId;
    if (openSlot) {
      slotId = openSlot[0];
    } else {
      // Bench rounds: BENCHn-POS slots.
      const benchCount = [...filledByUser[ownerId]].filter((s) => s.startsWith('BENCH')).length;
      const benchPos = ['ST', 'CB', 'CM', 'GK'][benchCount % 4];
      slotId = `BENCH${benchCount + 1}-${benchPos}`;
    }

    if (pick === 0) {
      await expectRpcError(otherToken, 'start_turn', { p_room_id: room.id, p_slot_id: slotId }, 'not_your_turn', 'non-owner start_turn');
    }

    room = await rpcOk(token, 'start_turn', { p_room_id: room.id, p_slot_id: slotId }, 'start_turn spins club');
    const expectedPos = slotId.startsWith('BENCH') ? slotId.split('-')[1] : slotPos[slotId];
    assert(room.spun_club_id && room.spun_position === expectedPos, `spun ${room.spun_club_id} for ${room.spun_position}`);

    if (pick === 1) {
      const wrong = allPlayers.find((p) => p.club_id !== room.spun_club_id);
      await expectRpcError(token, 'make_pick', { p_room_id: room.id, p_player_id: wrong.id, p_slot_id: slotId }, 'wrong_club', 'picking from another club');
      await expectRpcError(host.access_token, 'auto_pick', { p_room_id: room.id }, 'turn_not_expired', 'auto_pick before deadline');
    }

    if (pick === 2) {
      const beforeClub = room.spun_club_id;
      room = await rpcOk(token, 'reroll_club', { p_room_id: room.id }, 'reroll club');
      assert(room.spun_club_id !== beforeClub && room.rerolls_used === 1, 'reroll changed club exactly once');
      await expectRpcError(token, 'reroll_club', { p_room_id: room.id }, 'no_rerolls_left', 'second reroll');
    }

    const pos = room.spun_position;
    const choice = allPlayers
      .filter((p) => p.club_id === room.spun_club_id && (p.pos === pos || (p.alt_pos ?? []).includes(pos)) && !picked.has(p.id))
      .sort((a, b) => overall(pos, b) - overall(pos, a))[0];
    assert(choice, `legal player available at ${room.spun_club_id}/${pos}`);

    room = await rpcOk(token, 'make_pick', {
      p_room_id: room.id, p_player_id: choice.id, p_slot_id: slotId,
    }, `draft ${choice.name}`);
    picked.add(choice.id);
    filledByUser[ownerId].add(slotId);
    assert(room.pick_number === pick + 1, `pick_number advanced to ${room.pick_number}`);
  }

  assert(room.status === 'manager', `draft completed -> manager (got ${room.status})`);
  const finalPicks = await refreshFromDb();
  assert(finalPicks.length === totalPicks, `${totalPicks} picks stored`);
  assert(autoVerified, 'timeout auto-pick verified');

  // Manager phase: both lock their drafted starters, host starts tournament.
  for (const [userId, token] of [[host.user.id, host.access_token], [guest.user.id, guest.access_token]]) {
    const xi = {};
    for (const row of finalPicks.filter((p) => p.user_id === userId)) {
      if (SLOTS_433.some(([id]) => id === row.slot_id)) xi[row.slot_id] = row.player_id;
    }
    assert(Object.keys(xi).length === 11, 'manager XI has 11 starters');
    await rpcOk(token, 'set_xi', { p_room_id: room.id, p_xi: xi, p_lock: true }, 'manager locks XI');
  }
  room = await rpcOk(host.access_token, 'start_tournament', { p_room_id: room.id }, 'host starts tournament');
  assert(room.status === 'tournament', 'tournament started');

  // Cleanup: both leave -> room deleted.
  await rpcOk(guest.access_token, 'leave_room', { p_room_id: room.id }, 'guest leaves');
  await rpcOk(host.access_token, 'leave_room', { p_room_id: room.id }, 'host leaves');
  console.log('== ALL DRAFT CHECKS PASSED ==');
}

main().catch(async (err) => {
  console.error(err.message ?? err);
  if (cleanupCtx) {
    try {
      await rpc(cleanupCtx.guestToken, 'leave_room', { p_room_id: cleanupCtx.roomId });
      await rpc(cleanupCtx.hostToken, 'leave_room', { p_room_id: cleanupCtx.roomId });
      console.error('cleanup: test room removed');
    } catch (_) {
      console.error('cleanup: could not remove test room (harmless orphan)');
    }
  }
  process.exit(1);
});
