// Generates supabase/migrations/0004_pool_expansion.sql from
// assets/data/seed.json: INSERTs only the expansion players (by id),
// idempotent via ON CONFLICT DO NOTHING. No truncates — safe to run
// against a live database with rooms/picks present.
// Usage: node tools/generate_expansion_sql.js

const fs = require('fs');
const path = require('path');

const NEW_IDS = [
  'szczesny', 'cubarsi', 'balde', 'de-jong', 'olmo', 'ferran',
  'lunin', 'militao', 'mendy', 'tchouameni', 'guler', 'brahim', 'endrick',
  'onana', 'yoro', 'mazraoui', 'ugarte', 'amad', 'zirkzee',
  'sommer', 'pavard', 'dumfries', 'barella', 'calhanoglu', 'thuram',
  'sportiello', 'pavlovic', 'emerson-royal', 'reijnders', 'loftus-cheek', 'gimenez',
  'urbig', 'guerreiro', 'tah', 'palhinha', 'goretzka', 'coman',
  'ortega', 'akanji', 'nunes', 'kovacic', 'marmoush', 'savinho',
  'mamardashvili', 'konate', 'gomez', 'frimpong', 'jones', 'chiesa',
];

const root = path.join(__dirname, '..');
const seed = JSON.parse(
  fs.readFileSync(path.join(root, 'assets', 'data', 'seed.json'), 'utf8'),
);
const byId = Object.fromEntries(seed.players.map((p) => [p.id, p]));
const missing = NEW_IDS.filter((id) => !byId[id]);
if (missing.length) {
  console.error(`missing from seed.json: ${missing.join(', ')}`);
  process.exit(1);
}

const esc = (v) => `'${String(v).replace(/'/g, "''")}'`;
const lines = [
  '-- Gaffer · migration 0004 — pool expansion (48 new players)',
  '-- Run after 0003. Idempotent: safe to re-run. No data is deleted.',
  '',
  'begin;',
  '',
];
for (const id of NEW_IDS) {
  const p = byId[id];
  const alt = p.alt.length ? `array[${p.alt.map(esc).join(', ')}]::text[]` : 'array[]::text[]';
  const [pace, shooting, passing, dribbling, defending, physical] = p.attrs;
  lines.push(
    `insert into public.players (id, name, pos, alt_pos, club_id, nation, era, first_active_year, pace, shooting, passing, dribbling, defending, physical, market_value_m, is_legend) values (${esc(p.id)}, ${esc(p.name)}, ${esc(p.pos)}, ${alt}, ${esc(p.club)}, ${esc(p.nation)}, ${esc(p.era)}, ${p.year}, ${pace}, ${shooting}, ${passing}, ${dribbling}, ${defending}, ${physical}, ${p.value_m}, ${p.legend}) on conflict (id) do nothing;`,
  );
}
lines.push('', 'commit;', '');

const out = path.join(root, 'supabase', 'migrations', '0004_pool_expansion.sql');
fs.writeFileSync(out, lines.join('\n'));
console.log(`wrote ${out} (${NEW_IDS.length} players)`);
