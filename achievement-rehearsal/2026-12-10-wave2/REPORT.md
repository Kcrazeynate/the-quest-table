# Achievement Tracker Wave 2 — CLONE Rehearsal Report (2026-12-10)

Nathan directed the start 2026-12-10 ~13:10 PT ("Let's start working on
the phase two achievements"). This pass is clone-only: **production was
not touched** (verified at the end: still 14 active definitions, no
`rolls.natural`, no `combatants.is_boss`, no `record_combat_outcome`,
0 wave-2 awards). Clone: yenjnwgshqattyxbsnra. Evidence: `probe/`,
`tests/` in this folder; app changes staged in `app-staging/` with
patches at `app.js.wave2.patch` / `index.html.wave2.patch`.

## Step 0 — Scope verification (production, read-only): PASS

- Registry exactly as the design says: 22 definitions, 14 active;
  wave 2's 7 inactive with the seeded rule shapes the evaluator
  expects —
  `natural_20`/`natural_1`: first_event on `roll`, payload_filter
  `{"natural": 20}` / `{"natural": 1}`;
  `boss_slayer`: event_flag on `combat_ended`, flag `boss_defeated`;
  `flawless_victory`: event_flag on `combat_ended`, flag `flawless`;
  `last_one_standing`: event_flag on `combat_ended`, flag
  `last_one_standing`;
  `lifesaver`: event_flag on `heal`, flag `target_was_down`;
  `back_from_the_brink`: event_flag on `death_save`, flag
  `stabilized`.
- Production has no `rolls.natural`, no `combatants.is_boss`, no
  `record_combat_outcome`, no wave-2 triggers. The evaluator needs no
  changes: all 7 rule shapes were implemented in wave 1.

## Clone drift check

Schema parity with production on **every** surface wave 2 touches
(definitions, columns, triggers, RLS — probe files in `probe/`).
Data differs (the clone still holds wave-1 rehearsal residue: 105
campaigns / 598 events / 180 awards vs production's 5 / 16 / 19).
A full re-copy was judged unnecessary: all rehearsal assertions are
scoped to fresh fixture ids, so residue cannot contaminate them.
Fixtures: 3 disposable users (DM + players A/B), one table, one
campaign, two characters (`tests/fixture.sql`).

## Step 1 — Migration chunk 2 on the clone: PASS

File: `migrations/achievement-tracker-wave2-chunk2.sql`
(one transaction, idempotent).

- §1 `rolls."natural"` integer + range check 1–20. **No backfill**
  (design forbids un-mixing naturals from historical totals).
  Note: the column name must be quoted in DDL — unquoted `natural`
  is a syntax error in ADD COLUMN; first clone attempt caught this,
  fixed, re-ran clean.
- §2 `combatants.is_boss boolean not null default false`.
- §3 `achievements_roll` trigger (rolls insert → `roll` event;
  attribution via campaign → party → character by player key;
  unattributed rolls record nothing).
- §4 `achievements_heal` trigger (character_changes kind `hp`,
  hp_from/hp_to from the change row's meta; `source='battle'`
  write-backs excluded).
- §5 `achievements_death_save` trigger (characters update of the
  death-save columns; fires on the transition into 3 successes with
  ≥ 1 failure — the LOCKED brink rule).
- §6 `record_combat_outcome` RPC: DM/admin-only (party/campaign DM
  check), resolves reported character ids against the campaign's
  table (owned, non-companion, seated only), applies the anti-farm
  gates server-side, records one `combat_ended` event per surviving
  player character with the three precomputed flags. EXECUTE granted
  to authenticated only (ACL verified: `{postgres, authenticated}`).
- §7 Activates the 7 definitions; post-checks assert 22 total /
  21 active, `a_story_worth_playing` still deferred, registry
  validator passes, RLS still on for `rolls` and `combatants`
  (today's snapshots lesson — no new tables are created, and the two
  extended tables are asserted).
- **Idempotency: chunk applied twice; second run clean, state
  unchanged (21 active, columns present once).**

## Step 2 — Functional tests on the clone: ALL PASS

`tests/test1_events.sql` (assertion block; reaching the final select
means every assertion held):

- **natural_20**: roll with natural 20 → `roll` event + award (A).
- **natural_1**: roll with natural 1 → award (B).
- Null-natural roll → no event. Roll by unmatched key ("Someone")
  with natural 20 → no event. Natural 7 → event recorded, no award.
  Exactly 3 roll events for the fixture campaign.
- **lifesaver**: real path — DM drives char B 12→0 then heals 0→6
  through `apply_character_change`: heal event with
  `target_was_down=true`, lifesaver awarded (to the DM account —
  see J1). A second heal 6→10 records `target_was_down=false`, no
  new award. A synthetic `source='battle'` change row 0→5 emits
  **no** heal event (write-back exclusion works).
- **back_from_the_brink**: death-save dots 1 failure then successes
  1→2→3 → one `death_save` event (`stabilized=true`) + award.
  Negative: 3 successes with 0 failures → no event.
- **Wave-1 regression**: fixture character creation awarded
  `first_character` to both players; a `slot` change row awarded
  `first_spell`; `recheck_achievements` runs as a signed-in user.

`tests/test2_combat.sql` (all assertions held):

- **Battle 1** (boss at 0 HP, one enemy, A standing at 15 HP, B down
  at 0): exactly **one** `combat_ended` event (survivor A only) with
  payload `boss_defeated=true, flawless=false,
  last_one_standing=true`; A awarded **boss_slayer** +
  **last_one_standing**; dropped B awarded neither.
- **Idempotency**: the same battle key called again records 0 new
  events.
- **Battle 2** (boss alive at 30 HP, app claims `boss_defeated=true`,
  nobody dropped, both survive): RPC **overrides** boss_defeated to
  false in both events; `flawless=true`; **flawless_victory**
  awarded to both A and B; no boss_slayer.
- **Battle 3** (solo participant): payload `flawless=false,
  last_one_standing=false` — both size gates hold.
- **Negative**: a non-DM player calling `record_combat_outcome` is
  rejected.

Final fixture award snapshot — A: natural_20, back_from_the_brink,
boss_slayer, flawless_victory, last_one_standing (+ first_character,
first_spell); B: natural_1, flawless_victory (+ first_character);
DM: lifesaver. **All 7 wave-2 badges proven end-to-end.**

## Step 3 — App changes (STAGED, not applied to the tree)

The profile view/edit build (v414) was editing app.js / index.html
concurrently, so wave-2 app changes were built on a snapshot in
`app-staging/` and delivered as patches
(`app.js.wave2.patch`, `index.html.wave2.patch`). Verified: patches
apply cleanly onto the current tree files, the patched result is
byte-identical to the staged copies, and `node --check` passes.

App diff (design build-order step 5, nothing more):
1. `saveRoll` gains a `natural` argument, computed by a new
   `naturalForRoll(die, count, mode, dice)` helper at both roll
   paths (3D physics and 2D fallback): kept die for a single d20
   and for advantage/disadvantage; null for non-d20 and multi-dice
   rolls. Helper unit-tested: **11/11 cases pass**.
2. Combatant form gains the **Boss checkbox** (Decision 8);
   `addCombatant` saves `is_boss` and resets the box; the combatant
   card shows a "Boss" tag when set.
3. Battle tracking + outcome call: an in-memory per-battle tracker
   (participants, last-seen HP, anyone-dropped, bosses seen/down,
   battle key = earliest combatant `created_at`) is maintained from
   `loadCombatants`; `recordCombatOutcome()` runs at both battle-end
   paths — Clear Battle (after HP write-back, before the delete) and
   removing the last fighter — and never blocks the clear.
4. The optional "Achievement earned!" toast was **left out**: the
   RPC returns awards, but surfacing them would ride the DM-animation
   system or an interrupting alert; neither is trivial. The badge
   grid/scorecard already show earnings on next profile load.

## Judgement calls flagged for Nathan

- **J1 — Lifesaver credits the account that applied the HP change.**
  The app records no "healed by" character, and HP edits are DM-only,
  so in practice the DM's account earns Lifesaver when they apply a
  heal that lifts someone from 0 HP. Alternatives: hold the badge
  until a healer-attribution exists, or credit via the DM preset
  flow. Built as J1 so the path is real and rehearsed; the badge's
  meaning should get Nathan's ruling before production.
- **J2 — Dropped players don't earn boss_slayer** (design's literal
  "one event per surviving player character"). Flawless is
  unaffected (it needs nobody dropped, so all participants are
  survivors when it can fire).
- **J3 — last_one_standing also requires ≥ 2 participants**
  (mirrors the locked flawless gate; a one-character fight can't
  farm it).
- **J4 — boss_defeated is app-reported, server-checked.** The RPC
  overrides it to false if a flagged boss is still standing at call
  time; a boss killed and already removed from the tracker is
  trusted from the app's report.
- **J5 — combat_ended payload stores survivors as user ids**
  (design example showed names; the evaluator reads only the
  precomputed flags, and ids are the auditable form).
- **J6 (app) — A boss removed from the tracker counts as down.**
  The tracker removes dead enemies, so absence is the common death
  signal; a boss the DM removes by hand while it still stands is
  indistinguishable client-side. The alternative (boss must be seen
  at 0 HP) would miss most real boss kills, because the killing
  blow and the removal land in the same tracker update.
- **J7 (app) — "Tracked intact" heuristic.** A battle counts as
  tracked-from-the-start only if this device saw it begin while it
  looked brand new (round 1, everyone at full HP). Otherwise
  anyone_dropped fails closed and Flawless Victory cannot award —
  per the design's reload rule.

## What remains before production

1. Nathan's rulings on J1 (especially), J2, J3, J6, J7.
2. Nathan's Go.
3. Production run, mirroring wave 1: run chunk 2 on production
   (SQL editor or the production Management helper, as he directs),
   verify post-state (21 active, columns, ACL, triggers), apply the
   two patches to the then-current tree app.js / index.html, bump +
   version-log, upload, live-verify, and Nathan's phone/PC check
   (roll a nat 20, run a boss fight to Clear Battle, check the
   profile badges).
