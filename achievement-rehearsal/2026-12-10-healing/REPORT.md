# Healing & Revival Tracking — Clone Rehearsal Report

**Date:** 2026-12-10 (run ~18:25–19:45 PT)
**Design:** `~/workspace/dnd-hub/healing-tracking-design.md` — LOCKED (Amendment 2, Nathan's rulings 2026-12-10 ~18:22 PT)
**Clone:** `yenjnwgshqattyxbsnra` (quest-table-clone). **Production was not touched** (verified before and after — see §5).
**Verdict: rehearsal PASSED.** All fixtures pass. The only remaining gates are Nathan's separate Go for (1) the production migration chunk, (2) the app deploy, (3) activation — three distinct steps, in that order.

---

## 1. What was built

### Migration chunk — `~/workspace/dnd-hub/migrations/achievement-tracker-healing-chunk.sql`
1. **`apply_character_change`** gains optional `p_actor_character_id` + `p_method`. Validates the actor is a character on the target's table (invalid actor is dropped, never blocks the change), writes `{actor_character_id, method}` into the change row's `meta`, and adds one permission exception: a player whose **own character is the actor** may apply an HP **increase** via `spell` / `potion_given` / `potion_self` methods (the automatic player flows). The old 7-arg signature is dropped first — CREATE OR REPLACE alone would have created an overload (caught in rehearsal).
2. **Heal trigger** (`trg_achievement_heal`) rewritten attribution-aware: emits `achievement_events` only for attributed heals of player characters, with payload `{hp_healed (effective only), method, attributed: true, lifesave}`. `lifesave` = target was at 0 HP, actor ≠ target, method ∈ {spell, potion_given, help_up, spare_the_dying}.
3. **`stabilize_character(target, actor, method)`** RPC: DM or the actor's owner; sets HP 0→1 (no-op unless at 0), writes the change row with attribution meta via a dedicated `app.stabilize_change` guard flag (the character-stat guard trigger otherwise blocks player stabilizes — caught in rehearsal), idempotency key includes the transaction id (a fixed key collided within one transaction — caught in rehearsal).
4. **`record_heal_attribution(...)`** RPC: DM-only; records one battle-tracker heal as an attributed change row (source `battle`) without touching HP (the tracker write-back owns HP). Idempotent per `(battle_key, seq)`.
5. **Evaluator**: new `sum_payload` rule type (sums a payload field per user across their characters), definition CHECK + row validator extended to match.
6. **`healing_hands` definition inserted INACTIVE** (tiers 25/50/100/200/350/500/750/1000/1500/2000/3000/5000, `sum_payload` on `hp_healed`, label "500 HP healed"). Lifesaver stays inactive; its activation (separate file, below) also flips its `flag_field` to `lifesave`.

### Activation chunk — `~/workspace/dnd-hub/migrations/achievement-activation-healing.sql` (separate step, NOT part of the chunk)
Flips `healing_hands` + `lifesaver` active and switches lifesaver's `flag_field` `target_was_down` → `lifesave`. Because pre-system events carry no `lifesave` flag and no `hp_healed`/`attributed` payload, **no recheck can ever award either badge from pre-system play** — retroactivity is locked out by construction.

### App patches — STAGED, NOT DEPLOYED (`app-staging/`: full `app.js`, `index.html`, `styles.css` + `.patch` diffs + `apply_patch.py`)
- **Cast-with-target**: healing spells (Cure Wounds, Healing Word, Mass Cure Wounds, Heal, Prayer of Healing, Aura of Vitality) open the target picker **before** the slot spends; the heal is rolled by the app (dice + spellcasting modifier) and applied with `{actor: caster, method: spell}`. Dismissing the picker spends nothing. Spare the Dying routes through `stabilize_character` with the caster as actor. (Feasibility: cast functions were single call sites riding the existing `callApplyChange` wrapper — no redesign needed. Goodberry deliberately excluded in v1: it makes berries; eating is a different flow.)
- **Potions actually heal**: using a healing potion rolls it (2d4+2 / 4d4+4 / 8d4+8 / 10d4+20), heals, then consumes; full-HP and at-0 guards consume nothing. **Give potion** on a card: giver pick = whose pack (a player tapping is the giver by construction), DM may adjust the rolled amount, giver is the recorded actor. **Help up**: player taps with their own character; DM picks which character they act through (companions included).
- **Tracker attribution**: each tracker heal during a battle is logged with the acting combatant (turn context) or the session default; flushed at Clear Battle via `record_heal_attribution`, idempotent per battle key + sequence.
- **Residue path only**: manual HP+ rides the session default (visible caption on the DM's card view, tap to change); with no default, a 0→up manual tap opens the actor/method picker once and its pick becomes the default. The change log renders attribution from meta ("— by Liora (potion)").

## 2. Rehearsal results (clone, per fixture)

| # | Fixture | Result |
|---|---------|--------|
| 1 | Spell-cast heal attributed automatically, zero extra prompts (one `apply_character_change` call carries actor+method) | **PASS** |
| 2 | Potion given by a non-healer counts for the giver | **PASS** |
| 3 | Stabilize counts for Lifesaver (1A) — incl. player-initiated stabilize | **PASS** |
| 4 | Self-save excluded (2A) — self-stabilize records `lifesave=false`; self-heals never lifesave | **PASS** |
| 5 | Companion save recorded faithfully as the companion's; no event, no award, never the DM (3A) | **PASS** |
| 6 | Tracker two-healer fight splits correctly (7 / 6 / 3 across three healers incl. turn-context + default fallback) | **PASS** |
| 7 | Overheal banks effective HP only (10b) | **PASS** |
| 8 | Unattributed / manual-default-free events never count for Lifesaver; battle write-back (source `battle`, no attribution) emits nothing | **PASS** |
| 9 | Invalid actor (other table's character) dropped silently, change still applies | **PASS** |
| 10 | Player-flow permission: own-character spell heal allowed; healing someone else's character *as* another actor refused; damage via the exception refused | **PASS** |
| 11 | Healing Hands tier crossings exact ({25, 50} from a 55 total) after activation; recheck idempotent | **PASS** |
| 12 | Pre-system fixture event (no `lifesave`/`hp_healed`) contributes nothing after activation — retroactivity lock holds | **PASS** |
| 13 | Validator accepts a well-formed `sum_payload` definition, rejects one missing `value_field` | **PASS** |
| 14 | Regression sweep: Wave 1 + Wave 2 (natural_20, first_spell, first_character, boss_slayer, back_from_the_brink) still award; non-DM tracker RPC refused | **PASS** |

Test files: `tests/` (`fixture.sql`, `align_clone.sql`, `test1_heals.sql`, `test2_stabilize_tracker.sql`, `test3_activation.sql`, `test3b_post_activation.sql`).

### Bugs the rehearsal caught (all fixed in the chunk before any production consideration)
1. Captured `pg_get_functiondef` bodies lacked trailing semicolons.
2. New params on `apply_character_change` created an overload instead of replacing — chunk now drops the old signature first.
3. Unassigned actor record dereferenced when no actor passed.
4. Character-stat guard trigger blocked player stabilizes — dedicated `app.stabilize_change` flag (the codebase's own `app.slot_change` pattern).
5. Stabilize idempotency key collided within one transaction — key now includes txid.

## 3. Capture-and-diff gate
Production bodies of `apply_character_change`, `trg_achievement_heal`, `evaluate_achievements`, `validate_achievement_definition_row` captured to `probe/` before building; clone parity verified on all touched surfaces (only data and the clone's wave-2-era lifesaver activation differed — an alignment step mirrored production's inactive lifesaver before testing).

## 4. Production runbook (each step needs Nathan's separate Go)

**Step 1 — Migration chunk.** Run `~/workspace/dnd-hub/migrations/achievement-tracker-healing-chunk.sql` on production (`lstaouwvgalwceswnwvi`).
Post-checks: definitions 23 total / 20 active (healing_hands present, inactive; lifesaver still inactive); `apply_character_change` resolves to the 9-arg signature only (no 7-arg overload); `stabilize_character` + `record_heal_attribution` exist; a no-attribution HP change behaves exactly as before.

**Step 2 — App deploy.** Deploy the staged `app-staging/` files (app.js, index.html, styles.css) as the next version via `~/workspace/upload_hub.py`; verify live index + file md5 as usual.
Post-checks (Nathan's device): cast Cure Wounds → target picker appears before the slot spends, heal lands with the caster named in the change log; drink a healing potion at less than full HP → HP rises and the potion is consumed; Give potion / Help up visible on the right cards; tracker heal in a battle → Clear Battle → heal credited to the acting character.

**Step 3 — Activation.** Run `~/workspace/dnd-hub/migrations/achievement-activation-healing.sql` on production.
Post-checks: definitions 23 total / 22 active (only `a_story_worth_playing` inactive); lifesaver `flag_field = 'lifesave'`; run a recheck and confirm **zero** new lifesaver/healing_hands awards from pre-activation events; first post-activation stabilize by a player on a downed ally awards Lifesaver.

**Rollback:** Step 3 reverses by flipping both definitions inactive. Step 1 is designed backward-compatible — the two new `apply_character_change` params are optional with defaults, so the current app's 7-param named calls resolve against the 9-param function; confirm this explicitly as the first post-check of Step 1 (one ordinary HP change from the live app before deploying Step 2).

## 5. Production untouched — verification
Checked after the rehearsal via the production connector: **22 definitions / 20 active**, inactive exactly [`lifesaver`, `a_story_worth_playing`]; **16 events**; **19 rows** in `user_achievements`; `stabilize_character` and `record_heal_attribution` **absent** from the production API surface. No app files were deployed (live version remains v419).
