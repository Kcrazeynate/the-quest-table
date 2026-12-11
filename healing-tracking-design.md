# Healing & Revival Attribution Tracking — Design

Status: **Design only. Nothing built, migrated, or deployed.**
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

- **Working name: "Healing Hands"** (key `healing_hands`).
  Alternatives if Nathan wants a different flavour: *The
  Mender*, *Field Medic*, *Guardian Angel*, *Combat Medic*.
  (Not *Lifeline* — too close to Lifesaver, and the two badges
  will sit side by side.)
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
- **Tier display** is a genuine sub-decision (10c): the stored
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

## 4. Capture UX, per path

Locked principles applied: program everything that can be a tap;
one writer per field; every tap gives visible feedback; the
button rule (a switch shows its state, an action button shows
its result).

*(Amended — this section was rewritten for Amendment 1.)*
Original design goal: zero extra taps for an ordinary heal,
with the attribution question appearing only at a 0 → up
crossing. Nathan's widening makes *every* heal carry an actor,
so that goal is now impossible in its literal form — the
design instead defends the next best thing, stated plainly:

> **Steady state: zero extra taps. The cost is paid once per
> session, not once per heal.**

The mechanism is a **carried default**: the app remembers the
last actor + method named for a heal at this table (in memory
only — it dies on reload or table switch, so a stale default
can never quietly fabricate credit across sessions) and
applies it to ordinary heals automatically. The default is
always **visible where the hands are**: a small caption by the
HP controls — "Heals by Liora · spell — tap to change" — and
the change log names the actor on every heal ("Healed by
Liora (spell)"), so a wrong default is seen and corrected,
not silently banked. Three moments still ask outright,
because a default is not good enough there:

- **The first heal of a session** (no default yet): the sheet
  opens, one pick sets the default, every later ordinary heal
  is one tap again.
- **Every 0 → up crossing**: the sheet always opens (§4a) —
  a lifesave is a badge moment, and it never rides a default.
- **A player acting from their own phone** (Give potion /
  Help up): no question at all — the actor is locked to
  their own character (Decision 9), which is not a default
  but a fact.

Inference where the app genuinely knows: if a healing spell
was cast at this table in the last minute (the cast is
logged on the caster, path 5), the sheet and the default
**pre-select that caster with method `spell`** — a
pre-selection the human confirms by applying, never a silent
attribution. Whose *turn* it is in the tracker works the same
way (§4b). Everything else the app might "guess" — the table's
usual healer, the highest-Wisdom character — is deliberately
**not** inferred: a guessed actor is a fabricated badge.

**Tap-cost summary** (HP + is one tap today; that is the
baseline this design is judged against):

| Path | Today | After | Extra |
|---|---|---|---|
| Card heal, ordinary, default set | 1 tap | 1 tap | **0** |
| Card heal, first of session | 1 tap | sheet + pick + apply | +2, once per session |
| Card heal, 0 → up | 1 tap | sheet + pick + apply | +2 (the sheet from the original design) |
| Tracker heal, ordinary | amount + Heal | amount + Heal | **0** (turn/default attribution) |
| Tracker heal, 0 → up | amount + Heal | sheet + pick + apply | +2 |
| Give potion (any target) | *(doesn't exist)* | pick giver (pre-picked if one carrier) + confirm | new flow, 1–2 taps |
| Own potion, standing | 1 tap (Use, no HP) | 1 tap (Use — roll shown, HP applied) | **0** |
| Help up | *(doesn't exist)* | pick helper (locked for players) + confirm | new flow, 1–2 taps |

The one path that **cannot** attribute without friction is
the plain card + with no default and no recent cast — a cold
start. The design's answer is the one-time sheet above, not
a guess. Every other path either knows, carries, or asks at
a moment where asking is the point.

### 4a. Character card HP + (path 1) — defaults, and the "Who brought them back?" sheet

For an ordinary heal (target above 0), **+ applies exactly as
today, in one tap**, carrying the session default actor +
method into `apply_character_change`. The caption by the HP
controls shows who will be credited; tapping the caption
opens the sheet to change the default without healing.

When the DM taps **+** (or enters a heal amount) on a character
whose HP is **0**, and the result would take them above 0, the
tap opens one small sheet instead of applying silently —
default or no default:

> **Bring Milo back**
> HP: [ − ] 4 [ + ]
> Who did it?
> [ Liora ] [ Sylvie ] [ Milo himself ] [ Someone else ]
> How? [ Spell ] [ Potion ] [ Other ] *(method row — Decision 5;
> pre-selected sensibly per entry path, one tap to change)*
> [ **Bring him back** ]

One tap on a name, one on the gold button — two taps total for
the whole revival, and the HP change + attribution go through
`apply_character_change` in a single call. Tapping away / ✕
applies nothing (the sheet *is* the heal; there's no
half-applied state to amend later — this is why the picker is
pre-apply, not a post-hoc amend bar; see Decision 6).

Defaults in the sheet: HP amount pre-filled with the tapped
delta. No actor pre-selected — a wrong default is a wrong
badge, and the carried session default is **not** carried
into this sheet — with one exception: a healing spell cast at
this table in the last minute pre-selects its caster with
method `spell` (the cast is a logged fact, and the gold
button still has to be tapped by a human who can see the
pre-selection). The actor chips list every other character
at the table **including companions** (Liora is a legitimate
answer — §2c), plus the target themself, plus "Someone else"
(records `method: other`, `attributed: false` — an off-sheet
NPC or the DM's narration; honest, and earns nothing).
Whoever is picked here also becomes the session default for
ordinary heals — the sheet is how the default gets set.

### 4b. Battle tracker Heal (path 2)

The tracker already has a Heal amount button per combatant.
*(Amended)* **Every** heal on a party-character combatant now
records an entry in the battle's in-memory attribution list
(target, actor, method, tracker HP before/after that heal),
held next to `battleTrack`; at Clear Battle the entries are
emitted per-heal via `record_heal_attribution` (§2b) — *not*
through the write-back row.

Attribution in the tracker defaults from the one thing the
tracker genuinely knows: **whose turn it is.** A heal applied
while a party character's turn is current defaults to that
character (heals overwhelmingly happen on the healer's own
turn), with method carried from the session default; if the
current turn belongs to an enemy or nobody, the session
default carries instead. The Heal popover shows the actor it
will record ("by Sylvie · spell — tap to change") — same
cost as today: type the amount, tap Heal. When the target
combatant is a party character at 0 HP and the heal takes
them up, the full sheet opens instead (actor chips + amount,
method row) — a mid-fight revival is still a badge moment.
If the sheet is dismissed, the heal applies unattributed —
the fight never waits on bookkeeping.

### 4c. "Give potion" on a character's card (paths 4 + 1)

A new action button on a character's card — primary on a
**downed** character's card, *(amended)* available on any
card, since potions heal the merely-hurt too and every heal
now counts toward the totals — visible when at least one
*other* character at the table is carrying a healing potion
(inventory line matching the potion names the app already
displays — healing potions are the ones the party actually
carries: the 4× Potion of Healing in the current party's
hands, and their greater/superior kin by name):

> **Give potion** → sheet: Who gives it? [ chips of carriers —
> if only one carrier, pre-selected ] → the potion's healing is
> rolled for you (2d4+2 for a standard potion, shown on the
> sheet, DM-adjustable before applying — Decision 7) →
> [ **Give it** ]

Applying does three things, each through its existing writer:
removes one potion from the giver's inventory (kind `item`,
today's `useItem` machinery), applies the HP to the target with
`actor = giver, method = potion_given`, and shows the result on
both cards. The giver can be a player tapping on their own
phone: the action is offered to the giver's owner as well as
the DM, with the actor locked to *their* character (Decision 9)
— that's the moment Nathan described, a non-healer helping
someone up with what's in their pack, and it shouldn't need the
DM's phone to happen.

*(Amended)* **Drinking your own potion now heals you.** Under
the widened scope, Use on a healing potion (owner or DM
tapping) rolls the potion's dice (Decision 7), applies the HP
through `apply_character_change` with `actor = the drinker,
method = potion_self`, and consumes the item — the roll and
the new HP show on the card, same single tap as today's Use.
Two guards: at full HP the tap warns "already at full health"
and consumes nothing (a 0-effective heal shouldn't eat a
potion or pad a total — and `hp_healed` would be 0 anyway);
and the heal counts toward the drinker's *own* record only
as a self-heal — it feeds no lifesave (Decision 2) and, per
the §2d recommendation, no ranking total either (Decision
10a). A character at 0 still cannot use their own potion —
in the fiction they're unconscious; someone has to give it
to them, and that someone is the actor.

### 4d. "Help up" on a downed character's card (path 6)

A second new action button on a downed character's card:

> **Help up** → sheet: Who helps? [ chips — for a player, their
> own character pre-selected and locked; the DM may pick
> anyone, companions included ] → How? [ By hand (Medicine) ]
> [ Spare the Dying ] → [ **Help them up** ]

Calls `stabilize_character` (§2b): the target's card shows
**Stable**, death-save successes read 3, the helper is recorded.
Whether it also *earns* Lifesaver is Decision 1 — the record is
written either way, so the ruling can be applied at activation
without re-recording anything.

### 4e. The DM-applied-on-behalf case

This is the everyday case, not an edge case: the DM runs Liora,
Liora casts Cure Wounds, the DM taps Milo's +. Under §4a the
sheet asks "Who did it?" and the DM taps **Liora**. The change
row records Liora as actor; per §2c/Decision 3 no badge is
awarded to anyone, and — critically — **the DM is not credited**
the way today's trigger would credit them. Same flow when the
DM applies a heal on behalf of a *player* character whose
player is away from their phone: tap Sylvie, Angela earns it.
The account that tapped is never the answer to "who did it?" —
the character is.

### 4f. What deliberately does NOT change

- DM Party panel: stays read-only. It's a status screen; the
  capture surfaces are the cards and the tracker, where the
  hands already are.
- Character editor: typing HP stays a non-event (Decision 8).
- Spell casting: casting Cure Wounds still just spends the
  slot. The *healing* is captured where HP moves (§4a/§4b),
  with `method: spell` — bolting target-picking onto the cast
  button would tax every cast. The cast does leave one useful
  trace: a healing-spell cast in the last minute pre-selects
  its caster in the sheet and the session default (§4) — a
  fact the app logged, offered for confirmation, never
  silently applied.
- Death-save dots: unchanged. `Help up` is the attributed
  path; the dots remain the DM's manual override.

### 4g. The friction risk, named *(Amended)*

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

## 6. Decisions for Nathan

Answer by number. Each has my recommendation; none is decided
until you say so.

**1. Does stabilizing count for Lifesaver?**
A hand up / Spare the Dying leaves the target at 0 HP — no HP
gained, but they were dying and now they're not.
Options: (a) Yes, counts — "revive a downed party member" is
the badge's own text, and your hand-up example *is* a stabilize;
(b) No — Lifesaver is HP back from 0 only, stabilization is its
own good deed.
**Recommendation: (a) Yes.** Your words were "giving them a
hand up," and a hand up doesn't restore HP. Excluding it would
hold the badge back from the exact case you named.

**2. Does self-healing count?**
Raising *yourself* from 0 (your own potion handed to you is the
giver's act — that's covered; this is purely actor = target).
Options: (a) No — Lifesaver is about saving someone else;
(b) Yes — getting yourself back up is still a lifesave.
**Recommendation: (a) No.** The badge's name and text are about
a party member saving another. Rule 4 in §3 (actor ≠ target)
stands or falls with this.

**3. When a companion (Liora) is the one who saves them?**
Companions have no player account to award.
Options: (a) Record it faithfully, award nobody — the DM is
*not* credited for Liora's save; (b) Credit the DM's account
(they run the companion); (c) Don't offer companions in the
picker at all.
**Recommendation: (a).** Crediting the DM for an NPC's heal is
the same unfairness as today, wearing a better costume. The
record still says Liora did it.

**4. Do battle-tracker heals count?**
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

**5. How much "how" do we record?**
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

**6. Picker shape: pre-apply sheet, or post-tap amend?**
Options: (a) The sheet in §4a — tapping + on a downed character
opens it, the heal and the attribution land in one call
(recommended in §4a); (b) + applies instantly as today, then a
"who did it?" bar lingers on the card to amend the record —
one more moving part server-side, and a bar everyone learns
to ignore is a pile of unattributed heals.
**Recommendation: (a).** The question is asked at the moment
of the act, while the answer is in everyone's head, and only
ever for a 0 → up crossing.

**7. Potion strength: rolled for you, or typed by the DM?**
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

**8. The editor loophole: leave it, or close it?**
Typing HP in the full character editor writes no change row,
so an editor heal can never earn Lifesaver (same as today).
Options: (a) Leave it — the editor is sheet maintenance and
corrections, the play paths are the cards and the tracker;
(b) Close it — route editor HP changes through the same
attribution sheet.
**Recommendation: (a) Leave it.** Fail-closed is the tracker's
standing posture: an unrecorded moment earns nothing, and
nobody plays the game through the editor mid-fight.

**9. Who may attribute?**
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

**10. A ranking badge for total healing — Healing Hands (§2d).**
Added by Amendment 1, on your words: healing totals as "a
ranking achievement… for people that like to play the support
roles." The badge itself: tiered on cumulative HP healed,
Roman-tier pattern, working name **Healing Hands**, tiers
25 / 50 / 100 / 200 / 350 / 500 / 750 / 1,000 / 1,500 /
2,000 / 3,000 / 5,000. Four sub-decisions ride with it:

**10a. Whose healing counts — others, or self too?**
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

**10b. Overheal: rolled amount, or HP actually restored?**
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

**10c. Tier label: the HP amount, or a Roman rank?**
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

**10d. Name and thresholds — as proposed?**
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

## 7. Build order (when approved — mirrors Wave 2)

Nothing here runs until the decisions above are answered and
Nathan gives the Go, same as Wave 2.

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
while other work was in flight):
- The revival sheet (§4a) on card HP + and tracker Heal (§4b),
  actor chips from the table roster, method row (Decision 5).
- *(Amended)* The carried session default (§4): in-memory
  actor + method per table, the "Heals by …" caption by the
  card HP controls and in the tracker Heal popover, ordinary
  heals passing the default through `apply_character_change`,
  recent-healing-cast pre-selection.
- *(Amended)* Battle in-memory attribution **list** (one
  entry per heal), emitted at Clear Battle via
  `record_heal_attribution` (§2b) — the write-back path
  itself is untouched.
- Give potion (§4c) and Help up (§4d) buttons — Give potion
  on any card, Help up on downed cards — with the
  player-locked actor rule (Decision 9).
- *(Amended)* Own-potion Use applies its rolled HP with
  `method: potion_self` and the full-HP guard (§4c).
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

*End of design. Awaiting Nathan's answers to §6, Decisions
1–10 (Decision 10 and §2d/§4 as amended 2026-12-10).*
