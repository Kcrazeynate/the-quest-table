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
type, no new table, no evaluator change.** The registry row, the
rule shape, and the §4 trigger already exist. Attribution rides
the plumbing that already carries `hp_from`/`hp_to`.

### 2a. What a revival record needs

| Fact | Where it lives | Notes |
|---|---|---|
| Who acted — **character** | `character_changes.meta.actor_character_id`, copied into the `heal` event payload | The actor is a *character*, not an account: Liora can be the actor even though the DM's finger tapped. The earner's account is derived server-side from that character's row (`user_id`), never passed by the browser |
| Who acted — **account** (earner) | The `heal` event's `user_id`, as today | Resolved by the trigger from the actor character. Companions have no account — see §2c |
| Who was helped | `character_id` on the change row / `target_character_id` in the payload (exists today) | |
| How | `meta.method` → payload `method`: `spell` (spell or class feature — Lay on Hands, Second Wind-style features land here unless Decision 5 splits them), `potion_given`, `potion_self`, `help_up` (stabilize by hand / Medicine), `spare_the_dying`, `other` | Captured at the tap, never inferred later |
| How much HP | `hp_before` / `hp_after` (exist today); for a stabilize, `hp_after = 0` with `stabilized: true` | |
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

**Battle write-back (path 2) needs one deliberate change.** The
blanket `source = 'battle'` exclusion stays for ordinary
write-backs (a sync is not a heal act), **but** a write-back row
that carries validated attribution in its meta is a real heal
that happened in the tracker during the fight, and the upgraded
trigger treats it as one. The app accumulates attributions
in-memory during the battle (combatant → actor + method, set by
the capture UX in §4) and passes them through `writeBackOne`'s
existing `callApplyChange`. Fail-closed like the Wave 2 battle
tracker: page reload mid-battle loses the in-memory attributions,
the write-back lands unattributed, no lifesave — annoying, never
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

---

## 4. Capture UX, per path

Locked principles applied: program everything that can be a tap;
one writer per field; every tap gives visible feedback; the
button rule (a switch shows its state, an action button shows
its result). Design goal: **zero extra taps for an ordinary
heal; the attribution question appears only at the one moment
it matters — a character crossing from 0 HP up.**

### 4a. Character card HP + (path 1) — the "Who brought them back?" sheet

When the DM taps **+** (or enters a heal amount) on a character
whose HP is **0**, and the result would take them above 0, the
tap opens one small sheet instead of applying silently:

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
pre-apply, not a post-hoc amend bar; see Decision 6). Heals on
anyone above 0 HP never see this sheet: the + button behaves
exactly as today.

Defaults: no actor pre-selected (a wrong default is a wrong
badge), HP amount pre-filled with the tapped delta. The actor
chips list every other character at the table **including
companions** (Liora is a legitimate answer — §2c), plus the
target themself, plus "Someone else" (records `method: other`,
`attributed: false` — an off-sheet NPC or the DM's narration;
honest, and earns nothing).

### 4b. Battle tracker Heal (path 2)

The tracker already has a Heal amount button per combatant.
When the target combatant is a party character at 0 HP and the
heal takes them up, the same sheet opens (actor chips + amount,
method row), the combatant's HP updates as today, and the
attribution is held in the battle's in-memory tracker next to
`battleTrack`. At Clear Battle, `writeBackOne` passes it
through, and the upgraded §4 trigger counts it (§2b). If the
sheet is dismissed, the heal applies unattributed — the fight
never waits on bookkeeping.

### 4c. "Give potion" on a downed character's card (paths 4 + 1)

A new action button on a **downed** character's card, visible
when at least one *other* character at the table is carrying a
healing potion (inventory line matching the potion names the
app already displays — healing potions are the ones the party
actually carries: the 4× Potion of Healing in the current
party's hands, and their greater/superior kin by name):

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

Self-service while *not* down stays as today (Use just consumes
the item — no HP automation in v1 beyond this flow; see
Decision 7's scope note). A character at 0 cannot use their own
potion — in the fiction they're unconscious; someone has to
give it to them, and that someone is the actor.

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
  button would tax every cast for a question only revivals
  need answered.
- Death-save dots: unchanged. `Help up` is the attributed
  path; the dots remain the DM's manual override.

---

## 5. The in-between events (already ruled, restated)

Heal events recorded from Wave 2's launch (2026-12-10) until
this system lands carry no attribution and credit the applier.
Under §3 they can never earn Lifesaver: no `lifesave` flag
exists on them, the definition will read only that flag, and
`recheck_achievements` replays events as recorded — it cannot
invent an actor. They are not edited or backfilled. If Nathan
ever wants a specific real moment honoured, that's a manual
conversation, not a migration.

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
trigger excludes — counting them means attributed write-backs
become heal events (§2b).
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
tap" — the app knows what a Potion of Healing does. (Scope:
this covers the Give-potion flow on a downed character.
Drinking your own potion while standing stays Use-as-today in
v1; automating every inventory drink is a bigger item
automation project.)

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

**Step 1 — Migration (one chunk, idempotent, one transaction).**
- §1 `apply_character_change`: add `p_actor_character_id` /
  `p_method` (defaulted, backwards-compatible), same-table
  validation, meta write. Body otherwise verbatim — re-diffed
  against the captured deployed body.
- §2 Replace `trg_achievement_heal`: attribution-aware version
  (§2b), including the attributed-`battle` write-back carve-out
  (Decision 4) and the companion no-award rule (Decision 3).
- §3 `stabilize_character` RPC (Decision 1 determines whether
  its events carry `lifesave: true`; the RPC ships either way
  if Help up ships).
- §4 Post-checks: definition still inactive at this step;
  validator clean; RLS untouched; a probe asserts a pre-system
  heal event (fixture copied from the live shape) has no
  `lifesave` flag.
- **Activation is NOT in this chunk.** It is Step 4, after the
  app ships — the Wave 2 J1 lesson: never activate a rule
  before the capture path that feeds it is live.

**Step 2 — App changes, staged as patches** (as Wave 2 did
while other work was in flight):
- The revival sheet (§4a) on card HP + and tracker Heal (§4b),
  actor chips from the table roster, method row (Decision 5).
- Battle in-memory attribution map, passed through
  `writeBackOne` (Decision 4).
- Give potion (§4c) and Help up (§4d) buttons on downed cards,
  with the player-locked actor rule (Decision 9).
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

**Step 4 — Activation (separate small migration, Nathan's Go
required again).** Update the `lifesaver` definition:
`flag_field = 'lifesave'`, `active = true`; post-check asserts
21 active definitions and that a recheck over the fixture
pre-system events awards zero Lifesavers.

**Step 5 — Production run + device check.** Same shape as the
Wave 2 PROD-RUN report. Nathan's phone check: drop Milo to 0,
have Sylvie give him a potion from Angela's phone (or the DM
sheet naming Sylvie), watch the badge land on the right
account; Help up a downed character and confirm the card shows
Stable with the helper named in the log.

---

*End of design. Awaiting Nathan's answers to §6, Decisions 1–9.*
