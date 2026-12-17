# The AI DM, Phase 3 — starters join, and the AI keeps the real State

**What this is:** the design for Phase 3 of the live AI DM. Phase 1
(v471) taught the site AI to narrate from a saved story framework.
Phase 2 (v477) taught it to keep the books — collect-then-resolve
turns, self-checked effects, real dice, direct application, and an
after-the-fact audit-and-challenge path. Phase 3 closes the two
gaps both phases deliberately left:

1. **Starter campaigns.** The shop-window starters — the first
   thing a new table meets — still cannot be run by the site AI at
   all, because starting one saves no framework for the AI to run
   from. This is the landing page's kept promise, word for word:
   *"your AI will be able to run the campaign itself."* For a
   starter table today, it can't.
2. **Campaign State upkeep.** The site AI remembers through a
   private note of at most ~120 words that it rewrites every turn.
   The real Campaign State — the structured record the app shows
   in its State tab and outside AIs read first — is kept by
   machinery that only exists for one table on the outside-AI
   path. An AI DM campaign's State is nobody's job today.

**Status: LAUNCHED as v484 on 2026-12-17 — Nathan's
conditional go (2026-12-16 ~23:41 PT) discharged: the
independent checker came back clean (CHECKER-REPORT.md incl.
both delta checks, CHECKER-121.md — all PASS) and the clone
rehearsal came back clean (REHEARSAL.md S1–S13 with defects
D1/D2 fixed and re-proven live in REHEARSAL-2.md R1/R2; item
121 live-proven R3–R8; no unresolved critical or major
findings). Production: SQL applied twice + read-back verified,
gemini-ai function v11 ACTIVE, site v484 hash-verified on both
origins, State publisher + watcher hook live. Launch record:
`fix-rehearsal/2026-12-16-ai-dm-phase3/REPORT.md`. Earlier
status: RULED — Nathan ruled all 10 recommendations "A" on
2026-12-16 (~20:54 PT) and gave the build go the same evening
(~20:58 PT, "Build Phase 3"). Build in progress, report-first
(Rec 10A); build package:
`fix-rehearsal/2026-12-16-ai-dm-phase3/`.** Added ruling
(2026-12-16 ~20:57 PT): for published-adventure starters, the
framework generation does what it does from the premise — no
forced clean-room renaming — and those starters are ALWAYS
FREE, never gated by subscription limits (the subscription
buys hosting/infrastructure only, never content); the honest
copy line stays — the site AI runs its own version of the
premise. The recommendations are §10; everything before them
is the ground they stand on.

**Code and data read for this study:** `ai-dm-live-design.md`
(Phase 1) and `ai-dm-phase2-design.md` (Phase 2, as launched);
the live `app.js` at v478 (the starter catalogue and start flow,
the story snapshot save, the State tab reader); the deployed
Phase 2 function's context assembly (`gemini-ai-index.ts` in the
Phase 2 package); the Phase 1 and Phase 2 SQL (`ai_dm_state`, the
framework gate in `set_ai_dm_enabled`); the migrations for
`create_party_campaign`, the `starters` catalogue table, and the
`stories` table; the scene-end hook definition that writes
Campaign State today; `state-file-upgrade-design.md` (2026-12-11,
still unruled); and the production campaign list, read-only.

---

## 1. What carries over, locked

Nothing in this section is re-argued, and none of it appears in
the recommendations:

- **No approval system.** Play never stops for a tap. Phase 3
  adds no approval step for a starter handoff, a State write, or
  anything else. Where a human judgement genuinely belongs —
  correcting the record — it happens after the fact, in the
  DM/owner's own time, exactly as Phase 2's challenge path does.
- **Smooth and continuous governs.** A mechanism a player can
  feel as machinery — a second wait, a gate, a "the AI is
  updating its notes" pause — is the wrong mechanism.
- **Host-key law (v458).** The campaign owner's key pays first;
  the table owner's key is the backstop only when the campaign
  owner has no key connected at all; a key that is off or capped
  never falls back; every call records its actor. Phase 3 spends
  calls only under this law and says whose allowance every new
  call draws on (§7).
- **One DM per campaign.** A campaign is run by a human, by the
  site AI, or by an outside AI — never two at once. This becomes
  a load-bearing rule for State in §6.3: **one writer of the
  State at a time, enforced, not hoped for.**
- **The record wins.** Sheets, log, rolls, and quests are the
  truth; any AI-kept summary is a summary. Phase 2 already runs
  on this rule for its standing note; Phase 3 extends it to the
  real State (§5.4).
- **Generic copy.** Every player-facing string in this design is
  written for any table. No string names a real table, person,
  or campaign.
- **Scale and dual audience.** Hundreds of tables, not today's
  handful; teaching one tap away for new players, never in a
  seasoned player's way.

---

## 2. Where things stand (verified in the code)

### 2.1 Why a starter cannot be AI-DM'd today — the exact gap

It is one missing write, and everything else follows from it:

- The starter catalogue lives in `app.js` as `STARTER_CAMPAIGNS`:
  13 starters, each carrying an id, title, level range, source
  line, a one-sentence synopsis, a short description (two to
  three sentences), cover art, categories — and, for exactly one
  starter, a list of opening quests. The database `starters`
  table holds only `id` and `title` (it exists for ratings).
  **There is no full adventure text for any starter anywhere in
  the system** — not in the app, not in the database, not in the
  repo. These are published adventures; the site carries a
  premise, deliberately.
- Starting a starter (the v472/v475 start flow) calls
  `create_party_campaign(..., p_starter_id)`, which records
  `campaigns.starter_id` and creates the campaign. It seeds the
  starter's opening quests where the starter lists any, opens
  the default world map — and **saves no `stories` row**. Own
  stories and shared stories, by contrast, save a framework
  snapshot at start: a copy of the story row (its structured
  fields — premise, setting, tone, villain, stakes, climax,
  structure, and the rest of the `stories` shape) with
  `source_story_id` pointing at the original and `campaign_id`
  at the new campaign.
- The AI DM's gate is that snapshot. `dm_turn` looks up the
  campaign's `stories` row and, finding none, returns
  `skipped: "no_snapshot"` — silently. `set_ai_dm_enabled`
  refuses outright: *"This campaign has no story framework
  saved, so the site AI has nothing to run yet."* The starter
  start screen therefore disables both the AI DM and the books
  switches and says so in plain words (v475), and a blank
  campaign gets the same honest note (v478). The client copy is
  already written; it is the capability that is missing.

So the missing piece is not a switch, a prompt, or a trigger.
**It is that a starter start produces nothing in the `stories`
shape for the AI to run from.**

### 2.2 The Phase 1 sketch's assumption does not survive the code

Phase 1's Phase 3 sketch says a starter's start flow should
save *"a real framework (built from the starter's full text)."* 
**There is no full text to build from** (§2.1). The published
adventure's text is not the site's to copy in — and, stated
plainly, reproducing it would be reproducing someone else's
book. What the site owns is the premise: a title, a synopsis, a
short description, sometimes opening quests. Any starter
framework must therefore be **an original framework written
from the premise** — the same act the Story Creator performs
when a host describes an idea — not a transcription of the
published adventure. A table that knows the published adventure
will notice differences; the framework is the table's own
version of the premise, and the start screen must say that in
plain words rather than letting anyone believe the site is
running the book. §3 designs within that honesty.

### 2.3 Starter campaigns are not hypothetical — two are the live game

Production today (read-only check, 2026-12-16): six campaigns.
Three of them are starter campaigns — one completed, one solo
and in progress, and **one in active multiplayer progress under
the outside-AI path, started from a starter before frameworks
existed**. The mid-handoff question (§3.4) is therefore not an
edge case: the most-played campaign shape on the site is
"starter, already in progress, no framework." A Phase 3 that
only works for brand-new starter starts would miss the tables
that need it most.

### 2.4 Campaign State today — one writer, one table, outside the app

Verified shape of the present system:

- **Storage.** Plain JSON files on the web host, one per
  campaign (`campaign-state-<campaign_id>.json`), plus an
  append-only Archive file per campaign and a mirror file for
  the active campaign. Top-level fields: `campaign_id`,
  `campaign_name`, `party_id`, `party_name`, `location`,
  `situation`, `current_goal`, `open_threads`, `waiting_on`,
  `key_facts`, `party` (name, xp, level, hp, gold), `last_scene`,
  `updated_at`. The app's State tab *reads* these files and
  renders them; the app never writes them. The files are
  readable without sign-in by anyone holding the URL — that is
  their purpose (a cold outside AI reads State first, per the
  AI Guide), and it means **the State format is player-safe by
  construction: it has never carried DM-only secrets.**
- **The writer.** A single outside hook (the scene-end hook):
  a watcher polls for new posts, a worker model reads each
  post, a verifying agent checks the model's findings against
  the sheets and applies them — rewriting the State file,
  appending the Archive record, writing log entries and
  effects, and deploying the changed files. Its definition
  names **one party** (the table on the outside-AI path) and
  it runs on the site's own worker key, not on any player's
  connected key. No equivalent writer exists for any other
  table, and nothing in the app or the function writes State
  for an AI DM campaign. The AI DM's campaigns have a State tab
  that will sit at "No campaign state yet for this story"
  forever, unless a human keeps the file by hand.
- **The AI DM's actual memory.** `ai_dm_state.stands_note` — a
  single text value, service-role only, capped by the prompt at
  ~120 words, **replaced wholesale every turn** with the new
  note the model returns in its envelope. No history, no
  versions, no structure, nothing a player or DM can see, and
  no Archive behind it. It is a sticky note, and Phase 1 said
  so when it chose it. A long campaign's memory is exactly as
  deep as the last turn's 120 words plus what the record
  (log, quests, sheets) re-supplies each turn.

### 2.5 The state-file upgrade does not do what Phase 1 said it does

Phase 1's design deferred real State upkeep to *"the State
living in the database, which is its own already-specced project
(`state-file-upgrade-design.md`)."* Read against the actual
spec, that sentence is wrong in two ways:

1. **The specced upgrade keeps State as files.** Its 14
   decisions (2026-12-11, **none of them ruled yet**) upgrade
   the file's *shape* — structured `quests`, `npcs_met`,
   `canon_facts`, party entries with class and `played_by`,
   verbatim fact retirement — and leave the outside hook as the
   writer, deploying files as today. Nothing in it moves State
   into the database, and an Edge Function cannot write those
   files (it holds no repo credential, and giving it one is a
   security decision nobody has made).
2. **Its writer is the outside-AI path's writer.** Even fully
   built, it would keep State for the one table its hook serves
   and no other.

So Phase 3 cannot ride on that project. It must decide State's
home for AI DM campaigns itself (§5), and it should adopt the
upgrade spec's *field shape* where the two overlap, so a
campaign that moves between paths meets the same State format
either way (§5.2). Whether the unruled upgrade spec proceeds
for the outside-AI path is a separate question for Nathan; this
design neither builds it nor blocks it.

### 2.6 What the Phase 2 pipeline already gives Phase 3

- Context is assembled **server-side** in `dm_turn` from the
  framework snapshot, the standing note, party slices, active
  quests, met NPCs and places, rolls, battle state, and recent
  chat — and the resolution envelope already returns an updated
  `stands_note` **in the same call**, at no extra billing.
  State upkeep that rides the envelope is nearly free; State
  upkeep that makes its own calls is a design choice that must
  justify itself (§7).
- `ai_dm_state` already carries Phase 2's queues
  (`correction_queue`, `deferred_effects`) consumed at the next
  turn — the pattern a State-correction queue would follow.
- The turn record (`ai_dm_turns`) already stores what each
  resolution read and did, and the challenge path already gives
  the DM/owner a flag-and-correct route into the AI's memory.
  §5.5 extends that pattern to State rather than inventing a
  second one.
- Billing discipline is settled: usage reserved before the call,
  actor recorded, cap refusal worded and honest.

---

## 3. Starter handoff — giving a starter a framework

### 3.1 The shape of the fix

At the moment a starter campaign is started **with the site AI
as its DM** (the host picks Player), the site generates an
original framework in the exact `stories` shape from the
starter's premise and saves it as the campaign's snapshot —
`source_story_id` pointing at nothing (there is no original
story row; the snapshot records its starter id and its origin
in its own fields), `campaign_id` at the new campaign. From
that instant, the campaign is indistinguishable from a
shared-story campaign as far as `dm_turn`, the switches, and
Phase 2 bookkeeping are concerned: the gate in §2.1 opens
because the thing it gates on now exists.

Generation uses the Story Creator's existing machinery — the
same `generate` action, the same JSON shape, the same
validation — with a prompt built from the starter's title,
synopsis, description, level range, and opening quests where
the starter lists them. One call, on the host's key under v458
(the start already bills its calls to the host), inside the
start flow's existing wait — the rotating-lines wait the start
flows already show. If generation fails or returns something
the validator rejects, **the campaign still starts** — as a
human-DM campaign, with the start screen saying plainly that
the framework could not be written and the choice can be made
later in Campaign Settings (where a retry lives). A failed
generation must never cost a table its start.

### 3.2 What the generated framework is — and is not

- It is an **original treatment of the premise**: setting,
  hook, villain, stakes, structure, opening situation — written
  by the AI from two or three sentences, the way the Story
  Creator writes from a host's idea. It is not the published
  adventure, does not reproduce its encounters, maps, or text,
  and the start screen's wording says the table is getting the
  site AI's own version of the premise. This is not legal
  caution dressing up a copy; there is nothing in the system
  to copy *from* (§2.2).
- It is **the table's framework, editable like any other.**
  The host can open it in the Story Creator, read every field,
  and change any of it before or during play — it is a story
  row like any other once saved. A host who owns the published
  adventure can replace the generated treatment with their own
  text through the ordinary story tools.
- Its quality ceiling is honest: a framework grown from three
  sentences is thinner than one a host wrote or a shared story
  carries. The mitigation is the same one the Story Creator
  already relies on — the checklist fields must all be present
  and the opening must be concrete — plus the AI DM's standing
  strength: it improvises colour well and is fenced from
  inventing *facts that change the game* by Phase 2's checks.

### 3.3 When generation happens

Only when it is wanted. If the host picks **Dungeon Master** at
starter start, no framework is generated and nothing is billed:
the table runs by hand, exactly as today, and the premise stays
copyable for an outside AI. If the host later flips the AI DM
switch in Campaign Settings, *that* is when generation is
offered and run — the switch's refusal message (§2.1) gains a
companion action for starter campaigns: write the framework
now, on the host's key, then turn on. The switch never silently
bills a generation call; the person flipping it is told a
framework will be written first, in the same plain style as the
existing hints. Recommendation 2 puts this to Nathan.

### 3.4 Mid-handoff — a starter campaign already in progress

The hard case, and (§2.3) the common one. A starter campaign
weeks into play, run by a human DM or an outside AI, whose DM
seat wants the site AI to take over. A framework generated from
the premise alone would describe a campaign that has not
started — wrong locations, un-met NPCs still waiting, quests
the party finished still open. Handing that to the AI DM would
make its first turns confidently wrong in exactly the way the
"record wins" rule exists to prevent.

The design's shape: **the handoff framework is generated from
the premise *and the campaign's own record*.** The generation
prompt carries, server-side:

- the starter premise (as §3.1);
- the campaign's quests with their real statuses;
- the party's sheets as they stand (level, XP, HP, gold,
  inventory — the §6.3 slice of Phase 2, reused);
- the campaign log's titles and recent entries;
- the met NPCs and places the campaign already has;
- **the campaign's Campaign State file, where one exists** —
  for a campaign on the outside-AI path this is the richest
  single source (location, situation, goal, threads, key
  facts), and it is read server-side over the same public file
  the app reads;
- the recent AI Chat / board conversation, so "where things
  stand" starts from the last scene, not the first.

The generated snapshot is then a *continuation framework*: its
opening situation is the campaign's present situation, its
structure runs from here to the premise's climax, and the AI's
standing note is seeded from the same record rather than left
empty. The human DM is told, in the handoff's confirmation, what
the AI was given and that the framework is theirs to read and
edit — the Story Creator shows it like any story. Nothing about
the handoff touches the sheets, the quests, or the log: it
writes one story row and one memory note, and play continues
from the next post. If the campaign later hands back to a human
or the outside AI, the framework stays as a story row the table
owns; nothing is un-generated, and §6.3's one-writer rule
governs State from that moment.

One honest limit: a campaign with **no** State file, a thin log,
and a long history held in the human DM's head will hand over
only what the record holds. The handoff confirmation says what
sources went in — including "no Campaign State was found" when
that's true — so the DM seat can judge whether to write a
paragraph of their own into the framework before flipping the
switch. That is a setup choice offered once, in settings, not a
gate on play.

### 3.5 What does not change

- The starter catalogue, its text, and the carousel: untouched.
  The premise shown to players stays the premise.
- Starters started as human-DM campaigns behave byte-for-byte
  as today until someone flips the switch.
- The "not wired yet" era's leftover copy (the start screen's
  disabled-switch hints) is *replaced by working switches*, with
  wording in the same plain style — including the honest line
  that the AI runs its own version of the premise.

---

## 4. State upkeep — what the AI writes, and when

### 4.1 What "State" means in Phase 3

Phase 3 grows the AI's memory from the 120-word sticky note
into the campaign's real State, in the **same field shape the
outside-AI path reads** (§2.4), extended with the state-file
upgrade spec's structured fields (§2.5) so the format converges
instead of forking:

- `location`, `situation`, `current_goal` — where the party is,
  what is happening, what they are trying to do;
- `open_threads`, `waiting_on` — what is unresolved, and what is
  waiting on whom;
- `key_facts` — current facts only, with the upgrade spec's
  hygiene rule adopted: a fact leaves when it is resolved or
  contradicted, never merely because recent beats didn't
  mention it, and retired facts move to the Archive record,
  verbatim;
- `quests` — structured, from the quests table (name, status,
  one-line hook), never prose-carried;
- `npcs_met` — structured, from the NPC rows the party has
  actually met (see the honest flag in §8.3);
- `canon_facts` — the campaign's permanent trip-up list,
  added only from DM/owner-confirmed corrections, never
  inferred;
- `party` — name, class, played-by, level, XP, HP, gold,
  **read fresh from the sheets at write time**, never carried
  in the AI's head;
- `last_scene`, `updated_at`.

And the Archive gains what it has on the outside path: one
record per scene-sized beat — scene name, date, the facts that
stopped being current, and the changes written out in words —
so "did we get XP from that fight last week?" stays answerable
for an AI DM campaign too.

Fields the record already owns are **never written from the
model's memory**: party numbers come from the sheets, quest
statuses from the quests table, at the moment of the write.
The model's job is the prose fields — location, situation,
goal, threads, facts — the parts that are judgement, not data.

### 4.2 When — inside the turn, consolidated at scene ends

Two rhythms, deliberately:

1. **Every resolution updates the working State in the same
   call.** The Phase 2 envelope already returns a fresh
   standing note per resolution; Phase 3 widens that return
   into a *State delta* — the prose fields as they now stand,
   plus any facts retired this turn. No extra call, no extra
   wait. Most turns change little (a location line, a thread
   resolved), and the delta is small because the format asks
   for the fields, not an essay.
2. **A consolidation runs at scene boundaries** — when the
   AI's own scene label changes, or after a battle clears, or
   when the State has accumulated enough deltas that a fresh
   reader would trip (a size/contradiction threshold the
   function checks deterministically). Consolidation is the
   one place a *separate* upkeep call may run (§7): it re-reads
   the record (log, quests, sheets, Archive) and rewrites the
   State clean, retiring contradicted facts into the Archive
   and appending the scene's Archive record. It runs **after**
   the turn's narration has posted, off the play path entirely;
   if it fails or is refused, the working State stands and the
   consolidation simply tries again at the next boundary. Play
   never waits on housekeeping.

### 4.3 Where it lives — the database, published outward

The Edge Function can only write what it can reach: the
database. So for AI DM campaigns, **the State's source of truth
moves into the database** — a per-campaign State record (the
field shape of §4.1 as structured data, plus its version
history, §6.1) in a service-shaped table alongside `ai_dm_state`,
read by clients only through a member-checked path, the way
Phase 2's turn records are read through the DM-seat RPC.

Two readers then have to be served honestly:

- **The app's State tab** reads the database State for an AI DM
  campaign (it already branches per campaign; the file remains
  the source for campaigns that have one). What a player sees
  is the same rendering, from the same fields.
- **Outside readers** — a player bringing their own AI helper to
  an AI DM campaign — read files, not tables. A small
  watcher-side publisher, in the established push-sender
  pattern, renders the database State into the campaign's
  `campaign-state-<id>.json` (and Archive) on the web host
  whenever it changes, so the public file contract ("State is
  per campaign, at the same URL shape") holds for AI DM
  campaigns too. The publisher is a renderer, never a writer of
  record: if it lags or fails, the database State is still the
  truth and the tab still shows it; the file catches up on the
  next change. Recommendation 4 asks Nathan to confirm this
  two-step shape against the alternative (§10).

Privacy follows the file's existing rule, unchanged: published
State is player-safe — it carries no DM-only framework material,
no DCs, no private working. The AI's *private* working (the
parts of its note that are a DM's secrets) stays in the
service-only side of the record, exactly where Phase 2 keeps
DCs: in the turn record and the private note, never in the
published fields. The line is drawn field by field in the
build, and the rehearsal (§9) includes a secrets sweep of a
published file.

### 4.4 The standing note does not die — it retires

Once the real State exists, the 120-word `stands_note` stops
being the memory. The turn context carries the State's prose
fields where the note used to sit (they are the same kind of
text, structured), plus the private working note shrunk to what
is genuinely private (near-term intentions, NPC voices in
play). Campaigns mid-flight at launch migrate by seeding: the
first Phase 3 turn builds the State from the existing note plus
the record, the same seeding §3.4 uses for handoffs. No
campaign's memory resets to empty because a phase shipped.

---

## 5. Correcting AI-written State

### 5.1 The Phase 2 pattern extends — with one honest difference

Phase 2's challenge works on a *turn*: a past event, judged
after the fact, corrected forward. State is different in one
way that matters: **it is a living document, not an event.**
A wrong fact in State does its damage by being *read* — by the
AI next turn, by a player in the tab — so correction cannot
only queue a note for the AI's memory; the document itself must
be fixable, promptly, by a human hand. The design therefore
gives State both halves:

- **Direct edit by the DM/owner.** The State tab (for an AI DM
  campaign) gains an edit affordance for the DM seat — the same
  seat that controls the AI DM switch — over the prose fields:
  location, situation, goal, threads, waiting-on, key facts,
  canon facts. Saving an edit writes a **new version** (§6.1)
  attributed to that person, and queues a correction notice the
  AI consumes at its next turn, in the exact shape of Phase 2's
  correction queue: the old text, the new text, and "a person
  corrected this" — so the AI does not cheerfully re-write the
  wrong fact back next turn. Data fields (party numbers, quest
  statuses) are not editable here; they are read from the
  record, and if they look wrong the record is what gets fixed,
  by the ordinary tools.
- **Challenge still applies to the turn that wrote it.** A
  State write is part of a resolution, and that resolution's
  turn record carries the State delta it applied. Challenging
  the turn (Phase 2, unchanged) flags the write with it; the
  challenge view shows the delta — "this turn moved the party
  to the mill; retired the fact 'the bridge is intact'" — so a
  DM/owner auditing a decision sees its State footprint in the
  same place. A correction ruling on the challenge can restore
  the prior version of any field the turn changed (§6.1 makes
  that a restore, not a retype).

### 5.2 Who can see it

- **The published State** (tab + file): every campaign member,
  as today — it is the table's shared picture, and the outside
  path already publishes it wider than that.
- **Version history and the correction queue:** the DM seat,
  through the same gate as the audit view (`can_control_ai_dm`).
  Players do not need the archaeology; the DM/owner does,
  because they are the referee.
- **The private working note:** nobody's client. Service role
  only, as Phase 2 already keeps it.

### 5.3 What a correction can never do

It never rewrites history: prior versions stand (§6.1), the
Archive keeps retired facts verbatim, and a restored field is a
new version that *says* it is a restore. The audit trail shows
the wrong fact, the correction, and who made it — the same
principle as Phase 2's never-rewritten log.

---

## 6. Failure honesty — a bad State write can never lose the State

### 6.1 Versioning is the guarantee

Every State write — a turn delta, a consolidation, a human
edit, a restore — creates a **new version row**; nothing is
ever updated in place or deleted. The current State is the
newest version; the full history is retained. From that one
decision, the guarantees follow mechanically:

- A bad AI write (a hallucinated location, a fact retired too
  early, a consolidation that mangles a thread) is **one
  version**. The prior version is intact, one restore away.
- A failed write (the function dies mid-turn, the envelope is
  malformed) writes **no version at all**: the write is a
  single insert at the end of the resolution, after the
  narration posts, and a turn that fails before it leaves the
  previous State untouched. The Phase 1 fallback discipline
  carries over — malformed envelope, keep the previous State,
  post the narration, move on.
- A consolidation that produces a *worse* State than the
  working one is caught the way Phase 2 catches bad effects:
  deterministic checks before the version lands (required
  fields present, no data field contradicting the record it
  was just read from, retired facts actually present in the
  current version — verbatim, per the upgrade spec's rule), and
  a consolidation that fails its checks is dropped, logged in
  the turn record, and retried at the next boundary.

### 6.2 How the table finds out

Honesty without noise, in the Phase 2 style:

- **Nothing pops up during play.** No "State updated" toast, no
  warning card. The State tab simply shows the current version,
  with its `updated_at` and — new in Phase 3 — a quiet line
  naming the writer of the current version in generic words
  ("Kept by the site AI" / "Last corrected by the DM"), so a
  player reading a wrong fact can see whose it is.
- **The DM/owner's audit view shows State deltas per turn**
  (§5.1), so a pattern of sloppy upkeep is visible to the one
  person whose job it is to notice.
- **A restore is one action in the version history**, labelled
  as a restore, and the AI is told through the correction queue
  — the table is never asked to vote, confirm, or wait.

### 6.3 One writer at a time — enforced

The State's writer is a function of who DMs the campaign, and
the design makes it a rule the machinery checks, not a
convention:

- `ai_dm_enabled` **on** → the site AI is the State's writer
  (this design). The outside scene-end hook's beat-writer must
  not also write that campaign's State: today it cannot (it
  serves one named party), and Phase 3's build adds the
  explicit guard — the publisher of §4.3 renders only AI DM
  campaigns' files, the hook keeps only its own table's, and
  the two sets are disjoint by the same flag.
- `ai_dm_enabled` **off** → Phase 3 writes nothing. A human DM's
  campaign keeps whatever State machinery it had (today: the
  hook, for the one table it serves; by hand, for anyone else).
  The site AI never "helps" with State for a campaign it is
  not DMing.
- **The handover moment is the flag flip.** When the DM seat
  turns the AI DM on (with §3.4's handoff), the AI becomes the
  writer from that turn; when they turn it off, the AI stops
  mid-stride — the current version stands as the last AI-kept
  State, readable by whoever writes next, in the same format.
  Because the format is shared (§4.1), an outside AI picking
  the campaign up reads a State it recognises. No translation
  gap in either direction.

---

## 7. Cost and caps — whose allowance, and what a cap hit does

All under v458, unchanged. The accounting, per piece:

- **Turn-carried State deltas: zero extra calls.** The delta
  rides the resolution envelope the table already paid for. Its
  only cost is tokens — the State's prose fields in context and
  a small structured return — which the design keeps bounded
  the Phase 1 way: State fields are short by format, and the
  context carries the State *instead of* the old note, not in
  addition to it.
- **Starter framework generation: one call per starter start**
  (or per switch-on handoff), billed to the campaign host as
  the actor-host of the start, exactly like a Story Creator
  generation — because it is one. It counts against the host's
  daily cap as one call. A start refused for cap reasons starts
  the campaign anyway (§3.1) and offers the framework again
  later; the cap can delay the AI, never the table.
- **Consolidation calls: the only genuinely new spend.** One
  call per scene boundary at most — in practice a handful per
  session, against the ~150 turns a heavy session already
  spends. They bill to the campaign host, with the actor
  recorded as the player whose turn triggered the boundary
  (the system's existing actor discipline; the usage page can
  show them distinctly as upkeep by their action name, so a
  host auditing spend sees narration and housekeeping
  separately). Recommendation 6 asks whether consolidations
  should instead ride a *separate, smaller* upkeep allowance;
  the design recommends against a second allowance — one cap,
  honestly labelled rows, is simpler to reason about and the
  sums are small (§2 of the Phase 1 doc prices a whole heavy
  session at roughly $0.65; consolidations add cents).
- **When the cap is hit mid-campaign:** the resolution itself
  already refuses the Phase 1 way — plain wording, no
  half-posted turn, play continues by hand or by the paste
  path. Upkeep adds one rule of its own: **an upkeep failure
  can never be the reason a turn fails.** Consolidation runs
  after the narration posts and outside the turn's claim; if
  it is refused (cap, key off, model error), it is skipped and
  retried at the next boundary, and the working State — updated
  by the turn's own delta, which cost nothing extra — is
  already current. The worst a capped campaign gets is a State
  that is a few scenes stale in its *polish*, never a stalled
  table and never a lost State.
- **The publisher and the tab cost no AI calls at all.**

---

## 8. The hard problems, named plainly

### 8.1 A generated framework is not the published adventure

This is the design's biggest honesty item, and §3.2 states it
without varnish: starter tables get the AI's own version of a
premise. Some tables will pick a starter *because* it is a
known, loved adventure, and the AI's treatment will differ from
the book — different villain's plan, different dungeon. The
mitigations are real but partial: the premise's named facts are
carried in verbatim; the host can read and edit the whole
framework; a host with the book can overwrite it. What the
design refuses to do is pretend otherwise in the copy. If
Nathan wants the site to one day carry licensed or
hand-authored frameworks for specific starters, that is a
content project, not this build — Recommendation 1's Option C
names it so he can rule it in or out knowingly.

### 8.2 Two States during the transition

Until Phase 3 launches, "Campaign State" means a file the
outside path keeps. After it, an AI DM campaign's State is a
database record *published as* that file. During any period
where both exist for one campaign (a handoff, a flag flip), the
rule of §6.3 decides which is the truth — but a reader who
fetches the file in the lag between a database write and the
publisher's render sees the older version. The lag is small
(the publisher runs on change, in minutes at worst), the file
carries `updated_at`, and the tab — the surface players
actually read — is never behind. Named here so nobody
discovers it mid-handoff and calls it a bug.

### 8.3 "Met" is a judgement, and the data doesn't carry it yet

`npcs_met` needs to know whom the party has met. The NPC table
has **no met flag** — the state-file upgrade spec proved row
existence cannot mean met (story casts are seeded before the
party meets anyone; publishing the cast as "met" would be
wrong facts and spoilers at once). The upgrade spec's fix — a
`met` flag flipped on a verified first on-screen meeting — is
unruled and unbuilt. Phase 3 therefore has to choose: adopt
that one small piece of the upgrade spec inside this build
(the flag, flipped by the AI DM's own resolutions when an NPC
first appears on screen with the party, correctable by the DM
seat), or ship Phase 3 State without `npcs_met` and let the AI
derive "met" per turn from the record (weaker, and it re-derives
wrongly in the same ways the cold-start test showed). The
design recommends adopting the flag (Recommendation 5) and
says plainly that this pulls one decision out of the unruled
spec into this build, where Nathan rules it on its merits.

### 8.4 State is only as good as the record beneath it

The AI keeps State from the log, the chat, and the sheets. A
table that plays half its game in voice chat (the Discord
pattern) gives the record — and therefore the State — only what
was posted. That is already true of the outside path's State;
Phase 3 inherits the limit rather than fixing it, and the
DM/owner's direct edit (§5.1) is the standing remedy. The
design does not pretend the AI can remember what it never saw.

### 8.5 Consolidation can drift

A periodic rewrite-from-the-record can *lose* a nuance the
turn-by-turn deltas held (a promise an NPC made, phrased
exactly). The verbatim-retirement rule and the checks of §6.1
bound the damage, the version history makes any loss
recoverable, and the Archive keeps retired facts — but the
first consolidation that eats something a table cared about
will be found by a player, not by a test. The rehearsal (§9)
includes a long-campaign consolidation drill for exactly this
reason, and the design keeps consolidations *infrequent by
construction* (scene boundaries only) so the exposure is small.

### 8.6 The framework gate's wording debt

The Phase 2 refusal ("A framework is saved when a campaign is
started from a story in the Story Creator") becomes incomplete
the day starters generate frameworks: shared stories save
frameworks too, and now starters do. The build updates the
refusal and the start-screen hints to the general truth — a
framework is saved when a campaign starts from a story, or is
written for a starter when its table asks the site AI to run
it. Small, but copy that contradicts the feature is how a table
learns not to trust the hints.

---

## 9. Build shape (when Nathan says go)

Report-first, in the v471/v477 package style — one idempotent
SQL file, function redeploys, site files, in a rehearsed order.
Rough shape:

- **SQL:** the database State record (current State + version
  history + correction queue entries for State, reusing the
  Phase 2 queue pattern); the `npcs.met` / `met_where` columns
  if Recommendation 5A is ruled; a marker on the snapshot row
  recording that a framework was generated for a starter (and
  from which starter), so the audit can tell a generated
  framework from an authored one forever. No changes to the
  effect kinds, `characters`, `quests`, or `rolls`.
- **Function** (gemini-ai, next version): the starter-framework
  generation action (premise-only and handoff variants), gated
  and billed like a Story Creator generation; the resolution
  envelope widened from `stands_note` to the State delta; the
  consolidation call and its deterministic checks; State
  seeding for handoffs and for campaigns migrating from the
  note; the framework gate unchanged in shape (a generated
  snapshot is a snapshot).
- **Client:** the starter start flow's switches become real
  (Player → generation inside the start wait; DM → no
  generation, no billing); the Campaign Settings switch-on path
  for starter and in-progress campaigns gains the handoff
  action; the State tab reads the database State for AI DM
  campaigns and gains the DM seat's edit + version-history +
  restore surface; the audit view shows State deltas alongside
  effects; refusal and hint copy updated per §8.6.
- **Publisher:** a watcher-side renderer in the established
  `~/workspace/dnd-hub-push/` pattern (or its sibling hooks
  home) that renders changed database States to their files;
  the scene-end hook's own table is explicitly out of its
  reach (§6.3).
- **Rehearsal must cover, at minimum** (clone, fictional
  tables, **real model calls** — the Phase 2 precedent: the
  envelope and the State machine are the product):
  - a starter started as Player: framework generated, saved,
    and the AI DM running its first turns from it; the same
    starter started as DM: no call billed, no framework, play
    by hand;
  - a generation failure at start: campaign starts anyway,
    wording honest, retry in Settings works;
  - a **mid-handoff**: a cloned in-progress starter campaign
    (quests partly done, sheets levelled, a State file present)
    flips to the AI DM, and its first turns continue the
    campaign that exists — right location, finished quests
    still finished, met NPCs met;
  - State upkeep across a multi-scene session: deltas landing
    per turn, a consolidation at a scene boundary, retired
    facts appearing in the Archive verbatim, party numbers in
    State matching the sheets at every step;
  - a deliberately bad State write (a poisoned turn) found in
    the audit view, corrected by direct edit, and restored
    from version history — with play continuing throughout;
  - the cap hit mid-campaign: turns refuse the Phase 1 way,
    upkeep defers silently, nothing stalls, nothing is lost;
  - books off, AI DM on: State upkeep still runs (§10,
    Recommendation 7);
  - an outside-AI campaign untouched: the hook's State file
    byte-identical before and after, the publisher never
    rendering it;
  - a secrets sweep: a generated starter framework's DM-only
    material and the AI's private note appear in **no**
    published State file and no client-readable State response;
  - solo play: handoff and upkeep invisible, exactly Phase 1's
    feel with a State tab that fills in.
- **Nathan's phone checks after launch** would be: start a
  starter as Player and play its first turns; open the State
  tab mid-session and see it current; correct one fact as DM
  and watch the AI honour the correction next turn.

---

## 10. Recommendations — the open choices

Each recommendation is independent unless it says otherwise.
The locked basis in §1 is not repeated here and needs no
ruling.

### Recommendation 1 — Where a starter's framework comes from

**Option A — Generated from the premise at the moment it is
wanted.** *(Recommended.)* §3 as designed: the Story Creator's
machinery writes an original framework in the `stories` shape
from the starter's premise (plus the campaign's own record, for
a handoff), the host can read and edit it like any story, and
the copy says plainly that the site AI runs its own version of
the premise.

**Option B — Run from the premise alone, no framework.** Teach
`dm_turn` to run a starter campaign from its synopsis and
description directly. No generation call, nothing to edit, and
the AI improvises the entire adventure structure turn by turn
from three sentences. Cheapest — and it throws away the
framework's whole discipline (secret-keeping brief, structure,
the Phase 2 check's grounding in framework facts) for exactly
the campaigns new players start with.

**Option C — Hand-authored frameworks for the catalogue.** A
person writes a real framework for each of the 13 starters,
once, shipped with the site. Best quality per starter — and a
content project with an authoring and rights question per
starter (several are published adventures), not a build task.
It can still happen later for individual starters; Option A's
generated snapshots are per-campaign, so an authored framework
would simply replace them at start.

### Recommendation 2 — When the framework is generated

**Option A — At start when the host picks Player; at switch-on
for everyone else.** *(Recommended.)* §3.3 as designed: no
generation, and no billed call, for a human-DM starter start;
the Campaign Settings switch-on path offers and runs
generation for starter campaigns that lack a framework.

**Option B — Always at start, whatever role the host picks.**
Every starter campaign gets a framework whether or not the AI
will ever run it. One billed call per starter start, including
tables that never use it — simpler to explain, spendthrift by
default.

**Option C — Never automatically; a separate "Write the
framework" button in Campaign Settings.** The start flow stays
exactly as today (switches disabled for starters), and the DM
seat writes the framework as its own deliberate step before the
AI DM can be switched on. Most explicit — and one more piece of
setup furniture between a new table and its first AI-run
session, against the dual-audience grain.

### Recommendation 3 — How a mid-handoff framework is built

**Option A — From the premise plus the campaign's own record.**
*(Recommended.)* §3.4 as designed: quests with real statuses,
live sheets, log, met NPCs and places, the existing State file
where one exists, and recent conversation go into the
generation; the snapshot opens at the campaign's present
situation and the standing memory is seeded from the same
record. The handoff confirmation lists the sources used,
including when no State file was found.

**Option B — From the premise alone; the AI catches up from
the record each turn.** Simpler generation, and the framework
describes a fresh campaign while the record describes the real
one — the AI spends its first sessions reconciling the two,
and its structure (what the villain does next, what the climax
is) is planned against a story that has already half happened.

**Option C — No mid-handoff in Phase 3.** Starter campaigns
already in progress stay with their human or outside DM; only
new starter starts can be AI-run. Cleanest build — and it
excludes the most-played campaign shape on the site (§2.3)
from the feature indefinitely.

### Recommendation 4 — Where State lives for AI DM campaigns

**Option A — Database record as the truth, published to the
file.** *(Recommended.)* §4.3 as designed: the function writes
State to the database (versioned, §6.1); the app tab reads it
there; a watcher-side publisher renders it to the campaign's
State file so outside readers keep their contract. One writer,
one truth, the file a rendering.

**Option B — Database only; no file for AI DM campaigns.** The
tab reads the database; no publisher is built. Less machinery
— and a player at an AI DM table who brings their own AI
helper finds no State file where the guide promises one,
breaking the site's own front-door contract for exactly the
newest tables.

**Option C — Keep State as files; give the function a way to
write them.** The function would need a repo credential and a
deploy step per write — a standing secret in the function with
write access to the site's host, spent on every turn, with
file-conflict behaviour under two writers to design. Named so
it can be ruled out knowingly: it is the only option that makes
the *file* the truth, and it buys that with the worst security
and reliability shape of the three.

### Recommendation 5 — The "met" flag for NPCs

**Option A — Adopt the flag inside this build.**
*(Recommended.)* §8.3 as designed: `npcs.met` and `met_where`,
flipped by the AI DM's resolutions on a verified first
on-screen meeting, correctable by the DM seat; the outside
path's writer may use the same flag when its own upgrade is
ruled. One decision pulled forward from the unruled
state-file spec, ruled here on its merits.

**Option B — Ship State without `npcs_met`.** Phase 3 State
carries quests, facts, threads, and party, and the AI derives
"who have we met" from the log and NPC notes per turn. The
field arrives whenever the state-file upgrade is ruled —
meanwhile the AI DM's State is missing the field the format
promises, and the derivation is the one the cold-start test
already showed going wrong.

**Option C — Treat NPC rows as met.** Ruled out in advance by
the evidence (§8.3): it would publish un-met casts as met,
wrong facts with spoilers attached.

### Recommendation 6 — How consolidation calls are billed

**Option A — The same cap, labelled rows.** *(Recommended.)*
§7 as designed: consolidations bill to the campaign host under
v458 like every call, recorded distinctly so the usage page
shows upkeep separately from narration; no second allowance to
explain, cap, or run dry independently.

**Option B — A separate upkeep allowance.** Consolidations draw
on their own small daily allowance (say 25/day) on the host's
connection, so housekeeping can never eat narration's budget —
and narration's cap can never starve housekeeping. Two numbers
for a host to understand, for a saving measured in cents
(§7).

**Option C — Consolidations on the site's worker key.** The
site pays for upkeep the way the outside path's hook is paid
for today. Breaks v458's shape (a table's play running on a key
that is not its host's), does not scale past the site's own
quota, and hides a real cost of AI DM play from the host whose
campaign causes it. Named for completeness; not recommended.

### Recommendation 7 — State upkeep when the books are off

**Option A — Upkeep runs whenever the AI DM is on.**
*(Recommended.)* State is the AI's *memory*, not its
bookkeeping: a books-off campaign has still asked the AI to DM,
and a DM who cannot remember where the party is cannot DM.
The books switch governs effects on sheets; the State switch
would govern memory, and a memory-off AI DM is a contradiction
the table would feel within three turns.

**Option B — Upkeep follows the books switch.** Books off
means the AI keeps only the old 120-word note. One switch
fewer to explain — and books-off campaigns (a deliberate,
supported shape since Phase 2) get a visibly forgetful DM for
a reason no player would guess.

**Option C — A third switch: "Let the AI DM keep the State."**
Full control, in the Phase 2 switch style — and a third
choice on the start screen Nathan just had simplified, for a
distinction Option A argues is not real.

### Recommendation 8 — Who may correct State, and how

**Option A — DM seat edits directly; challenges cover the
turn that wrote it.** *(Recommended.)* §5 as designed: the DM
seat (the same `can_control_ai_dm` gate as the switches and
the audit view) edits prose fields in the State tab, every
save a new attributed version, the AI told through the
correction queue; data fields are never hand-edited because
they are read from the record.

**Option B — Challenge-only correction.** No direct edit;
the DM/owner challenges the offending turn and corrects
through Phase 2's guided path, or fixes the underlying record
and lets the next consolidation sort it out. No new surface —
and a wrong *location line* (no effect, no turn worth
challenging, just a stale sentence) has no clean correction
route, which is the most common State error there is.

**Option C — Any member may edit.** The State is the table's
shared picture, so the table keeps it. Most wiki-like — and
the one-writer rule (§6.3) dies by a thousand editors: the
AI's corrections discipline assumes a referee, not a crowd.

### Recommendation 9 — How much version history is kept, and who sees it

**Option A — Every version kept; history visible to the DM
seat.** *(Recommended.)* §6.1 as designed: versions are small
(a campaign's State is kilobytes), a restore is one action in
the DM seat's history view, and the guarantee "a bad write can
never lose the State" is only real if the prior versions
actually exist.

**Option B — Keep the last few versions only** (say ten, older
ones pruned). Nearly the same guarantee in practice, one
pruning job to build and one argument about the number —
against storage that costs effectively nothing at this size.

**Option C — No history; a single current State with an undo
of the last write only.** Smallest build, and the guarantee of
§6 collapses to "the *last* write can't lose the State" — the
one before it can.

### Recommendation 10 — Build mode, when Nathan says go

**Option A — Report-first.** *(Recommended.)* Build,
independent check, clone rehearsal with fictional tables —
including real-model rehearsal of a starter handoff and a
multi-scene State-upkeep run, since the generated framework and
the State machine are the product — then Nathan's Go to
launch. This phase writes a campaign's long-term memory and
generates the brief every future turn is DM'd from; the report
is where that gets looked at before it is live.

**Option B — Loop grant through launch.** The whole chain —
build, check, rehearse, fix, re-test, launch — runs on one
grant, with an outcome report at the end.

---

## 11. Explicitly out of scope

- **The state-file upgrade for the outside-AI path.** Its 14
  decisions stay unruled and unbuilt by this design; Phase 3
  adopts its field shape and (if Recommendation 5A is ruled)
  its met flag, and nothing more. The scene-end hook's own
  behaviour is untouched except the §6.3 disjointness guard.
- **Licensed or hand-authored starter texts** (Recommendation
  1C's content project), and any change to the starter
  catalogue's player-facing text.
- **Archive-aware long memory beyond State + Archive** —
  multi-scene planning and the stronger-model option from the
  Phase 1 sketch remain follow-ons, undesigned here.
- **Narration voices and multi-provider support** — separately
  designed/parked, unchanged by this phase.
- **Approval of anything.** No step in the handoff, the
  upkeep, or the correction path asks a player to approve the
  AI's work before play continues. Corrections are after the
  fact, as ruled in Phase 2.

---

*Companion records: Phase 1 design and rulings in
`ai-dm-live-design.md`; Phase 2 design, rulings, and the
as-built record in `ai-dm-phase2-design.md`; the State file's
present shape and the unruled upgrade spec in
`state-file-upgrade-design.md`; host-key law in
`~/memory/topics/quest-table-business-dm-ai.md`.*
