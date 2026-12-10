# Achievement Tracker Wave 2 — PRODUCTION Run Report (2026-12-10)

Nathan's Go: 2026-12-10 ~13:27 PT, after the clone rehearsal passed
(REPORT.md in this folder) and his rulings landed (~13:25 PT):
- **J1: Lifesaver HELD** — not activated (see the migration amendment).
- J2 as built (dropped players don't earn boss_slayer).
- J3 as built (last_one_standing needs >= 2 participants).
- J6 as built (a boss removed from the tracker counts as down).

Production: lstaouwvgalwceswnwvi. SQL ran via the production
Management-API helper (2026-12-08-prod-run/prod_mgmt.py). Evidence:
prod-run/ in this folder (pre_state.json, migration_result.json,
post_state.json, post_checks.json, smoke_rpc_guard.out.json,
backup/ = pre-patch app.js + index.html).

## Step 1 — Pre-flight: PASS

- Production pre-state identical to the rehearsal's assumptions
  (fresh probe, not the rehearsal snapshot): 22 definitions /
  14 active; all 7 wave-2 definitions inactive with the seeded rule
  shapes; rolls columns have NO `natural`; combatants columns have
  NO `is_boss`; record_combat_outcome count 0; no wave-2 triggers;
  RLS on for rolls and combatants; counts rolls 433, events 16,
  awards 19, campaigns 5, characters 6, combatants 0, users 3,
  parties 4.
- No other build mid-upload (no upload process running; tree at
  v414, styles.css?v=256).

## Step 2 — Migration chunk 2 on production: PASS

- The migration file was amended BEFORE the run, per J1: 'lifesaver'
  removed from the §7 activation set, the §7 post-check now expects
  20 active and additionally asserts lifesaver stays inactive, and a
  header comment cites Nathan's 2026-12-10 ruling (no healing /
  revival attribution tracking yet — anyone can revive with a potion
  or a hand up — so Lifesaver credit can't be assigned fairly; the
  §4 heal trigger still ships and records events, the inactive
  definition never awards, and those events must NOT be
  retroactively rechecked for lifesaver later). The file's status
  header now records the approval and this run.
- Apply returned [] (success; an in-file post-check failure would
  have rolled the whole transaction back).
- Post-state verified by fresh probes:
  - Registry: 22 total / **20 active**. Active keys are exactly the
    14 wave-1 keys + natural_20, natural_1, boss_slayer,
    flawless_victory, back_from_the_brink, last_one_standing.
    Inactive keys are exactly [a_story_worth_playing, lifesaver].
  - rolls."natural" present (+ rolls_natural_range constraint);
    combatants.is_boss present.
  - record_combat_outcome: exactly 1 overload; ACL
    {postgres=X, authenticated=X} — no anon/public EXECUTE,
    matching the clone rehearsal.
  - Triggers live: achievements_roll (rolls), achievements_heal
    (character_changes), achievements_death_save (characters).
  - validate_achievement_definitions() runs clean.
  - RLS still enabled on rolls and combatants.
  - No data disturbance: events still 16, awards still 19,
    wave-2 awards 0.

## Step 3 — App deploy (v415): IN REPO, PAGES NOT YET SERVING

- The two rehearsal patches were applied to the current v414 tree:
  dry-run clean, applied clean, and the patched app.js / index.html
  are **byte-identical** to the clone-rehearsed staged copies
  (md5 app.js 97e62f4e596f4a3f659d58e1a41c734b, index.html
  b7121b460e8e7d91190a6f5b6d51e308). `node --check` passes;
  wave-2 markers present (naturalForRoll / recordCombatOutcome,
  combatant-boss checkbox).
- Version bumped to app.js?v=415 (styles.css unchanged at v=256);
  v415 entry added at the top of version-log.md (it records the
  Lifesaver hold).
- Upload: upload_hub.py was cut by its 280s wrapper mid-walk (the
  usual pattern), but all three changed root files were verified in
  the repo by git blob SHA, identical to local:
  app.js 0812f32e671e0bab6073366512ffb73d69681881,
  index.html bdd22bbb5186f5f0dd60111af1449fbc6fa21498,
  version-log.md dd68255b9cccc8761f8aa1311f318057edb8d6a7.
- **GitHub Pages is the blocker, same failure mode as v413 earlier
  today:** the build triggered by the upload sat in "building" with
  a frozen timestamp from 21:31:04Z and then ERRORED at 21:42:12Z.
  A fresh build was requested through the Pages API (queued
  21:43:09Z); as of this report it is still in "building" with its
  timestamp frozen at 21:43:09Z, and the live site still serves
  **v414** (live index reads app.js?v=414; live app.js md5 is the
  v414 file 2d559802888d0d4b5cce9a71966f65bb, 0 wave-2 markers).
  So: v415 is NOT live yet. Nothing is wrong with the files — this
  is GitHub's side. When the build clears, Nathan will get the
  new-version pop-up as usual; if it stays stuck, the v413 remedy
  (a small no-change commit to trigger a fresh build, his approval)
  is the known fix.
- Fail-safe note: until v415 serves, the v414 app writes rolls
  without `natural` (NULL), which the new roll trigger ignores by
  design, and never calls record_combat_outcome. The database half
  being live ahead of the app breaks nothing.

## Step 4 — Production smoke checks: PASS (state + no-regression)

- No fake rolls/battles were manufactured on real campaigns (per
  the run order; the clone rehearsal already proved the mechanics
  end-to-end).
- record_combat_outcome authority guard probed live: called from a
  no-identity context it raises 'record_combat_outcome requires a
  signed-in caller.' before reading or writing anything — zero
  state change (counts re-verified after: 20 active, wave-2
  awards 0).
- Wave 1 no-regression: the 14 wave-1 keys are all still active
  (exact list verified), the definition validator passes, and
  pre-existing events/awards counts are untouched (16 / 19).

## Deviations from the rehearsal

1. Lifesaver activation removed (Nathan's J1 ruling) — registry
   lands at 20 active instead of the rehearsed 21. Intended.
2. GitHub Pages build errored/stuck — v415 not yet serving (see
   Step 3). Everything else matched the rehearsal exactly.

## Nathan's device re-check (once the v415 pop-up lands)

1. Roll a d20 in a campaign (dice roller): a natural 20 or natural 1
   should now count toward the Natural 20 / Natural 1 badges on the
   roller character's profile (remember: no backfill — only rolls
   from v415 onward carry a natural).
2. Battle tracker → add a combatant: the form should show the Boss
   checkbox; check it and the combatant card should carry a "Boss"
   tag.
3. Run a battle to the end and hit Clear Battle: nothing should
   break, and if a flagged boss fell with survivors standing, the
   survivors' profiles should show Boss Slayer (plus Flawless
   Victory / Last One Standing when their conditions were met).

## Overall

Database half: **LIVE and verified** (20 active badges, all wave-2
plumbing in place, Lifesaver held as ruled). App half: **built,
verified, in the repo — waiting on GitHub Pages**, which errored
once and is stuck on the retry as of this report.
