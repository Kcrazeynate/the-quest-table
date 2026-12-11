# Auto-Animation Completion — CLONE Rehearsal Report (2026-12-10)

Nathan's rulings 2026-12-10 ~19:30 PT on the two investigated items.
This pass is clone-only: **production was not touched** (verified
before and after — see §5). Clone: yenjnwgshqattyxbsnra. Evidence:
`probe/`, `tests/` in this folder; app changes staged in
`app-staging/` (full `app.js` + `app.js.auto-anim.patch`).

**Verdict: rehearsal PASSED.** Every fixture passes, twice in a row
(full sequence re-run end-to-end). The only remaining gate is
Nathan's Go for the production run (§4).

---

## 1. What was built

### Migration — `migrations/auto-animation-synth-victory.sql`
One transaction, idempotent (applied twice on the clone; second run
clean, state unchanged). Three parts:

**Item 1 — `synth_character_change_log` (Fix B).** An AFTER UPDATE
trigger on `characters` that synthesises the `character_changes` row
`apply_character_change` would have written, when ALL of these hold:
`auth.uid() IS NULL` (server-side writer — the same trust line
`block_character_stat_change` already draws), neither
`app.character_change` nor `app.slot_change` nor
`app.stabilize_change` is `'1'` in the transaction, the
`app.suppress_change_synth` opt-out is not set, the character is
seated (party not null), and the field actually changed. One row per
changed field among **hp / xp / gold / level** (v1 scope), with
`source = 'auto'`, `amount` = signed delta (level: the NEW level,
the RPC convention), `meta` = from/to + `revision`, `campaign_id` =
the table's active campaign (party_id only when no campaign —
mirroring the RPC exactly, which is what makes synthesised rows
undoable through `undo_character_change`), and a neutral generated
detail (`XP 711 -> 801 (auto)`).

**Item 2a — terminal marker.** `battle_state` gains
`terminal_battle_key` + `terminal_result`. One marker per battle,
shared by both results: first terminal state wins.

**Item 2b — `fire_dm_preset` gains `'defeat'`** (text `Defeat!`,
effect `down`). The function body is the production body plus the
one new case. **Effect pick: `down`.** Defeat means the whole party
is down, and `down` is the preset set's somber, longer moment (it
sits in the 6-second class with its own Downed sound); `damage` is a
momentary hit flash, wrong weight for losing a fight. The harness
and SQL fixtures both assert effect `down` end to end.

**Item 2c — `fire_battle_terminal_once(campaign, battle_key,
result, enemies_seen, party_down_seen)`.** DM-gated
(`is_campaign_dm`, same as `fire_dm_preset`). Locks (or creates) the
campaign's `battle_state` row; returns NULL if the marker already
holds this battle key (either result — first wins). Otherwise it
re-verifies the live combatant rows before inserting the same
table-wide `dm_events` row the manual preset produces:
- **Victory** (Nathan's amended rule — *"Victory is victory even if
  they run away"*): no enemy stands; the battle provably had enemies
  (an enemy body on the tracker, or the client tracker's
  `enemies_seen`); at least one party combatant stands. No kill is
  required. A manual Victory! for this battle (a table-wide sparkle
  event at/after the battle key) takes the marker instead — the DM
  beat the automation to it, no second event.
- **Defeat**: an enemy stands, no party combatant stands, and the
  party is on the tracker (or was seen down). A mutual wipe
  satisfies neither and fires nothing.

### App patches — STAGED, NOT DEPLOYED (`app-staging/app.js`)
- `battleTrack` gains `enemySeen`, `partyDownSeen`, `terminalSent`;
  `battleTrackObserve` records them and ends with the new check.
- **`battleTerminalCheck()`**: only the acting DM's client asks, at
  most once per battle per client. Victory when no enemy stands and
  a party member stands; defeat when an enemy stands and the party
  is down (present, or seen down before removal). It also runs once
  inside both battle-end paths (Clear Battle, last-fighter removal)
  before `recordCombatOutcome()`, catching a DM screen that loaded
  late. Everything else — the check rides the observation loads that
  already happen on every combatant change, including hook-driven
  (REST) battles, because `loadCombatants` is how every client
  learns about them.
- `DM_PRESETS` gains `{ key: "defeat", label: "Defeat!" }` after
  Victory — the DM can send by hand what the system sends itself.
- `node --check` clean; the diff is 111 lines.

## 2. Rehearsal results (clone, per fixture)

### Item 1 — SQL (`tests/test1`, `test2`, `test2b`)
| # | Fixture | Result |
|---|---------|--------|
| 1 | Worker XP PATCH 711→801 (null uid) → exactly one row: kind xp, amount +90, source `auto`, meta xp_from/to, campaign = active campaign, detail `XP 711 -> 801 (auto)` | **PASS** |
| 2 | RPC XP (DM claims) → exactly one row, the RPC's own (`manual`); no `auto` twin | **PASS** |
| 3 | Battle write-back shape (RPC, source `battle`) → its own row only, no twin | **PASS** |
| 4 | Editor save shape (direct UPDATE, uid present) → no rows | **PASS** |
| 5 | Worker HP 21→0 → one hp row, meta `hp_to = 0` (the "is down!" contract); **zero** new heal events | **PASS** |
| 6 | Worker heal 0→7 → one hp row; **zero** heal events (both heal-trigger generations return early on null uid — production's wave-2 trigger verified by body read, clone's healing-trigger by this fixture) | **PASS** |
| 7 | Multi-field PATCH (xp +10, gold +50 in one UPDATE) → exactly two rows, one per kind, correct deltas | **PASS** |
| 8 | No-op PATCH and non-stat PATCH → no rows | **PASS** |
| 9 | Undo of a synthesised row via `undo_character_change` → value restored, row marked undone, no new row written | **PASS** |
| + | Level 2→3 → row with amount = 3 (new level), level_from/to meta | **PASS** |
| + | `app.suppress_change_synth` opt-out honoured; temp_hp-only PATCH → no row (documented v1 scope); vault character PATCH → no row | **PASS** |

### Item 2 — SQL (`tests/test4_terminal.sql`, DM claims)
| # | Fixture | Result |
|---|---------|--------|
| S1 | Mid-battle (one enemy down, one standing) → neither fires | **PASS** |
| S2 | Last enemy drops → exactly one Victory! (custom, sparkle, target null); marker set; repeat call → no second event | **PASS** |
| S3 | Manual Victory! first → automation takes the marker, adds no event | **PASS** |
| S4 | Party wipe → exactly one Defeat! (custom, `down`, target null); Victory for the same battle blocked | **PASS** |
| S5 | **All enemies removed with zero kills → Victory fires** (Nathan's rule); negative control (no enemy ever seen) → no fire | **PASS** |
| S6 | No-enemy tracker → neither fires | **PASS** |
| S7 | Enemy standing at "clear" → neither fires | **PASS** |
| S8 | First-wins isolation: Victory fired, then the field flips to a textbook wipe — re-verification alone would pass the Defeat; only the marker blocks it → no Defeat | **PASS** |
| S11 | Mutual wipe (all enemies 0, all party 0) → neither fires | **PASS** |
| S10 | Manual `fire_dm_preset('defeat')` → Defeat!/down row; bogus preset and bogus result both raise | **PASS** |
| S9 | Non-DM caller → rejected | **PASS** |

### Item 2 — client logic (`tests/client_harness.js`)
The harness extracts `battleTrackStart` / `battleTrackObserve` /
`battleTerminalCheck` **verbatim** from the staged app.js and drives
them against stubs, with `db.rpc` mirrored faithfully from the SQL
(marker + re-verification). **17/17 PASS**: mid-battle silence; one
enemy down ≠ victory; last enemy down → one victory ask; re-observe
asks nothing (client flag); reload asks again and the server marker
keeps it to one event; reinforcements after the fire → no second
event (documented v1 limit); rout → victory with `enemies_seen`
carried; wipe → one Defeat (`down`); party-only tracker silent;
non-DM client never asks; hook-driven combatant change observed by
an open DM client fires once; mutual wipe silent.

### Regression sweep (`tests/test3_regression.sql`)
**PASS**: natural-20 roll → event + award; back_from_the_brink via
direct death-save updates (and those updates wrote no change rows);
RPC damage + heal on a second character → exactly the RPC's two
rows, zero `auto` rows, exactly one heal event (the pre-existing
unattributed-to-applier behaviour, unchanged); `record_combat_outcome`
smoke with a staged finished battle → combat_ended event recorded
with `boss_defeated=false`.

## 3. What the rehearsal caught (all fixed before this report)

1. **Fixture bug (mine):** the first fixture draft omitted `xp`
   from the character insert, so chars started with xp NULL. The
   trigger behaved correctly anyway (null-safe detail, `-`
   placeholder) — the fixture now sets xp explicitly.
2. **Fixture artifact (test-only):** battle keys in the terminal
   tests are now generated from `clock_timestamp()` per scenario.
   In production a battle key *is* a real timestamp (the earliest
   combatant's `created_at`) and the manual-victory check compares
   event times against it; synthetic past keys false-matched
   earlier scenarios' events. No RPC change was needed — the
   production time ordering is the honest one.
3. **Fixture artifact (test-only):** the manual Victory! in S3 is
   stamped with wall-clock `created_at` after firing. In production
   the manual fire is its own transaction, so its `now()` lands
   after the battle key; inside the single test transaction `now()`
   is frozen at file start and would have predated the key.
4. **Assertion corrected to the real contract:** `combat_ended`
   events are stored with `campaign_id` NULL — the achievement
   event store keys them by user + idempotency key. That is
   existing wave-1/2 behaviour, untouched by this chunk; the
   regression assertion now checks the event on those terms.
5. **Suite rerun-cleanliness:** the fixture now also clears the
   fixture users' achievement events/awards and rolls, so the full
   sequence passes back-to-back (verified: two consecutive runs).

No bugs were found in the migration chunk itself across two full
runs; it applied cleanly twice (idempotent) before testing began.

**Clone parity note:** the clone lacked `fire_dm_preset` entirely
(the dm-animation-presets migration was never rehearsed there).
The chunk's full-function replacement creates it on the clone and
replaces it on production with the superset — same net body plus
`defeat`. Also, the clone carries the healing chunk (inactive on
production); nothing in this chunk interacts with it beyond the
heal-trigger safety property, which holds under both trigger
generations (see fixture 6).

## 4. Production runbook (Nathan's Go is the only gate)

**Step 1 — Migration.** Run
`~/workspace/dnd-hub/migrations/auto-animation-synth-victory.sql`
on production (`lstaouwvgalwceswnwvi`).
Post-checks: trigger `characters_synth_change_log` exists;
`battle_state` has both terminal columns;
`fire_battle_terminal_once` exists; `fire_dm_preset` body contains
the defeat case; definitions still 22 total / 20 active (this chunk
touches no definitions).

**Step 2 — App deploy.** Deploy `app-staging/app.js` as the next
version via `~/workspace/upload_hub.py` (index bump + version-log
entry); verify live index + file md5 as usual.
Post-checks (Nathan's device): DM panel shows a **Defeat!** preset
button; start a tracker battle on a test table, drop the last
enemy → Victory! plays table-wide on its own; clear the battle →
no second Victory!; a worker/DM-agent XP award (e.g. the next
scene-end log effect) plays the "+XP" animation on open clients.

**Rollback:** Step 2 reverses by redeploying the previous app.js.
Step 1 reverses with: drop the trigger + function, drop the two
battle_state columns, remove the defeat case from fire_dm_preset
(re-run `migrations/dm-animation-presets.sql`), drop
`fire_battle_terminal_once`. Synthesised rows already written are
ordinary change rows — they stay in the log and remain undoable;
there is nothing to unwind.

**Standing warning (goes with Step 1):** never backfill historical
`character_changes` rows while clients are connected — the Realtime
animation path has no age check and would replay them all. The
trigger only ever writes at the moment of a live change.

## 5. Production untouched — verification

Probed via the production connector before and after the rehearsal
(`probe/prod_state.json`): **22 definitions / 20 active, 16 events,
19 awards**, no synthesis trigger, no terminal columns, no
`fire_battle_terminal_once`, `fire_dm_preset` without defeat, **0**
`source='auto'` rows. Live site still serves **app.js?v=419**,
byte-identical to the repo's app.js (md5
`dfd19ae902f82456e789c844afd38b11`). No app files were deployed.
