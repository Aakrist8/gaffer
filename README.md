# Gaffer

Draft an all-time XI with friends, simulate the tournament, and back it up
with real predictions.

Flutter client for web, Android and Windows, backed by Supabase.

## Setup

1. Create a Supabase project.
2. Enable **Authentication → Providers → Anonymous sign-ins**.
3. Copy the Project URL and the **publishable** key.
4. Create `dart_defines.json` from the example:

```powershell
Copy-Item dart_defines.example.json dart_defines.json
```

```json
{
  "SUPABASE_URL": "https://<project-ref>.supabase.co",
  "SUPABASE_ANON_KEY": "sb_publishable_..."
}
```

`dart_defines.json` is gitignored. Never put the `service_role` / secret key
in a client build.

## Run

```powershell
flutter run -d chrome --dart-define-from-file=dart_defines.json
```

Or use the VS Code launch configurations in `.vscode/launch.json`.

Without dart-defines the app boots into a setup screen instead of failing.

## Verify

```powershell
flutter analyze
flutter test
flutter build web --release --dart-define-from-file=dart_defines.json
```

## Layout

```
lib/
  app/            theme, router, responsive shell, shared widgets
  core/           config and Supabase bootstrap
  features/
    auth/         anonymous session gate
    play/         draft entry (rooms land in Session 2)
    predict/      match + value prediction (Phase 6)
    players/      club/player pool browser
    rooms/        join-by-code deep links
    profile/      guest identity and diagnostics
```

## Architecture rules

These are non-negotiable and are checked in review:

- **Server is the referee.** Wheel spins and picks run as Postgres RPCs that
  validate turn ownership, deadline and player legality.
- **Simulation runs server-side**, once, and is stored. Clients read results;
  they never compute an official score.
- **Integer-only simulation math** with a named PRNG, so results are
  reproducible and auditable via a stored `result_hash`.
- **No third-party crests or player photographs.** Original badges only.
- **No betting language or odds.** This is a game, not a tipster.

## Status

- [x] Session 1 — scaffold, theme (Pitch Black / Graphite / Electric Lime /
      Off White / Concrete / Steel), responsive shell, guest auth,
      deep-link stub
- [x] Phase 1 (early) — 8-club pool (138 players), player cards, tactical
      pitch preview; ratings derived from six attributes
- [x] Session 2 — online rooms and lobby (migration 0001 + seed applied in
      Supabase; create/join/ready/start-draft verified end-to-end via API)
- [x] Session 3 — draft engine (order wheel reveal, club roulette + reroll,
      validated picks, snake order, 45s timer with auto-pick; verified
      end-to-end against the live DB by `tools/verify_draft_e2e.mjs` —
      full 22-pick draft incl. real timeout auto-pick)
- [x] Session 4 — chemistry (0–3/player, 0–100 team), live link lines on
      draft + squad pitches, manager bonus up to +15 (total can exceed
      100). Migration 0003 applied & verified (leagues backfilled,
      `set_manager` round-trip tested).
- [x] Pool expansion (187) + 15-man manager phase (migrations 0004/0005
      applied; full 30-pick draft + XI locks + tournament start verified
      end-to-end)
- [x] Session 5 — tournament bracket + server-side simulation (built per
      `SIMULATION_FORMULA.md`; migration 0006 + `simulate-match` Edge
      Function deployed; 3-player E2E verified: bye -> semi (pens) ->
      final -> champion + hash verify)
- [x] Session 5b — live matches (SQL tick engine in
      `0007_live_matches.sql` + 11v11 watch screen built; applied; live E2E + browser demo verified)
- [ ] Session 6 — match predictor and transfer value estimator
