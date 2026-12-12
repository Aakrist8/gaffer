# Gaffer — Session 5 Simulation Formula (Neutral Venue)

Status: approved design, not yet implemented.
All matches are played at a **neutral venue**. There is no home/away
distinction and no home advantage anywhere in the formula. Teams are
labelled Team 1 / Team 2 (bracket seeding only determines pairings).

## 1. Team strengths (0–99 scale, from the locked starting XI)

Per-player line contributions:

- **DEF contribution** = defending*0.60 + physical*0.25 + pace*0.15
- **MID contribution** = passing*0.40 + dribbling*0.25 + (defending+physical)/2 *0.35
- **ATK contribution** = shooting*0.45 + dribbling*0.25 + pace*0.15 + passing*0.15

Team strengths are weighted averages over the XI:

- **DEF_strength** = 20% GK contribution (defending/physical based) + 80% defenders
- **MID_strength** = midfielders (CDM/CM slots)
- **ATK_strength** = forwards and wide players (LW/RW/ST slots)

(Position groups follow the formation slots, e.g. LW/RW count as attack,
DM/CM as midfield, LB/CB/RB as defence.)

## 2. Chemistry scaling

Team chemistry is computed by the existing chemistry engine
(`lib/features/squad/chemistry.dart`): base 0–100 plus manager bonus
0–15, total capped at 115 for simulation purposes.

```
chemFactor = 0.95 + 0.10 * (totalChem / 100)     // totalChem capped at 115
effectiveATK = ATK_strength * chemFactor
effectiveMID = MID_strength * chemFactor
effectiveDEF = DEF_strength * chemFactor
```

Chem 100 -> x1.05, chem 0 -> x0.95, chem 115 -> x1.065.
Chemistry matters, talent still matters more.

## 3. Expected goals (neutral venue — symmetric, no home term)

```
lambda1 = 1.35 * exp( 0.045*(ATK1 - DEF2) + 0.03*(MID1 - MID2) )
lambda2 = 1.35 * exp( 0.045*(ATK2 - DEF1) + 0.03*(MID2 - MID1) )
clamp lambda to [0.15, 4.2]
```

- 1.35 = league-average goals per team
- 10-point ATK/DEF gap multiplies xG by ~1.57
- 10-point MID gap multiplies xG by ~1.35

## 4. Goals — Poisson sampling

Goals for each team are sampled independently from Poisson(lambda),
using an integer PRNG (mulberry32) seeded per match
(hash of room seed + match id, fixed in the stored match row).

Properties: evenly matched teams (lambda ~1.4) mostly draw 1–1 / win by
1; a team better by ~10 points wins in 90 minutes ~65–70% of the time.
Upsets happen naturally; the better team usually wins.

## 5. Draw resolution — extra time, then penalties

1. If level after 90 minutes: extra time in 5-minute chunks.
   Per chunk, each team scores with probability based on
   lambda * (5/90) approximated as a Bernoulli/Poisson step.
   First goal wins ("golden goal"). Maximum 30 minutes.
2. If still level: penalty shootout.
   - 5 kicks per team, alternating.
   - Conversion base 72%, adjusted by taker's shooting
     (e.g. +/- up to 8 points scaled from shooting 50–99).
   - Sudden death rounds until a winner is decided.

## 6. Scorer, assist, events

- Scorer for each goal: weighted by shooting*0.5 + dribbling*0.3 + pace*0.2
  over the scoring team's XI (forwards dominate, GK ~never).
- Assist (70% of goals): weighted by passing/dribbling among the other X,
  favouring midfielders and wide players.
- Goal minutes: weighted toward late game (intensity rises after 60').
- Non-goal events (misses, saves, cards) are generated for the commentary
  feed from the same seeded RNG without affecting the score:
  chance count ~ Poisson(lambda * 2.5) per team, minutes uniform.

## 7. Per-player match ratings

- Base 6.0
- Goal: +1.2 each (hat-trick bonus inside the same cap by minutes played)
- Assist: +0.7 each
- Win: +0.4; draw in a won-by-shootout match: +0.1
- Clean sheet: GK/DEF +0.8
- Conceded: GK/DEF -0.3 per goal conceded
- Clamp to [2.0, 10.0]
- Man of the Match = highest rating on the winning team

## 8. Bracket

- Seeded by draft order (pick 1 = seed 1).
- Standard single-elimination bracket for the next power of two >= players
  (2v3-style pairings from seeding order).
- Byes = bracketSize - playerCount, awarded to the top seeds.
  E.g. 3 players: seed 1 byes into the final, seeds 2v3 play the semi-final.
  5 players: seeds 1–3 bye into round 2.
- A round's matches are all simulated, then the next round is paired
  from the winners (reseeded by original bracket position).

## 9. Server authority (non-negotiable)

- Simulation runs **once**, in the Supabase Edge Function
  (`simulate-match`), and the result is stored in `matches`
  with `result_json` + `result_hash` (sha256 of canonical JSON).
- Insert is `ON CONFLICT DO NOTHING` on match id: concurrent triggers
  from many clients produce exactly one result. Clients only read.
- Inputs snapshotted at resolve time: both locked XIs (xi_selection,
  falling back to drafted formation picks), manager ids, formation,
  chemistry inputs, match seed, engine version.
- Integer PRNG (mulberry32) + integer per-mille weights in the engine;
  the TS engine is the single implementation. Shared test vectors
  (`sim_vectors.json`) guard against silent changes.
- `verify_match(match_id)` recomputes from stored inputs and compares
  hashes — any historical result can be replayed and proven.

## 10. Worked example (demo teams, neutral venue)

DemoHost: ATK ~86, MID ~85, DEF ~84, chem 61 + manager 6 = 67
DemoGuest: ATK ~88, MID ~86, DEF ~84, chem ~40, no manager

```
lambdaHost  = 1.35 * exp(0.045*(86-84) + 0.03*(85-86)) = 1.35 * exp(0.06)  ≈ 1.43
lambdaGuest = 1.35 * exp(0.045*(88-84) + 0.03*(86-85)) = 1.35 * exp(0.21)  ≈ 1.66
```

(with chemistry scaling applied to the strengths first in the real engine)
Expected: a coin-flip game, most likely 1–1, 2–1 either way, or a 1-goal win.

## 11. Verification plan

- Pure engine unit tests (Deno/Node): lambda clamping, Poisson sampler
  distribution sanity (seeded, deterministic), shootout termination,
  golden-goal path, scorer weighting excludes GK at sane rates.
- Shared `sim_vectors.json`: fixed inputs -> expected strengths/lambdas
  (scores asserted in the E2E script, not golden-matched to RNG stream
  details beyond the pinned engine version).
- Live E2E script after deploy: 2-player tournament forced through
  draw -> extra time -> penalties; 3-player tournament checks the bye;
  replay verification (`verify_match`) returns true for every match.
