# Auto-Animation + Victory/Defeat — PRODUCTION RUN (2026-12-10)

Nathan's Go: 2026-12-10 ~19:48 PT ("Go — run both production runs,
auto-anim first"). Executed 2026-12-11 ~03:48–04:05Z. **Verdict: PASS.**

## Pre-state (production, captured before Step 1)
22 definitions / 20 active; 18 achievement events; 21 awards (up from
the rehearsal-time 16/19 — live play since, Gnomengarde completion);
0 `source='auto'` rows; no synth trigger; no terminal columns; no
`fire_battle_terminal_once`; `fire_dm_preset` without defeat.
Live app v419 (md5 dfd19ae9…), tree clean.

## Step 1 — Migration `migrations/auto-animation-synth-victory.sql`
Applied via the Management-API helper. Result `[]` (clean DDL).
Post-checks — **ALL PASS**:
- Trigger `characters_synth_change_log` present (1).
- `battle_state` has `terminal_battle_key` + `terminal_result`.
- `fire_battle_terminal_once` exists.
- `fire_dm_preset` body contains the defeat case.
- Definitions still **22 total / 20 active**; events 18, awards 21 —
  unchanged by the chunk.

## Step 2 — App deploy (v420)
Staged `app-staging/app.js` copied to the tree byte-identical
(md5 9596cd75…), index bumped to `app.js?v=420`, version-log entry
added, uploaded via `upload_hub.py`. The three changed files verified
in the repo by blob SHA (app.js 9cc540ad…, index.html b3acf087…,
version-log.md 77ddecbe…). **Live-verified:** the live index serves
`app.js?v=420` and the live app.js md5 matches the staged file
byte-for-byte. (The uploader's full-tree walk was still crawling
unchanged files — GitHub API slow today — after all changed files
were confirmed in-repo and live; it was stopped so Run 2 could
proceed. No changed file was left behind.)

## Step 3 — Smoke (no manufactured data)
- Authority probe: `fire_battle_terminal_once` called through the
  REST API with a non-DM context and a nonexistent battle key →
  rejected (permission denied), **zero** dm_events written
  (count 105 before and after), `source='auto'` rows still 0.
- No fake character changes were created on any real campaign.

## Nathan's device re-check (owed)
DM panel shows a **Defeat!** button; test battle — drop the last
enemy → Victory! plays table-wide unprompted; Clear Battle → no
second Victory!; the next worker-applied XP award animates on open
screens.
