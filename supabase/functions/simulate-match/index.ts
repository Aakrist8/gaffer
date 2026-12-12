// Gaffer · simulate-match Edge Function (single-file deploy).
// The ONLY place match results are computed. Clients trigger it and read
// the stored result; they never compute scores. See SIMULATION_FORMULA.md
// at the project root — this file implements it exactly.
//
// Deploy: Supabase Dashboard -> Edge Functions -> New function
// name "simulate-match", paste this whole file, Deploy.
// (Or: supabase functions deploy simulate-match)

const ENGINE_VERSION = '1.0.0';

// ---------------------------------------------------------------------------
// Pure engine (no Deno APIs below this line until the handler) —
// unit-testable via tools/verify_simulation.mjs
// ---------------------------------------------------------------------------

interface PlayerIn {
  id: string;
  name: string;
  pos: string;
  altPos: string[];
  clubId: string;
  nation: string;
  pace: number;
  shooting: number;
  passing: number;
  dribbling: number;
  defending: number;
  physical: number;
}

interface ClubIn {
  id: string;
  league: string;
}

interface XiEntry {
  slotId: string;
  player: PlayerIn;
}

interface TeamInput {
  userId: string;
  xi: XiEntry[];
  managerId: string | null;
}

interface MatchInput {
  matchId: string;
  seedBase: number;
  formationId: string;
  team1: TeamInput;
  team2: TeamInput;
  clubs: ClubIn[];
}

const SLOT_POS: Record<string, Record<string, string>> = {
  '433': {
    GK: 'GK', LB: 'LB', LCB: 'CB', RCB: 'CB', RB: 'RB', DM: 'CDM',
    LCM: 'CM', RCM: 'CM', LW: 'LW', ST: 'ST', RW: 'RW',
  },
  '442': {
    GK: 'GK', LB: 'LB', LCB: 'CB', RCB: 'CB', RB: 'RB', LM: 'LW',
    LCM: 'CM', RCM: 'CM', RM: 'RW', LST: 'ST', RST: 'ST',
  },
  '352': {
    GK: 'GK', LCB: 'CB', CCB: 'CB', RCB: 'CB', LWB: 'LB', DM: 'CDM',
    LCM: 'CM', RCM: 'CM', RWB: 'RB', LST: 'ST', RST: 'ST',
  },
};

const FORMATION_LINKS: Record<string, [string, string][]> = {
  '433': [
    ['GK', 'LCB'], ['GK', 'RCB'], ['LB', 'LCB'], ['LCB', 'RCB'], ['RCB', 'RB'],
    ['LB', 'LCM'], ['LCB', 'DM'], ['RCB', 'DM'], ['RB', 'RCM'],
    ['DM', 'LCM'], ['DM', 'RCM'], ['LCM', 'LW'], ['LW', 'ST'], ['ST', 'RW'],
    ['RCM', 'RW'],
  ],
  '442': [
    ['GK', 'LCB'], ['GK', 'RCB'], ['LB', 'LCB'], ['LCB', 'RCB'], ['RCB', 'RB'],
    ['LB', 'LM'], ['LCB', 'LCM'], ['RCB', 'RCM'], ['RB', 'RM'],
    ['LM', 'LCM'], ['LCM', 'RCM'], ['RCM', 'RM'], ['LM', 'LST'], ['LCM', 'LST'],
    ['RCM', 'RST'], ['RM', 'RST'], ['LST', 'RST'],
  ],
  '352': [
    ['GK', 'LCB'], ['GK', 'CCB'], ['GK', 'RCB'], ['LCB', 'CCB'], ['CCB', 'RCB'],
    ['LCB', 'LWB'], ['LCB', 'LCM'], ['CCB', 'DM'], ['RCB', 'RWB'], ['RCB', 'RCM'],
    ['LWB', 'LCM'], ['DM', 'LCM'], ['DM', 'RCM'], ['LCM', 'RCM'], ['RCM', 'RWB'],
    ['LCM', 'LST'], ['RCM', 'RST'], ['LST', 'RST'],
  ],
};

const KNOWN_LEAGUE: Record<string, string> = {
  bar: 'La Liga', rma: 'La Liga', mun: 'Premier League', mci: 'Premier League',
  liv: 'Premier League', int: 'Serie A', mil: 'Serie A', bay: 'Bundesliga',
};

const MANAGERS: Record<string, { nation: string; main: string; former: string[]; leagues: string[] }> = {
  pep: { nation: 'Spain', main: 'mci', former: ['bar', 'bay'], leagues: ['Premier League', 'La Liga', 'Bundesliga'] },
  ancelotti: { nation: 'Italy', main: 'rma', former: ['mil'], leagues: ['La Liga', 'Serie A'] },
  ferguson: { nation: 'Scotland', main: 'mun', former: [], leagues: ['Premier League'] },
  paisley: { nation: 'England', main: 'liv', former: [], leagues: ['Premier League'] },
  cruyff: { nation: 'Netherlands', main: 'bar', former: [], leagues: ['La Liga'] },
  mourinho: { nation: 'Portugal', main: 'int', former: ['rma', 'mun'], leagues: ['Serie A', 'La Liga', 'Premier League'] },
  hitzfeld: { nation: 'Germany', main: 'bay', former: [], leagues: ['Bundesliga'] },
  capello: { nation: 'Italy', main: 'mil', former: ['rma'], leagues: ['Serie A', 'La Liga'] },
  sacchi: { nation: 'Italy', main: 'mil', former: [], leagues: ['Serie A'] },
  delbosque: { nation: 'Spain', main: 'rma', former: [], leagues: ['La Liga'] },
};

function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function hashSeed(s: string): number {
  let h = 2166136261;
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

function poisson(rng: () => number, lambda: number): number {
  const l = Math.exp(-lambda);
  let k = 0;
  let p = 1;
  do {
    k++;
    p *= rng();
  } while (p > l && k < 20);
  return k - 1;
}

function weightedPick<T>(rng: () => number, items: T[], weight: (t: T) => number): T {
  let total = 0;
  for (const it of items) total += Math.max(0.0001, weight(it));
  let r = rng() * total;
  for (const it of items) {
    r -= Math.max(0.0001, weight(it));
    if (r <= 0) return it;
  }
  return items[items.length - 1];
}

function leagueOf(clubId: string, clubs: ClubIn[]): string {
  const found = clubs.find((c) => c.id === clubId)?.league ?? '';
  return found || KNOWN_LEAGUE[clubId] || '';
}

function linkScore(a: PlayerIn, b: PlayerIn, clubs: ClubIn[]): number {
  if (a.clubId === b.clubId) return 1.0;
  const sameLeague = leagueOf(a.clubId, clubs) !== '' &&
    leagueOf(a.clubId, clubs) === leagueOf(b.clubId, clubs);
  const sameNation = a.nation === b.nation;
  if (sameLeague && sameNation) return 0.75;
  if (sameLeague || sameNation) return 0.5;
  return 0;
}

function neighboursOf(formationId: string, slotId: string): string[] {
  const links = FORMATION_LINKS[formationId] ?? [];
  const out: string[] = [];
  for (const [a, b] of links) {
    if (a === slotId) out.push(b);
    if (b === slotId) out.push(a);
  }
  return out;
}

function teamChemistry(
  formationId: string,
  xi: XiEntry[],
  clubs: ClubIn[],
  managerId: string | null,
): { base: number; bonus: number; total: number } {
  const bySlot = new Map(xi.map((e) => [e.slotId, e]));
  const posMap = SLOT_POS[formationId] ?? SLOT_POS['433'];
  let sum = 0;
  for (const entry of xi) {
    const slotPos = posMap[entry.slotId] ?? '';
    const positionScore = entry.player.pos === slotPos
      ? 1.0
      : entry.player.altPos.includes(slotPos) ? 0.5 : 0.0;
    const neighbours = neighboursOf(formationId, entry.slotId);
    let linkTotal = 0;
    for (const nId of neighbours) {
      const n = bySlot.get(nId);
      if (n) linkTotal += linkScore(entry.player, n.player, clubs);
    }
    const linkPart = neighbours.length === 0 ? 0 : (linkTotal / neighbours.length) * 2;
    sum += Math.min(3, positionScore + linkPart);
  }
  const base = xi.length === 0 ? 0 : Math.round((sum / (xi.length * 3)) * 100);

  let bonus = 0;
  const manager = managerId ? MANAGERS[managerId] : undefined;
  if (manager) {
    let main = 0, mid = 0, nation = 0;
    for (const entry of xi) {
      const p = entry.player;
      if (p.clubId === manager.main) main += 2;
      else if (manager.former.includes(p.clubId) ||
        manager.leagues.includes(leagueOf(p.clubId, clubs))) mid += 1;
      else if (p.nation === manager.nation) nation += 1;
    }
    bonus = Math.min(main, 8) + Math.min(mid, 4) + Math.min(nation, 3);
  }
  return { base, bonus, total: base + bonus };
}

interface Strengths { atk: number; mid: number; def: number; chemTotal: number; chemFactor: number }

function teamStrengths(
  formationId: string,
  team: TeamInput,
  clubs: ClubIn[],
): Strengths {
  const posMap = SLOT_POS[formationId] ?? SLOT_POS['433'];
  const byPos = (want: string[]) =>
    team.xi.filter((e) => want.includes(posMap[e.slotId] ?? ''));
  const avg = (xs: number[]) =>
    xs.length ? xs.reduce((s, x) => s + x, 0) / xs.length : 50;

  const defOf = (p: PlayerIn) => p.defending * 0.6 + p.physical * 0.25 + p.pace * 0.15;
  const midOf = (p: PlayerIn) => p.passing * 0.4 + p.dribbling * 0.25 + ((p.defending + p.physical) / 2) * 0.35;
  const atkOf = (p: PlayerIn) => p.shooting * 0.45 + p.dribbling * 0.25 + p.pace * 0.15 + p.passing * 0.15;

  const gks = byPos(['GK']);
  const defs = byPos(['LB', 'CB', 'RB']);
  const mids = byPos(['CDM', 'CM']);
  const fwds = byPos(['LW', 'RW', 'ST']);

  const gkDef = gks.length ? defOf(gks[0].player) : 50;
  const defAvg = defs.length ? avg(defs.map((e) => defOf(e.player))) : 50;

  const chem = teamChemistry(formationId, team.xi, clubs, team.managerId);
  const factor = 0.95 + 0.10 * (Math.min(chem.total, 115) / 100);

  return {
    atk: avg(fwds.map((e) => atkOf(e.player))) * factor,
    mid: avg(mids.map((e) => midOf(e.player))) * factor,
    def: (0.2 * gkDef + 0.8 * defAvg) * factor,
    chemTotal: chem.total,
    chemFactor: factor,
  };
}

function goalMinute(rng: () => number, maxMinute: number): number {
  const skew = 1 - Math.pow(rng(), 0.7);
  return Math.min(maxMinute, Math.max(1, Math.floor(skew * maxMinute) + 1));
}

export function computeMatch(input: MatchInput) {
  const s1 = teamStrengths(input.formationId, input.team1, input.clubs);
  const s2 = teamStrengths(input.formationId, input.team2, input.clubs);

  const clamp = (x: number) => Math.min(4.2, Math.max(0.15, x));
  const lambda1 = clamp(1.35 * Math.exp(0.045 * (s1.atk - s2.def) + 0.03 * (s1.mid - s2.mid)));
  const lambda2 = clamp(1.35 * Math.exp(0.045 * (s2.atk - s1.def) + 0.03 * (s2.mid - s1.mid)));

  const rng = mulberry32(hashSeed(`${input.seedBase}:${input.matchId}`));

  let goals1 = poisson(rng, lambda1);
  let goals2 = poisson(rng, lambda2);

  const events: Record<string, unknown>[] = [];
  const pickScorer = (team: TeamInput) =>
    weightedPick(rng, team.xi, (e) => Math.max(1, e.player.shooting * 0.5 + e.player.dribbling * 0.3 + e.player.pace * 0.2));
  const pickAssist = (team: TeamInput, scorerId: string) => {
    const others = team.xi.filter((e) => e.player.id !== scorerId);
    if (!others.length || rng() > 0.7) return null;
    return weightedPick(rng, others, (e) => Math.max(1, e.player.passing * 0.6 + e.player.dribbling * 0.4)).player.id;
  };
  const addGoals = (team: TeamInput, count: number, etBase: number) => {
    for (let i = 0; i < count; i++) {
      const scorer = pickScorer(team);
      const minute = etBase === 0
        ? goalMinute(rng, 90)
        : Math.min(120, etBase + 1 + Math.floor(rng() * 5));
      events.push({
        minute,
        type: 'goal',
        teamUserId: team.userId,
        playerId: scorer.player.id,
        assistId: pickAssist(team, scorer.player.id),
      });
    }
  };
  addGoals(input.team1, goals1, 0);
  addGoals(input.team2, goals2, 0);

  let wentExtraTime = false;
  let pens: Record<string, unknown> | null = null;

  const shootout = () => {
    const takers = (team: TeamInput) =>
      [...team.xi].sort((a, b) => b.player.shooting - a.player.shooting).map((e) => e.player);
    const t1 = takers(input.team1);
    const t2 = takers(input.team2);
    const kicks: { teamUserId: string; playerId: string; scored: boolean }[] = [];
    let s1p = 0, s2p = 0;
    const kick = (team: TeamInput, takersList: PlayerIn[], idx: number) => {
      const p = takersList[idx % takersList.length];
      const prob = Math.min(0.9, Math.max(0.55, 0.72 + (p.shooting - 75) * 0.002));
      const scored = rng() < prob;
      kicks.push({ teamUserId: team.userId, playerId: p.id, scored });
      return scored;
    };
    let round = 0;
    while (true) {
      round++;
      if (kick(input.team1, t1, round - 1)) s1p++;
      const rem1 = Math.max(0, 5 - round) + (round > 5 ? 0 : 0);
      // Early clinch checks (regulation rounds only).
      if (round <= 5) {
        const left2 = 5 - round + 1;
        if (s1p > s2p + left2 - 1 && s1p - s2p > (5 - round) + 0 && round < 5 && s1p > s2p + (5 - round)) break;
        if (s2p > s1p + (5 - round)) break;
      }
      if (kick(input.team2, t2, round - 1)) s2p++;
      if (round <= 5) {
        if (s1p > s2p + (5 - round)) break;
        if (s2p > s1p + (5 - round)) break;
      }
      if (round > 5 && s1p !== s2p) break;
      if (round > 40) break; // absolute safety
      void rem1;
    }
    pens = { team1: s1p, team2: s2p, kicks };
    return s1p > s2p ? input.team1.userId : input.team2.userId;
  };

  if (goals1 === goals2) {
    wentExtraTime = true;
    let decided = false;
    for (let chunk = 1; chunk <= 6 && !decided; chunk++) {
      const p1 = 1 - Math.exp(-lambda1 * (5 / 90));
      if (rng() < p1) {
        goals1++;
        addGoals(input.team1, 1, 90 + (chunk - 1) * 5);
        decided = true;
        break;
      }
      const p2 = 1 - Math.exp(-lambda2 * (5 / 90));
      if (rng() < p2) {
        goals2++;
        addGoals(input.team2, 1, 90 + (chunk - 1) * 5);
        decided = true;
      }
    }
    if (goals1 === goals2) shootout();
  }

  const winnerId = pens
    ? ((pens.team1 as number) > (pens.team2 as number) ? input.team1.userId : input.team2.userId)
    : goals1 > goals2 ? input.team1.userId : input.team2.userId;

  // Non-goal chances + cards (commentary flavour, seeded).
  const maxMinute = wentExtraTime ? 120 : 90;
  const addChances = (team: TeamInput, lambda: number) => {
    const count = poisson(rng, lambda * 2.5);
    for (let i = 0; i < count; i++) {
      const shooter = pickScorer(team);
      events.push({
        minute: goalMinute(rng, maxMinute),
        type: rng() < 0.5 ? 'save' : 'miss',
        teamUserId: team.userId,
        playerId: shooter.player.id,
      });
    }
    const yellows = Math.min(5, poisson(rng, 1.1));
    for (let i = 0; i < yellows; i++) {
      const p = weightedPick(rng, team.xi, (e) => Math.max(1, e.player.physical));
      events.push({
        minute: goalMinute(rng, maxMinute),
        type: 'yellow_card',
        teamUserId: team.userId,
        playerId: p.player.id,
      });
    }
  };
  addChances(input.team1, lambda1);
  addChances(input.team2, lambda2);

  events.sort((a, b) => (a.minute as number) - (b.minute as number));

  // Ratings.
  const ratings: Record<string, number> = {};
  const rateTeam = (team: TeamInput, gf: number, ga: number) => {
    const scorerGoals = new Map<string, number>();
    const assists = new Map<string, number>();
    for (const e of events) {
      if (e.type !== 'goal') continue;
      if (e.teamUserId === team.userId) {
        scorerGoals.set(e.playerId as string, (scorerGoals.get(e.playerId as string) ?? 0) + 1);
        if (e.assistId) assists.set(e.assistId as string, (assists.get(e.assistId as string) ?? 0) + 1);
      }
    }
    for (const entry of team.xi) {
      const p = entry.player;
      const slotPos = (SLOT_POS[input.formationId] ?? SLOT_POS['433'])[entry.slotId] ?? '';
      let r = 6.0;
      r += Math.min(2.4, (scorerGoals.get(p.id) ?? 0) * 1.2);
      r += (assists.get(p.id) ?? 0) * 0.7;
      if (team.userId === winnerId) r += 0.4;
      else if (pens) r += 0.1;
      if (ga === 0 && (slotPos === 'GK' || slotPos === 'LB' || slotPos === 'CB' || slotPos === 'RB')) r += 0.8;
      if (slotPos === 'GK' || slotPos === 'LB' || slotPos === 'CB' || slotPos === 'RB') r -= 0.3 * ga;
      ratings[p.id] = Math.round(Math.min(10, Math.max(2, r)) * 10) / 10;
    }
  };
  rateTeam(input.team1, goals1, goals2);
  rateTeam(input.team2, goals2, goals1);

  let motm: string | null = null;
  let best = -1;
  for (const team of [input.team1, input.team2]) {
    if (team.userId !== winnerId) continue;
    for (const e of team.xi) {
      if ((ratings[e.player.id] ?? 0) > best) { best = ratings[e.player.id]; motm = e.player.id; }
    }
  }

  return {
    engineVersion: ENGINE_VERSION,
    team1: { userId: input.team1.userId, goals: goals1, xg: Math.round(lambda1 * 100) / 100, strengths: s1 },
    team2: { userId: input.team2.userId, goals: goals2, xg: Math.round(lambda2 * 100) / 100, strengths: s2 },
    winnerId,
    wentExtraTime,
    pens,
    events,
    ratings,
    motm,
  };
}

function stableStringify(value: unknown): string {
  if (value === null || typeof value !== 'object') return JSON.stringify(value);
  if (Array.isArray(value)) return '[' + value.map(stableStringify).join(',') + ']';
  const keys = Object.keys(value as Record<string, unknown>).sort();
  return '{' + keys.map((k) =>
    JSON.stringify(k) + ':' + stableStringify((value as Record<string, unknown>)[k]),
  ).join(',') + '}';
}

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

// ---------------------------------------------------------------------------
// HTTP handler (Deno / Supabase Edge Functions)
// ---------------------------------------------------------------------------

async function handler(req: Request): Promise<Response> {
  const corsHeaders = {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers':
      'authorization, x-client-info, apikey, content-type',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
  };
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  const json = (status: number, body: unknown) =>
    new Response(JSON.stringify(body), {
      status,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  try {
    const deno = (globalThis as any).Deno;
    const BASE = deno.env.get('SUPABASE_URL') as string;
    const ANON = deno.env.get('SUPABASE_ANON_KEY') as string;
    // Service role bypasses RLS for the one authoritative write.
    // Clients never see this key — it exists only in the function env.
    const SERVICE = deno.env.get('SUPABASE_SERVICE_ROLE_KEY') as string;
    const authHeader = req.headers.get('Authorization') ?? '';
    if (!authHeader) return json(401, { error: 'missing Authorization' });

    const body = await req.json().catch(() => ({}));
    const matchId = body.match_id as string;
    if (!matchId) return json(400, { error: 'match_id required' });

    const rest = async (path: string, init?: RequestInit, useService = false) => {
      const res = await fetch(`${BASE}/rest/v1/${path}`, {
        ...init,
        headers: {
          apikey: useService ? SERVICE : ANON,
          Authorization: useService ? `Bearer ${SERVICE}` : authHeader,
          'Content-Type': 'application/json',
          Prefer: 'return=representation',
          ...(init?.headers ?? {}),
        },
      });
      const text = await res.text();
      let parsed: any = null;
      try { parsed = JSON.parse(text); } catch { parsed = text; }
      return { ok: res.ok, status: res.status, body: parsed, text };
    };

    const matchRes = await rest(`matches?id=eq.${matchId}&select=*`);
    const match = matchRes.body?.[0];
    if (!match) return json(404, { error: 'match not found' });

    if (body.action === 'verify') {
      const stored = match.result_json;
      if (!stored?.inputs) return json(200, { verified: false, reason: 'no stored inputs' });
      const computed = computeMatch(stored.inputs);
      const computedHash = await sha256Hex(stableStringify(computed));
      return json(200, {
        verified: computedHash === match.result_hash,
        storedHash: match.result_hash,
        computedHash,
      });
    }

    if (match.status === 'played') return json(200, match.result_json);
    if (match.status === 'bye') return json(400, { error: 'cannot simulate a bye' });
    if (!match.team1_user_id || !match.team2_user_id) {
      return json(400, { error: 'teams not decided yet' });
    }

    const roomRes = await rest(`rooms?id=eq.${match.room_id}&select=*`);
    const room = roomRes.body?.[0];
    const membersRes = await rest(`room_members?room_id=eq.${match.room_id}&select=*`);
    const picksRes = await rest(`picks?room_id=eq.${match.room_id}&select=*&limit=500`);
    const playersRes = await rest(`players?select=*&limit=500`);
    const clubsRes = await rest(`clubs?select=*&limit=100`);

    const clubs: ClubIn[] = (clubsRes.body ?? []).map((c: any) => ({
      id: c.id, league: c.league ?? '',
    }));
    const playersById = new Map<string, PlayerIn>();
    for (const p of playersRes.body ?? []) {
      playersById.set(p.id, {
        id: p.id, name: p.name, pos: p.pos, altPos: p.alt_pos ?? [],
        clubId: p.club_id, nation: p.nation, pace: p.pace, shooting: p.shooting,
        passing: p.passing, dribbling: p.dribbling, defending: p.defending,
        physical: p.physical,
      });
    }

    const buildTeam = (userId: string): TeamInput => {
      const member = (membersRes.body ?? []).find((m: any) => m.user_id === userId);
      const xiMap = new Map<string, string>();
      if (member?.xi_selection && typeof member.xi_selection === 'object') {
        for (const [slot, pid] of Object.entries(member.xi_selection)) xiMap.set(slot, pid as string);
      } else {
        for (const pick of picksRes.body ?? []) {
          if (pick.user_id !== userId) continue;
          if ((SLOT_POS[room.formation_id] ?? {})[pick.slot_id]) xiMap.set(pick.slot_id, pick.player_id);
        }
      }
      const xi: XiEntry[] = [];
      for (const [slotId, pid] of xiMap) {
        const player = playersById.get(pid);
        if (player) xi.push({ slotId, player });
      }
      return { userId, xi, managerId: member?.manager_id ?? null };
    };

    const input: MatchInput = {
      matchId: match.id,
      seedBase: room.seed ?? 0,
      formationId: room.formation_id ?? '433',
      team1: buildTeam(match.team1_user_id),
      team2: buildTeam(match.team2_user_id),
      clubs,
    };
    if (input.team1.xi.length !== 11 || input.team2.xi.length !== 11) {
      return json(400, { error: `incomplete XIs (${input.team1.xi.length}v${input.team2.xi.length})` });
    }

    const computed = computeMatch(input);
    const hash = await sha256Hex(stableStringify(computed));
    const stored = { ...computed, inputs: input };

    const patch = await rest(`matches?id=eq.${match.id}&status=eq.pending`, {
      method: 'PATCH',
      body: JSON.stringify({
        status: 'played',
        score1: computed.team1.goals,
        score2: computed.team2.goals,
        winner_id: computed.winnerId,
        result_json: stored,
        result_hash: hash,
        engine_version: ENGINE_VERSION,
        seed: hashSeed(`${input.seedBase}:${match.id}`),
        played_at: new Date().toISOString(),
      }),
    }, true);
    if (!patch.ok) return json(500, { error: 'store failed: ' + patch.text.slice(0, 300) });

    if (!patch.body?.length) {
      // Lost a concurrent race — return the stored result.
      const again = await rest(`matches?id=eq.${match.id}&select=result_json`);
      return json(200, again.body?.[0]?.result_json ?? stored);
    }

    await rest(`rpc/advance_tournament`, {
      method: 'POST',
      body: JSON.stringify({ p_room_id: match.room_id }),
    }, true).catch(() => undefined);

    return json(200, stored);
  } catch (e) {
    return new Response(JSON.stringify({ error: String((e as Error)?.message ?? e).slice(0, 400) }), {
      status: 500,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    });
  }
}

const denoGlobal = (globalThis as any).Deno;
if (denoGlobal?.serve) denoGlobal.serve(handler);
