# Healing & Revival Attribution Tracking — Design

Status: **LOCKED — Nathan ruled on all decisions 2026-12-10
~18:22 PT (see Amendment 2 and §6). Clone rehearsal COMPLETE
2026-12-10 — all fixtures passed; report at
`achievement-rehearsal/2026-12-10-healing/REPORT.md`. Production
migration, app deploy, and activation each still need Nathan's
separate Go.**
Date: 2026-12-10
Author: Rick (for Nathan's approval)
Phase chosen by Nathan 2026-12-10 ~17:41 PT. This phase exists to
unlock one badge: **Lifesaver**, held inactive by Nathan's
2026-12-10 J1 ruling.

Nathan's ruling, in his words: "it doesn't have to be a healer to
bring somebody back… a non-healer player can help them up by giving
them a healing potion or giving them a hand up." And the standing
rule from the Wave 2 production run: Lifesaver counts **forward
only** from the day attribution exists. The heal events recorded
between Wave 2's launch and this system landing stay unattributed
and **never** count — no retroactive recheck, ever (see §5).

Companion docs: `achievement-tracker-design.md` (Lifesaver's
definition and the event/evaluator machinery),
`migrations/achievement-tracker-wave2-chunk2.sql` §4 (the heal
trigger this design extends).

---

## Amendment 1 — scope widened by Nathan, 2026-12-10 ~17:48 PT

Nathan, in his words: "It shouldn't just track 0 hp saves but
all of it, healing had can be ranking achievement too for
people that like to play the support roles."

Three changes, applied throughout this doc:

1. **Attribution capture is no longer only for 0 → up
   crossings.** *Every* heal records actor + method + amount —
   card heals, battle-tracker heals, potion use (drunk and
   given), spell heals — so the event log supports healing
   totals, not just lifesaves. The capture UX is reworked
   (§4) around a carried default so the widened capture costs
   the DM **zero extra taps in the steady state**; the full
   "who did it?" sheet now appears only where attribution is
   genuinely undecided (first heal of a session, and every
   0 → up crossing, as before).
2. **A new tiered ranking badge for total healing done**
   (§2d, Decision 10) — support-role recognition in the
   Treasure Hunter tier pattern. It sums the *same* `heal`
   events Lifesaver reads; the two badges share one record.
3. **One mechanism replaced:** tracker heals can no longer
   ride the Clear Battle write-back row (§2b). A write-back
   collapses a whole fight into one row — a target who went
   20 → 5 (damage) → +7 (Liora) → +6 (Sylvie) writes back as
   20 → 18, a *decrease* the §4 trigger can't even see, let
   alone split between two healers. Attributed tracker heals
   get their own per-heal records instead.

Lifesaver itself is unchanged: attributed, other-character,
0 → up (or stabilize, per Decision 1), forward-only (§3, §5).

---

## Amendment 2 — LOCKED rulings, 2026-12-10 ~18:22 PT

Nathan answered Decisions 1–10 in full:

- **1A** Stabilizing (hand up / Spare the Dying) **counts**
  for Lifesaver.
- **2A** Self-saves do **not** count for Lifesaver.
- **3A** Companion saves are recorded faithfully as the
  companion's; **nobody is awarded** (never the DM).
- **4A** Battle-tracker heals **count**.
- **5A** Method **is recorded** (`spell` / `potion_given` /
  `potion_self` / `help_up` / `spare_the_dying` / `other`).
- **6 + 9 — AUTOMATIC ATTRIBUTION (supersedes the
  sheet-first design of the original §4/§6).** Nathan's
  words: "I want it to be auto — if the logs say Sylvie used
  healing hands on Milo that should log it," and on Q9,
  "It should be automatic." Attribution is **derived from
  the action itself**, never a permissions/naming question.
  The capture model is reworked automatic-first (§4 as
  amended below):
  - A healing spell cast **carries its target** — the cast
    log itself is the attribution. Adding target selection
    at cast time (healing spells at minimum) is core scope;
    the tap belongs to the cast, the natural moment.
  - Potion given / self-used: the item flow knows giver,
    receiver, and the rolled amount (7A) — automatic.
  - Battle tracker: heals attribute from the acting
    combatant (turn context) automatically.
  - Help up / stabilize: the actor is whoever taps it with
    their own character — automatic by construction.
  - The **only residue** is a bare manual HP+ with no logged
    cause. That path alone keeps the session-default caption
    mechanism, and the 0 → up sheet survives **only there**,
    as a last resort. Once casts carry targets, that path is
    the rare exception — the design says so plainly in §4.
    Asking is not reintroduced anywhere the action already
    knows the answer.
- **7A** Potions are rolled by the app (2d4+2 standard),
  DM-adjustable before applying.
- **8A** The editor loophole is **left open**. Nathan: "if
  they want to cheat to get an achievement I don't care."
- **10a A** Healing Hands counts healing of **others only**.
- **10b A** **Effective HP only** (`hp_after − hp_before`).
- **10c A** Tier label shows the **amount** ("500 HP healed").
- **10d** Name **"Healing Hands"** and tiers
  25 / 50 / 100 / 200 / 350 / 500 / 750 / 1,000 / 1,500 /
  2,000 / 3,000 / 5,000 **approved**.

§6 below is retained as the decision record, with each
decision marked RULED. §3's lifesave rule is final as
written (its conditions 1–5 already encode 1A/2A/3A).

---

## 1. Current state — how healing actually happens today

Every path by which a character at 0 HP gets HP back (or gets
stabilized), and who the app currently thinks did it:

| # | Path | Mechanics today | Heal event? | Who is credited today |
|---|---|---|---|---|
| 1 | Character card HP **+** button (`changeCharHp`) | DM-only (`isActingDm()` + the RPC itself refuses non-DMs for kind `hp`). Goes through `apply_character_change`, kind `hp`, source `manual`, writes a `character_changes` row with `hp_from`/`hp_to` in `meta` | Yes — Wave 2 §4 trigger fires on the change row | **`auth.uid()` of the applier — in practice the DM**, because HP edits are DM-only. The cleric's player never gets credit; the DM does |
| 2 | Battle tracker HP +/− and Damage/**Heal** amount buttons (`changeCombatantHp`) | Updates the `combatants` row only. Nothing touches the character sheet until battle end | **No** | Nobody. At Clear Battle, write-back (`writeBackOne`) syncs tracker HP onto the sheet with source `battle`, which §4 **deliberately excludes**. The most common revival moment in the game — a heal mid-fight — produces no heal event at all, not even an unattributed one |
| 3 | Full character editor HP field (`saveChar`) | DM can type HP directly; a plain `characters` UPDATE. Players editing their own sheet have the HP field stripped server-side in the app logic | **No** | Nobody — no `character_changes` row exists, so no trigger can see it. Sheet maintenance, invisible to the tracker (fail-closed today; see Decision 8) |
| 4 | Potions / items (`useItem`) | Owner or DM taps Use: one inventory line is removed via `apply_character_change`, kind `item`, source `item`, logged as "Used Potion of Healing" | **No HP effect at all** | Nobody. Using a healing potion today does not heal anyone — no dice, no HP. The HP still has to be added separately through path 1, by the DM |
| 5 | Healing spells (Cure Wounds, Healing Word, …) | `castSpellAtLevel` / cantrip / ritual calls only spend the slot or log the cast **on the caster**. There is no target, no healing amount, no HP movement | No (a `spell_cast` event for First Spell, nothing else) | The caster gets a spell-cast log; the actual revival lands via path 1 and credits the DM |
| 6 | Death saves (`setDeathSave` dots on the card) | DM-only direct `characters` UPDATE of `death_save_successes` / `death_save_failures`. Reaching 3 successes = stable, in fiction | No heal event (the §5 death-save trigger fires `back_from_the_brink` for the **target** when 3 successes follow ≥1 failure) | There is no "stabilize / help up" action at all. Nobody can be recorded as the one who knelt down and stopped the bleeding. Death-save counts are also never auto-reset by the app |
| 7 | DM Party panel | Read-only status display (HP, Down, save counts). No controls | — | — |
| 8 | Rest | No rest mechanic exists in the app | — | — |

Two structural facts underneath all of it:

- **`character_changes` has no actor column**, and
  `apply_character_change` does not record who called it. The only
  identity available to the §4 trigger is `auth.uid()` at insert
  time — the account that applied the change.
- **HP is DM-only everywhere.** A player cannot raise anyone's HP,
  including their own character's, through any existing control.
  So "who healed whom" is not merely unrecorded — the app's
  permission shape makes the DM the applier of essentially 100%
  of heals, which is exactly why J1 credited the DM and why
  Nathan held the badge.

What §4 records today, exactly (Wave 2, live): on a
`character_changes` insert with kind `hp`, not undone, source
≠ `battle`, `hp_to > hp_from` (both read from the row's `meta`,
which `apply_character_change` writes from the locked character
row), and a non-null `auth.uid()`, it emits one `heal` event
**to the applier's account** with payload
`{target_character_id, target_was_down: (hp_from = 0), hp_before,
hp_after}`, idempotency key `heal:<change id>`. Targets that are
companions (`npc_*`) or ownerless record nothing. The Lifesaver
definition (`event_flag` on `heal`, flag field `target_was_down`)
is registered but **inactive**, so these events accumulate
unawarded — by design, and permanently ineligible (see §5).

---

## 2. The event model

**Principle: extend the existing `heal` event; add no new event
type, no new table.** The registry row, the Lifesaver rule
shape, and the §4 trigger already exist. Attribution rides
the plumbing that already carries `hp_from`/`hp_to`.
*(Amended: the ranking badge in §2d needs one new evaluator
rule type — a sum over event payloads. That is the single
exception, flagged precisely in §2d; everything else about
the evaluator is untouched.)*

### 2a. What a revival record needs

| Fact | Where it lives | Notes |
|---|---|---|
| Who acted — **character** | `character_changes.meta.actor_character_id`, copied into the `heal` event payload | The actor is a *character*, not an account: Liora can be the actor even though the DM's finger tapped. The earner's account is derived server-side from that character's row (`user_id`), never passed by the browser |
| Who acted — **account** (earner) | The `heal` event's `user_id`, as today | Resolved by the trigger from the actor character. Companions have no account — see §2c |
| Who was helped | `character_id` on the change row / `target_character_id` in the payload (exists today) | |
| How | `meta.method` → payload `method`: `spell` (spell or class feature — Lay on Hands, Second Wind-style features land here unless Decision 5 splits them), `potion_given`, `potion_self`, `help_up` (stabilize by hand / Medicine), `spare_the_dying`, `other` | Captured at the tap, never inferred later |
| How much HP | `hp_before` / `hp_after` (exist today); for a stabilize, `hp_after = 0` with `stabilized: true` | |
| **Effective HP healed** | New payload field **`hp_healed`**, computed by the trigger as `hp_after − hp_before` (≥ 0; 0 for a stabilize) | *(Amended)* This is the amount the ranking badge sums (§2d) — HP actually restored, never the rolled/requested amount, so overheal never counts (Decision 10b). One computed field, one source of truth: no path reports its own "amount" |
| Helped someone else | New payload flag **`healed_other`**, computed by the trigger: `actor_character_id ≠ target_character_id` | *(Amended)* The ranking badge filters on it (Decision 10a). Computed server-side like `lifesave`, because a payload `@>` filter cannot express "actor ≠ target" |
| Target was down | `target_was_down` (exists today) | `hp_before = 0` |
| **It was a lifesave** | New payload flag **`lifesave: true`**, computed by the trigger — see §3 | The definition's flag field switches from `target_was_down` to `lifesave` at activation |
| Attributed or not | Payload `attributed: true/false` | Every pre-system event lacks it (= false). Unattributed heals keep recording exactly as today |
| In / out of battle | Payload `in_battle`: derived from whether a battle is running for the campaign at insert time (any combatants present), plus the path's source | Cheap context for audit; no rule reads it in v1 |
| When / where | Event `created_at`, `campaign_id` (exist today); also add `party_id` — §4 currently passes NULL for it, the heal path can supply the target's table | |

### 2b. How attribution gets into the change row

One writer per field, as locked: **`apply_character_change`
stays the only writer of HP change rows.** It gains two optional
parameters — `p_actor_character_id uuid default null`,
`p_method text default null` — validated inside the RPC:

- The actor character must sit at the **same table** as the
  target, be non-dismissed and non-pending. Anything else →
  the params are ignored (change applies unattributed), never
  an error that blocks a heal mid-game.
- On success the RPC writes `actor_character_id` and `method`
  into the change row's `meta`, from the validated row — the
  browser asserts a character id, the server proves it.
- Old app versions calling the RPC without the new params keep
  working (defaults NULL = today's behaviour). This is the same
  backwards-compat shape Wave 2 used for `rolls.natural`.

The §4 trigger is then replaced with a version that reads the
attribution out of `meta`:

- No actor in meta → emit exactly today's event (recipient =
  applier, `attributed: false`, `lifesave: false`). Nothing
  about the existing record changes.
- Actor present → recipient = the actor character's owner;
  payload gains `actor_character_id`, `method`, `attributed:
  true`, and the computed `lifesave` flag (§3).
- Same idempotency key (`heal:<change id>`) — one change row,
  at most one heal event, as today.

**Battle write-back (path 2) — mechanism replaced by
Amendment 1.** The original draft let an attributed write-back
row count as a heal. That cannot work once *all* heals are
tracked, for two reasons: a write-back is **one row per
combatant per battle**, collapsing every heal (and every hit)
into a single net delta — and the net can be zero or negative
while real heals happened inside it (20 → 5 → +7 → +6 writes
back as 20 → 18; the §4 trigger, which requires
`hp_to > hp_from`, never fires). Per-heal amounts and per-heal
actors are destroyed by the collapse, and no meta on that row
can resurrect them.

So: the blanket `source = 'battle'` exclusion now stays
**absolute** — a write-back is a sync, never a heal act — and
each attributed tracker heal gets its **own record** at Clear
Battle time, through one small dedicated RPC on the
`stabilize_character` pattern (§2b below):

`record_heal_attribution(p_target_character_id,
p_actor_character_id, p_method, p_hp_before, p_hp_after,
p_battle_key)` — validates actor and target sit at the same
table (same validation as `apply_character_change`), changes
**no HP** (the write-back already landed it), and emits the
`heal` event directly with the full payload of §2a
(`attributed: true`, `in_battle: true`, computed `hp_healed`,
`healed_other`, `lifesave`), idempotency key
`battle-heal:<battle_key>:<seq>` where `<seq>` is the heal's
index in the battle's attribution list, so a retried Clear
Battle cannot double-record. The app accumulates the list
in-memory during the battle (one entry per heal: target,
actor, method, tracker HP before/after that heal — §4b).
Fail-closed like the Wave 2 battle tracker: page reload
mid-battle loses the in-memory list, the write-back lands
unattributed, no lifesave and no totals — annoying, never
wrong.

**Stabilization has no HP row to ride.** A hand-up produces no
`character_changes` kind-`hp` row (HP stays 0), so it gets one
small dedicated RPC — the `record_combat_outcome` pattern, the
one genuinely new call site in this design:

`stabilize_character(p_target_character_id, p_actor_character_id,
p_method)` — DM or the actor's owner (guard in §4); sets the
target's death-save successes to 3 through the normal character
write path (the §5 trigger then fires `back_from_the_brink` for
the target exactly as it does for DM-set dots today — no new
behaviour there), and emits a `heal` event **directly** (not via
a change row) with payload `{target_character_id,
target_was_down: true, hp_before: 0, hp_after: 0, stabilized:
true, actor_character_id, method, attributed: true, lifesave:
<per Decision 1>}`, idempotency key
`stabilize:<target>:<txid>` so a double-tap in one transaction
cannot double-record, and distinct stabilizations stay distinct
moments.

No other plumbing. The evaluator, the registry mechanics, the
scorecard, and `noteAchievements` are untouched.

### 2c. The companion problem

A companion (Liora, Bram, Finn — `npc_*` slots, `user_id` NULL)
can be the actor in the fiction, but `achievement_events.user_id`
is NOT NULL and references a real account: **there is nobody to
award.** The attribution still records faithfully —
`actor_character_id` = Liora's id lands in the change row's meta
either way. What happens at event time is Decision 3:
recommended is *record the heal event under no one* — i.e. the
trigger emits nothing when the actor character is a companion
(the audit trail lives in `character_changes.meta`), and the DM
is **not** credited for Liora's save. The DM didn't do it; Liora
did; badges belong to player accounts.

### 2d. The ranking badge — total healing done (Amendment 1)

Nathan's ask: healing totals as a **ranking achievement for
people who play support roles**. Shape, following the tiered
patterns already live (Treasure Hunter's value tiers, Questing's
tier list, Roman-numeral tier display):

- **Name: "Healing Hands"** (key `healing_hands`) —
  APPROVED by Nathan (10d). (Alternatives *The Mender*,
  *Field Medic*, *Guardian Angel*, *Combat Medic* were
  offered and not taken; *Lifeline* was excluded as too
  close to Lifesaver.)
- **What it sums:** the `hp_healed` field (§2a) across the
  user's attributed `heal` events where `healed_other` is true
  — healing done **to other characters**, by any method (spell,
  potion given, feature). Self-healing excluded (Decision 10a);
  overheal excluded by construction, because `hp_healed` is
  HP actually restored (Decision 10b). Stabilizes contribute
  0 — they are Lifesaver's territory, not this badge's.
  Unattributed heals never count: their events carry no
  `attributed: true`, so the filter can't match them — which
  also makes this badge forward-only for free, same as
  Lifesaver, with no special lock needed.
- **Totals are per account, across all their characters and
  tables** — events already carry the earner's `user_id`, so a
  player who supports on two characters still climbs one
  ladder. That's right for a *player* badge about a play style.
- **Tiers** (cumulative effective HP healed):
  **25 / 50 / 100 / 200 / 350 / 500 / 750 / 1,000 / 1,500 /
  2,000 / 3,000 / 5,000** — twelve tiers. The scale, from real
  D&D numbers: a low-level support heals ~7–9 HP per Cure
  Wounds or Healing Word and casts maybe 4–8 heals in a
  session, so **tier I (25) lands in the first session someone
  actually plays support**, and ~50–100 by the end of it. 500
  is roughly a full low-level campaign of steady supporting;
  1,000+ is a dedicated healer across a long campaign (Lay on
  Hands pools and higher-level spells push the per-session
  rate up as levels rise); 5,000 is a career number across
  campaigns — a summit, not an expectation.
- **Tier display** (10c, RULED (a): show the amount): the stored
  tier here is an HP total, and the app's bare-number display
  renders "Level ⟨Roman⟩" — fine for 5/10/15/20, nonsense for
  500 ("Level D") or 5,000. Recommendation: this badge shows
  the plain amount ("500 HP healed"), Treasure-Hunter-style;
  Roman rank labels stay with the badges whose tiers are
  counts or levels.

**Evaluator impact — flagged precisely, because the original
§2 claim of "no evaluator change" no longer holds.** The live
evaluator's rule types are `first_event`, `count_events`
(counts *rows*), `count_distinct`, `threshold` (reads *one*
event's payload value), `event_flag`, and `state_check`. None
of them sums a payload field across events, so cumulative
healing fits no existing shape — `count_events` with a filter
would count *heals*, not *HP healed*, a different badge.
The build work, all in the Step 1 migration chunk:

1. A seventh rule type, **`sum_payload`**: in
   `evaluate_achievements`, a branch mirroring `count_events`
   but computing `sum(achievement_safe_int(payload,
   value_field))` over the user's events of the definition's
   `event_type` matching its `payload_filter`, awarding via
   the existing `tier_steps` loop. With this badge's
   definition: `event_type = 'heal'`,
   `value_field = 'hp_healed'`,
   `payload_filter = {"attributed": true, "healed_other":
   true}` (both filter keys are plain payload values, so the
   existing `@>` filter machinery carries them unchanged).
2. The `rule_type` CHECK constraint on
   `achievement_definitions` gains `'sum_payload'`.
3. `validate_achievement_definitions()` (and the definitions
   row trigger) must accept and validate the new type —
   require `value_field`, positive ascending `tier_steps`,
   same posture as `count_events` — since the validator
   currently raises on any rule type it doesn't know.
4. Recheck-safety: the sum is computed from the event log
   only, so `recheck_achievements()` replays it exactly —
   no state reads, no new backfill surface. Pre-system events
   lack `hp_healed` (safe-int reads NULL → contributes
   nothing) and lack `attributed: true` (filtered out), so a
   recheck can never mint totals from the in-between events
   of §5.

The badge's definition row ships **inactive** in the Step 1
chunk and activates at Step 4 alongside Lifesaver (§7).

---

## 3. What counts for Lifesaver, precisely

Proposed rule (the trigger computes it; the evaluator just reads
the flag, as it already does):

> A `heal` event has `lifesave: true` when **all** of these hold:
> 1. `target_was_down` — the target was at exactly 0 HP before;
> 2. the target is **above** 0 HP after — *or* the event is a
>    stabilization, if Nathan rules stabilizations count
>    (Decision 1);
> 3. `attributed: true` — an actor character was recorded and
>    server-validated;
> 4. `actor_character_id ≠ target_character_id` — it was
>    **another character's** action (Decision 2);
> 5. the actor character has an owner (not a companion —
>    Decision 3) — that owner is the earner.

At activation, the Lifesaver definition row is updated in place
(it's data, not code): `flag_field` changes from
`target_was_down` to `lifesave`, `active` flips to true. That
one change is also the retroactivity lock: **every heal event
recorded before this system lands has no `lifesave` flag at
all**, so `recheck_achievements()` — which is strictly
event-replay — can never award Lifesaver from them, on any
future recheck, for anyone. The old events are not edited,
flagged, or deleted; they simply can never satisfy the rule.

A heal on a healthy ally is not a lifesave (unchanged from the
original design). A heal from 0 by an *unattributed* path (the
DM quietly typing HP, a lost battle attribution) is not a
lifesave. An undone heal: undo never inserts a compensating
change row today, and an earned badge is never revoked by a
later undo — both unchanged from Wave 2's J1 note.

*(Amended)* **One event, two badges.** The same attributed
`heal` event carries both the `lifesave` flag (read by
Lifesaver's `event_flag` rule) and the `hp_healed` amount
(summed by Healing Hands' `sum_payload` rule, §2d). A revival
heal from 0 therefore feeds both at once: it is a lifesave
*and* its restored HP lands in the healer's total. A stabilize
sets `lifesave` (per Decision 1) with `hp_healed: 0` — it
counts for the first badge and adds nothing to the second.
Neither badge has its own event stream; there is one record
of what happened, and two rules reading it.

---

## 4. Capture UX, per path — AUTOMATIC-FIRST (Amendment 2)

Locked principles applied: program everything that can be a tap;
one writer per field; every tap gives visible feedback; the
button rule (a switch shows its state, an action button shows
its result).

*(Rewritten by Amendment 2, 2026-12-10 ~18:22 PT. The
Amendment 1 version of this section — session default
everywhere, sheet at every 0 → up crossing — is superseded.
Nathan's ruling: attribution is derived from the action
itself. "If the logs say Sylvie used healing hands on Milo
that should log it.")*

> **The rule: the action names the actor. No path asks "who
> did it?" when the action already knows.**

Per path:

- **Healing spell casts carry a target (§4a).** Casting a
  healing spell asks *who it lands on* — a question about
  the spell, asked at the cast, the natural moment — and
  that pick plus the cast log **is** the attribution:
  actor = caster, method = `spell`, amount = the rolled
  healing. There is no second attribution step anywhere.
- **Potions know their people (§4c).** Drinking your own:
  actor = drinker, `potion_self`. Giving one: the flow
  starts from the giver's pack, so actor = giver,
  `potion_given`. The app rolls the dice (7A). Automatic.
- **Tracker heals take the acting combatant (§4b).** A heal
  applied in the tracker attributes to the character whose
  turn it is (falling back to the session default only when
  the turn belongs to an enemy or nobody). The Heal popover
  shows the name it will record. No question.
- **Help up is its own attribution (§4d).** A player tapping
  Help up acts with their own character — the actor is the
  tapper's character by construction. (When the DM taps it
  while running a companion, the helper pick is part of
  running that companion, not an attribution prompt aimed
  at players.)
- **The residue: a bare manual HP+ (§4e).** A + tap with no
  cast, no item, no turn context behind it is the one
  action that genuinely doesn't know. It alone keeps the
  Amendment 1 machinery: a carried **session default**
  (in memory only, dies on reload/table switch) shown as a
  visible caption — "Heals by Liora · spell — tap to
  change" — and, only when there is no default and the tap
  takes someone from 0 to above 0, the §4a-of-Amendment-1
  sheet as a **last resort**. Stated plainly: once casts
  carry targets, this path is the rare exception — a DM
  hand-waving HP with no action behind it — not the way
  heals normally flow. The change log names the actor on
  every attributed heal, so a wrong default is seen, not
  silently banked.

Nothing else is inferred. The app never guesses "the usual
healer": a guessed actor is a fabricated badge.

**Tap-cost summary** (HP + is one tap today; that is the
baseline this design is judged against):

| Path | Today | After | Extra |
|---|---|---|---|
| Healing spell cast | pick slot level | pick target, then slot level (roll + apply automatic) | +1 tap *on the cast* — the attribution itself is free |
| Own potion | 1 tap (Use, no HP) | 1 tap (Use — rolled, HP applied) | **0** |
| Give potion | *(doesn't exist)* | pick target + confirm (roll shown) | new flow |
| Tracker heal | amount + Heal | amount + Heal | **0** (turn attribution) |
| Help up | *(doesn't exist)* | 1 tap (players) | new flow |
| Manual card HP+, default set | 1 tap | 1 tap | **0** |
| Manual card HP+, cold, 0 → up | 1 tap | last-resort sheet | rare residue path only |

### 4a. Healing spell casts carry a target (path 5) — NEW

Today `castSpellAtLevel` / `castCantrip` spend the slot (or
log the cast) on the caster and stop: no target, no amount,
no HP. Under Amendment 2 the cast itself becomes the heal:

- A maintained list of healing spells (Cure Wounds, Healing
  Word, Mass Cure Wounds, Heal, Prayer of Healing, Aura of
  Vitality, Goodberry, and Spare the Dying as the stabilize
  cantrip) is recognised by name in the cast flow.
- Casting one opens a **target picker** — the table's
  characters, the same chips pattern as elsewhere — *before*
  the slot is spent. Picking a target is part of casting the
  spell, not an attribution form: every targeted spell in
  the fiction has a recipient, and the app finally records
  the one fact it was throwing away.
- On cast: the slot spends exactly as today (tracked, not
  traded), the app rolls the spell's healing dice for the
  slot level used (+ the caster's spellcasting modifier,
  from the ability the app already uses for that class),
  shows the roll, and applies the HP to the target through
  `apply_character_change` with `actor = the caster's
  character, method = spell`. The heal event that falls out
  of the trigger is therefore attributed **by the cast
  itself** — if the log says Sylvie cast Cure Wounds on
  Milo, the attribution is Sylvie → Milo, with no further
  question asked of anyone, ever. That is Nathan's example,
  implemented literally.
- Spare the Dying (cantrip, no slot): target picker, then
  `stabilize_character(actor = caster, method =
  spare_the_dying)` instead of an HP change.
- Non-healing spells cast exactly as today — no picker, no
  extra tap. The tax lands only where the fiction already
  has a target.
- A cast whose target picker is dismissed spends nothing
  and records nothing — no half-cast state.

Feasibility note (rehearsal, 2026-12-10): the cast flow is
one function per cast kind with a single call site each in
the card renderer, and the target's HP write rides the
existing `callApplyChange` wrapper — this is a staged patch
of a few hundred lines, not new plumbing. Spell dice come
from a small per-spell table in the patch (the app's spell
descriptions are prose today; the dice for the healing list
are few and fixed by the SRD).

### 4b. Battle tracker Heal (path 2)

The tracker already has a Heal amount button per combatant.
*(Amended)* **Every** heal on a party-character combatant
records an entry in the battle's in-memory attribution list
(target, actor, method, tracker HP before/after that heal),
held next to `battleTrack`; at Clear Battle the entries are
emitted per-heal via `record_heal_attribution` (§2b) — *not*
through the write-back row.

Attribution is automatic, from the one thing the tracker
genuinely knows: **whose turn it is.** A heal applied while
a party character's turn is current attributes to that
character — heals overwhelmingly happen on the healer's own
turn. If the current turn belongs to an enemy or nobody, the
session default (§4e) carries instead. The Heal popover
shows the actor it will record ("by Sylvie · spell") — same
cost as today: type the amount, tap Heal. No sheet opens in
the tracker under Amendment 2, at 0 → up or anywhere else:
the acting combatant is the answer, and dismissing a dialog
mid-fight was the Amendment 1 behaviour Nathan's "it should
be automatic" overruled. Fail-closed on reload, as designed:
a lost in-memory list means the write-back lands
unattributed — annoying, never wrong.

### 4c. Potions (path 4) — the item flow knows

**Drinking your own potion now heals you.** Use on a healing
potion (owner or DM tapping) rolls the potion's dice (7A:
2d4+2 standard; greater / superior / supreme by their dice),
applies the HP through `apply_character_change` with
`actor = the drinker, method = potion_self`, and consumes
the item — one tap, exactly today's Use, except the potion
finally does something. Guards: at full HP the tap warns
"already at full health" and consumes nothing; a character
at 0 cannot use their own potion (unconscious in the
fiction — someone must give it to them, and that someone is
the actor). A self-heal feeds no lifesave (2A) and no
Healing Hands total (10a) — both by the computed flags, not
by special cases.

**Give potion** is a new action on a character's card —
primary on a **downed** character's card, available on any
card — visible when at least one *other* character at the
table carries a healing potion:

> **Give potion** → Who receives is the card you're on; the
> giver is picked from the carriers (pre-picked when only
> one carries) → the roll is shown (DM-adjustable, 7A) →
> [ **Give it** ]

The giver pick is not an attribution question — it is
*whose pack the potion comes out of*, a fact the flow
cannot proceed without, and it doubles as the attribution
(`actor = giver, method = potion_given`) with no extra
step. Applying removes one potion from the giver's
inventory (today's `useItem` machinery), applies the HP to
the target, and shows the result on both cards. A player
tapping Give potion on their own phone is the giver by
construction — their character, their potion — which is
Nathan's founding example: a non-healer helping someone up
with what's in their pack, no DM phone required.

### 4d. "Help up" on a downed character's card (path 6)

A new action button on a downed character's card:

> **Help up** → [ **Help them up** ] (method: By hand /
> Spare the Dying is not here — that's the cantrip, §4a)

For a player, the tap *is* the action: the actor is their
own character, `method = help_up`, recorded by
`stabilize_character` (§2b) with no picker at all. When the
DM taps Help up while running the table, a helper pick
appears (companions included) — that pick is the DM
recording which character they are running the action
through, the same way the DM taps a companion's Cast
button; it is not a prompt aimed at players about their
own deeds. The target's card shows **Stable**, death-save
successes read 3, the helper is named in the log. Per 1A,
the record earns Lifesaver at activation.

### 4e. The residue: bare manual HP+ (path 1)

What remains: the DM taps + on a card with no cast, no
item, and no battle behind it — HP conjured by hand. This
is the **only** path that keeps asking anything, and the
design states plainly how rare it is once casts carry
targets: in a table actually playing through the app's
spells, potions, and tracker, nearly every heal arrives
with its actor attached; the manual + is the DM correcting
or hand-waving, not playing.

For that path alone, the Amendment 1 machinery survives:

- A carried **session default** (last actor + method named
  at this table; in memory only — dies on reload or table
  switch) applies to ordinary manual heals automatically,
  shown in a visible caption by the HP controls ("Heals by
  Liora · spell — tap to change"). One tap, as today.
- If there is **no default yet** and the tap takes a
  character from 0 to above 0, the last-resort sheet opens
  once — actor chips (companions and the target themself
  included, plus "Someone else" = unattributed) and a
  method row — and its pick becomes the session default.
  With a default set, even a manual 0 → up rides it and
  stays one tap; the caption and the change log naming the
  actor are the error-catching layer.

The DM-applied-on-behalf case dissolves under automatic
attribution: when Liora casts, the DM taps **Liora's** Cast
button and picks Milo — the cast log names Liora, the event
records Liora, and per 3A nobody is awarded. The account
that tapped is never the answer; under Amendment 2 it is
never even asked.

### 4f. What deliberately does NOT change

- DM Party panel: stays read-only. It's a status screen;
  the capture surfaces are the cards and the tracker, where
  the hands already are.
- Character editor: typing HP stays a non-event (8A —
  left open on Nathan's word).
- Non-healing spell casting: untouched (see §4a).
- Death-save dots: unchanged. `Help up` is the attributed
  path; the dots remain the DM's manual override.

### 4g. The friction risk, named *(Amended)*

*(Amendment 2 note: automatic attribution removes most of
this risk by construction — casts, potions, tracker heals,
and Help up carry their actor with zero added friction, so
there is nothing to route around. What follows is retained
for the one residue path, the manual HP+ of §4e, where the
default mechanism still applies.)*

The widened scope's obvious risk: **HP + is one tap today,
and any design that makes it two is a design the DM will
route around within one session** — and a routed-around
system records nothing, which is worse than a narrower
system that gets used. The mitigations, in order of how
much weight they carry: (1) the carried default keeps the
steady state at exactly one tap (§4) — the question is
asked once per session, at the first heal, when the table
is settling in rather than mid-fight; (2) the default is
visible and the log names the actor on every heal, so the
failure mode is a *seen* wrong credit, correctable by
changing the default — not silent corruption; (3) the sheet
never rides a default at a 0 → up crossing, so the moment
that carries a badge always gets a human answer; (4) if the
default is simply wrong for a given heal (someone else
stepped in), the caption is the change control — one tap on
it re-asks without healing. The residual risk is a DM who
never looks at the caption banking a session of heals to
the wrong character; the totals badge makes that visible on
the healer's profile, which is where it would be caught —
and Decision 6's alternative (an amend bar on every heal)
was rejected in the original design for producing exactly
the ignore-it pile this avoids.

---

## 5. The in-between events (already ruled, restated)

Heal events recorded from Wave 2's launch (2026-12-10) until
this system lands carry no attribution and credit the applier.
Under §3 they can never earn Lifesaver: no `lifesave` flag
exists on them, the definition will read only that flag, and
`recheck_achievements` replays events as recorded — it cannot
invent an actor. They are not edited or backfilled. If Nathan
ever wants a specific real moment honoured, that's a manual
conversation, not a migration. *(Amended)* The same events
are likewise invisible to Healing Hands (§2d): they carry no
`hp_healed` and no `attributed: true`, so the sum's filter
passes over them — healing totals, like lifesaves, start
counting the day attribution lands.

---

## 6. Decisions — ALL RULED 2026-12-10 ~18:22 PT

Nathan answered by number; the ruling is recorded at the
head of each decision below and in Amendment 2. The
recommendations are retained as the record of what was
proposed.

**1. Does stabilizing count for Lifesaver?** — **RULED (a) Yes** (Amendment 2).
A hand up / Spare the Dying leaves the target at 0 HP — no HP
gained, but they were dying and now they're not.
Options: (a) Yes, counts — "revive a downed party member" is
the badge's own text, and your hand-up example *is* a stabilize;
(b) No — Lifesaver is HP back from 0 only, stabilization is its
own good deed.
**Recommendation: (a) Yes.** Your words were "giving them a
hand up," and a hand up doesn't restore HP. Excluding it would
hold the badge back from the exact case you named.

**2. Does self-healing count?** — **RULED (a) No** (Amendment 2).
Raising *yourself* from 0 (your own potion handed to you is the
giver's act — that's covered; this is purely actor = target).
Options: (a) No — Lifesaver is about saving someone else;
(b) Yes — getting yourself back up is still a lifesave.
**Recommendation: (a) No.** The badge's name and text are about
a party member saving another. Rule 4 in §3 (actor ≠ target)
stands or falls with this.

**3. When a companion (Liora) is the one who saves them?** — **RULED (a) record faithfully, award nobody** (Amendment 2).
Companions have no player account to award.
Options: (a) Record it faithfully, award nobody — the DM is
*not* credited for Liora's save; (b) Credit the DM's account
(they run the companion); (c) Don't offer companions in the
picker at all.
**Recommendation: (a).** Crediting the DM for an NPC's heal is
the same unfairness as today, wearing a better costume. The
record still says Liora did it.

**4. Do battle-tracker heals count?** — **RULED (a) Yes** (Amendment 2).
Mid-fight revivals are where most lifesaves happen, but today
the tracker writes back with source `battle`, which the heal
trigger excludes — counting them means each attributed
tracker heal gets its own heal event at Clear Battle (§2b,
as amended — the write-back row itself stays excluded).
Options: (a) Yes, count them — attributed tracker heals are
real heals; (b) No — v1 counts card heals only, tracker later.
**Recommendation: (a) Yes.** A Lifesaver that can't be earned
in combat is a badge about quiet moments only. The fail-closed
reload behaviour keeps it honest.

**5. How much "how" do we record?** — **RULED (a) Record it** (Amendment 2).
The method list (spell / potion given / potion self / hand up
/ Spare the Dying / other) rides along in the record.
Options: (a) Record it — costs one pre-selected row in the
sheet, and it's the difference between an audit trail and a
guess if a future badge ever cares (and the card log can say
"Liora's potion brought Milo back"); (b) Who only — simpler
sheet, method gone forever.
**Recommendation: (a) Record it.** Cheap now, impossible to
reconstruct later — the same argument that built the whole
event log.

**6. Picker shape: pre-apply sheet, or post-tap amend?** — **SUPERSEDED by Amendment 2**: neither as posed — attribution is automatic from the action (cast target, item flow, turn context, tapper). The sheet survives only as the last resort on the bare manual HP+ path (§4e).
Options: (a) The sheet in §4a — tapping + on a downed character
opens it, the heal and the attribution land in one call
(recommended in §4a); (b) + applies instantly as today, then a
"who did it?" bar lingers on the card to amend the record —
one more moving part server-side, and a bar everyone learns
to ignore is a pile of unattributed heals.
**Recommendation: (a).** The question is asked at the moment
of the act, while the answer is in everyone's head, and only
ever for a 0 → up crossing.

**7. Potion strength: rolled for you, or typed by the DM?** — **RULED (a) rolled by the app, DM-adjustable** (Amendment 2).
Options: (a) The sheet rolls the potion's dice (2d4+2 standard)
and shows the roll; the DM can adjust the number before
applying; (b) The sheet just asks for an HP amount, like
today's Heal button.
**Recommendation: (a).** "Program everything that can be a
tap" — the app knows what a Potion of Healing does. (Scope,
as amended: the rolled-amount rule covers both potion flows —
Give potion, and drinking your own while standing, which
Amendment 1 brought into scope in §4c. Automating *non-healing*
inventory items is still a separate, bigger item-automation
project.)

**8. The editor loophole: leave it, or close it?** — **RULED (a) Leave it** — Nathan: "if they want to cheat to get an achievement I don't care" (Amendment 2).
Typing HP in the full character editor writes no change row,
so an editor heal can never earn Lifesaver (same as today).
Options: (a) Leave it — the editor is sheet maintenance and
corrections, the play paths are the cards and the tracker;
(b) Close it — route editor HP changes through the same
attribution sheet.
**Recommendation: (a) Leave it.** Fail-closed is the tracker's
standing posture: an unrecorded moment earns nothing, and
nobody plays the game through the editor mid-fight.

**9. Who may attribute?** — **SUPERSEDED by Amendment 2**: attribution is automatic, not a permission. Nobody names anybody; the action records its actor (§4).
Options: (a) The DM can name any actor (they run the table,
companions included); a *player* using Give potion / Help up
on someone else's card is locked to their own character as
the actor — they can only claim their own deeds; (b) DM only,
players ask the DM to record it; (c) Anyone can name anyone.
**Recommendation: (a).** It's the difference between the
system recording what happened and the system taking the
DM's word for what happened — and it lets Sylvie's player
give Milo a potion from her own phone, mid-game, without
passing a phone around. (c) is a farming hole; (b) makes the
DM a bottleneck for other people's badges.

**10. A ranking badge for total healing — Healing Hands (§2d).** — **RULED: badge approved** (10d); sub-rulings below (Amendment 2).
Added by Amendment 1, on your words: healing totals as "a
ranking achievement… for people that like to play the support
roles." The badge itself: tiered on cumulative HP healed,
Roman-tier pattern, working name **Healing Hands**, tiers
25 / 50 / 100 / 200 / 350 / 500 / 750 / 1,000 / 1,500 /
2,000 / 3,000 / 5,000. Four sub-decisions ride with it:

**10a. Whose healing counts — others, or self too?** — **RULED (a) Others only**.
Options: (a) Others only — the badge is about supporting the
party; your own Second Wind or self-drunk potion is keeping
yourself up, not supporting anyone; (b) All healing,
including self — simpler to explain ("HP you restored,
period"), and self-heals are already recorded either way.
**Recommendation: (a) Others only.** The badge exists to
recognise a play style — the person who spends their turn
and their spells on *other people's* hit points. Self-healing
is already its own reward (you're standing), and counting it
would let a self-sufficient fighter out-rank the cleric who
kept the whole party alive. Mechanically it's one computed
flag (`healed_other`, §2a) in the badge's filter — the
self-heal records still exist, they just don't feed this
ladder.

**10b. Overheal: rolled amount, or HP actually restored?** — **RULED (a) Effective only**.
A 14-point Cure Wounds into an ally missing 3 HP — does the
healer bank 14 or 3? Options: (a) Effective only — HP
actually restored (`hp_after − hp_before`); (b) Rolled —
what the dice said, overheal included.
**Recommendation: (a) Effective only.** Three reasons: it's
the honest measure of what the healing *did*; it can't be
farmed by dumping big heals into nearly-full allies; and
it's free — `hp_before`/`hp_after` are already in every
record, so the effective amount is computed by the trigger
(`hp_healed`, §2a) with no path reporting its own number. A
side benefit: it rewards healing the people who are actually
hurt, which is the support instinct the badge is for.

**10c. Tier label: the HP amount, or a Roman rank?** — **RULED (a) Show the amount**.
The tiers here are HP totals (25…5,000). The app's
bare-number display renders "Level ⟨Roman⟩" — right for
levels and counts, wrong at this size ("Level D" for 500).
Options: (a) Show the amount — "500 HP healed," the way
Treasure Hunter's tiers are GP amounts; (b) Rank I–XII,
hiding the amounts behind the rank.
**Recommendation: (a) Show the amount.** A support player
knows exactly what "1,000 HP healed" means and can watch the
next tier coming; a bare rank hides the score the badge is
about. (If you'd rather every tiered badge read the same
way, (b) is a display-only change — the stored tiers are the
amounts either way.)

**10d. Name and thresholds — as proposed?** — **RULED: approved as proposed** ("Healing Hands", 25 → 5,000).
"Healing Hands," tiers 25 → 5,000 as listed in §2d (tier I
inside the first real support session, 500 ≈ a campaign of
steady supporting, 5,000 a career summit). Alternatives on
the name: *The Mender*, *Field Medic*, *Guardian Angel*,
*Combat Medic*.
**Recommendation: approve as proposed**, or rename / retune
by number — thresholds are data, changeable later without
touching code, and awards already earned are never revoked
by a retune (the standing tier rule).

---

## 7. Build order (mirrors Wave 2)

Status: decisions answered and LOCKED (Amendment 2);
clone rehearsal (Steps 0–3) authorised 2026-12-10.
Activation (Step 4) and the production run (Step 5) each
still need Nathan's separate Go.

**Step 0 — Clone refresh.** Re-copy production to the clone
project first (standing rule: the clone cannot prove what it
doesn't match). Capture the deployed bodies of
`apply_character_change` and the §4 trigger
(`pg_get_functiondef`) and save the diffs to the rehearsal
report — capture-and-diff is a gate, not a check.
*(Amended)* The capture list also includes
`evaluate_achievements` and `validate_achievement_definitions`
— Step 1 §5 touches both for the `sum_payload` rule type,
and they get the same verbatim-body treatment.

**Step 1 — Migration (one chunk, idempotent, one transaction).**
- §1 `apply_character_change`: add `p_actor_character_id` /
  `p_method` (defaulted, backwards-compatible), same-table
  validation, meta write. Body otherwise verbatim — re-diffed
  against the captured deployed body.
- §2 Replace `trg_achievement_heal`: attribution-aware version
  (§2b) emitting the full amended payload (`hp_healed`,
  `healed_other`, `attributed`, `lifesave`), and the companion
  no-award rule (Decision 3). The `source = 'battle'`
  exclusion stays absolute — no carve-out.
- §3 `stabilize_character` RPC (Decision 1 determines whether
  its events carry `lifesave: true`; the RPC ships either way
  if Help up ships).
- §4 *(Amended)* `record_heal_attribution` RPC (§2b):
  validates same-table actor/target, emits a `heal` event
  directly, changes no HP, idempotency key
  `battle-heal:<battle_key>:<seq>`.
- §5 *(Amended)* **Evaluator: the `sum_payload` rule type**
  (§2d) — new branch in `evaluate_achievements`, the
  `rule_type` CHECK constraint extended,
  `validate_achievement_definitions()` + the definitions row
  trigger taught the new type. Bodies otherwise verbatim —
  re-diffed against captured deployed bodies like §1.
- §6 *(Amended)* Insert the `healing_hands` definition row
  **inactive** (activation is Step 4, with Lifesaver).
- §7 Post-checks: both definitions still inactive at this
  step; validator clean; RLS untouched; a probe asserts a
  pre-system heal event (fixture copied from the live shape)
  has no `lifesave` flag and contributes nothing to a
  `sum_payload` sum.
- **Activation is NOT in this chunk.** It is Step 4, after the
  app ships — the Wave 2 J1 lesson: never activate a rule
  before the capture path that feeds it is live.

**Step 2 — App changes, staged as patches** (as Wave 2 did
while other work was in flight). *(Rewritten by Amendment 2
for automatic attribution.)*
- **Cast-with-target for healing spells (§4a):** the healing
  spell list + dice table; target picker in
  `castSpellAtLevel` / `castCantrip` before the slot spends;
  rolled healing applied to the target via `callApplyChange`
  with the new actor params (actor = caster, method =
  `spell`); Spare the Dying routes to `stabilize_character`.
- `callApplyChange` gains optional actor/method arguments,
  passed through to the RPC's new params; every existing
  caller is unchanged without them.
- **Potions (§4c):** `useItem` on a healing potion rolls and
  applies (`potion_self`, full-HP guard); the **Give potion**
  flow (giver pick from carriers, roll shown/adjustable,
  item consumed from the giver, HP applied with
  `potion_given`).
- **Help up (§4d)** on downed cards → `stabilize_character`
  (player: own character, no picker; DM: helper pick).
- **Tracker attribution (§4b):** `battleHealLog` list beside
  `battleTrack` (target, turn-context actor, method, HP
  before/after per heal), emitted at Clear Battle via
  `record_heal_attribution` alongside `recordCombatOutcome`
  — the write-back path itself is untouched.
- **Residue path (§4e):** the session default + caption on
  card HP controls, and the last-resort sheet for a cold
  manual 0 → up only.
- Change-log rendering picks up the attribution the meta now
  carries ("Brought back by Liora (potion)") — display only,
  the log already reads meta.

**Step 3 — Clone rehearsal, per-path tests.** Disposable
fixtures, real signed-in sessions, asserted *before* any
recheck: attributed card heal from 0 → Lifesaver-capable event
to the right account (definition still inactive: no award
yet); unattributed heal → event as today, no flag; self-heal →
per Decision 2; companion actor → per Decision 3, DM not
credited; tracker heal + write-back → counted or not per
Decision 4; Give potion decrements the giver's inventory once
and heals once; Help up → target stable, actor recorded;
double-tap / retry → one event (idempotency keys); editor-typed
HP → no event; **regression: all six live Wave 2 badges and the
Wave 1 set still award on their fixtures**, and the pre-system
fixture event earns nothing under a full recheck.
*(Amended) Additional fixtures for the widened capture:*
ordinary (above-0) card heal under a session default → attributed
event with correct `hp_healed`, **and the tap count is one**;
first-heal-of-session → sheet opens, pick becomes the default;
tracker battle where one target is healed by **two different
actors** with damage in between (the 20 → 5 → +7 → +6 case) →
two per-heal events with the right actors and amounts, net
write-back row emits nothing; retried Clear Battle → no
duplicate `battle-heal` events; overheal (roll 14 into 3
missing) → `hp_healed` = 3; self-drunk potion → attributed
self-heal event, excluded from the Healing Hands sum by the
`healed_other` filter; unattributed heal → excluded from the
sum by the `attributed` filter; a fixture user crossing the
25 and 50 tiers mid-sequence → both tiers award in order, and
a full recheck reproduces exactly the same awards (sum is
event-replay-safe); the validator accepts a well-formed
`sum_payload` definition and rejects one missing
`value_field`.

**Step 4 — Activation (separate small migration, Nathan's Go
required again).** Update the `lifesaver` definition:
`flag_field = 'lifesave'`, `active = true`; *(amended)* flip
`healing_hands` active in the same step; post-check asserts
22 active definitions and that a recheck over the fixture
pre-system events awards zero Lifesavers and zero Healing
Hands tiers.

**Step 5 — Production run + device check.** Same shape as the
Wave 2 PROD-RUN report. Nathan's phone check: drop Milo to 0,
have Sylvie give him a potion from Angela's phone (or the DM
sheet naming Sylvie), watch the badge land on the right
account; Help up a downed character and confirm the card shows
Stable with the helper named in the log; *(amended)* an
ordinary above-0 heal from the DM's phone applies in one tap
with the "Heals by" caption naming the right character, and
the healer's Healing Hands progress moves by the HP actually
restored.

---

*End of design. LOCKED 2026-12-10 (Amendments 1–2, §6
rulings). Clone rehearsal:
`achievement-rehearsal/2026-12-10-healing/REPORT.md`.*
