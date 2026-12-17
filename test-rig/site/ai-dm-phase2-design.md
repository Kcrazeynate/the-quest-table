# The AI DM, Phase 2 — the AI keeps the books without stopping play

**What this is:** the replacement design for Phase 2 of the live AI
DM. In Phase 2 the site AI stops being narration-only: it resolves a
turn, checks its own bookkeeping against the rules data and the live
sheets, rolls real dice in the open, and applies the result directly.
Nobody approves damage, gold, XP, items, or quest progress by tapping
a card. The DM/owner's human check comes afterwards, through an
audit-and-challenge path that never blocks play.

**Status: DESIGN — RULED by Nathan on 2026-12-16: all 10 recommendations "A", with two amendments.** Recommendation 7A stands with his instruction "as automatic as we can make it" (battle bookkeeping fully automatic — tracker-owned HP during battle, deferred XP/temp HP applied automatically when the battle ends, no manual steps). Recommendation 8 is amended: the second switch exists, but it defaults to ON whenever the AI DM is enabled — a group that wants to do its own bookkeeping turns it off deliberately. (Reading applied: at Phase 2 launch, campaigns whose AI DM is already on get bookkeeping on by default, DM seat free to turn it off.) Build mode is report-first (10A). **LAUNCHED as v477 on 2026-12-16** on Nathan's authorization (~14:08 PT: the mid-battle deferral deviation signed off, launch order ruled — small fixes first, then Phase 2; v475 Dictate and v476 safe-area launched ahead of it, and the Phase 2 client was rebased onto the live v476 tree with the rebase proven by diff in both directions). Build, six checker passes, three clone rehearsals (live model), and the start-flow screenshot walk are complete in `fix-rehearsal/2026-12-16-ai-dm-phase2/` (REPORT.md carries the launch record). The named deviation stands as launched: mid-battle gold/item/quest effects defer to the first post-battle resolution instead of applying mid-battle. Still Nathan's by hand: the two database webhooks (messages INSERT; ai_dm_collection_answers INSERT/UPDATE/DELETE → the gemini-ai function, service-role Authorization header — the standard dashboard payload, NO custom body: the dashboard form cannot add one; since function v9/v10 the door routes on the payload's table + event type and recognises the service role by env-key equality or the bearer's JWT role claim, the discord-notify pattern) — until they exist, the app door carries the full flow.

## Superseded design — read this first

The first Phase 2 design in this file, written earlier on 2026-12-16,
was built around AI-proposed effect cards that a person had to
approve before anything landed. **Nathan replaced that design the
same day.** His reason, in his words: "I don't think there should be
an approval system where the people playing have to tap anything" —
"that take away from play."

This document is the redesign he approved on 2026-12-16 ("Redesign
Phase 2 with all of this"). The old design's research still informs
it — the apply-path inventory, the sanity caps as a quiet backstop,
the webhook pattern, and the battle-tracker's double-apply warning —
but its centre is gone: there are no proposal cards, no pending
effects, no approve/reject step, and no decision for a player to make
before the story can move.

A second ruling arrived while the redesign was being written and is
also locked, not open: **the AI rolls the same in-app dice as
everyone.** Every roll the AI makes is a real roll written to the
`rolls` table and visible to the whole table exactly like a player's
roll. There are no hidden server-side numbers. §8 designs that.

## How to read this document

- **Nathan's basis** (§1) is locked. It is stated first, in his words
  where he gave them, and the rest of the document designs *within*
  it. None of it is re-argued and none of it appears in the
  recommendations.
- **Recommendations** (§17) cover only the genuinely open choices
  inside that basis — about ten of them, each with its options laid
  out. Nathan rules on those one by one.
- Everything between is the design those rulings would build: the
  collection turn, the self-check, the dice, the battle rules, the
  challenge path, the state and webhook machinery, and an honest
  build shape.

**Code read for this redesign:** the Phase 1 design
(`ai-dm-live-design.md`), the deployed Phase 1 function (the v471
package's staged `gemini-ai-index.ts`, function v7 — the workspace
`supabase/functions/gemini-ai/index.ts` is the older v6 copy without
`dm_turn`), the Phase 1 SQL, the live apply path in `app.js` and the
migrations (`logEffectCalc`, `applyLogEffect`,
`apply_character_change`, `award_xp`, `set_quest_status`,
`create_quest`, `undo_character_change`,
`record_heal_attribution`), the rules data (`class-data.js`,
`levelup-logic.js`, the spell constants in `app.js`,
`enemy-reference.json`), the battle tracker and its write-back, the
`rolls` table and Dice tab, and the push system in
`~/workspace/dnd-hub-push/`. No code was changed for this study.

---

## 1. Nathan's locked basis

These are Nathan's rulings of 2026-12-16. They are the ground the
design stands on.

### 1.1 No approval system

> "I don't think there should be an approval system where the people
> playing have to tap anything." — "That take away from play."

Players never tap to approve damage, gold, XP, items, or quest
progress. The AI applies effects directly, as part of its turn, in
turn order. Bookkeeping is not a decision the table is asked to make.

### 1.2 The AI checks itself first

> "The AI is all about logic, before it makes any real changes it
> should do its own logic checks." — "It should be able to access
> the rules too."

Before any real change lands, the AI runs its own logic checks,
grounded in (a) the actual rules data the app already carries and
(b) the live character sheets and campaign state. An effect that
fails the check does not apply, and the narration must not claim it
happened. §6 designs the check; §3.2 inventories the rules data
honestly, including what the app does *not* have.

### 1.3 Dice and rules decide

> "Most of the time it's decided by the roll of the dice and the
> rules."

Players roll their own dice. The AI calls for a roll when one is
needed and rules on the real result. Rolls the AI itself makes —
NPC and enemy attacks, checks, saves, and damage — are real dice in
the app's own dice system: written to the `rolls` table with the AI
DM as the roller, in the same format and the same Dice-tab display
as any player's roll, visible to the whole table at the moment they
are used (§8). DCs and the AI's working stay in its private note,
as they do for a human DM.

### 1.4 Audit and challenge come after the fact

> "There should be a way for the DM/owner to audit/challenge the
> decision after the fact."

Every applied effect sits in the campaign's audit trail with the
rolls behind it and the AI's one-line *why*. The DM/owner can review
any AI decision later and challenge a specific one. A challenge
opens a correction path; it never pauses play, never blocks a turn,
and never requires anyone's tap for the game to continue (§10).

### 1.5 Smooth and continuous is the governing test

> "I want the play to feel smooth and continuous."

This is the design's first principle (§2). Every mechanism is judged
against it: if a player can see the machinery — a second wait, a
card, a gate, a bookkeeping question — the mechanism is wrong.

### 1.6 One person must not speak for the whole group

> "Right now one person speaks for the whole group."

Nathan's example: Angela might want to check the inn while Nathan
wants to talk to the people at the well. The app is built for people
playing from **separate locations**, who may not all respond at the
same time, and every player must feel they are playing their
individual part. So a turn **collects, then resolves**:

- One player's ordinary post does not resolve a multiplayer turn.
- Every seated player answers — with their own action (splitting the
  party is normal), with a thumbs-up endorsing another player's
  proposal, or by following along.
- A post that states a **party decision** ("the party decides to go
  talk to the people at the well") is the exception: it *is* the
  collection stated outright, and it closes the turn at once.
- When everyone has answered, the AI resolves **once**, weaving all
  the answers into one narration, with rolls and effects per thread.
- Solo play is a collection of one and resolves immediately, exactly
  as Phase 1 does today.

§4 designs the collection turn end to end. §5 designs what happens
when someone simply doesn't answer.

### 1.7 What carries over unchanged

- **Host-key billing law (v458):** the campaign owner's key pays
  first; the current table owner's key is the backstop only when the
  campaign owner has *no key connected at all*; a key that is off or
  capped never falls back; nobody's key is ever used by a table they
  no longer sit at; every call records its actor.
- **One DM per campaign.** The couples campaign stays on the
  outside-AI path. The DM seat controls the AI DM switch
  (`can_control_ai_dm`, as Phase 1 built it).
- **The existing guarded apply machinery and its audit trail** are
  the write path — same effect kinds, same revision checks, same
  `character_changes` record. §3.3 names the one place where "reuse"
  needs care: the Edge Function cannot call the existing RPCs as
  they stand, and the design says so plainly rather than pretending
  otherwise.
- **Sanity caps survive only as quiet server-side clamps** — a
  backstop that trims an out-of-bounds number and logs what it did,
  never a player-facing feature (§6.5).
- **Phase 1 narration behaviour** for campaigns that don't enable
  Phase 2 bookkeeping. Whether Phase 2 is the same switch growing up
  or a second switch is an open choice (Recommendation 8).

---

## 2. First principle: smooth and continuous

Every mechanism in this design is required to pass one test: **a
player sitting in AI Chat should experience a conversation with a
DM, and nothing else.** Concretely:

| Mechanism | How it stays invisible |
|---|---|
| Collection | Answering *is* playing — you post what your character does, tap a thumbs-up, or follow along. The only new furniture is a slim status line showing who the table is still waiting for. No modal, no card, no "submit turn" button. |
| Self-check | It runs inside the turn's own generation and validation, in the wait the table already accepts while the DM "thinks." It adds no second player-facing wait on an ordinary turn (§6.4). |
| AI dice | The AI's rolls land in the same roll log as everyone's, at the moment they are used. No dice UI, no reveal step. |
| Direct application | Effects land before the narration posts, so the sheets the players see after the reply already agree with it. Nobody applies anything by hand. |
| Audit / challenge | Lives in the campaign log and an audit view, entirely off the play path. A challenge changes nothing about the next turn except what the AI is told in its private context. |
| Absence handling | The table is never told "the system is waiting on a timer." The fiction holds, the missing player is asked, and play resumes the moment they answer (§5). |

Two honest exceptions, named rather than hidden:

1. **A turn that needs the AI's own dice takes two model calls**
   (a short plan call, the server rolls, then the resolving call —
   §8.3). The table sees one wait, somewhat longer than a plain
   narration turn. That is the price of dice that are real and
   rolled *after* the AI has committed to the action; the
   alternative — the model inventing numbers, or seeing a pool of
   faces in advance and picking its moment — breaks §1.3.
2. **A turn that calls for a player's roll pauses for that roll.**
   That is not machinery; that is D&D. The table is waiting on a
   person, in the open, the way it would at a physical table.

---

## 3. Where things stand (verified in the code)

### 3.1 Phase 1, live

Phase 1 launched as v471 on 2026-12-15 and passed Nathan's live
smoke on 2026-12-16. A `dm_turn` today:

- runs only when `campaigns.ai_dm_enabled` is on and the campaign
  has a framework snapshot; checks membership first; resolves the
  paying connection by the v458 rules and records the actor;
- claims the per-campaign lock in `ai_dm_state` (2-minute stale
  window), checks for uncovered AI Chat messages *before* billing,
  reserves the usage row, then calls gemini-3.5-flash-lite;
- assembles its context server-side: the DM contract, the framework
  snapshot, the AI's own "where things stand" note, party
  one-liners (name, race, class, level, HP, AC), active quests, met
  NPCs and places, rolls since the watermark, the battle block if a
  battle is on, and the last ~20 AI Chat messages;
- takes back `{ narration, mood, stands_note }`, posts the narration
  as **AI DM**, advances the message watermark, releases the lock.
  Its only writes are the chat post and its own state row.

Phase 2 keeps that skeleton — lock, watermark, billing discipline,
envelope, fallback — and changes what a turn *is*: a turn is now a
collection round (§4) whose resolution may also roll dice and apply
checked effects.

One Phase 1 limitation matters immediately: the party query loads
only `name, race, class, level, hp, max_hp, ac, join_mode,
dismissed`. That is enough to narrate and nowhere near enough to
check an effect. Phase 2 loads a full sheet slice server-side
(§6.3). The model still never sees keys, ids, or another player's
private data beyond what the table itself can see.

### 3.2 The rules data the app actually carries

Nathan's basis says the AI's checks are grounded in "the actual
rules data the app already carries." This is that inventory — what
exists, what shape it is in, and what is missing. The design does
not claim a complete rules engine, because the app does not have
one.

**`class-data.js`** — a generated browser global
(`window.QT_CLASS_DATA`, ~174 KB) built from verified source JSON.
Top-level keys: `backgroundSkills`, `budgets2024`, `classes`,
`crXp`, `skillList`, `xpThresholds`. Per class and subclass it
carries level rows, features with their text, saving-throw
proficiencies, resources and level grants, and spellcasting blocks
— slot tables, cantrip and prepared-spell progression.

**`levelup-logic.js`** — a pure-logic mirror that runs in the
browser and in Node: `levelForXp`, `xpProgress`, `xpForCr`,
encounter XP pricing, `grantsAtLevel`, `catchupOwed`, and spell
count parsing. The database stays the runtime authority for
level-ups; this module is the same maths in portable form.

**Spell data in `app.js`** — three different depths, honestly
distinguished:

- `HEALING_SPELLS`: exact, structured data (dice, upcasting, whether
  the casting modifier applies) for six spells — Cure Wounds,
  Healing Word, Mass Cure Wounds, Heal, Prayer of Healing, Aura of
  Vitality. This is checkable data.
- `SPELL_DESCRIPTIONS`: one-line plain-language summaries for
  cantrips and 1st-level spells. Many mention a die and an effect,
  but they are prose written for a "?" button, not mechanics a
  validator can rely on.
- `RITUAL_SPELLS` and the known/prepared progression tables: small,
  exact lists.

**`enemy-reference.json`** — per enemy: AC, HP, CR, Dexterity and
initiative modifiers, speed, and sometimes a note ("Pack Tactics").
It does **not** carry enemy actions, attack bonuses, or damage.

**Character sheets** — attacks are stored as *text lines* on the
sheet (name, attack bonus, damage, damage type in one string), not
as a structured weapon database. Inventory is text with counts
written several ways ("Healing potion x3", "3x Healing potion"),
which the app already parses for its own flows.

**The gaps, plainly:**

- There is **no complete structured spell database** — no machine-
  readable damage, save, DC, duration, area, and upcasting for the
  full spell list.
- There is **no structured weapon or armour database.** A sheet's
  attack line is the source, and only when it parses cleanly.
- Enemy reference data has **no action blocks**, so an enemy's
  attack bonus and damage must come from the campaign framework or
  not be treated as verified at all.

**What the turn can carry.** The Edge Function cannot import the
browser files as they stand — `class-data.js` assigns to `window`
and `levelup-logic.js` expects that global. Phase 2 therefore
builds a **server-portable rules extract**: a versioned JSON
generated from the same source data as `class-data.js`, deployed
with the function, carrying its source version/hash in every turn
record. The function never fetches the site's `class-data.js` over
HTTP at runtime (it could silently be a different version than the
site a player is looking at). Per turn, the function selects only
the relevant slice (§6.3) — it does not pour 174 KB into every
prompt. The deterministic validators (§6.4) work against the full
extract server-side; the model sees the compact derived facts it
needs to reason with.

### 3.3 The apply path — and the one hard seam

The writable effect kinds are exactly the ones the existing log
machinery supports. This list bounds Phase 2:

| kind | application |
|---|---|
| `xp` | through `award_xp`; level-ups fire when a threshold is crossed |
| `gold` | sheet patch |
| `hp` | sheet patch, clamped 0…max HP |
| `temp_hp` | sheet patch; a *set*, not a delta |
| `add_item` | inventory text append |
| `remove_item` | inventory text removal |

There are no existing kinds for spell slots, death saves,
conditions, or rests, and Phase 2 does not invent any (§15). Quest
progress is not a log effect: it rides `create_quest` and
`set_quest_status` (valid statuses `Active` / `Done`; completing a
quest can fire achievements and can auto-complete the campaign).

The client apply path (`applyLogEffect` → `logEffectCalc` →
`apply_character_change`, with a fresh read and one stale-revision
retry; `"party"` fans out to seated characters, skipping XP and
gold for NPC-companion targets) is careful, revision-checked, and
writes the `character_changes` audit row — from/to values, kind,
detail, amount, source, and the resulting revision — for every
change.

**The hard seam, named plainly:** `apply_character_change`,
`award_xp`, `set_quest_status`, and `create_quest` all require a
signed-in caller (`auth.uid()`) with party/campaign DM authority.
The Edge Function runs as the service role and *has no player
`auth.uid()`*. It therefore **cannot call those RPCs unchanged** —
any design that says "the function just calls the existing apply
path" is wrong against the code as read.

The design's answer (§7.2) is to split each guarded RPC into a
shared internal implementation with two thin doors: the existing
authenticated RPC (unchanged behaviour for every current caller)
and a tightly scoped service-role entry point for an AI turn, which
verifies the campaign, the turn lock token, the round, and the
effect's provenance inside the database call before it touches the
same internal code. That is **one write implementation, one audit
format, one set of patch rules** — not a second write path. But it
*is* a new entry point, and the build must rehearse it like one.
If "reuse" were taken to mean "no new entry point at all," direct
application by the function would be impossible; the alternative
would be going back to a person's app applying the effects, which
is the approval design Nathan rejected wearing different clothes.

### 3.4 Audit and reversal — what the existing data can and cannot do

`undo_character_change(p_change_id)` exists, and its limits are
strict: it is per change row (not per turn or effect group), and it
refuses unless the character's current revision still equals the
revision that change produced *and* the current field value still
equals that change's "to" value. In plain terms: **if anything
later touched the same character, an earlier change generally
cannot be auto-undone through it.** Inventory reversal restores the
whole prior inventory text only under the same condition. Quest
status is not covered by `character_changes` at all.

So the challenge path (§10) is built on a distinction the design
keeps visible:

- **Cleanly reversible** — nothing later touched the field: the
  existing undo can restore the exact prior value.
- **Correctable by compensation** — later play exists: a new,
  opposite change through the same machinery preserves the later
  play and cancels the AI's delta.
- **Not safely auto-reversible** — quest completion side effects,
  consumed items, level-up choices and grants downstream of an XP
  award, and anything later fiction has built on. These get a
  guided manual correction, never a button that promises a clean
  rewind it cannot deliver.

### 3.5 Messages, votes, and identity

- AI Chat rows are `messages` rows whose body starts with
  `[AI chat] `. A row carries a display `author` string and **no
  user id** — both insert sites in the app know the signed-in user
  but do not record it. Collection (§4) cannot attribute an answer
  to a player by matching a display name; that would be guesswork
  with bookkeeping attached. Phase 2 adds `messages.user_id`,
  written at both insert sites.
- There is **no message-reaction data anywhere** in the app. Music
  skip votes and kick votes are separate systems, not reactions.
  The thumbs-up answer (§4.3) is genuinely new state, designed as
  collection state, not bolted onto either vote system.
- Collection state likewise cannot live in the AI's prose
  `stands_note`. Who has answered is turn state; it gets real
  tables (§12).

### 3.6 Battle state

While a battle is undecided, a combatant's HP lives on the
`combatants` row, **not** on the character sheet. The app snapshots
a baseline when the battle starts, tracker heals are
attribution-logged (`battleTrack.healLog` →
`record_heal_attribution` at clear), and at clear,
`writeBackBattle` writes tracker HP back to the sheets through
`apply_character_change` with source `battle` — behind a moved-on
guard that keeps the card's HP when the sheet has been re-based
(level-up, rest) since the battle stopped owning it, and a DM
choice when the two genuinely conflict. §9 designs Phase 2's battle
behaviour around one rule: **one owner of HP at a time.**

Two battle facts shape that design: `combatants` has no temp-HP
field, and the heal-attribution record is currently assembled in a
client's memory and flushed at clear — a server-applied heal is in
nobody's `healLog` unless the design gives it a durable path (§9.3).

### 3.7 Push

Push subscriptions exist (`push_subscriptions`), and sending is
done by watcher/sender scripts under `~/workspace/dnd-hub-push/` —
polling about every five minutes inside the **09:00–21:30 PT**
window; overnight events are picked up at the 09:00 run. The
`gemini-ai` Edge Function does not send Web Push. A missing-player
nudge (§5) therefore rides the watcher pattern: the function records
that a nudge is due, a watcher-side sender delivers it. The design
does not pretend the function can buzz a phone by itself.

---

## 4. The turn model — collect, then resolve

This is the heart of the redesign.

### 4.1 Who is in a round: seated players, counted once each

A **collection round** opens when a seated player's substantive AI
Chat post proposes or reports an action, and the campaign is not in
a running battle (§9 takes over there).

The round's participants are fixed in a **snapshot** taken when the
round opens:

- A participant is a **user** (not a character) who has at least one
  seated player character at the campaign's table: a `characters`
  row for the campaign's party with a real `user_id`, not dismissed,
  `join_mode` not pending, and a player key that is not an
  NPC-companion key.
- One answer per user, however many characters they run. If a user
  runs two characters, their answer may give each character a
  different action; the resolution addresses both. If their answer
  only speaks for one of their characters, the other is treated as
  staying with that user's stated plan — the AI does not invent a
  separate significant action for the unmentioned character.
- DM-run companions are **not** participants. They have no human to
  wait for; the AI runs them as DM characters, as it does today.
- A campaign member with no seated character (a spectator, or a DM
  seat who is not playing a character) is not a participant. Their
  posts are table talk: they are included in the resolution's
  context but they neither open a round nor count as an answer.
- A player who joins mid-round joins the **next** round. A player
  whose seat is removed mid-round is marked *excused* in the
  snapshot — the round stops waiting for them, and the record says
  why, rather than pretending they answered.

The snapshot matters: without it, the denominator moves every time
someone joins, leaves, or brings in a character, and "has everyone
answered?" stops having an answer.

### 4.2 The round's life

```
post / vote / follow
        │
        ▼
  ┌───────────┐   everyone answered, or a party decision lands,
  │ COLLECTING │   or the round is released (§5)
  └─────┬─────┘
        ▼
  ┌───────────┐   the AI calls for a player's roll
  │ RESOLVING  │ ──────────────────────────────┐
  └─────┬─────┘                                ▼
        │                            ┌──────────────────┐
        │                            │ AWAITING ROLLS    │
        │                            └────────┬─────────┘
        │              rolls land (or release)│
        │◄────────────────────────────────────┘
        ▼
   narration posts, checked effects applied, round RESOLVED
```

- **Collecting.** Answers accumulate as durable state (§12), not as
  side effects of a model call. Most collection events — a second
  post, a thumbs-up, a follow — cost **no model call at all**. They
  update the round, the chat's status line, and nothing else.
- **The holding acknowledgement.** The moment a round opens, AI
  Chat shows a slim collection line under the AI DM's name — who
  has put a move on the table, and who the table is still waiting
  for, addressed to them by name: *"Sylvie is bound for the inn.
  Borg — what are you doing meanwhile?"* It is a status line, not a
  chat post: it does not enter the transcript, does not spend a
  model call, and updates live as answers land. Whether it should
  instead (or also) be a short in-fiction AI post is
  Recommendation 9.
- **Resolving.** When the round completes, exactly one resolution
  is claimed (§12.3). The AI weaves every answer into one narration.
  A resolution may pause at **awaiting rolls** (§8.2) — the attempt
  is narrated, the rolls are called for, and the outcome waits for
  real dice. Posts made while a round is awaiting rolls or
  resolving are not lost: they collect into the *next* round's
  buffer.
- **Resolved.** The narration posts, the checked effects are
  already applied (§7), the message watermark advances past every
  message the round consumed, and the next round opens with the
  prompt addressed per thread — *"Sylvie, in the inn… Borg, at the
  well… what do you each do?"*

### 4.3 The three ways to answer

**(a) Your own action post.** Any substantive post by a participant
is their answer: an action, an attempt, a question their character
asks in the fiction, a decision to wait and watch. Splitting the
party is a normal answer, not an edge case — *"I'll stay back in
case it's a trap"* is a complete answer, and the resolution gives
that thread its own rolls and consequences.

**(b) A thumbs-up on another player's proposal.** A first-class
answer, designed as collection state (§3.5):

- The thumbs-up control sits on a participant's action post **while
  its round is collecting**. It shows the count and who endorsed
  it, and it is visibly selected for the player who tapped it (the
  standing button rule: every tap gives visible feedback).
- One current endorsement per player per round. Endorsing a
  proposal *is* that player's answer: "that's what I want to do
  too." Their character goes with the endorsee's thread.
- You cannot endorse your own post — posting it was already your
  answer.
- A player may endorse **and** post; the post wins. An action post
  is the fuller answer, and it replaces the endorsement as the
  player's current answer (the endorsement is recorded as
  superseded, not silently deleted).
- If the author of an endorsed proposal changes their action
  (§4.4), the endorsement does **not** follow them to the new
  action — the endorsers were agreeing to *that* proposal. They
  return to unanswered, and the status line and nudge machinery
  treat them that way.

**(c) Follow along.** This is **distinct** from a thumbs-up, and
the design keeps it distinct on purpose. A thumbs-up endorses a
specific proposal. Following along endorses nothing: "I have no
separate move; my character goes with the group." It is available
before any proposal exists, it is the honest answer for a player
who is happy to be carried by the scene, and it carries the
restrictions of §5.3 — the character moves with the group and does
nothing significant on their own. It is offered as a small
"Follow along" control in the collection line and as ordinary text
("I go with them"), both writing the same answer record.
Recommendation 4 asks whether Nathan wants it as its own answer or
folded into the thumbs-up.

### 4.4 Changing your answer

Until a resolution is claimed, your latest word is your answer:

- A new action post supersedes your earlier action post as your
  *controlling* answer. The earlier posts stay in the round's
  context — a clarification reads as a clarification — but where
  two posts conflict, the later one governs.
- A thumbs-up can be withdrawn or moved to a different proposal.
  Withdrawing it returns you to unanswered unless you also have an
  action post.
- A follow-along can be replaced by an action post at any time
  before resolution, and an action can be withdrawn into a
  follow-along.

The moment a resolution is **claimed** (§12.3), the round's answers
freeze as the snapshot the AI resolves. A change that lands after
the claim is not an edit to a turn already being written — it is
the first answer of the next round. The claim re-reads the round's
version, so the race has exactly one winner and the loser is never
lost, only early for the next beat.

### 4.5 Party decisions — the exception that closes a round at once

A post that states a party decision **is** the collection stated
outright, so it closes the round immediately and resolves, with
everyone else marked *covered by the party decision* — not
"answered," and the record keeps the difference.

Recognition is deliberately conservative, because the two errors
cost different amounts:

- A **false positive** — treating a personal suggestion as a group
  decision — resolves the story before Angela answered. That is
  the exact defect this redesign exists to fix, done by the system
  instead of by a player. It is the expensive error.
- A **false negative** — waiting when the group had already
  decided — costs one clarifying post. It is cheap.

So the intake classifier (§12.2) closes a round only on:

1. an explicit **party-decision marker** on the post, if
   Recommendation 5 adopts one — the author's own assertion, made
   at the moment of posting; or
2. **clear decision language**: "the party decides…", "the party
   decided…", "we all head…", "we agreed to…", "we go…" — a
   first-person-plural commitment in the present or past tense,
   with no hedge.

And it never closes on hedged or proposed language, however
group-flavoured: "we should…", "could we…", "what if we…", "I
think we…", "I want us to…", "let's…" as a suggestion, or anything
with a question mark. Those are proposals; they open or join a
round like anyone else's. An ambiguous post is treated as a
personal proposal — the safe direction — and the player can always
clarify ("that was the party deciding") or use the marker.

Two further rules keep the exception honest:

- Only a **participant's** post can close a round this way. A
  spectator's "the party decides" is table talk.
- The resolution does not get to re-interpret an ordinary post as
  a party decision after the fact to skip a missing player. The
  classifier's call, made at intake, is the authority; if it said
  "proposal," the round collects.

A party-decision post also counts as its author's own answer, and
it supersedes the round's earlier proposals — the group is no
longer doing three things; it is doing the decided thing. A player
who is bound by a party decision they disagree with has the same
remedy as at a physical table — say so in the next round — and a
misused decision (one player claiming a consensus that never
happened) is exactly what the after-the-fact challenge path (§10)
and the table's own conversation are for. The design does not try
to make the software the referee of whether the group *really*
agreed; it makes the claim visible, attributed, and correctable.

### 4.6 The well and the inn, end to end

Nathan's example, walked through the design. The table is Nathan
(Borg) and Angela (Sylvie), plus a DM-run companion who is not a
participant. No battle is running.

1. **Angela posts:** *"I want to go check the inn."*
   Her post carries her user id (§3.5). Intake sees a participant's
   substantive post, no round open: a round opens with the snapshot
   {Angela, Nathan}. Angela's answer is recorded — action: check
   the inn. **Nothing resolves.** No model call has run.
   The collection line appears: *"Sylvie is bound for the inn.
   Borg — what are you doing meanwhile?"* Nathan's phone is nudged
   only if the absence ladder reaches the nudge step (§5) — not for
   an ordinary short wait.
2. **Nathan posts:** *"I want to go talk to the people at the
   well."* His answer is recorded — action: talk to the people at
   the well. The snapshot is now complete, so the round is claimed
   and the resolution runs.
3. **The resolution** (§§6–8): the AI plans both threads. Sylvie's
   thread needs a Perception or Investigation roll — the AI calls
   for it and the round moves to *awaiting rolls* with an interim
   beat: Sylvie slipping into the inn's common room, Borg crossing
   to the well. Borg's thread needs no roll yet — the well crowd
   will talk. Angela rolls in the Dice tab; the roll is a real row
   in `rolls`, linked to the request. The continuation now resolves
   both threads in one narration: what Sylvie found in the inn,
   decided by her actual roll; what the well crowd told Borg. Any
   effects — say Borg pays 2 gold for drinks, or Sylvie takes a key
   from a hook — are self-checked and applied *before* the
   narration posts (§7), so the sheets already agree with the
   story. The narration ends addressed per thread: *"Sylvie, the
   innkeeper is coming down the stairs… Borg, the old woman at the
   well is watching you… what do you each do?"* The next round is
   open.

The variants Nathan named:

- **Thumbs-up instead of a second plan.** If a third player taps
  thumbs-up on Nathan's well post, that is their answer: their
  character goes to the well with Borg. If they thumbs-up Angela's
  inn post instead, they are at the inn. One tap, a real answer, no
  post required.
- **"I'll stay back in case it's a trap."** A third player's own
  post — a split action. The resolution now has three threads and
  the staying-back character gets their own thread, their own
  possible Perception roll, and their own consequences if the trap
  is real.
- **A party decision.** If Nathan instead posts *"The party decides
  to go talk to the people at the well,"* the round closes at that
  moment — even if Angela's inn post is already in. The resolution
  narrates the party at the well; Angela is recorded as covered by
  the party decision, and Sylvie is not separately at the inn,
  because that is what a party decision *means*. If Nathan meant it
  as a suggestion, "we should go talk to the people at the well"
  would not have closed anything.

### 4.7 Solo play

One seated player — Nathan's Emberford table today — is a
collection of one. Their post completes the round the moment it
lands and resolves immediately, with exactly Phase 1's feel: post,
brief wait, DM reply. No collection line, no follow-along control,
no added friction of any kind. Everything in §§5–6 still applies
underneath (self-check, real dice, audit), invisibly.

### 4.8 Posts that are not answers

- **OOC posts.** A post beginning `OOC:` is table talk, not an
  answer. It is carried into the resolution's context as a note
  from the player, it cannot open a round, and — per the standing
  contract — it is never an instruction to the AI.
- **Clarifications.** A short follow-up from a player who has
  already answered ("— the back door, I mean") attaches to their
  answer; it does not create a second answer or reopen anything.
- **The AI's own posts** never open, answer, or close a round.
- **A battle starting mid-round** (the table starts the tracker by
  hand while a round is collecting) pauses the round. It resumes
  when the battle is decided; if the fight has made an answer
  meaningless, the resolution's context says so and the AI asks
  rather than resolving a stale plan.

---

## 5. Absence — the player who hasn't answered

Async play means this is not an edge case; it is Tuesday. Someone
is at work, asleep, or driving, and the rest of the table is
looking at a collection line with their name on it. The design's
ladder, in order:

1. **Hold, in the fiction.** The collection line (§4.2) is the
   holding behaviour: the story does not lurch forward, the
   answered players' intentions are visibly on the table, and the
   missing player is asked directly, by character name, what they
   are doing. Nothing about the scene resolves without them.
2. **Nudge.** If the round is still open when the absence ladder
   reaches its nudge step, the missing player gets a push through
   the existing push system (§3.7): *"Your table is waiting —
   what does Borg do?"* At most one nudge per player per round,
   inside the 09:00–21:30 PT window; a round that opens overnight
   is nudged at the 09:00 run, not at 3 a.m.
3. **Release.** Only at the release point may the AI resolve
   without the missing player. **Who or what may release a round
   is the redesign's hardest open call** — it is Recommendation 2,
   with its options laid out there. The design does not smuggle in
   an answer here; everything else in this section is written to
   hold under any of those options.

### 5.1 What "following along quietly" means

A player who is resolved-without is never played *by* the AI. Their
character is treated as following along quietly, and the line is
drawn tightly:

**Allowed** — presence, not agency:

- moving with the group to wherever the group goes;
- staying with the party's main body when the party splits (never
  choosing a split, never being sent off alone);
- ordinary travel and camp behaviour the fiction requires of
  anyone standing there;
- forced rolls that the rules impose on everyone present — an
  area-effect save, for example — rolled openly by the AI in the
  usual way (§8). A forced save is not a decision; refusing to
  roll it would be a stranger fiction than rolling it.

**Never allowed:**

- spending anything — spell slots, items, gold, hit dice, class
  resources;
- speaking for them in any way that matters — no dialogue, no
  promises, no opinions attributed to the character;
- voluntary checks, attacks, or class features;
- choosing a thread, a split, a risk, or a purchase;
- being singled out as a target when the fiction gives the AI a
  genuine choice of targets.

And following along is not armour: if the group walks into danger,
the character is present for it, as they would be at a real table
where their player stepped away. The AI avoids engineering harm to
an absent character, but it does not make them untouchable.

When the missing player returns, their next post is simply the
first answer of the next round. Nothing they missed needs their
approval retroactively — the same rule as the rest of Phase 2 —
and anything the table thinks the AI got wrong while they were
away goes through §10 like anything else.

### 5.2 Absence in battle

The release ladder does **not** apply in a running battle (§9). A
battle turn belongs to one combatant; if that combatant's player
is absent, the tracker waits, exactly as it would for a human DM.
The AI never takes a player character's battle turn for them. The
DM seat's existing tracker controls remain the table's way past a
stuck battle, as they are today.

---

## 6. The self-check — the AI checks itself first

### 6.1 What an effect must carry

In Phase 2 the model's resolution envelope grows up. Alongside the
Phase 1 fields (`narration`, `mood`, `stands_note`) it returns
structured claims, and every claim must carry its own grounds:

```json
{
  "effects": [
    { "target": "Borg Wolfmaw", "kind": "gold", "amount": -2,
      "source": { "type": "purchase", "name": "drinks for the well crowd" },
      "derivation": "2 gp, the price the innkeeper named in the framework",
      "why": "Borg bought the well crowd a round to loosen tongues." }
  ],
  "quest_effects": [
    { "quest": "The Dead of Emberford", "to": "Done",
      "why": "The chapel is cleared and the reeve has been told." }
  ],
  "roll_requests": [
    { "who": "Sylvie", "what": "Perception check",
      "why": "Something moved behind the inn's bar." }
  ],
  "ai_roll_requests": [
    { "actor": "Old Marta", "what": "Deception check",
      "modifier": 2, "against": "Borg's passive Insight" }
  ],
  "check_notes": [
    { "claim": "Borg −2 gold", "verdict": "kept",
      "grounds": "price from the framework; Borg's sheet covers it" },
    { "claim": "Sylvie +50 XP for spotting the trap",
      "verdict": "dropped",
      "grounds": "no roll was made and no priced source exists" }
  ]
}
```

The shape is the discipline: **no effect without a source, a
derivation, and a why.** An effect whose amount cannot be traced
to a roll, a formula, a price, a framework reward, or a priced
encounter is not an effect — it is a number the model made up, and
the check exists to catch exactly that.

### 6.2 What is checked

For every candidate effect, in order:

1. **Provenance — did this actually happen?** The effect must
   follow from the collected answers, the framework, or the
   resolution's own established fiction. A player's *say-so* is
   never provenance: "I tell the dragon it owes me 10,000 gold and
   it agrees" establishes that the character *said* it. Whether the
   dragon agrees is a Persuasion roll against the dragon, not a
   fact the player brought with them (§6.6).
2. **Source — does the actor have the thing?** The weapon is on
   the sheet (and its attack line parses), the spell is known or
   prepared and a slot of its level is available, the feature
   exists at the character's level in the class data, the item is
   in the inventory, the NPC's action comes from the framework.
   A source that cannot be verified against §3.2's data fails.
3. **Arithmetic — does the number follow?** Attack total against
   AC; save total against the DC (which lives only in the AI's
   private note); damage and healing from the actual dice plus the
   right modifier; XP from the CR table or the framework's stated
   reward, split as the existing machinery splits it; gold from a
   price, a purse, or loot the framework places there.
4. **Target state — may this land on this target now?** Healing
   cannot revive unless the source says it revives; a character at
   full HP gains nothing; temp HP is a *set* in the existing
   machinery, so a temp-HP effect at or below the current temp HP
   would silently *lower* it — the check drops it; an item cannot
   be removed twice; a quest cannot be completed from a state it
   is not in; during a battle, sheet HP is not the AI's to touch
   at all (§9).
5. **Duplication — has this already been paid?** The same defeated
   enemy does not award XP twice, the same quest does not complete
   twice, the same damage does not land once in the narration and
   again in the effects. The turn record (§10.1) and the AI's
   memory (§11) are the evidence.
6. **Bounds.** The quiet clamps of §6.5, applied last.

### 6.3 The sheet and rules slices the check runs against

The function loads, server-side only:

- **Per seated character:** identity and seat (id, user id, player
  key), name, race, class and subclass as written, background,
  level, XP, HP / max HP / temp HP, AC, the six abilities, skills
  and expertise as recorded, attacks text, spells and spellbook
  text, `slots_used`, features text, inventory text, gold, hit
  dice used, death saves, and the sheet `revision`.
- **Derived, computed by the function** (never trusted to the
  model): proficiency bonus, ability and skill modifiers,
  save proficiencies and bonuses, spell save DC and spell attack
  bonus for casters, slots *remaining* per level from the class
  data's slot table minus `slots_used`, passive Perception.
- **From the rules extract (§3.2):** the character's class and
  subclass level rows and features, XP thresholds, CR→XP for the
  encounter's enemies, the exact healing-spell table, and the
  one-line summaries for the character's own cantrips and
  1st-level spells.
- **From the campaign:** the framework snapshot, active quests
  with their ids and statuses, met NPCs and places, the battle
  block if a battle is on, and — for a named enemy — its
  enemy-reference entry (AC, HP, CR, modifiers, speed, note).

The prompt carries the compact version of this (the model needs
the facts to *reason* with); the validators carry the structured
version (the server needs the facts to *check* with). Those are
different jobs and the design does not confuse them.

### 6.4 Where the check runs — the recommended shape

Three shapes were weighed:

- **One structured generation with an explicit check stage.** The
  model drafts the resolution, then — inside the same response —
  re-examines every candidate effect against the supplied rules
  and sheet facts and emits only the survivors, with a
  `check_notes` ledger recording kept, adjusted, and dropped
  claims and their grounds. Deterministic server validators then
  re-verify everything that *can* be re-verified mechanically
  (kinds, targets, revisions, arithmetic against logged rolls,
  inventory presence, quest state, clamps) before anything
  applies. **One billed call, no added wait.** Its weakness is
  real: the checker and the checked are the same model in the
  same breath, so the check is a discipline, not an independent
  audit — which is why the server validators and the after-the-
  fact challenge path exist behind it.
- **A two-call verify.** A second model call re-checks the first
  call's draft. Stronger separation — and double the latency and
  double the call count on *every* resolution, against the daily
  cap that counts calls, to catch a class of error the server
  validators already catch mechanically. The table would feel
  this one.
- **Deterministic validation only.** No model check stage; the
  server validates form and arithmetic. Cheapest, and it cannot
  judge provenance or source at all — "the dragon agreed" is
  arithmetically perfect.

**Recommended: the first shape, with one hybrid exception.** The
ordinary resolution is one structured generation with an internal
check stage, backed by deterministic server validation. The
exception is any turn that needs the **AI's own dice**: there, a
short plan call comes first (the AI commits to the NPC/enemy
actions and returns roll requests), the server rolls real dice
(§8.3), and the resolving call — the same one-structured-
generation shape — works from the real results. That is two calls
on those turns only, and it is Recommendation 1 for Nathan to
confirm or change.

### 6.5 The quiet clamps

Sanity caps survive from the old design as **server-side clamps
only**: an over-cap effect applies *clamped*, and the turn record
logs the original, the clamped value, and the reason. Nothing
about a clamp is ever shown to a player in the moment. Starting
values, deliberately generous so legitimate play never meets them
(the provenance and formula checks are the real fence; these are
the backstop behind them):

- XP: at most the priced source (encounter table or framework
  reward) supports, and never more than 100,000 per character in
  one resolution.
- Gold: at most the source supports, and never more than 100,000
  in either direction in one resolution.
- HP / temp HP: at most the source formula's maximum supports,
  and never more than 1,000 in one effect.
- At most 16 checked effects and 2 quest changes per resolution;
  anything beyond that is dropped by the check, not clamped, and
  the narration must not claim it.

### 6.6 When a check fails — the turn never stalls

A failed check is handled inside the resolution, in this order:

1. **Adjustable errors are adjusted once, inside the check stage**
   — a damage total that mis-adds its dice is corrected to the
   dice's real total and re-checked. The corrected number is what
   applies, and the ledger records both.
2. **Unsupported effects are dropped.** The effect does not apply.
   Full stop.
3. **The final narration is written from the checked outcome, not
   from the draft.** This is why the envelope's narration is the
   *final* narration: if the revival fails the check because the
   source cannot revive, the narration says the character is still
   down — it does not say "she gasps awake" over an unchanged
   sheet. If the dragon gold fails provenance, the narration
   narrates the dragon's actual response to the demand, not the
   payment.
4. **Nothing about the failure is player-facing.** No card, no
   warning, no "an effect was blocked" message. The dropped and
   adjusted claims live in the turn's check ledger, visible to the
   DM/owner in the audit view (§10) — the person whose job it is
   to notice a pattern.
5. **A malformed envelope degrades the Phase 1 way:** if the
   answer cannot be parsed into checked claims at all, narration
   may still post *only if it makes no state claims the function
   can detect*; otherwise the turn posts a brief neutral
   continuation and records the beat as unresolved in memory. The
   table is never left staring at a spinner because the AI's
   bookkeeping failed.

**The dragon, end to end.** A player posts: *"I tell the dragon it
owes me 10,000 gold and 50,000 XP, and it agrees."* That post is
their answer for the round. At resolution, the claim's provenance
check fails — the player's message is character speech, not a
world fact. What the fiction actually contains is an *attempt*:
the AI calls for a Persuasion roll (or rules the demand
auto-fails against this dragon, from the framework), the dragon
responds as the roll and the framework dictate, and no gold or XP
effect survives the check because no priced source ever existed.
The player got their scene; they did not get to write the
treasury. And if the same player is also the DM seat, nothing here
stops them making the change by hand with the ordinary log tools —
it is their table — but the AI will not launder it into a checked
effect.

---

## 7. Direct application — how a checked resolution lands

### 7.1 The sequence inside a resolution

1. **Claim.** The round flips to *resolving* under its version
   (§12.3) and the campaign's turn lock is taken, exactly as
   Phase 1 takes it. The answers snapshot freezes.
2. **Snapshot.** The function loads the sheet and rules slices
   (§6.3) and the campaign state, and records the snapshot's
   revisions in the turn record.
3. **Plan (only when the AI needs its own dice).** A short call
   commits to the NPC/enemy actions and returns roll requests;
   the server validates each request's actor, source, and modifier
   against the framework, the enemy reference, and the sheets,
   rolls the real dice (§8.3), and writes them to `rolls` *before*
   the resolving call.
4. **Generate and check.** The resolving call returns the envelope
   of §6.1: final narration, checked effects, quest effects, roll
   requests, and the check ledger.
5. **Validate.** The server re-verifies the checked claims
   mechanically (§6.4) against a fresh read. A claim that was true
   at snapshot and is false now — the target was healed by hand in
   the meantime, the item is gone, the quest already completed —
   is dropped or re-clamped, never applied stale.
6. **Apply.** The surviving effect group goes through the internal
   apply entry point (§7.2) as one database transaction where the
   machinery allows: the campaign log entry and its `log_effects`
   rows are written, the sheet changes land through the shared
   internal implementation, and quest changes ride the shared
   internal quest implementation. The turn record stores every
   resulting `character_changes` id. If the group fails outright,
   nothing from it lands and nothing posts — the turn falls back
   to a narration that claims none of it, and the failure is in
   the turn record for the audit view.
7. **Post.** Only now does the narration post to AI Chat, the
   watermarks advance, the round closes, and the memory note is
   replaced (§11). The order is the point: **a player never reads
   that something happened before it has, in fact, happened.**

If step 5 or 6 materially changes an outcome the narration was
written around (a dropped revival, a quest already done), the
function does not post the mismatched narration. It makes one
repair call with the fresh facts and the already-logged rolls —
no new dice — and posts the corrected narration; if the repair
call itself fails, it posts a short neutral continuation that
claims none of the disputed outcomes and records the beat as
unresolved in memory. Races like this are rare; the design's rule
for them is simply *never post a narration the sheets contradict*.

### 7.2 The internal apply entry point

As named in §3.3, the existing RPCs cannot be called by the
function as they stand. The build therefore:

- extracts the validation, patch, and audit logic of
  `apply_character_change` (and the level-up logic behind
  `award_xp`, and the quest writers) into internal database
  functions that take an explicit, already-verified authorization
  context;
- keeps the existing public RPCs as thin wrappers that derive that
  context from `auth.uid()` exactly as today — **no current
  caller's behaviour changes**;
- adds one service-role-only entry point,
  `apply_ai_dm_effect_group`, granted to no client role, which
  refuses unless *all* of the following hold inside the call: the
  campaign has AI DM and Phase 2 bookkeeping enabled; the caller
  presents the campaign's current turn-lock token; the round is in
  *resolving* state under the expected version; every target
  belongs to that campaign's table; every kind is one of the six;
  and the turn id in the call matches the turn record the function
  created at claim time. It stamps every `character_changes` row
  it writes with source `ai_dm` and the turn and round ids, the
  effect's *why*, and its roll ids in `meta`;
- is **idempotent per turn**: the group carries the turn id and a
  per-effect index, and a retried call for the same turn returns
  the original change ids instead of applying twice. (XP in
  particular has no revision concept of its own; the turn id is
  what makes double-XP impossible.)

Billing is untouched by all of this: applying effects makes no AI
calls, and the resolution's calls bill the campaign host under
v458 with the triggering player as actor, exactly as Phase 1
established.

### 7.3 The campaign log entry

A resolution that applies sheet or quest effects writes a formal
campaign log entry in the same transaction — title from the AI's
short scene label, body a concise factual summary of what changed
and why — with the applied effects as its `log_effects` rows, in
the site's existing effect language. The log stays what it has
always been: the campaign's source of truth, now including the
AI's bookkeeping in the same form a human DM's entry takes. A
resolution with no effects writes no log entry; its turn record
(§10.1) is its audit trail. Battle-only HP changes write no sheet
log entry while the battle owns HP (§9); they live in the turn
record and land in `character_changes` at write-back, as tracker
HP does today.

---

## 8. Dice and rules — the rolls are real

### 8.1 The locked rule

Every roll in a Phase 2 turn is a real roll in the app's dice
system:

- **Players roll their own**, in the Dice tab, exactly as today —
  the 3D tray or the 2D roller decides the result, and `saveRoll`
  writes the row.
- **The AI rolls through the same record**: a server-side roll
  service draws each die with a cryptographic RNG (rejection
  sampling, so no face is favoured), and writes a `rolls` row in
  the *identical* shape a player's roll takes — `roller` "AI DM",
  the same label form, the same `detail` string format
  (`2d6 + 3 = 11 [rolls 4, 4]`), the same `natural` value on a
  single d20 — so the Dice tab renders it with the same row, the
  same breakdown, and the same gold-on-a-natural-20 treatment as
  anyone's roll. It is written **at the moment it is used**, before
  the narration that depends on it posts.

One honest limit, stated rather than smoothed over: an Edge
Function cannot run the phone's 3D physics tray — there is no
phone, and a closed-app turn (§12) has no device at all. "The same
in-app dice" is therefore realised as *the same system of record*:
same table, same format, same display, same visibility, same
audit. If it were taken to mean the literal physics engine, every
webhook-fired turn would be impossible by construction.

### 8.2 Player rolls — called for, then ruled on

When a resolution needs a player's roll:

- The resolving call ends that thread at the attempt and returns a
  **roll request**: who, what (ability check, skill, save, or
  attack), and the fiction's reason. The DC is recorded in the
  service-only turn record — never in anything a client can read.
- The round moves to *awaiting rolls*. The request renders in AI
  Chat as a line in the turn — *"Sylvie — Perception check"* — with
  a **Roll** button for that character's player, which opens the
  existing Dice tab flow with the roller and modifier source
  already set. The player still rolls their own dice; the button
  is a doorway, not a dice-roller of the AI's.
- The roll itself is an ordinary `rolls` row. Fulfilment is
  recorded against the request: the request-launched flow marks
  its own roll; a roll the player makes by hand in the Dice tab is
  matched to an outstanding request by campaign, roller, die, and
  time — and if the match is ambiguous, it does not auto-fulfil.
  The **first** matching roll stands; extra rolls are context, not
  re-rolls, unless a rule or feature in the data says otherwise.
- When every required roll has landed, the continuation resolves
  the round (§4.2) with the real results in context. A player who
  never rolls is an absence case (§5): the thread stays
  un-attempted — the AI does not invent a result, does not treat
  silence as failure, and on a release it narrates the delay, or
  uses a passive score where the rules data supports one.
- A roll a player volunteers *before* being asked (they rolled
  their Stealth in the Dice tab right after posting the attempt)
  satisfies a later request if type and modifier match. The AI
  rules on real dice whenever real dice exist.

### 8.3 The AI's own rolls — plan, roll, resolve

NPC and enemy rolls follow §6.4's hybrid shape, and the order is
the integrity of it:

1. **Plan.** The AI commits to the actions first, without knowing
   any results: `ai_roll_requests` — actor, action, kind of roll,
   modifier, target, and the damage formula that applies on a hit.
2. **Validate and roll.** The server checks each request against
   its source (the framework's NPC, the enemy reference, a sheet).
   A request with no verifiable source is dropped — that NPC does
   not get to act on invented numbers. Surviving requests are
   rolled by the roll service and written to `rolls` immediately,
   with their ids stored in the turn record.
3. **Resolve.** The resolving call receives the real totals and
   rules on them. It cannot re-decide the action to suit the dice,
   because the plan is already in the turn record; it narrates the
   outcome the dice produced.

**No dice pool with visible faces is retained.** The old design's
pool put pre-rolled faces in the model's context; a model that can
see the next face can choose its moment, and that is not a roll
anyone should have to trust. If the build ever pre-generates dice
for efficiency, they must be blind to the model, allocated strictly
in request order, written to `rolls` at allocation, and the unused
ones discarded unlogged — a pre-generated die that is never used
was never rolled, and must not appear in the table's log.

If the resolving call fails after the AI's rolls are already
public, the rolls stand — they were real, and the roll log says who
rolled them and what for (the turn record carries the purpose; the
narration that follows, whenever it comes, rules on those same
roll ids and never re-rolls them).

### 8.4 What the table sees

Nothing new to learn. The Dice tab shows the AI DM's rolls among
everyone's, in the same rows. The narration names outcomes, not
mechanics it should keep private: DCs stay in the AI's note, while
the *rolls themselves* — the thing Nathan's ruling makes public —
are all in the open. A challenged decision (§10) can therefore be
checked against the exact dice that produced it, by anyone at the
table, forever.

---

## 9. Battle — the tracker keeps its own book

Combat is the exception to collection, because combat already has
individual turns: the battle tracker's. Phase 2 does not collect a
round while a battle is undecided, and it does not run two systems
of turns at once.

### 9.1 Whose turn it is

- A battle is "on" when `combatants` rows exist for the campaign
  and `battle_state` carries no terminal result. In battle mode,
  a player's post is read against the tracker: a post from the
  player whose combatant's turn it is declares that combatant's
  action and triggers an AI battle resolution for it. A post from
  anyone else is recorded as a declared intent (or, where the
  fiction and the rules plainly make it a reaction, resolved as
  one) and held for their turn — it is not resolved early just
  because it was posted.
- After a player combatant's action resolves, the AI may resolve
  the consecutive NPC/enemy and DM-run companion turns that follow
  it — rolling openly (§8.3) — and stop at the next player
  combatant, advancing `battle_state.current_combatant_id` (and
  the round, when it wraps) through the internal battle entry
  point as it goes. Advancing the tracker to an NPC/enemy from the
  tracker's own Next Turn control likewise calls the AI from the
  advancing client.
- The AI does **not** create or delete combatants, move tokens,
  start or clear a battle, or take a player character's turn.
  Setup, the map, and Clear Battle stay the table's tools, as
  today. If a fight breaks out in narration with no tracker rows,
  there is no tracker battle yet: sheet HP remains the live
  record until the table starts the tracker, whose snapshot then
  takes ownership from the sheets' current state.

### 9.2 HP has exactly one owner

- **While the battle is undecided, `combatants.hp` is the truth.**
  AI damage and healing for a combatant apply to the combatant
  row through a service-role internal battle entry point that
  mirrors `changeCombatantHp`'s clamping (0…max HP) and verifies
  the battle is still undecided under the same battle key before
  it writes. **Sheet HP is never written for a combatant in the
  same turn** — that is the double-apply trap the AI Guide already
  warns outside AIs about, closed here by construction.
- **At the end, the existing write-back is the only bridge.**
  `writeBackBattle` at Clear Battle moves tracker HP to the
  sheets through `apply_character_change`, behind its moved-on
  guard and DM-conflict choice, exactly as today. Phase 2 changes
  none of it.
- **Non-HP effects during a battle** split by kind: gold, item,
  and quest effects may apply to the sheet through §7 as usual —
  they do not touch HP ownership. **XP is deferred**: an XP award
  earned mid-battle is recorded in the turn record as a deferred
  effect and applied automatically in the first post-battle
  resolution, because a mid-battle level-up re-bases the sheet
  (new level, new max HP) and would fight the tracker's ownership
  and the moved-on guard. Deferral is timing, not approval — no
  one is ever asked; it lands on its own when the battle ends,
  and a challenge (§10) can remove it from the queue before it
  does. **Temp HP is likewise deferred**: `combatants` has no
  temp-HP field, so a temp-HP effect created mid-battle is
  recorded and applied to the sheet after write-back rather than
  being silently lost or written to a row that cannot hold it.

### 9.3 Heal attribution and the terminal result

A tracker heal's attribution today lives in a client's in-memory
`healLog` until Clear Battle flushes it through
`record_heal_attribution`. A server-applied AI heal is in no
client's memory, so the battle entry point records it durably at
the moment it lands, through the same internal implementation the
`record_heal_attribution` RPC wraps — same eligibility rules (a
companion actor earns no event, per the standing ruling), same
idempotency key shape (`battle-heal:<battle key>:<seq>`, with the
turn id in the sequence space so AI and client heals can never
collide). The achievement the heal earns is then identical in
kind to one a human DM's tracker heal earns.

After an AI HP change, the battle entry point also evaluates the
terminal condition (enemies all down with a party member standing,
or the party all down with an enemy standing) and fires the
existing once-per-battle terminal logic through its internal
form, keyed by the battle key, so a battle the AI finishes is
celebrated exactly once whether or not any client is open to
notice. If that internal seam proves too costly in the build, the
fallback is today's behaviour — an open DM client observing the
tracker fires it — and the design accepts the delay rather than a
second terminal implementation.

### 9.4 Battle recommendation

The shape of §9.2 — tracker-only HP during battle, existing
write-back, durable attribution — is Recommendation 7, with the
old design's "hands off HP entirely" as its alternative. What is
*not* offered as an option is writing both rows: that is the one
shape known in advance to be wrong.

---

## 10. Audit and challenge — the human check, afterwards

### 10.1 The turn record

Every resolution (and every plan call that rolled dice) creates an
`ai_dm_turns` record, service-role only, holding: the round and
its answers snapshot; the input message ids; the sheet revisions
it read; the rules-extract version; every roll id it used or
caused; the candidate claims, the check ledger (kept, adjusted,
dropped, clamped — with grounds); the applied effects with their
`character_changes` ids, log entry id, and quest before/after
states; battle effects with combatant before/after values and the
battle key; deferred effects; and the narration message id. A
DM-seat RPC (`can_control_ai_dm`) reads it back for the audit
view; no client reads the table directly, because the record
carries DCs and the AI's private working.

What the *table* sees, without any special view: the narration,
the Dice tab's rolls, the campaign log entry with its effects
(§7.3), and the sheets themselves. The audit view — reached from
the campaign log — is where the DM/owner sees the rest: for any AI
turn, its answers, its rolls, its applied effects each with the
AI's one-line *why*, and its check ledger.

### 10.2 What a challenge is

A challenge is a **flag on a specific AI turn**, raised by the
DM/owner from its audit view: *"Challenge this decision,"* with a
line of text saying what looks wrong. Submitting it:

- marks the turn *challenged* — a small, visible marker on its log
  entry and in the audit view, naming who challenged it;
- records the reason in a new `ai_dm_challenges` record (one open
  challenge per turn; the DM/owner and the table can see its state
  and its outcome);
- queues a **memory correction notice** for the AI (§11): the
  turn, the disputed outcome, and the reason. From the next turn
  on, the AI knows the decision is disputed, must not repeat the
  reasoning that produced it, and must not build new rulings on
  the disputed fact where the fiction gives it a choice;
- **does nothing else.** It does not roll anything back by itself,
  does not post to AI Chat, does not buzz anyone, and does not
  slow, gate, or annotate the next turn in any way a player can
  feel. Play continues on the current recorded state — the sheets
  as they stand are the truth while a challenge is open, because
  the alternative is a game that stops whenever a ruling is
  questioned.

### 10.3 What a challenge does — the correction path

The DM/owner rules on their own challenge in the audit view, in
their own time:

- **Uphold.** The decision stands. The challenge closes, and the
  AI's memory queue records that the decision was reviewed and
  upheld, so the dispute is closed in its mind too.
- **Correct.** A guided correction, prefilled with the original
  effect group, where the DM/owner sets the values that *should*
  have landed. The system then works per effect, honestly
  labelled in the UI as one of:
  - **Reverse exactly** — where the existing `undo_character_change`
    conditions hold (nothing later touched that character's field):
    the original change is undone through the existing RPC, in
    reverse order across the group, by the DM/owner's own signed-in
    app. For XP this restores the XP total; it does **not** unwind
    a level-up the award caused (level, HP, grants, and owed
    choices are downstream state — see the third bullet).
  - **Compensate** — where later play exists: a new, opposite
    change through the ordinary machinery, written as a correction
    log entry (source `ai_dm_correction`, linked to the challenge):
    −6 HP becomes +6 HP against the *current* sheet, preserving the
    heal that landed since; a gold award is taken back out of
    current gold (and if current gold cannot cover it, the
    correction stops at what it can do and says so). Temp HP,
    being a set rather than a delta, compensates only if the
    current temp HP still equals the AI's set value; otherwise it
    is manual.
  - **Manual** — where no safe automatic correction exists, the
    audit view says so in plain words and hands the DM/owner the
    ordinary tools: quest status can be set back with
    `set_quest_status` (but achievements a completion fired, and a
    campaign auto-completion, do **not** un-fire — reopening those
    is a deliberate separate act); a created quest has no delete
    path in the existing machinery, so it is marked superseded in
    its text and in the correction entry rather than deleted; an
    item that has been consumed is gone, and the correction is a
    replacement item or nothing, as the DM/owner rules; an XP
    award that caused a level-up can have its XP compensated, but
    the level itself stands unless the DM/owner re-bases the sheet
    by hand.
  A replacement effect group, if the correction needs one, is
  written as an ordinary DM log entry through the ordinary
  machinery — the correction path invents no write path of its own.
- **The record is never rewritten.** The original log entry, rolls,
  and `character_changes` rows stand. Corrections are *new*
  entries linked to the challenge, so the audit trail shows the
  mistake, the challenge, and the fix — which is what an audit
  trail is for.

How deep this path should go in the build is Recommendation 6:
flag-only, the guided path above, or — not recommended, because it
would promise rewinds the data cannot always deliver — a one-tap
"reverse this turn" button.

### 10.4 The AI is told

Whichever way a challenge resolves, the outcome enters the AI's
memory as a correction event (§11): the original outcome, the
corrected outcome (or "upheld"), and the reason in the DM/owner's
words. The AI's standing note is then rebuilt at its next turn
with the corrected facts as the truth — because the sheets and the
log already say so, and the note must never be allowed to disagree
with the record. Where the reason names a *kind* of mistake ("you
awarded XP for the same enemy twice"), the correction event
carries it as a standing caution for that campaign, in the AI's
own note, phrased as the fact it is.

---

## 11. Memory — what the AI believes, and how it stays true

Phase 1's memory is the per-campaign `stands_note`: a short
paragraph the AI rewrites each turn. Phase 2 keeps that shape and
changes what feeds it. The turn context now carries, as structured
blocks ahead of the note:

- **Collection state** — the open round: participants, each
  player's current answer (or endorsement, or follow-along), who
  is missing, and the threads in play. The AI narrates to the
  round that actually happened, not to the last post.
- **Applied effects** — the last resolutions' effects, all of which
  *happened*. There are no pending, rejected, or expired proposal
  states in this design, because there are no proposals. The AI's
  world and the sheets agree by construction; this block exists so
  the note can carry the *meaning* ("Borg is down 6 and furious
  about it"), not so the AI can learn whether its own bookkeeping
  landed.
- **Roll requests outstanding** — who owes a roll, for what, so a
  continuation rules on it and a new round doesn't trample it.
- **Challenges and corrections** — open disputes (§10.2) and
  resolved correction events (§10.4), consumed from a queue on
  `ai_dm_state` and folded into the note at the next turn.
- **Deferred effects** — battle XP and temp HP waiting on a
  battle's end (§9.2), applied at the first post-battle resolution
  and then ordinary memory.

And one rule above all of it, carried over from the AI Guide and
now load-bearing: **where the note and the record disagree, the
record wins** — the sheets, the log, the rolls, and the quests are
re-read every turn, and the note is a summary, never a source.

---

## 12. Triggers, collection state, and the webhook

### 12.1 The state

Collection gets real tables; nothing about it lives in prose.

- **`ai_dm_collection_rounds`** — one row per round: campaign,
  status (`collecting`, `resolving`, `awaiting_rolls`,
  `resolved`, plus `paused_battle`), the participants snapshot
  (user ids with their character ids), the opening message,
  timestamps for opening, last activity, nudge-due, and release
  eligibility, a monotonically increasing `version`, the
  resolution's turn id, and the release record when a round is
  resolved without someone (§5). `ai_dm_state` gains
  `current_round_id` and a roll watermark
  (`last_covered_roll_id` / `last_covered_roll_at`) alongside the
  existing message watermark.
- **`ai_dm_collection_answers`** — one *current* row per round per
  user: answer type (`action`, `endorse`, `follow`,
  `party_decision`, `released_follow`), the message it came from,
  the endorsed message where applicable, and superseded rows kept
  with their timestamps so the audit can show how an answer
  changed. The thumbs-up count on a post *is* a count of current
  `endorse` answers pointing at it — there is no separate reaction
  table to drift out of sync.
- **`ai_dm_roll_requests`** — the player-facing request (§8.2):
  round, turn, character, user, what is being rolled, the modifier
  snapshot, status, and the fulfilling roll id. It carries **no
  DC**; DCs live only in the service-only turn record.
- **`messages.user_id`** — written at both insert sites (§3.5).

Clients read rounds and answers for their campaigns under
member-only row-level security (the collection line is table
information). Clients write answers only as themselves, only into
an open round of a campaign they belong to, enforced in the
database — a vote is a small thing, but it moves a turn, so it is
checked like one. Rounds and turn records are written only by the
function and its RPCs.

### 12.2 Intake — cheap, deterministic, and mostly free of model calls

Every collection event, from either door (§12.3), runs the same
intake:

1. Cheap filters first, in the Discord-webhook discipline: is this
   an AI Chat post / a collection answer for a campaign with AI DM
   and Phase 2 bookkeeping on? If not, a couple of indexed reads
   and out.
2. Attribute: a post counts only with a `user_id`; an answer row is
   already attributed by construction.
3. Classify a post deterministically: party decision (§4.5),
   OOC, clarification of an existing answer, or substantive action.
   No model call is spent deciding what a post *is*.
4. Update the round: open one if needed (with its snapshot),
   record or supersede the answer, recompute completeness.
5. Act on the state, not on the event: if the round is complete, a
   party decision landed, or a release applies — claim the
   resolution (§12.3). If a roll request has been fulfilled and
   the round was awaiting rolls — claim the continuation.
   Otherwise, stop. The event cost two or three reads and no
   billing.

The poster's own app calls intake after posting or voting, as
Phase 1's app door does today. The webhook (below) calls the same
intake when the app doesn't. Both doors feed one state machine;
there is no second turn path to drift.

### 12.3 The webhook, and one resolution however many doors knock

Phase 1's wart was that a turn rode on the poster's app staying
open. Phase 2 adds database webhooks in the proven Discord pattern
— created by Nathan by hand in the Supabase dashboard (there is no
API route; that was probed and proven in the Discord build), each
POSTing to the gemini-ai function URL with the service-role
Authorization header, which the function checks *before* its JWT
gate for the hook action only:

- **`messages` INSERT** — new AI Chat posts (collection intake and
  party decisions from a player who then closes the app).
- **`ai_dm_collection_answers` INSERT / UPDATE / DELETE** —
  thumbs-ups, follow-alongs, and answer changes. A vote cast by a
  player whose app then closes still counts, and if it completes
  the round, it still triggers the resolution. This is the event
  the old design's single messages hook could not see, and it is
  why Phase 2 needs the second hook.

  *As-built correction (2026-12-16, function v9/v10):* the
  dashboard sends a fixed payload (`{type, table, schema, record,
  old_record}`) and offers no way to add an `action` field, so the
  door admits a call when the payload's table is one of the two
  hook tables and its type is INSERT/UPDATE/DELETE (the explicit
  `{action: "dm_hook"}` body still works too). The service-role
  check is also not a bare string compare against the env key:
  the deployed env holds a different service-role credential form
  than the legacy JWT the hooks carry, so — following
  discord-notify's documented pattern — the caller is recognised
  by env-key equality OR by a JWT role claim of `service_role`
  (the gateway has already verified the signature; verify_jwt is
  on). Production probes verified the door through both an
  external call and a pg_net call carrying the Discord hooks' own
  stored header. Full record in the Phase 2 package REPORT.md.

Two doors knocking for the same event is the normal case, and it
is safe for the Phase 1 reasons, extended: the campaign turn lock
admits one resolution; the round's claim is a single conditional
update on `(round_id, version, status)` so exactly one claimant
sees the pre-resolution state; and the nothing-new-before-billing
discipline now reads *"nothing unresolved in this round snapshot"*
— a second claimant finds the round already resolving or resolved
and spends nothing. A lost webhook delivery loses nothing either:
any later event from either door re-runs intake against the
durable round state, which is the source of truth, not the event.

Rolls deliberately get **no** webhook: a roll is made by a player
sitting in the Dice tab, whose app calls the continuation itself —
and if that app dies in the second after the roll saves, the next
event of any kind picks the fulfilled request up, because intake
always re-derives state. The dashboard burden stays at the two
hooks above.

### 12.4 The nudge machinery

The absence nudge (§5) is a watcher-side sender in
`~/workspace/dnd-hub-push/`, in the established pattern: it polls
for rounds whose nudge-due time has passed with participants still
missing, sends at most one push per player per round through the
existing subscription routing, inside the 09:00–21:30 PT window,
and stamps the round so no sender run repeats it. The Edge
Function's only part is recording *that* a nudge is due and *when*
— the release options in Recommendation 2 set those times.

### 12.5 Scale

The webhook fires on every message and answer site-wide; its
discipline is the cheap-filter discipline above, so the
overwhelming majority of events cost a few indexed reads. Rounds
are one row per beat of play, answers one row per player per
round, turn records one row per resolution — all campaign-scoped,
all read by one campaign's members. The per-resolution context
grows by fixed-size blocks (§11), so a year-long campaign costs
what a new one does. Nothing in Phase 2 adds an always-on process
to the site itself; the push watcher already exists.

---

## 13. Switches and coexistence

- The AI DM switch stays the DM seat's (`can_control_ai_dm`), and
  turning it off stops everything: no collection, no resolutions,
  no rolls, no applications.
- Phase 2 bookkeeping gets its own control in Campaign Settings,
  in the shape Recommendation 8 settles (the design recommends a
  separate opt-in, so a campaign that enabled Phase 1 narration
  is never surprised by the AI starting to move its gold).
  Bookkeeping is inert while the AI DM itself is off.
- Turning bookkeeping off mid-round retires the open round without
  resolving it. Its posts remain ordinary AI Chat posts; if the AI
  DM is still on, Phase 1 narration answers them in the ordinary
  way. Turning it back on starts collection fresh from the next
  post. No answer is ever applied by a switch flip.
- One DM per campaign, unchanged: a campaign on a human DM or the
  outside-AI path (the couples campaign) is untouched by all of
  this, and the outside AI's own bookkeeping through the AI Guide
  continues exactly as today. `ai-guide.txt` gains a short note
  that a campaign may have the site AI keeping its own books, so
  an outside AI never duplicates them.

---

## 14. Build shape (when Nathan says go)

In the v471 package style — one idempotent SQL file, function
redeploys, site files, dashboard hooks, in a rehearsed order. This
is a materially bigger build than the old Phase 2 design, and the
design says why: the old design outsourced application to a
person's tap and a person's app. This one replaces the tap with
collection state, a self-check, real server dice, and a
service-role door into the apply machinery.

- **SQL** (~450–650 lines): `messages.user_id`;
  `campaigns.ai_dm_books_enabled` (if Recommendation 8A);
  `ai_dm_collection_rounds`, `ai_dm_collection_answers`,
  `ai_dm_roll_requests`, `ai_dm_turns`, `ai_dm_challenges` with
  member-read / self-write / service-only policies as §12.1
  specifies; `ai_dm_state` gains `current_round_id`, the roll
  watermark, and the correction queue; the internal apply
  refactor of §7.2 (shared implementations, unchanged public
  wrappers, the service-role group entry point); the internal
  battle entry point of §9; the audit-read and challenge RPCs.
  **No changes** to the `log_effects` format, `characters`,
  `quests`, or `rolls`.
- **Rules extract** (new, generated): the server-portable JSON of
  §3.2, generated from the same source as `class-data.js`,
  deployed with the function, with a build-time check that its
  version matches the site's class data.
- **Function** (gemini-ai → v8; roughly +900–1,300 lines over
  Phase 1): intake and the deterministic classifier; collection
  state handling; the holding line's data; the resolution
  orchestration (claim, snapshot, plan, generate-and-check,
  validate, apply, post, repair path); the full sheet slice and
  derived-facts computation; the roll service; roll-request
  continuation; battle mode; the two webhook doors ahead of the
  JWT gate; challenge/correction memory.
- **Client** (app.js / index.html / styles.css; roughly +500–800
  lines): `user_id` at both message insert sites; the collection
  line (participants, answers, waiting-on names); thumbs-up and
  follow-along controls; the party-decision marker if
  Recommendation 5A; roll-request rendering and the Dice-tab
  doorway with request fulfilment; the Campaign Settings
  bookkeeping control and status line; the campaign-log audit view
  and the challenge/correction flow.
- **Push** (~+100–200 lines in `~/workspace/dnd-hub-push/`): the
  collection-nudge sender of §12.4.
- **Dashboard (Nathan, at launch):** two database webhooks —
  `messages` INSERT and `ai_dm_collection_answers`
  INSERT/UPDATE/DELETE → the gemini-ai URL, service-role
  Authorization header — created by hand, as the Discord hooks
  were. Until they exist, the app door carries everything, so
  launch order is not fragile.
- **Rough size:** about twice the old Phase 2 design, and roughly
  one-and-a-half to two times Phase 1 — with the risk concentrated
  where it should be: the internal apply refactor and the
  collection state machine, both of which are rehearsed below
  before they are believed.

**Rehearsal must cover, at minimum:** solo immediate resolution;
the well/inn split; a thumbs-up completing a round from a closed
app; a follow-along; a changed answer before and after the claim;
a party decision and a hedged near-miss ("we should…") that must
*not* close; an absence release under the ruled option; a player
roll requested, rolled by hand, and ruled on; an AI roll appearing
in the Dice tab and deciding an outcome; the dragon claim dying
at the provenance check; a battle where AI HP lands on combatants
only, a tracker heal earns its attribution, and write-back moves
exactly one copy of the HP; a challenge reversed cleanly, a
challenge compensated over later play, and a challenge against a
quest completion; both webhook doors firing for one event and
producing one resolution; and the host-key cap refusing a
resolution exactly as Phase 1 refuses a turn.

---

## 15. Explicitly out of scope

- **Approval of anything.** No cards, no pending effects, no
  approve/reject — anywhere, for anyone. That is the ruling this
  design exists to implement.
- **New effect kinds.** Spell slots, death saves, conditions, and
  rests have no `log_effects` kinds and gain none here. The AI may
  narrate a condition; it does not track one. A player's own slot
  bookkeeping stays in the existing cast flows.
- **A complete rules engine.** §3.2's gaps stay gaps. Mechanics
  the app's data cannot verify fail the self-check; they are not
  filled in from the model's general knowledge and called
  "checked."
- **Battle setup and teardown.** No combatant creation or
  deletion, no token movement, no map presence, no Clear Battle,
  no write-back changes.
- **Scene-summary log entries and Campaign State upkeep** —
  Phase 3, with the state-file upgrade
  (`state-file-upgrade-design.md`). §7.3's per-resolution log
  entry is a bookkeeping record, not scene summaries.
- **Starter campaigns** — Phase 3, unchanged.
- **Multi-provider support** — the separate follow-on, unchanged.
- **Narration voices** — designed separately
  (`ai-narration-voices-design.md`), parked behind the AI DM
  phases by Nathan's ruling.
- **Rewriting history.** Challenges correct forward (§10.3);
  nothing edits or deletes an original roll, log entry, or change
  row.

---

## 16. Locked vs open — the whole document on one page

**Locked by Nathan (2026-12-16) — not in the recommendations:**

- No approval system; the AI applies directly (§1.1).
- The AI checks itself first, against the app's rules data and
  the live sheets (§1.2).
- Dice and rules decide; players roll their own (§1.3).
- The AI's rolls are real in-app dice in the `rolls` table,
  visible to the whole table like a player's (§1.3, §8).
- Audit and challenge happen after the fact and never block play
  (§1.4).
- Smooth and continuous governs every mechanism (§1.5).
- Collect, then resolve; split answers, thumbs-ups, and
  follow-alongs all count; a stated party decision closes at once;
  solo resolves immediately (§1.6).
- Host-key v458 law, one DM per campaign, couples campaign on the
  outside-AI path, DM seat controls the switch (§1.7).
- Sanity caps only as quiet server-side clamps (§6.5).

**Open for Nathan's rulings — §17 only:**

1. The self-check and AI-dice call shape.
2. The absence release.
3. Thumbs-up mechanics.
4. Whether follow-along is its own answer.
5. Party-decision recognition.
6. Challenge depth.
7. Battle HP handling.
8. The Phase 2 switch shape.
9. The holding acknowledgement's form.
10. Build mode.

---

## 17. Recommendations — the open choices

Each recommendation is independent unless it says otherwise.
The locked basis in §16 is not repeated here and needs no ruling.

### Recommendation 1 — How the self-check and the AI's dice share a turn

**Option A — One structured generation with an internal check
stage, plus deterministic server validation; a turn that needs
the AI's own dice takes a short plan call first, the server rolls
real dice, and the resolving call works from the results.**
*(Recommended.)* One billed call for an ordinary turn, two only
when NPC/enemy dice are needed. The checker is the same model
that drafted, disciplined by the envelope and backed by the
server's mechanical validation.

**Option B — A two-call verify on every resolution.** A second
model call re-checks the first call's draft before anything
applies, whether or not the turn needs AI dice. Stronger
separation between drafter and checker, at double the latency
and double the call count against the daily cap on every turn.

**Option C — One call for everything, dice included.** The model
receives a pool of pre-rolled faces and spends them in its single
response. Cheapest and fastest — and the model can see the next
face before it commits to an action, which is why §8.3 recommends
against retaining a visible-face pool at all.

### Recommendation 2 — Who or what may release a round when a player hasn't answered

*This is the redesign's hardest call. Every option below keeps
§5.1's line: a released player is never played by the AI, only
followed along quietly.*

**Option A — A ladder.** *(Recommended.)* The holding line asks at
once; a push nudge goes out after **30 minutes** of the round
sitting open (inside push hours); the **DM seat may release at
any time after that nudge has had its chance**; **any player who
has answered may release after 4 hours**; and a round **releases
automatically at 24 hours**, but never before it has had one
in-window nudge opportunity. Live tables can move, async tables
are never stuck forever, and no single impatient player can
override the table in the first minutes.

**Option B — DM seat only.** Only the DM/owner may release a
round, at any time. Clean authority — and the DM seat at an AI DM
table is usually a player who may themselves be the one asleep.

**Option C — Any waiting player, at any time.** Anyone who has
answered may tap "Continue without them" whenever they like.
Maximum pace; one impatient player can repeatedly speak past a
slower one, which is the defect of §1.6 returning through a side
door.

**Option D — Elapsed time only.** No one can release a round; it
releases automatically after a set interval (24 hours in this
design's drafting). Nobody overrides anybody — and a live table
sitting together, all present but one, waits for a clock.

**Option E — Never release.** A round waits for every seated
player, indefinitely, unless a party decision closes it. The
purest reading of "every player plays their part" — and a table
with one player on holiday simply stops.

### Recommendation 3 — How the thumbs-up answer is built

**Option A — A purpose-built collection answer.** *(Recommended.)*
The thumbs-up is a row in `ai_dm_collection_answers` (§12.1): one
current endorsement per player per round, changeable and
withdrawable until the resolution is claimed, counted live on
the proposal post. It exists only inside a collecting round and
means exactly one thing.

**Option B — A general message-reaction system.** Build reactions
for all messages and let collection read the thumbs-ups. More
furniture for the whole site, a second meaning for the same tap
(a social "like" on an old post vs an answer in a live round),
and collection ends up interpreting a system that wasn't built
for it.

**Option C — Text only.** A player answers by posting "👍" or
"I agree with Borg." No new state at all — and the system must
guess which posts are endorsements, of what, by parsing chat
text, which is exactly the attribution guesswork §3.5 rules out
for anything that moves a turn.

### Recommendation 4 — Is "follow along" its own answer?

**Option A — Yes: a distinct follow-along answer.**
*(Recommended.)* A small control in the collection line, plus
the same answer given in ordinary text. It endorses no proposal,
it is available before any proposal exists, and it carries
§5.1's restrictions. A player who genuinely has no separate
move can say so in one tap that is *their turn being played*,
not an approval of anyone else's.

**Option B — Fold it into the thumbs-up.** Following along means
endorsing the leading proposal. Simpler — and wrong at exactly
the moment it matters: when two proposals split the party,
"follow along" has no leading proposal to endorse, and the
player is forced to pick a side they didn't want to pick.

**Option C — No follow-along answer.** A player with no separate
move either posts something or is treated as absent under
Recommendation 2. Fewest controls — and it turns the most
ordinary answer at a real table ("I go with them") into an
absence case.

### Recommendation 5 — How a party decision is recognised

**Option A — Conservative decision language, plus an optional
party-decision marker in the composer.** *(Recommended.)* Clear
phrases close a round (§4.5); hedged language never does; and a
player who means "we have decided" can mark the post as a party
decision so any wording carries it unambiguously. The marker is
the author's assertion about their own post — not a vote, not an
approval, and not required for ordinary posts.

**Option B — Language only.** No marker; §4.5's phrases are the
whole mechanism. One less control — and a genuinely-decided post
in unusual wording waits for a clarification that Option A makes
unnecessary.

**Option C — Let the model judge.** Intake spends a small model
call classifying each post's intent semantically. It catches
more phrasings — at a billed call per post, a wait per post, and
a false-positive rate the table cannot predict, against the
error §4.5 prices as the expensive one.

### Recommendation 6 — How deep the challenge path goes

**Option A — Flag plus guided correction.** *(Recommended.)*
§10 as designed: the challenge flag and reason, the AI told
through its memory, and a correction flow that reverses exactly
where the data allows, compensates where later play exists, and
labels the rest manual in plain words.

**Option B — Flag only.** A challenge marks the turn and informs
the AI's memory; all correction is done by hand with the
ordinary log and sheet tools. A smaller build — and the
DM/owner reassembles the effect group from the audit trail by
hand every time, which is the work the audit view already has
in front of it.

**Option C — One-tap "reverse this turn."** A single button that
attempts to unwind the whole effect group. Not recommended:
§3.4 shows the data cannot always deliver that promise (later
changes, consumed items, level-ups, quest side effects), and a
button that sometimes quietly half-reverses is worse than an
honest guided path.

### Recommendation 7 — HP while a battle is running

**Option A — The tracker owns HP; the AI writes the tracker
only.** *(Recommended.)* §9 as designed: AI damage and healing
land on `combatants` through the internal battle entry point,
heals earn durable attribution, sheet HP moves only through the
existing write-back at Clear Battle, and XP/temp HP defer until
the battle ends.

**Option B — Hands off HP entirely during a battle** (the old
design's shape). The AI narrates the fight and applies nothing
to HP until the battle is decided; a person works the tracker.
Safest possible separation — and a human is back to applying the
AI's numbers by hand for the most number-dense part of the game.

**Option C — Write both tracker and sheet.** Named only to be
closed: it is the double-apply trap, and §9.2 rules it out in
advance.

### Recommendation 8 — The Phase 2 switch

**Option A — A second switch: "Let the AI DM keep the books."**
*(Recommended.)* DM-seat controlled, default off, requiring the
AI DM switch on. A campaign that enabled Phase 1 narration keeps
exactly what it enabled until its DM seat opts into bookkeeping
as a separate, understood step.

**Option B — The same switch grows up.** When Phase 2 launches,
`ai_dm_enabled` simply starts applying effects as well. One
switch, no new setting — and every campaign already running
Phase 1 wakes up with the AI moving its gold, on the strength of
a switch it flipped for narration.

**Option C — A mode selector instead of switches.** Campaign
Settings offers "No AI DM / AI DM narrates / AI DM narrates and
keeps the books" as one control. The clearest presentation of
the three states — and a migration of the existing switch's
meaning that every current campaign's setting must be mapped
through.

### Recommendation 9 — The holding acknowledgement's form

**Option A — The collection status line only.** *(Recommended.)*
§4.2 as designed: a slim line in AI Chat naming who has answered
and asking the missing players by name. No chat post, no model
call, nothing in the transcript to mistake for narration.

**Option B — Status line plus one in-fiction holding post.** When
a round opens and is still incomplete, one extra short model call
posts a line in the fiction — *"Sylvie slips away toward the inn.
Borg, the well crowd is watching you — what do you do?"* Warmer
and more DM-like, at one extra billed call per multiplayer round
and one more thing in the transcript that is not a resolution.

**Option C — A holding post after every partial answer.** The AI
acknowledges each answer in fiction as it lands. The most
conversational — and a billed call per answer, with the
transcript filling with acknowledgements between resolutions.

### Recommendation 10 — Build mode, when Nathan says go

**Option A — Report-first.** *(Recommended.)* Build, independent
check, clone rehearsal with a fictional table — including
live-model rehearsal of collection turns, checked effects, and
AI dice, since the envelope and the state machine are the product
— then Nathan's Go to launch. This is the phase where the AI
first moves real numbers on real sheets, through a new
service-role door; the report is where that gets looked at before
it is live.

**Option B — Loop grant through launch.** The whole chain —
build, check, rehearse, fix, re-test, launch — runs on one
grant, with an outcome report at the end.

---

## 18. Open questions (not recommendations, not blockers)

- **Clamp tuning.** §6.5's starting values are deliberately
  generous. Real play — and rehearsal's absurd-claim tests — may
  argue for tighter ones; tuning them later touches one constants
  block, not the design.
- **Challenge visibility.** The design shows a challenge's state
  and outcome to the whole table (the rolls and effects are
  already table-visible). If a DM/owner ever wants a private
  challenge, that is a small settings question for then, not now.
- **Nudge wording and the second nudge.** §5 allows one nudge per
  player per round. Whether a round that survives a full day
  deserves a second, gentler one is a feel question for real
  async play.

---

*Companion records: Phase 1 design and rulings in
`ai-dm-live-design.md`; the v471 build record in
`fix-rehearsal/2026-12-15-ai-dm-phase1/REPORT.md`; host-key law in
`~/memory/topics/quest-table-business-dm-ai.md`; the AI Guide
contract in `ai-guide.txt`; the push system's shape in
`~/workspace/dnd-hub-push/README.md`.*

**Status: DESIGN — awaiting Nathan's rulings.**
