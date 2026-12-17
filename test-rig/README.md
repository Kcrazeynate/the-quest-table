# The Quest Table — Standing Test Rig

A permanent, seeded test fixture on the **clone** (Supabase project
`yenjnwgshqattyxbsnra`, quest-table-clone) so a full-site pass takes
minutes instead of being rebuilt for every build. **The rig never
touches production** — the site copy it serves points at the clone, the
driver records (and fails on) any request to the production host, and
every fixture name is fictional and prefixed `TEST RIG`.

Built 2026-12-17 on Nathan's go. The first full run drove the
2026-12-17 whole-site sweep (`~/workspace/dnd-hub/sweep-2026-12-17/`).

## What's in the fixture

Four clone-only test accounts (password for all: `TestRig-2026!`):

| Account | Role |
| --- | --- |
| `rig-dm@test.local` | DM / table owner / campaign host (has the clone AI key connected) |
| `rig-p1@test.local` | Player 1 (Rigwald, Rigbot, Rigvault) |
| `rig-p2@test.local` | Player 2 (Rigella, Rigbota, Rigexit) |
| `rig-pend@test.local` | Pending-approval joiner (Pendina) |

Three tables, five campaigns, all in a rich mid-game state:

- **TEST RIG — Main Table / Main Campaign** (AI DM off): characters at
  levels 5/3/3 (one 100 XP short of a level-up), a companion NPC, a
  pending-approval character, a battle mid-flight (round 2), a world
  map with markers, revealed fog around the party, and the party ★ at
  Rigford, music state, board posts, quests (Active + Done), log
  entries, NPCs (one met, one not), seeded dice rolls.
- **TEST RIG — AI Table / AI Campaign** (AI DM on, books on): a saved
  story framework and a seeded Campaign State, two seated players.
- **TEST RIG — Starter Campaign** (on the Main Table): a
  starter-started campaign (`delian-tomb`) with a generated-framework
  snapshot and Campaign State.
- **TEST RIG — Ended Campaign**: `completed_at` set — its card must
  offer no Leave button.
- **TEST RIG — Exit Table / Exit Campaign**: Player 2's *only*
  character lives here, for the full-exit leave + friend-rejoin flow.

Plus: Discord settings on the Main Table pointing at the clone's
`discord-mock` function (test sends land in `discord_mock_inbox`,
never in a live channel), a fake push subscription ("Rig Phone
(test)") in the DM's notification devices, friendships between the
accounts, and earned achievements for the DM and Player 1.

The DM's AI connection uses a clone-vault secret copied *inside SQL*
from the clone's existing rehearsal key, named the way the app names
its own secrets (`ai-key-<user id>`). No key value ever leaves the
database.

## Run the walk

```bash
bash ~/workspace/dnd-hub/test-rig/run_walk.sh
```

That one command:

1. builds the rig site from the current workspace tree with clone
   config (`build_site.py` → `test-rig/site/`),
2. seeds/resets the fixture (`seed/seed.sql` via the clone connector),
3. runs the browser walk (`walk/run.js`) — sign-in, tables, ended-card
   rule, characters + sheet edit, pending approval, the help panel, a
   log-driven level-up with owed choices, dice (flat + 3D), the battle
   tracker (advance/end/start), the map (★, markers, fog), music
   (play/pause/skip vote), a board post, a log entry that moves the
   party ★, quest delete + notification-device remove (trash-can
   confirms), Discord test send, achievements, AI Chat, a full AI DM
   collect-and-resolve turn, Campaign State, a live starter start, a
   custom campaign create, a character create, the full-exit leave +
   friend rejoin, and the pending joiner's own sign-in — printing
   PASS/FAIL per feature with evidence, timed,
4. runs the post-walk database assertions (`seed/verify.sql`),
5. reseeds, leaving the rig in its known state.

`bash run_walk.sh --keep` skips the final reseed so a failure can be
inspected in place. Walk output: `logs/walk-out.txt`,
`walk/results.json`, screenshots in `walk/shots/`.

## Reset the rig

```bash
python3 ~/workspace/custom-connectors/custom.supabase-clone/bin/mgmt.py \
  query ~/workspace/dnd-hub/test-rig/seed/seed.sql
```

The seed is idempotent: it deletes the whole rig block (ID prefix
`71570000-…`), anything named `TEST RIG%` (including tables/campaigns
the walk created through the UI), and the rig users' stray rows, then
re-inserts the fixture. The old per-build "cleanup to zero" rule does
**not** apply to the rig itself — the rig is persistent by design; it
applies to everything outside the rig.

## Notes and limits

- The clone's `gemini-ai` Edge Function is whatever version was last
  deployed to the clone (v9 at rig creation, vs production v11). AI
  checks therefore prove the flow against the clone function; a
  production-function change still needs its clone deploy before the
  walk can see it.
- Headless Chromium is not an iPhone: iOS-only behaviour (audio
  sessions, home-screen app chrome) still ends with Nathan's phone.
- Music bytes come from the local `assets/music/` files via driver
  interception, because the R2 bucket's CORS only allows the
  production origin — the true buffer-player path runs against the
  true files.
