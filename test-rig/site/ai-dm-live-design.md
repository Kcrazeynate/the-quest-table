# The AI DM, live in the site — design study

**What this is:** a design for letting a table's own connected API key run the
story inside The Quest Table — the site itself DMing live play, not just
drafting stories and answering the DM's private questions. Written
2026-12-15 for Nathan to rule on. No code was changed for this study.

**Status: LAUNCHED as v471 on 2026-12-15 (Nathan's Go ~11:38 PT) — production SQL verified by read-back, gemini-ai function v7 ACTIVE with verify_jwt true, site files hash-verified on both origins. Nathan's live two-account smoke still owed.
Go.** Nathan accepted all nine recommendations on 2026-12-15 (see Rulings).
The build package is `fix-rehearsal/2026-12-15-ai-dm-phase1/` (REPORT.md is
the plain-language record; production is still v470 — nothing launched).

**Code read for this study:** the repo at v470 (`version.json` says
`{"appVersion": 470}`; `app.js`, `index.html`, `ai-guide.txt`, and
`supabase/functions/gemini-ai/index.ts` read directly). Prices checked
against Google's published Gemini pricing on 2026-12-15.

---

## 1. Where things stand today (verified in the code)

### 1.1 The connected key, and what it already powers

One connection per account: a host pastes a Gemini key in Settings → Your
AI. The key lives in Supabase Vault; the browser never sees it. The
`gemini-ai` Edge Function is the only path that loads it. Its actions:

- `status` — "is a key connected / switched on" for your own account, or,
  with a campaign id, for the campaign's *effective* connection (see
  host-key rules below). Members only; it never exposes anyone's row.
- `save_key` / `clear_key` — validates the key with one small test call,
  then stores or deletes it in Vault.
- `generate` — one prompt string in (up to 100,000 characters), text out,
  with an optional JSON mode. This is the only thinking action.
- `generate_image` — exists but always answers "not available yet", even
  when the owner has allowed images. There is no live image path.

The model is fixed in the function: **gemini-3.5-flash-lite**.

**Host-key rules (settled in v458, not redesigned here):** a call that
names a campaign runs on the *campaign owner's* key — their switch, their
daily cap, their bill — after the function checks the caller is a member
of that campaign. Only when the campaign owner has *no key connected at
all* does the *table owner's* key cover, and only while that owner still
sits at the table. A key that is off or capped never falls back. Every
call writes a usage row naming the owner who pays **and** the member who
asked (`actor_id`), so a host can see who spent what. Limits: 30 calls a
minute per owner (burst protection), and a daily cap from the owner's own
Settings (starts at 500 calls a day; the owner can raise it; there is no
hard ceiling in the code). The usage row is written *before* the call, so
concurrent calls can't slip under a limit together, and a failed call
still counts — a retry loop can't hammer a key. A 429 from Gemini is
never retried; a 503 is retried once after two seconds.

Today `generate` powers exactly two things:

- **The Story Creator** — draft a whole adventure from an idea, sort a
  pasted adventure into fields, check a draft against the checklist. The
  model is asked for JSON; the app validates the answer, fills the form,
  and *a human checks every field before anything saves*.
- **The DM's private helper chat** — on the DM screen. Private by design:
  it lives in the DM's browser storage, never touches the shared tables,
  and no player sees it. Its prompt carries the campaign name, one-line
  party summaries, active quests, and the last few exchanges. Its
  standing instruction to the AI is worth quoting, because this design
  leans on it: *"you do not change the game yourself, the DM applies it."*

The home page already promises the rest, in the "Coming" line Nathan
ruled to keep (2026-12-15): *"your AI will be able to run the campaign
itself, narrating the story for the people you host while the site
handles the dice, the maps, and the bookkeeping. That part isn't built
yet."* This design is that part.

### 1.2 How live AI DMing works today — an outside AI, by hand

When a table plays with an AI DM today, the AI is **not** the connected
key. It is an outside AI agent with its own signed-in account on the site
(in practice, "Rick"), following the AI Guide. Step by step:

1. A player opens the **AI Chat** panel and posts. AI Chat is a view over
   the campaign's `messages` rows whose body starts with `[AI chat]`;
   the composer is labelled "Message the DM". The poster picks who
   they're posting as ("Chatting as" — since v470 the list is built from
   the table's own people). The tab re-reads every 15 seconds.
2. **Nothing in the site calls any AI.** An outside watcher notices new
   posts and wakes the external AI — and only inside the **AI Chat
   hours** kept in Settings (defaults 09:00–23:30, host's local time;
   the app comments note the watcher "runs outside the app" and reads
   those hours from `site_settings`).
3. The external AI reads the chat, the **Campaign State** file, and the
   campaign's story framework, then posts its reply as a normal message
   with author "Rick". The app gives that one name special treatment: a
   gold bubble and a **Play** button that reads the reply aloud.
4. Narration can carry a `[mood:…]` tag; the site strips the tag and
   Music Auto follows it. So the outside AI already steers the music.

**The AI Guide's contract** (`ai-guide.txt`, mirrored in the AI Guide
tab) is the rulebook that outside AI follows, and it matters here
because a built-in AI DM should follow the same contract:

- Start at `llms.txt`; read the **Campaign State** first — where the
  party is, the situation, the current goal, open threads, what is
  waiting on whom, key facts, and the party, in short facts. If the
  guide and the State disagree, the State is right.
- The campaign log is the source of truth. *"If it is not in the log, a
  quest, or an NPC entry, do not invent it."* Unsure? Ask on the Turn
  log instead of inventing.
- Scenes are marked on the Turn log with **Scene start / Scene end**
  posts; the log, State, and Archive are kept from those tags.
- Log entries can change XP, gold, HP, items, level, and temp HP, and
  sheets update from the log.
- In a battle, narration drives the tracker: damage and healing change
  the named combatant's HP, a dead enemy leaves the fight, turns follow
  the narration, out-of-turn actions are skipped unless they're legal
  reactions. *"Do not also update HP by hand while a battle is on."*
- Only the DM moves tokens on the area map, checking movement distance
  and opportunity attacks before confirming.

The State and Archive themselves are **plain JSON files on the web
host**, one per campaign (`campaign-state-<id>.json`, ~13 KB for the
current Dragon of Icespire Peak campaign). The app only *reads* them.
They are written from outside the app, by the external AI's own
tooling. Hold that fact; it shapes Phase 1 below.

### 1.3 Starting a campaign already promises an AI DM

Both start flows already tell the host the connected AI will run the
game:

- **Story Creator → Start campaign:** the review asks for the party, the
  host's own character, who can join, the world — and the host's role:
  **Player is the default, with the standing rule that "the AI runs the
  game unless the host picks Dungeon Master."** If a key is connected it
  says *"Your connected AI will run this campaign from the story
  framework. Nothing else to set up."* On Start, the campaign is created
  and a **framework snapshot** — a copy of the story, marked DM-only
  where the story marks it — is saved into the `stories` table against
  the new campaign. The confirmation says *"the campaign AI reads it
  from there."* Today, the only "campaign AI" that ever reads it is the
  outside one. No site code feeds the framework to Gemini during play.
- **No key (or key off):** the same review offers the framework as clean
  copyable text — *"paste it into your own AI"* — and the Story Creator
  has the matching paste path for drafting (copy the prompt out, paste
  the AI's JSON answer back, the app validates it). This paste path is
  the standing no-key fallback everywhere, and this design keeps it.
- **Starter campaigns (the shop-window carousel):** their Start button's
  handoff to "the group's AI DM" is the piece marked **"not wired yet"**
  in `app.js`. Starters carry a synopsis and description, not a full
  framework snapshot.

### 1.4 What an AI could read and write, as the data sits today

**Readable state (all in the database, campaign-scoped):** the story
framework snapshot (`stories` row for the campaign); character sheets
(`characters` — full sheets: HP, AC, abilities, skills, spells,
features, XP, gold, inventory); quests; NPCs and places; the campaign
log (`log_entries`, with `log_effects` rows carrying structured
changes); board and AI Chat messages; dice rolls (`rolls` — every roll
is saved); the battle tracker (`combatants` + `battle_state`, including
whose turn it is); music state. Plus the two static files (Campaign
State, Archive) that only a reader of the web host can see — an Edge
Function would have to fetch them over HTTP like anyone else.

**Writable state, and who may write it today:** any member can post
messages. The campaign log is DM-only in the app, and its effects are
applied by the DM's own client through a careful path: XP goes through
the `award_xp` RPC (level-ups happen the moment a threshold is
crossed); other changes go through a revision-checked apply — if the
sheet changed underneath, the apply notices and retries once instead of
overwriting. Sheets, quests, NPCs, and the battle tracker all have
their own guarded write paths. **There is no server-side "AI writes the
game" path at all today** — the outside AI writes by using the site as
a signed-in user, under a human account's permissions. (Phase 2's
redesign adds that server-side path deliberately and narrowly: a
service-role door into the *same* guarded implementations, not a
second set of write rules — see `ai-dm-phase2-design.md` §3.3 and
§7.2.)

---

## 2. The proposal, in plain language

**The feature:** when a campaign's DM seat belongs to the AI (the host
picked Player at start, or the DM turns AI DM on), the site itself runs
the story. A player writes to the DM in AI Chat; the site gathers where
the story stands, asks the table's connected Gemini key, and posts the
DM's reply in the chat — narration, NPC voices, rulings, and the music
mood — in seconds, at any hour, with nobody's outside AI involved.

**Scenario — the couples table, a Tuesday night.** Angela opens AI
Chat and writes, as Sylvie: *"I slip off the road and look through the
chapel window."* Her app posts the message, then asks the function for
the DM's turn. The function checks Angela is a member, sees the
campaign's key is Nathan's (he's the campaign owner) and it's on and
under cap, gathers the framework, the party's sheets, the active
quests, the recent chat and Sylvie's last rolls, and asks Gemini.
Seconds later a reply lands in the chat as **AI DM**: what Sylvie sees
through the window, ending with a question back to her. It carries a
mood tag, so the table's music shifts to Dungeon on everyone's device.
Nathan's usage page shows one call, owner Nathan, actor Angela. Cost:
about half a cent (see §3.3).

### Phase 1 — the smallest real version

- **Where it speaks: the AI Chat tab.** It is already "Message the DM",
  already campaign-scoped, already excluded from board/Discord noise,
  already has read-aloud for DM replies, and it re-reads every 15
  seconds on its own. The AI DM posts under a reserved name, **AI DM**,
  with the same gold-bubble treatment "Rick" gets today.
- **What a player does:** exactly what they do today — write in AI Chat
  and send. That post *is* the turn (see Decision 3 for the
  alternative). While the AI is working, the chat shows "The DM is
  thinking…" so nobody posts twice into the same turn.
- **What the site gathers per call — assembled inside the function,
  never in the browser.** This matters: if each player's app built the
  prompt, a tampered app could feed the AI a fake story. Server-side,
  after the membership check the function already runs, it reads:
  - the DM's instructions — the AI Guide contract, shortened into a
    prompt (State/log is truth, don't invent, never reveal DM-only
    framework sections, end turns by handing the action back);
  - the campaign's framework snapshot (the whole story, DM-only parts
    included — this is the AI's private brief; it is never sent to any
    player's device);
  - the AI's own short "where things stand" note (see below);
  - one-paragraph party summaries (name, class, level, HP, AC — the
    same shape the DM helper chat already builds), active quests, and
    NPCs the party has met;
  - the recent conversation: the last ~20 AI Chat messages, plus any
    dice rolls since the last turn, plus the battle state if a battle
    is on.
- **The memory problem, solved small.** The curated Campaign State
  lives in a static file the function can't responsibly write. So in
  Phase 1 the AI keeps its *own* running note — a short paragraph
  (where the party is, what's unresolved, what just changed) stored in
  the database against the campaign, fed back in on the next turn, and
  replaced each turn by the new one the AI returns. It is seeded empty;
  the first turn builds it from the framework's opening. The human-kept
  State tab is untouched and stays the outside AIs' source.
- **What the AI returns: narration only, in a small structured
  envelope.** The function already supports JSON mode; the DM call asks
  for `{ narration, mood, stands_note }` — the narration that posts to
  the chat (with the mood applied through the existing `[mood:…]`
  system), and the updated "where things stand" note. **No hit points,
  gold, XP, quests, or tracker changes in Phase 1.** When the story
  needs a number changed, the narration says so in plain words ("Milo
  takes 6 damage") and a human applies it with the tools that already
  exist — the same rule the DM helper chat works under today. Dice stay
  where they are: players roll in the Dice tab, the rolls are saved,
  and the function shows the AI the recent ones so it can rule on real
  results instead of inventing them.
- **One turn at a time, locked.** A small per-campaign lock (one "turn
  in progress" row): the first post claims it, any post that arrives
  while the AI is thinking simply waits and is included in the *next*
  turn, and a lock older than a couple of minutes is treated as dead
  and can be claimed again. The AI can never answer twice for the same
  messages, because each turn records the last message it covered.
- **Who pays, who asked:** unchanged v458 rules. The call carries the
  campaign id, so the campaign host's key pays and the posting member
  is recorded as the actor.
- **Human DM coexistence:** the AI DM only runs when the campaign's DM
  seat is the AI's — the host picked Player at start, or the campaign
  DM turns "AI DM" on in Campaign Settings. A human DM can turn it off
  at any time and DM by hand with the site as their tool (the standing
  product rule); their private helper chat works either way. The host's
  existing AI on/off switch still stops everything at once.

### Phase 2 — the AI starts keeping the books (with a hand on its shoulder)

> **Expanded into its own design (2026-12-16):** `ai-dm-phase2-design.md`
> is the full Phase 2 design — status: DESIGN, awaiting Nathan's
> rulings on the open choices inside it. **Nathan replaced the
> original approval-based sketch below on 2026-12-16:** there are no
> effect proposals and no approval tap. The redesign is built on
> collect-then-resolve turns (every seated player answers, by an
> action post, a thumbs-up, or following along; a stated party
> decision closes the turn at once), the AI checking its own
> bookkeeping against the rules data and live sheets before anything
> lands, real in-app dice for every AI roll, direct application
> through the guarded apply machinery, and a DM/owner
> audit-and-challenge path that runs after the fact and never blocks
> play. Scene-summary log bookkeeping and State upkeep remain
> Phase 3, and token movement is out of scope entirely. The sketch
> below is kept as the superseded original outline.

- **Structured effects, checked and applied directly.** The AI returns
  effects alongside narration in the shape the site already uses —
  `log_effects` rows (target, kind, amount, item). Before anything
  lands, the AI's own logic check and the server's validation test
  each effect against the rules data and the live sheets; survivors
  flow through the *existing* apply machinery (`award_xp`,
  revision-checked sheet changes), so a level-up, a stale sheet, and a
  double-apply are all handled by machinery that already exists. No
  person approves an effect; the DM/owner may challenge the decision
  afterwards.
- **Scene and log bookkeeping:** a resolution that applies effects
  writes its bookkeeping campaign log entry as part of the same
  transaction. AI-drafted scene summaries and Campaign State upkeep
  remain Phase 3, as below.
- **Battle assistance:** the AI reads the tracker and resolves enemy
  turns with real, visible dice; while a battle is undecided the
  tracker owns HP, so AI damage and healing land on combatant rows
  only and sheet HP moves through the existing write-back at Clear
  Battle. Token movement is out of scope.
- **Poster-independent trigger:** a database webhook on new AI Chat
  messages (the exact pattern the Discord connection shipped with on
  2026-12-14) so the DM answers even if the poster closes the app.
- **Campaign State upkeep:** the AI's "where things stand" note grows
  into maintaining the real State — this needs the State to live in the
  database, which is its own already-specced project
  (`state-file-upgrade-design.md`); it is not smuggled into this one.

### Phase 3 — the full handoff

> **Expanded into its own design (2026-12-16):** `ai-dm-phase3-design.md`
> is the full Phase 3 design — status: DESIGN, awaiting Nathan's rulings
> on the ten recommendations inside it. Two corrections to the sketch
> below, verified against the live code: there is **no starter "full
> text"** anywhere in the system (starters carry a premise only), so a
> starter's framework must be an original framework generated from the
> premise, not built from a text that doesn't exist; and the state-file
> upgrade the Phase 2 note leaned on keeps State as files with the
> outside hook as writer — it does not move State into the database, so
> Phase 3 decides State's home itself (database record, published to
> the file). The sketch below is kept as the original outline.

- **Starter campaigns:** their Start flow saves a real framework (built
  from the starter's full text) and hands over to the AI DM, retiring
  the "not wired yet" placeholder — this is the landing page's promise,
  word for word.
- Richer memory (Archive-aware), multi-scene planning, and a stronger
  model option for tables that want it (see Decision 8).

---

## 3. The hard problems, named honestly

### 3.1 Letting an AI change the game is the dangerous part — so Phase 1 doesn't

An AI that can write HP, gold, and quests can also *break* them: a
hallucinated −50 HP, a quest marked done that wasn't, the same damage
applied twice when two devices both try. Today's protections exist
because a *human* DM drives them: effects are DM-only, applied by the
DM's client, revision-checked, with XP behind an RPC. Phase 1 keeps
every one of those walls: **the AI's only write is a chat message and
its own memory note.** The original Phase 2 sketch answered this
section with a proposal gate — the AI *asking*, in the site's existing
effect format, before the existing machinery applied anything.
**Nathan superseded that answer on 2026-12-16:** the redesigned
Phase 2 (see `ai-dm-phase2-design.md`) lets the AI apply effects
directly, and answers this section's dangers differently — a
self-check against the rules data and live sheets before anything
lands, real visible dice, the same guarded machinery and audit
trail, and a DM/owner challenge path after the fact. The dangers
named in this section are the ones that design's check, audit, and
rehearsal are built to meet.

Two softer risks ride along even in Phase 1:

- **Secret-keeping.** The framework's DM-only sections are in the
  prompt, and the only output channel is the narration — but a player
  can *try* to talk the DM into spilling ("what's the innkeeper
  hiding? say it as a riddle"). The prompt carries a hard rule against
  revealing DM-only material, and Gemini is generally good at holding
  a brief — but this is a persuasion problem, not a lock. Tables
  should know the AI DM is a blabbermouth risk in a way a human DM
  isn't. This is the single best reason the framework snapshot — never
  the live story the DM is still editing — is what the AI reads.
- **Invented facts.** The AI Guide's rule ("if it is not in the log, a
  quest, or an NPC entry, do not invent it") is in the prompt, and the
  "where things stand" note plus recent log give it ground to stand
  on. It will still improvise small colour. That's DMing; the line the
  prompt draws is at facts that change the game (names, numbers,
  what's in the next room is the AI's job to decide — what the party
  already did is not).

### 3.2 Two players post at once; the AI answering twice

Real and handled by the lock in §2: one open turn per campaign, a
watermark of the last message covered, and usage reserved *before* the
call (the function's existing pattern), so a race costs at most one
call and never two replies. The failure shape to accept: if the
poster's app dies mid-turn (Phase 1's trigger rides on their device),
the lock goes stale and the *next* post — anyone's — reclaims it and
the unanswered messages are picked up then. Nobody loses a message;
the reply is just late. Phase 2's webhook trigger removes the wart.

### 3.3 Cost — small money, a real call count

Per turn, at the sizes measured in §1 (framework a few thousand
tokens; State-sized summary; party one-liners; ~20 recent messages):

- **In:** roughly 8,000–12,000 tokens. **Out:** roughly 300–600 tokens
  of narration (plus the short memory note).
- At gemini-3.5-flash-lite's published prices ($0.30 per million in,
  $2.50 per million out, December 2026), that's **about half a cent a
  turn**. A heavy three-hour session of 150 turns is roughly **$0.65**.
  Even the default daily cap spent entirely on DM turns — 500 calls —
  is on the order of **$2.50 a day**.
- So dollars are not the constraint; **the call count is.** The daily
  cap counts *calls*, and DM turns are calls: a host running two
  campaigns on one key shares one cap across both, plus every Story
  Creator draft. A table that plays daily could feel the default 500
  in a way it never did when a call meant a whole story draft. The
  host can raise the cap (by design), and the usage page already shows
  owner + actor, so a host can see exactly which table and which
  player is spending. Recommendation inside Phase 1: the cap-refusal
  message already names the host and the fix, so no new machinery —
  but the AI DM settings copy should say plainly that turns count
  against the same daily limit.
- Free-tier keys: Flash-Lite has a free tier, but its rate limits sit
  *below* the function's 30-a-minute burst cap, so a free key in busy
  play will sometimes answer "Gemini is rate limited right now." That
  message already exists and is honest; expect it, don't engineer
  around it in Phase 1.

### 3.4 Latency and failure behaviour

- A Flash-Lite call of this size typically returns in a few seconds —
  comfortably inside Edge Function time limits, and the chat's existing
  15-second refresh is the *slow* part of the loop (a snappier refresh
  on an open turn is a small client nicety, not a blocker).
- **Key switched off or capped mid-session:** the function already
  refuses with plain wording that names whose key and what to do
  ("This campaign's host has the AI switched off…", "Today's AI limit…
  is reached"). Phase 1 shows that line in the chat as a notice to the
  table — *not* as a fake DM post — and the turn closes, so play can
  continue by hand or by the paste path. Nothing is half-posted.
- **Model errors / empty replies:** the function already maps 401/403/
  429/503 and empty answers to plain messages, retries a 503 once, and
  never retries a 429. A failed turn leaves the players' messages
  standing and the lock released, so the next post tries again.
- **Malformed JSON in the envelope:** if the model's answer doesn't
  parse, fall back to posting its raw text as the narration and keep
  the previous memory note. A story hiccup, never a stuck table.

### 3.5 Content boundaries — what exists, and what doesn't

Honestly: **the function today sets no content rules of its own** — no
safety settings beyond Gemini's defaults, no app-level filter; the
only behaviour rules live in the prompts (the DM helper's "propose,
don't change" being the model). For a live DM the prompt must carry
the story's own tone (the framework has a tone field) and the
secret-keeping rule above. Anything stronger — per-table content
settings, a stricter model setting — is a real decision for later,
noted here so nobody believes it already exists.

### 3.6 Scale — hundreds of tables

The shape is friendly: one function call and a handful of database
reads per turn, the same shape as today's `generate`. The chat poll
already runs every 15 seconds for every open client, AI DM or not. The
lock keeps one row per *active* campaign, not per table ever created.
The two scale traps are designed out in §2: context is a **fixed-size
window** (framework + note + last ~20 messages), so a year-long
campaign costs the same per turn as a new one; and Phase 1's trigger
rides on a client that's already there, adding zero always-on
machinery. Phase 2's webhook needs care — it would fire on *every*
AI Chat insert site-wide, so its first line of code is "is this the AI
DM's campaign, and is that a player post" — the Discord function is
the working template for doing that cheaply and safely.

---

## 4. What already exists vs what is genuinely new

**Reused as-is:**

- Host-key resolution, membership check, switch/cap enforcement, and
  the refusal wording — the whole v458 machinery, untouched.
- Usage logging with `actor_id`; the Settings usage page already shows
  who spent what.
- AI status surfaces: the app already asks `status` per campaign and
  already words the no-key / off / capped states for members.
- JSON mode on `generate`, and the Story Creator's pattern of
  "AI proposes in a structure, the app validates, a human-facing
  surface shows the result."
- The `[mood:…]` narration tag and Music Auto; AI Chat itself, its
  15-second refresh, its read-aloud button.
- The framework snapshot saved at campaign start, and the paste
  fallback as the permanent no-key path.
- The `log_effects` format and its guarded apply path (Phase 2).
- The database-webhook → Edge Function pattern (Phase 2 trigger),
  proven by the Discord connection.

**Genuinely new:**

- A `dm_turn` action (or a sibling function) that assembles context
  server-side, runs the turn lock, and posts the reply as the AI DM.
- The reserved **AI DM** author identity in AI Chat, with the
  gold-bubble/read-aloud treatment generalised beyond the name "Rick".
- The per-campaign turn lock + the AI's "where things stand" memory
  note (one small table).
- The DM system prompt itself — the AI Guide contract turned into
  instructions a Lite model can hold.
- An "AI DM" on/off control per campaign, tied to the DM seat.
- The "DM is thinking…" state in the chat.

---

## 5. Decisions for Nathan

1. **Where does the AI DM speak?**
   - A. AI Chat only. *(Recommended — it's already the DM's room;
     the board and Turn log stay the table's own record.)*
   - B. The Turn log / board, like the outside AI's log posts.
   - C. Both — chat for talk, board for scene posts (that's Phase 2
     bookkeeping arriving early).

2. **What can the Phase 1 AI change?**
   - A. Narration only, plus its own memory note and the music mood.
     Numbers change by human hands, as the helper chat works today.
     *(Recommended.)*
   - B. Narration + structured effects, proposed and approved by one
     tap before they apply (Phase 2 pulled forward — a bigger first
     build).
   - C. Narration + effects applied automatically (not recommended —
     §3.1 is the argument).

3. **What triggers a turn?**
   - A. Posting in AI Chat is the turn (with the lock; casual lines
     cost ~half a cent each). *(Recommended — zero new habits for
     players.)*
   - B. An explicit "Ask the DM" button; plain posts stay free chatter
     until someone presses it.
   - C. A per-campaign setting choosing A or B.

4. **What carries the trigger in Phase 1?**
   - A. The poster's own app calls the function after posting.
     *(Recommended — no new machinery; the stale-lock covers a closed
     app.)*
   - B. A database webhook on new messages, so the DM answers even if
     the poster vanishes (more moving parts on day one).

5. **Are starter campaigns in Phase 1?**
   - A. No — Phase 1 covers campaigns with a saved framework (Story
     Creator starts and running campaigns). Starters join when their
     start flow saves a real framework (Phase 3 as drawn).
     *(Recommended.)*
   - B. Yes — build a framework from each starter's text as part of
     Phase 1, so the carousel's promise lands whole.

6. **How does the outside-AI path (AI Guide / paste) coexist?**
   - A. Both stay; a campaign has one DM at a time — site AI *or*
     outside AI — chosen by the DM seat setting, so two DMs never
     answer the same post. *(Recommended.)*
   - B. Retire the outside path once the site AI lands.
   - C. Leave both live with no coordination (two DMs can answer;
     not recommended).

7. **Who can switch a campaign's AI DM on or off?**
   - A. The campaign DM; if the host is playing (AI was the DM), the
     host. Mirrors the music-pin rule: the DM seat controls it.
     *(Recommended.)*
   - B. The host only, whoever DMs.
   - C. Any member (not recommended — it's the host's money).

8. **Which model DMs?**
   - A. Stay on gemini-3.5-flash-lite for everything. *(Recommended
     for Phase 1 — half a cent a turn, fast; judge its DMing on real
     play before paying more.)*
   - B. A stronger Gemini for DM turns only (roughly 3–25× the token
     price depending on tier — still small money per session, but a
     real quality/cost trade to make with eyes open).
   - C. The host picks per campaign in Settings.

9. **Build mode for Phase 1, when you say go:**
   - A. Report-first: build, independent check, clone rehearsal with a
     fictional table playing real turns, then your Go to launch.
     *(Recommended — this spends other people's keys and speaks in
     your tables; it's the subscription-build shape, not a copy fix.)*
   - B. Loop grant: build → check → rehearse → launch in one chain,
     outcome report after.

---

*Companion records: host-key design and rulings in
`~/memory/topics/quest-table-business-dm-ai.md`; the AI Guide contract
in `ai-guide.txt`; the framework/start flow in
`DM-STORY-CREATOR-DESIGN.md`; Campaign State's future in
`state-file-upgrade-design.md`.*

## Rulings (Nathan, 2026-12-15)

Nathan accepted all nine recommendations as presented:
1. The AI DM speaks in AI Chat only.
2. Phase 1 powers: narration only — no HP/gold/XP/quest writes.
3. Trigger: a player's post is the turn.
4. Trigger plumbing: the poster's app makes the call (webhook trigger is Phase 2).
5. Starters not in Phase 1 — framework-snapshot campaigns first.
6. Outside-AI path stays; one DM per campaign at a time.
7. On/off switch: the DM seat (the host if the host is playing).
8. Model: stay on the current fast model (Flash-Lite).
9. Build mode: report-first — build, check, clone-rehearse, report; launch only on Nathan's separate Go.

## Follow-on noted by Nathan (2026-12-15)

After the site AI DM works: multi-provider support for the Your AI connection. Today the slot is Gemini-only in practice — a key from another provider (e.g. an OpenAI key) is sent to Google and refused, and every AI feature errors until a Gemini key is saved. Nathan: "we should fix that soon too, after getting it to drive the story." Not part of Phase 1; needs its own design (provider choice at connect time, per-provider validation, model mapping).
Nathan's shape for the provider follow-on (2026-12-15): a dropdown in the Your AI connection to pick the provider — "the easiest way to have the switch." Each saved connection remembers its provider; keys validate against the picked provider's service.
Nathan's rule for the provider follow-on (2026-12-15): one person, one key working at a time — never multiple active keys per account. The dropdown switch replaces the saved key rather than adding a parallel one; switching back means pasting that provider's key again. This matches today's storage (a single Your AI connection per account) and keeps billing, the on/off switch, and the daily cap unambiguous.
