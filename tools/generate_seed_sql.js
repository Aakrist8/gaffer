// Generates supabase/seed.sql from assets/data/seed.json so the database
// pool always matches the bundled client pool.
// Usage: node tools/generate_seed_sql.js
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const seed = JSON.parse(
  fs.readFileSync(path.join(root, 'assets', 'data', 'seed.json'), 'utf8'),
);

const esc = (v) => `'${String(v).replace(/'/g, "''")}'`;

const lines = [];
lines.push('-- Gaffer · seed data generated from assets/data/seed.json');
lines.push('-- Regenerate with: node tools/generate_seed_sql.js');
lines.push(`-- clubs=${seed.clubs.length} players=${seed.players.length}`);
lines.push('');
lines.push('begin;');
lines.push('');
lines.push('truncate public.players, public.clubs cascade;');
lines.push('');

for (const c of seed.clubs) {
  lines.push(
    `insert into public.clubs (id, name, short_name, country, league, founded, tier) values (${esc(c.id)}, ${esc(c.name)}, ${esc(c.short)}, ${esc(c.country)}, ${esc(c.league ?? '')}, ${c.founded}, ${c.tier});`,
  );
}

lines.push('');

for (const p of seed.players) {
  const alt = p.alt.length ? `array[${p.alt.map(esc).join(', ')}]::text[]` : `array[]::text[]`;
  const [pace, shooting, passing, dribbling, defending, physical] = p.attrs;
  lines.push(
    `insert into public.players (id, name, pos, alt_pos, club_id, nation, era, first_active_year, pace, shooting, passing, dribbling, defending, physical, market_value_m, is_legend) values (${esc(p.id)}, ${esc(p.name)}, ${esc(p.pos)}, ${alt}, ${esc(p.club)}, ${esc(p.nation)}, ${esc(p.era)}, ${p.year}, ${pace}, ${shooting}, ${passing}, ${dribbling}, ${defending}, ${physical}, ${p.value_m}, ${p.legend});`,
  );
}

lines.push('');
lines.push('commit;');
lines.push('');

const out = path.join(root, 'supabase', 'seed.sql');
fs.mkdirSync(path.dirname(out), { recursive: true });
fs.writeFileSync(out, lines.join('\n'));
console.log(`wrote ${out} (${seed.clubs.length} clubs, ${seed.players.length} players)`);
