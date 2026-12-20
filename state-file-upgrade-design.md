# Campaign State File Upgrade — Design

Status: **DRAFT — design only, nothing built. Decisions are
numbered in §7 for Nathan to rule on; each carries a marked
recommendation. Scale decisions are tagged [SCALE].**
Date: 2026-12-11
Author: Rick (for Nathan's approval)

Chosen by Nathan 2026-12-10 ~23:54 PT as the second half of
"Fix those, and spec the state-file upgrade too" (the first half —
the guide/llms.txt text fixes — shipped as v435). The findings
behind it come from the cold-start AI test run the same evening: a
fresh AI with no backstage access answered five of six
session-start questions from `campaign-state.json` in one read, but
quests and NPCs had to be mined out of prose, party entries carried
no class or owner, and `key_facts` mixed current facts with
superseded ones the reader had to unwind itself.

Nathan's scale addition (2026-12-11 ~00:00 PT) applies throughout:
**the site has to work at the scale of hundreds of players and
tables, not today's two real players.** §6 is the scale section;
any piece of the design that fails the scale test is flagged where
it appears, not just there.

Companion docs: `llms.txt` and `ai-guide.txt` (the cold AI's front
doors), the scene-end hook definition
(`~/hooks/definitions/dnd-hub-scene-end.json` — the state writer's
process), `supabase-schema.sql` (quests / npcs / characters
tables).

---

## 1. Current state — how the State file is written today (verified)

**Shape.** `campaign-state-<campaign_id>.json` per campaign, plus
the plain `campaign-state.json` mirror of the table's active
campaign. Top-level keys today: `campaign_id`, `campaign_name`,
`party_id`, `party_name`, `location`, `situation`, `current_goal`,
`open_threads`, `waiting_on`, `key_facts`, `party`, `last_scene`,
`updated_at`. Party entries are `{name, xp, level, hp, gold}` —
gold omitted for DM companions. The Archive
(`campaign-state-archive-<campaign_id>.json`) is an append-only
array of `{scene, date, facts, changes}`, **oldest first, newest
last** (verified against the live Dragon file: record 0 is the
2026-12-06 opening, record 14 is the Lantern Inn performance).

**Writer.** One writer: the `dnd-hub-scene-end` hook. A watcher
script polls the board/AI chat for new posts; a worker (Gemini
checks each post, the worker verifies and applies) then, per its
step 8, rewrites the campaign's State file when anything changed —
location, situation, goal, threads, waiting_on, key_facts, party
(read fresh from the `characters` table), last_scene, updated_at —
and per step 9 appends an Archive record for each log-worthy beat,
then deploys the changed files (step 10). Step 5 already reads the
campaign's **Active quests** from the `quests` table for every
post, and step 7 can mark a quest Done. So the writer already
touches every data source this upgrade needs; nothing in §2
requires a new integration, only wider reads and a wider write.

**What's missing (the cold-start findings).**

- **Quests are prose.** There is no `quests` field. Statuses live
  inside one long `key_facts` sentence ("The guard captain's board
  lists three jobs: … Gnomengarde is now complete (Done); Dwarven
  Excavation and Umbrage Hill remain Active."). If that sentence is
  not rewritten when a quest changes, a cold AI reports stale
  statuses with total confidence.
- **No NPC record.** There is no NPC list in any public file. The
  cold AI had to mine names from state/archive prose and draw the
  met/mentioned line itself — Adabra Gwynn is *named* (she is a
  quest, not yet met), Facktore is only mentioned, Cryovain was
  sighted by a trader. Guessing that line is exactly where the
  site's own "do not invent" rule gets hard to obey.
- **Party entries lack class and played_by.** Classes hide in one
  prose key fact ("Level 3: Milo, Rogue Thief, HP 30, …"). Nothing
  marks Liora/Finn/Bram as DM-run companions rather than player
  characters, so a cold AI cannot tell whose sheet a human owns.
- **key_facts mixes current and superseded facts.** The live file
  carries ~35 facts, including pairs that contradict: "King Korboz
  … locked himself and King Gnerkli in their bedroom and will not
  come out" *and* "Korboz unchained and opened the door, himself
  again"; the suspect-barrel investigation facts *and* "the mimic
  is dead". The file promises "current affairs only"; a skimming
  AI reports mid-quest states, a careful one pays full price
  reading in order and doing the supersession work itself.

---

## 2. The new fields

All additions are **additive keys** on the existing per-campaign
State object. Nothing existing is renamed or removed.

```jsonc
{
  // …all current keys unchanged…
  "quests": [
    { "name": "Gnomengarde", "status": "Done",
      "hook": "Rock gnomes' messengers stopped; a shapechanger is in the caves." },
    { "name": "Dwarven Excavation", "status": "Active",
      "hook": "Dwarves east of Riverton not heard from in days." }
  ],
  "npcs_met": [
    { "name": "Ulla", "who": "Rock gnome guard of Gnomengarde",
      "where_met": "Gnomengarde, the waterfall ledges" }
  ],
  "canon_facts": [
    "Ferol is the healer and Dain is the guard; they are not brothers.",
    "There is no falling-star prophecy, no heartstone shard, no Crystal of Dawn, and no waking shards in this campaign."
  ],
  "party": [
    { "name": "Milo", "class": "Rogue (Thief)", "played_by": "player",
      "xp": 931, "level": 3, "hp": "30/30", "gold": "414 GP 7 CP" },
    { "name": "Liora", "class": "Cleric", "played_by": "DM companion",
      "xp": 931, "level": 3, "hp": "25/25" }
  ]
}
```

### 2a. `quests` — structured, sourced from the quests table

The `quests` table already holds `title`, `description`, `status`
(`Active` / `Done`), and `campaign_id`. At State-write time the
writer extends its step-5 read from Active-only to **all quests
for the campaign** and writes them as `{name, status, hook}`:

- `name` = `title`, `status` = the table's status verbatim.
- `hook` = a one-line summary. The table has no hook column;
  Decision 1 covers where the line comes from (recommendation: the
  first sentence of `description`, capped at ~120 characters — no
  schema change, and descriptions are written hook-first in
  practice).

Quest counts per campaign are small (single digits), so including
Done quests costs nothing and answers "what have we finished?"
without an Archive dig. The prose board sentence in `key_facts`
should then **stop carrying statuses** — the writer drops it on
the next write after this lands (see §5); one source of truth.

### 2b. `npcs_met` — structured, and "met" needs a flag (honest answer)

The `npcs` table today has `name`, `kind` (`NPC` / `Place`),
`notes`, `campaign_id`, `party_id`, `image_url` — **there is no
"met" field, and row existence cannot mean "met."** Proof from
the live system: story casts get NPC rows before the party meets
anyone — The Toll at Hollow Creek was seeded with five NPC rows
(Brenn, Old Tam, Pella, Reeve Alda, Ruk) straight from the story,
none of them met at seeding time. Treating rows as met would
publish a story's whole cast as "met" on day one: wrong facts,
and spoilers for quests built on not-yet-met people (Adabra Gwynn
is the standing example).

So this piece needs one small schema addition (Decision 2):

- `npcs.met boolean not null default false`
- `npcs.met_where text` — where the party first met them, written
  once when `met` flips.

The writer flips `met` when a verified beat first puts the NPC
**on screen with the party** (spoken to, fought, traded with —
present in the scene, not named in it). The checker's JSON gains
an `npcs_met_now` list (names, matched against the campaign's NPC
rows by the verifying worker, same discipline as `quest_completed`
today: unmatched names are dropped, never invented). The State
entry is `{name, who, where_met}`: `who` is a one-liner
(Decision 13 — recommendation: written by the worker at flip time
from the scene and stored in the State file; `notes` stays the
app's longer record), `where_met` copies `npcs.met_where`.

**Failure mode, stated plainly:** a name-check false positive
marks someone met who was only *mentioned* (the Facktore case —
his crossbow machine is discussed, he never appears). Mitigations:
the Gemini prompt must define met as physically present and
interacted with, the worker verifies against the post text (the
same verify step that already cuts invented facts), and a wrong
flip is one boolean to correct by hand — the State file is
regenerated from the table on the next write, so a correction
sticks. The reverse error (met but unflagged) shows as a missing
entry, visible the first time anyone asks "who have we met?" —
annoying, not corrupting.

### 2c. Party entries gain `class` and `played_by`

- `class`: the `characters` table already stores the full card
  string (e.g. `Rogue (Thief)`, subclass in parentheses). Publish
  it as-is (Decision 4) — it matches what the player's own card
  says, which is what a cold AI should repeat.
- `played_by`: `"player"` for entries backed by a human player's
  character row (player key not an `npc_*` companion key);
  `"DM companion"` for the DM-run party members. Companions
  (Liora, Finn, Bram) have **no `characters` rows** — they exist
  in the play record only, and the writer already carries them
  into `party` from the log/sheets read. Their `class` therefore
  comes from the same place their HP does today: the writer's
  verified scene knowledge, persisted by carrying the previous
  State file's value forward once established. The spec is honest
  about this asymmetry: player data is table-sourced, companion
  data is writer-carried, and `played_by` is exactly the field
  that tells a reader which is which.

### 2d. `canon_facts` — the trip-up list moves home [SCALE]

The anti-invention lists in the global guides currently carry
**one campaign's canon** (Ferol/Dain, the no-prophecy list) —
correct facts, wrong home. At hundreds of tables a global guide
cannot carry every campaign's canon, and a visiting AI for a
different table would be taught this table's facts. Design rule
(Decision 9): **the global guides (llms.txt, ai-guide.txt, the
in-app AI Guide) carry system rules only — how the site works,
never what is true in a story. Campaign canon lives in that
campaign's State file** as `canon_facts`: permanent, verified,
never time-sensitive (levels, locations, and quest states are
banned from it — the v435 purge rule, applied per campaign). The
writer maintains it conservatively: entries are added only from
DM-confirmed corrections (the class of event that produced the
Ferol/Dain entry — a human correcting an AI's invention), never
inferred from a single post.

---

## 3. key_facts hygiene — retirement, not accumulation

Rule: **a fact leaves `key_facts` only when it is resolved or
contradicted — never merely because recent beats didn't mention
it.** "Verla Pelc is sick with the blue lines" is not mentioned
during the whole Gnomengarde trip and is still true and
load-bearing; an absence-based cleanup would silently cure her.

Mechanism, built on the writer's existing verify discipline:

1. The Gemini check gains one key: `state_facts_retired` — a list
   of **verbatim strings copied from the current `key_facts`** that
   this post resolves or contradicts.
2. The verifying worker accepts a retirement only if the string
   matches a current fact **character-for-character** (no
   paraphrase retirements — a paraphrase match is how a still-true
   fact gets dropped by resemblance), and only if the post itself
   carries the resolution.
3. At State-write time (step 8), retired strings are removed from
   `key_facts` and **moved, verbatim, into the Archive record**
   for the scene that retired them (step 9 already writes "the
   facts that are no longer current" — this makes that step take
   the exact removed strings, once each, instead of a fresh
   summary). Nothing is deleted from the record; it changes
   address.
4. A sweep on the same write: facts contradicted by *later facts
   already in the file* (the Korboz pair — both entered at
   different times, the contradiction only visible once both
   exist) are retired into the newest scene's Archive record the
   same way, when the worker can name the resolving fact. This is
   the one judgement-heavy step; it runs only on a clear
   contradiction, and the worker's run report already lists what
   it applied, so a bad retirement is visible the morning after.

Failure modes:

- **Retired too early** (a fact dropped while still load-bearing):
  guarded by the contradiction-only rule and verbatim matching;
  recovery is cheap — the string still exists in the Archive
  record, and the next write can restore it. Worst case is one
  session where a cold AI misses a background fact, not data loss.
- **Never retired** (today's failure, continued): the file grows
  by a few facts per scene. The verbatim mechanism only fires when
  a post resolves something; long-arc facts (Cryovain over the
  peak) correctly survive for months. Acceptable: the file's job
  is to be *current*, not small — but see the next mode.
- **Double retirement / archive duplication:** a string can only
  be removed once (after removal it no longer matches verbatim),
  so duplication requires the same fact to be re-added and
  re-retired — possible across a long campaign, harmless (the
  Archive is a history; a fact that became true twice is recorded
  twice).

Prompt/process changes for the writer: the Gemini prompt gains
the `state_facts_retired` and `npcs_met_now` keys and the
definition of "met"; step 5's quest read widens to all statuses;
step 8's rewrite list gains `quests`, `npcs_met`, `canon_facts`,
and party `class`/`played_by`; step 9 takes retired strings
verbatim. No step is removed; no new service is introduced.

---

## 4. index.json — the real front door [SCALE]

Today a cold AI finds the State through llms.txt's links, which
are one table's links. That works because one story dominates.
At scale the discovery file must be **generated, complete, and
boring**:

```jsonc
{
  "version": 1,
  "updated_at": "2026-12-11T04:41:56Z",
  "guides": {
    "llms": "https://kcrazeynate.github.io/the-quest-table/llms.txt",
    "ai_guide": "https://kcrazeynate.github.io/the-quest-table/ai-guide.txt"
  },
  "tables": [
    {
      "party_id": "…", "party_name": "Nathan & Angela",
      "campaigns": [
        { "campaign_id": "…", "campaign_name": "Dragon of Icespire Peak",
          "status": "active",
          "state_url": "https://…/campaign-state-<id>.json",
          "archive_url": "https://…/campaign-state-archive-<id>.json" }
      ]
    }
  ]
}
```

**How a cold AI finds its table.** In order of authority:

1. **The human hands it the link.** The player or DM gives their
  AI the table's join link or the campaign's State URL directly —
  this is authoritative and needs no discovery at all.
2. **Index lookup.** The AI reads index.json and matches the
  table by the name its human used ("the Nathan & Angela table").
   Names are display strings, not keys; on a collision the AI
   must ask, never guess.
3. **Signed-in membership.** An AI with an account reads its own
   table memberships in the app — the strongest identity, but the
   only one that needs sign-in.

**What it may see without sign-in — said honestly.** State and
Archive files are static public files: anyone holding the URL can
read them, signed in or not. index.json therefore **lists public
tables only** (Decision 7); a private table is reachable only by
the lookup pattern (`campaign-state-<campaign_id>.json`) when
someone who knows the campaign id hands it over. Unlisted is not
the same as secret, and the spec does not pretend otherwise: a
table whose story must stay private needs its State **not
published at all** — a per-table publish switch (Decision 8),
defaulting to published for public tables and unpublished for
private ones. What never appears in any public file, at any
setting: the live board, chat, sheets, and quest *tables* — those
stay behind sign-in, as today. The State file is a summary a
table opts into publishing for its AIs' benefit.

**Who writes index.json.** It is a generated file; no human ever
edits it (a hand-maintained global directory is exactly the kind
of file that fails the scale test). The state writer regenerates
it at the end of any run that changed a State file: one read of
the parties/campaigns tables, one PUT alongside the State files it
already deploys. Concurrency: two tables' writers can PUT at once
and hit a sha conflict — the loser retries once, and a stale index
self-heals on the next write anywhere (its `updated_at` tells a
reader how fresh it is). Decision 11 covers the alternative (a
scheduled regenerator) for if write contention ever becomes real.

---

## 5. Migration

Additive only, per campaign, on its next write:

- The writer adds `quests`, `npcs_met`, `canon_facts`, and the
  party fields the first time it rewrites a campaign's State after
  this lands. No historical rewrite of any existing file, no
  backfill run.
- The one deliberate edit on first write: the prose board sentence
  in `key_facts` that carries quest statuses is dropped (its
  content now lives in `quests`), and the superseded pairs already
  sitting in `key_facts` are retired into a single Archive record
  for the current scene, verbatim, per §3 — the cleanup the live
  Dragon file needs happens through the normal mechanism, not a
  hand edit.
- `npcs.met` starts false for every existing row; the DM (or the
  writer, on the first beat that names an already-met NPC on
  screen) flips the ones the party has genuinely met. For the
  current Dragon cast this is a small, known list (Ulla, Pog,
  Fibblestib, Dabbledob, Korboz, Gnerkli, Emric, Ferol, Verla
  Pelc, the Riverton guard captain and the Lantern innkeeper as
  rows exist) — a one-time, by-hand confirmation at build time,
  not a migration script guessing from prose.
- Readers must treat a **missing** array as "not recorded", never
  as "none": the completed Frozen Sick State file will keep the
  old shape forever (completed campaigns are not rewritten), and
  an AI that reads `npcs_met` as absent must not conclude the
  party met nobody. The guides gain one line to this effect when
  the fields ship.
- The app's State tab reads its fields by name; new keys are
  invisible to it and need no app change. (Rendering the new
  arrays in the tab is a separate, later nicety — not this spec.)

---

## 6. Scale — what grows, what doesn't, what breaks

**Discovery.** File-per-campaign scales fine; *finding* the file
is the problem, and §4's generated index is the fix. The plain
`campaign-state.json` mirror is the opposite shape: a single
global name that silently means "whichever campaign the dominant
table is playing." A cold AI serving table #200 that reads the
mirror gets table #1's story with total confidence. The mirror
stays during the transition (today's readers, including Angela's
Muse, use it), marked deprecated in llms.txt once index.json
ships, and is retired when the generic writer lands
(Decision 10).

**Guides.** Covered as a design rule in §2d: global guides are
system-generic or they are wrong at scale. The current trip-up
list's campaign entries are the small-scale artifact; they move
to `canon_facts` and the guides shrink to rules that are true for
every table.

**Writing cost.** The writer's cost is per **beat**, not per
table: a run reads one campaign's messages, sheets, quests, and
NPCs, and writes that campaign's two files. A hundred quiet
tables cost nothing; ten tables playing on the same night cost
ten independent runs. Nothing in the per-run path reads or writes
a global aggregate — **except** index.json (§4, one extra read +
PUT per state-changing run, with the retry/self-heal rule) and,
today, the mirror file. Both are named here so the exception is a
decision, not an accident.

**Current-system pieces that fail the scale test (flagged, not
fixed by this spec):**

1. **The scene-end watcher is hand-built for one table.** Its
   script hardcodes a single `PARTY_ID`, and the worker prompt is
   written in that table's name ("for the Nathan & Angela
   table"). A second table's play is invisible to it — the same
   disease the push senders had (a hardcoded completed campaign)
   until they were rebuilt on 2026-12-10 to resolve tables live.
   The state writer needs the same treatment before table #3
   plays a scene: one generic writer, the party resolved from the
   wake, no per-table prompt text (Decision 12). Hand-cloning the
   hook per table is the "human hand-maintains a global file per
   table" failure in its purest form.
2. **llms.txt and ai-guide.txt are hand-maintained global files
   containing one table's links and canon.** Fine as today's
   front door; at scale their per-table content must shrink to
   zero (links give way to index.json; canon gives way to
   `canon_facts`), leaving only system rules a human rarely
   touches.
3. **The mirror file** (above) — a global name with a hidden
   "the" in it.

---

## 7. Decisions for Nathan

Reply by number; each has Rick's recommendation marked.

1. **Quest hook source.** (a) First sentence of the quest's
   `description`, capped ~120 chars, no schema change —
   **recommended**; (b) a new `hook` column on `quests`,
   DM-written. (a) now; (b) only if hooks read badly in practice.
2. **"Met" tracking.** Add `npcs.met` + `npcs.met_where`, flipped
   by the writer on a verified first on-screen meeting —
   **recommended**. (Row-existence-as-met is rejected in §2b: it
   publishes whole story casts as met, with spoilers.)
3. **Who can correct a met flag.** Writer-only at first; a DM
   tap in the app is a later nicety, out of scope here —
   **recommended**.
4. **Class format in State.** The card's full string
   (`Rogue (Thief)`) — **recommended**; splitting base/subclass
   fields adds a second spelling of the same fact.
5. **played_by values.** `"player"` / `"DM companion"` —
   **recommended** (matches the words the site already uses).
6. **Fact retirement.** Verbatim-string retirement only, on
   resolution/contradiction, retired strings move to the Archive
   verbatim; absence never retires — **recommended** (§3).
7. **[SCALE] Index listing.** index.json lists **public tables
   only**; private tables are lookup-by-campaign-id —
   **recommended**.
8. **[SCALE] State publishing.** A per-table publish switch:
   public tables publish by default, private tables do not —
   **recommended**. (The alternative, publish everything, makes
   every table's story world-readable by URL; said plainly so the
   choice is informed.)
9. **[SCALE] Canon's home.** `canon_facts` in each campaign's
   State file; the global guides go system-only — **recommended**
   (§2d).
10. **[SCALE] The mirror.** Keep `campaign-state.json` during the
    transition, mark it deprecated in llms.txt when index.json
    ships, retire it with the generic writer — **recommended**.
11. **[SCALE] Index writer.** The state writer regenerates
    index.json on each State-changing run, retry-once on conflict,
    self-healing — **recommended** over a scheduled regenerator
    (one less moving part; contention is theoretical until many
    tables play the same night).
12. **[SCALE] Generic writer first.** Rebuilding the scene-end
    writer to resolve its table live (no hardcoded party, no
    per-table prompt) is a **prerequisite phase** before a third
    table plays — **recommended** as its own build, gated like
    the other database-adjacent work.
13. **NPC `who` line.** Written by the worker at met-flip time
    from the scene, stored in the State entry — **recommended**
    over deriving from `notes` (notes are written for the app,
    not as one-liners, and include people the party hasn't met).
14. **Quest list scope.** All quests with status, Done included —
    **recommended** (§2a).

## 8. Build order (once ruled)

1. Migration: `npcs.met` + `npcs.met_where` (clone rehearsal →
   report → Nathan's Go → production, the standing gate).
2. Writer prompt/process update (Gemini keys, widened quest read,
   State schema, retirement mechanism, index regeneration) —
   tested against the clone's state files, then live on the
   active campaign.
3. One-time met-flag confirmation for the current Dragon cast
   (by-hand list, §5).
4. Guide touch-up: llms.txt/ai-guide.txt link index.json, mark
   the mirror deprecated, move the trip-up canon into Dragon's
   `canon_facts`, add the "missing means not recorded" line.
5. Separately, when Nathan says: the generic-writer rebuild
   (Decision 12) and the per-table publish switch (Decision 8,
   needs an app/settings surface — its own small design).

---

## 9. Two directors in the State document (Nathan, 2026-12-19 — ruled requirement, not yet designed in detail)

Nathan's words: "the Ai state document needs to have two directors — one for an Ai trying to DM and one for an Ai just trying to relay the story and decisions."

The Campaign State document must carry **two instruction blocks** ("directors"), because two different kinds of AI read it:

1. **The DM director** — for an AI that is *running the game* from the State: how to narrate and continue the scene, collect every player's answer before resolving, apply effects to sheets/log, respect the house rules and canon facts, and write the State back as it goes.
2. **The relay director** — for an AI that is only *following along*: read the story and the party's decisions, relay them faithfully to its own player, help them keep up and phrase their answers — and never rule, never invent, never move the game, never write game state. Live examples tonight: Angela's AI following the couples game through the AI Chat, and any player's own AI companion reading the public State render address (Piece 1) to follow a table it does not run.

Design notes to settle when this gets its slot: where each director lives in the document (a top-level `directors` block with `dm` and `relay` texts is the obvious shape); the relay director must be safe to serve on the fully public render address (it is — instructions carry no private data); the DM director served publicly is a product question (any outside AI could DM from it — that is arguably the point of the render address, but it is Nathan's call when designed). This requirement attaches to the State upgrade work; it does not jump the build queue.
