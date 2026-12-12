// Verifies the simulate-match engine in isolation (no network, no Deno).
// Usage: node tools/verify_simulation.mjs
import { computeMatch } from '../supabase/functions/simulate-match/index.ts';

const SLOTS = [
  ['GK', 'GK'], ['LB', 'LB'], ['LCB', 'CB'], ['RCB', 'CB'], ['RB', 'RB'],
  ['DM', 'CDM'], ['LCM', 'CM'], ['RCM', 'CM'], ['LW', 'LW'], ['ST', 'ST'], ['RW', 'RW'],
];

function player(id, pos, club, level) {
  return {
    id, name: id, pos, altPos: [], clubId: club, nation: 'N1',
    pace: level, shooting: pos === 'GK' ? 20 : level,
    passing: level, dribbling: level, defending: level, physical: level,
  };
}

function team(userId, club, level, managerId = null) {
  return {
    userId,
    managerId,
    xi: SLOTS.map(([slotId, pos]) => ({
      slotId,
      player: player(`${userId}-${slotId}`, pos, club, level),
    })),
  };
}

const clubs = [
  { id: 'mci', league: 'Premier League' },
  { id: 'rma', league: 'La Liga' },
];

function assert(cond, msg) {
  if (!cond) throw new Error(`ASSERT FAILED: ${msg}`);
  console.log(`  ok — ${msg}`);
}

const baseInput = (seedBase) => ({
  matchId: 'match-1',
  seedBase,
  formationId: '433',
  team1: team('u1', 'mci', 88, 'pep'),
  team2: team('u2', 'rma', 82),
  clubs,
});

console.log('== simulate-match engine verification ==');

const r1 = computeMatch(baseInput(12345));
assert(r1.team1.xg > r1.team2.xg, `stronger team has higher xG (${r1.team1.xg} vs ${r1.team2.xg})`);
assert(r1.team1.strengths.atk > 80 && r1.team1.strengths.def > 80, 'strengths in sane range');

const r2 = computeMatch(baseInput(12345));
assert(
  JSON.stringify(r1) === JSON.stringify(r2),
  'deterministic: same inputs -> identical result',
);

const goalEvents = r1.events.filter((e) => e.type === 'goal').length;
assert(
  goalEvents === r1.team1.goals + r1.team2.goals,
  'goal events match scoreline',
);
assert(
  Object.values(r1.ratings).every((x) => x >= 2.0 && x <= 10.0),
  'all ratings within [2,10]',
);
assert(
  r1.motm === null || r1.ratings[r1.motm] !== undefined,
  'MOTM is rated',
);

// Distribution sanity: mean goals approx lambda over many seeds.
let total1 = 0;
let total2 = 0;
const N = 2000;
for (let i = 0; i < N; i++) {
  const r = computeMatch(baseInput(1000 + i));
  total1 += r.team1.goals;
  total2 += r.team2.goals;
}
const mean1 = total1 / N;
const mean2 = total2 / N;
console.log(`  mean goals over ${N}: strong=${mean1.toFixed(2)} (xg ${r1.team1.xg}) weak=${mean2.toFixed(2)} (xg ${r1.team2.xg})`);
assert(Math.abs(mean1 - r1.team1.xg) < 0.35, 'strong team mean goals approx xG (incl. ET/pens effects bounded)');
assert(mean1 > mean2, 'strong team outscores weak team on average');

// Find a shootout path and check consistency.
let pensResult = null;
for (let seed = 1; seed <= 400 && !pensResult; seed++) {
  const r = computeMatch(baseInput(seed));
  if (r.pens) pensResult = r;
}
assert(pensResult, 'a shootout path exists within 400 seeds');
assert(
  pensResult.pens.team1 !== pensResult.pens.team2,
  `shootout decided (${pensResult.pens.team1}-${pensResult.pens.team2})`,
);
const pensWinner =
  pensResult.pens.team1 > pensResult.pens.team2 ? 'u1' : 'u2';
assert(pensResult.winnerId === pensWinner, 'winner matches shootout score');
assert(pensResult.wentExtraTime === true, 'shootout only after extra time');

console.log('== ENGINE CHECKS PASSED ==');
