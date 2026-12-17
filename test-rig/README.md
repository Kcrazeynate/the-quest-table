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

Three tables became four (a Starter Table was added in the run-2
calibration so the DM holds no character on the Main Table and
auto-derives DM mode there), five campaigns, all in a rich mid-game
state:

- **TEST RIG — Main Table / Main Campaign** (AI DM off): characters at
  levels 5/3/3 (one 100 XP short of a level-up), a companion NPC, a
  pending-approval character, a battle mid-flight (round 2), a world
  map with markers, revealed fog around the party, and the party ★ at
  Rigford, music state, board posts, quests (Active + Done), log
  entries, NPCs (one met, one not), seeded dice rolls.
- **TEST RIG — AI Table / AI Campaign** (AI DM on, books on): a saved
  story framework and a seeded Campaign State, two seated players.
- **TEST RIG — Starter Campaign** (on its own Starter Table, where
  the DM plays Rigstart): a starter-started campaign (`delian-tomb`)
  with a generated-framework snapshot and Campaign State. This table
  also exercises the role flip (auto-mode is Player where the DM has
  a character; the Settings test override flips it).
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

## Calibration notes (2026-12-17, from the sweep runs)

The walk was calibrated over ten runs on sweep day. What a future
run should know:

- **The walk's biggest enemy is clone latency variance, not the
  site.** The campaigns tab renders its list only at the end of a
  long async chain (board listing over the clone's ~108 leftover
  rehearsal campaigns, Discord, AI DM section, parties), and tab
  re-clicks restart that chain. The walk therefore polls DOM state
  with long budgets and treats tab opens as idempotent. Full runs
  ranged 24/90 → 59/90 on the *same code* purely on clone speed;
  judge a run by which checks failed, not the raw score, and re-run
  a failed cluster before believing it.
- **Verified end-to-end at least once across the runs** (UI or the
  post-walk DB assertions): sign-in for all four accounts, the
  campaign list + ended-card no-Leave rule (item 105), item 124's
  card behaviour, the party list and sheets, the log location write
  moving the party ★ (DB-proven in three separate runs), a fresh
  dice roll recorded, the friend-invite rejoin restoring Exit Table
  membership (DB-proven in four runs), music play, the map grid /
  markers / fog, the battle tracker's seeded round, the quest list.
- **Known environment limits (not site defects):**
  - The clone function's *framework generation* model call fails
    with "Gemini returned an error" (proven by direct API calls:
    the same key answers AI Chat; the generation call does not).
    The walk's live starter-start therefore starts the campaign but
    cannot prove framework generation on the clone. Production
    Phase 3 was rehearsal-proven separately at launch.
  - The clone `gemini-ai` deploy endpoint returned HTTP 201 without
    bumping the function version when a re-deploy was attempted on
    sweep day; the deployed clone function does answer Phase 3
    actions (`starter_framework` included), so treat the clone
    function as "a Phase 3 build, exact build unknown."
  - 3D dice cannot start in headless Chromium (no WebGL); the app
    shows its honest fallback line, which the walk records.
  - The DM's pending-approval list resisted automated navigation:
    approvals render only via the player campaign view's party
    loader, and the DM-view entry path could not be driven reliably
    headlessly. The approval *data* path is asserted in
    `seed/verify.sql` whenever a run does land the click; a human
    (or Nathan's phone) remains the reliable check for this surface.
- The walk answers the "Your character for this campaign" prompt
  with **Not yet** after every sign-in and campaign switch (the
  prompt suspends startup until answered), and dismisses the
  update notice, which fires on the rig because styles-only
  releases leave `version.json` ahead of the `app.js?v=` stamp
  (see the sweep report, Lens 1 finding 1).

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
