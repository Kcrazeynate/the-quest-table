# Sweep 2026-12-17 — Lens 2: Feature Gaps

**Scope:** Report only, no code changed. Read against live v490 (`index.html`,
`app.js`), the landing page and all 20+ Help pages, and the design docs in this
folder. Judged against three tests: (1) does the site's own copy promise it,
(2) does a real table need it to run and enjoy a campaign, (3) do D&D Beyond,
Roll20, Foundry, and Owlbear Rodeo treat it as table stakes. Dual-audience rule
applied throughout: fun for seasoned players AND a learning tool for new
players, teaching one tap away in the player's own numbers.

**Already queued / parked — not re-proposed here (one line each):** map
overhaul batches A–J incl. character-memory layer (approved, unbuilt);
AI narration voices (ruled, build parked); subscriptions (designed, unbuilt);
multi-provider AI beyond Gemini (landing copy already anticipates it);
Performance Batch C; email-delivery fix; table housekeeping items;
state-file upgrade (14 decisions still unruled); Discord database webhooks
(Nathan's to create in the Supabase dashboard).

**Checked and deliberately NOT flagged:** the landing line "Coming: your AI
will be able to run the campaign itself… That part isn't built yet" is now
stale (AI DM Phases 1–3 launched v471/v477/v484), but Nathan ruled that exact
line stays as-is. Recorded here only so the sweep shows it was checked.

---

## Part A — Promises the site makes but doesn't deliver

### A1. The campaign password does nothing
- **What:** The create-campaign form collects a "Campaign password" and then
  admits in its own hint text: *"The password is saved as the host's intent.
  For now, anyone who can sign in can join."* (`index.html`, gate and
  new-campaign forms, two places.)
- **Why a table needs it:** A host who sets a password believes their game is
  gated. It isn't. Anyone signed in who finds the campaign can join it. That
  is a trust bug wearing a feature's clothes — worse than not offering the
  field at all.
- **Evidence:** The hint text itself is the confession. Help (Tables) describes
  private tables gating on a join code, which is a different mechanism; the
  password field a new host actually fills in enforces nothing.
- **Size:** S–M (enforce it at join, or remove the field until it works).
- **Verdict:** Worth proposing — highest-priority item in Part A.

### A2. AI image generation is offered in Settings and dead behind the switch
- **What:** Settings → Your AI has an "allow pictures" toggle
  (`allow_images` on `ai_connections`, read/written in `app.js`), and the
  landing/Help copy tells hosts "the AI is chat only unless you allow
  pictures" — implying allowing them turns pictures on.
- **Why a table needs it:** Hosts flip the switch, spend AI calls expecting
  portraits/scene art, and get nothing. A toggle that can't do anything is
  the same class of broken promise as A1.
- **Evidence:** `ai-dm-live-design.md` §1.1, verified against the function:
  `generate_image` "exists but always answers 'not available yet', even when
  the owner has allowed images. There is no live image path."
- **Size:** S to label it honestly as not-yet in the UI; L to build it.
- **Verdict:** Worth proposing (the honest label now; the build is a
  separate, bigger decision).

### A3. "Built for D&D and other tabletop roleplaying games" — only D&D exists
- **What:** The landing page's standing line promises other systems. The app
  is hard-coded 5e throughout: fixed class list and level-up logic
  (`class-data.js`, `levelup-logic.js`), XP thresholds in Help, spell slots,
  death saves. No generic/freeform sheet, no second system, anywhere in
  `app.js` or `index.html`.
- **Why a table needs it:** A Pathfinder, Call of Cthulhu, or homebrew group
  that signs up on that line bounces off the character creator immediately.
- **Evidence:** Zero matches for any other system or a system-agnostic mode
  in the codebase; every rules structure assumes 5e.
- **Size:** L for real multi-system support; S to scope the copy to D&D.
- **Verdict:** Nice-to-have as a build; worth proposing as a copy-scope
  question, since the line is currently a promise.

### A4. No privacy policy, no terms, no account deletion, no data export
- **What:** Public sign-up is live, the Mission Board lists public campaigns,
  and profiles/characters are public by design — but there is no privacy page,
  no terms page, no "delete my account," and no way for a user to export
  their own data. `BUSINESS-PLAN.md` itself notes a privacy policy and
  consent are required before AdSense and are "small pages to add at launch."
  They were never added.
- **Why a table needs it:** The moment strangers (not just Nathan's friends)
  create accounts, this stops being polish and becomes the trust/legal floor:
  a player who cannot leave and take their characters with them is a player
  who hesitates to join.
- **Evidence:** Only HTML files in the repo root are `index.html`, `404.html`,
  `ghost-test.html`. Zero matches for account deletion or data export in
  `app.js`/`index.html`.
- **Size:** S for the two pages; M for self-serve delete/export.
- **Verdict:** Worth proposing — it gates any real public growth.

---

## Part B — Things nobody has promised or thought of (ranked by value to a real table)

### B1. Conditions and concentration tracking — the app's own code admits the hole
- **What:** Poisoned, Stunned, Prone, Frightened, Blinded, concentration on a
  spell, exhaustion — none of it is stored or shown anywhere. The DM screen
  carries the confession in a comment (`app.js`, `renderDmPartyStatus`):
  *"There is no conditions field on characters (nothing in the app stores
  one), so the screen shows what exists: HP, temp HP, down, and saves."*
- **Why a table needs it:** Conditions decide fights. Every table currently
  tracks "wait, is the ogre still stunned? who's concentrating on Bless?"
  in their heads or in chat scrollback — exactly the bookkeeping the Battle
  Tracker exists to kill. D&D Beyond, Roll20, and Foundry all put condition
  icons on the token/sheet; this is the single most "table stakes" absence
  in the app. Dual-audience bonus: a condition chip with a one-tap "what
  does Poisoned do to me, in my numbers" explanation is the "How your
  character works" pattern applied to the moment a new player needs it most.
- **Evidence:** The code comment above; death saves exist, conditions don't.
  The AI DM (Phase 2) applies damage/healing automatically but has no
  condition state to apply or check, so AI-run fights can't honour them
  either.
- **Size:** M (a conditions list on characters + combatants, chips on cards
  and tracker rows, clear-on-rest; AI-DM application can follow).
- **Verdict:** Worth proposing — **#1 finding of this lens.**

### B2. One-tap Short Rest / Long Rest
- **What:** Every resource in the game is tracked — `slots_used`,
  `hit_dice_used`, death saves, and per-class resources (Rage, Second Wind,
  Bardic Inspiration, Channel Divinity, Wild Shape, Focus/Sorcery Points,
  Lay On Hands pool — all enumerated in the "How your character works"
  logic) — but there is no Rest action anywhere. Restoring them is manual
  field-editing, several of those fields DM-only.
- **Why a table needs it:** Rests happen every session, often mid-session.
  Today a long rest means the DM hand-edits spell slots, hit dice, HP, and
  class resources character by character — the most repeated piece of pure
  bookkeeping in 5e, done by hand, in an app whose Phase 2 pitch is "the AI
  keeps the books without stopping play."
- **Evidence:** No rest function or button in `app.js`/`index.html` (only the
  Rest *music mood* and a Help line explaining what a level-up does NOT
  restore). All the underlying counters a rest would reset already exist.
- **Size:** M (short rest: spend hit dice with rolls logged, warlock slots,
  short-rest resources; long rest: full reset per the rules the app already
  encodes in its help text).
- **Verdict:** Worth proposing — the data is all there; only the button
  and the rules pass are missing.

### B3. Session scheduling — the thing that actually kills campaigns
- **What:** No calendar, no "next session" date, no availability poll, no
  RSVP, anywhere. Zero matches for scheduling/calendar concepts in the app.
- **Why a table needs it:** More campaigns die from "when are we playing
  next?" than from any rules problem. Every comparable platform either has
  it (Roll20 game listings show play times; D&D Beyond groups coordinate
  around it) or tables bolt on a separate tool. The Quest Table already owns
  the two hard parts: it knows the table's members, and it has a working
  push-notification system with polite hours (09:00–21:30) that could carry
  "Session Saturday 7pm — tap to confirm" and a day-of reminder.
- **Evidence:** Nothing exists; the notification infrastructure it would
  ride on is documented in Help (Notifications) and live.
- **Size:** M (next-session date set by DM + push reminders is the small
  core; availability polling is the optional second half).
- **Verdict:** Worth proposing.

### B4. A player-facing "Where we left off" recap
- **What:** The State tab and Archive exist, but they are written for an AI
  reader ("What the AIs read… in short facts, so an AI can catch up in one
  quick read"). There is no per-session, human-facing recap — no "Last
  session:" card on Home, no session list a player can skim before game
  night.
- **Why a table needs it:** Real tables play every week or two; players
  arrive having forgotten the last session. Async/board tables need it even
  more. A recap is also the new-player on-ramp: it's how a player who
  missed a session rejoins without a 20-minute briefing. The raw material
  (Archive scene records, Campaign Log) already exists — this is
  presentation, not new data.
- **Evidence:** Help (Logs) describes State/Archive purely as AI-facing;
  Home shows "the last few moves," not a session summary.
- **Size:** S–M.
- **Verdict:** Worth proposing.

### B5. Safety tools and a Session Zero surface
- **What:** No lines & veils, no X-card, no content notes — nothing. Zero
  matches in app, Help, or design docs. Mission Board listings carry level
  range and length but no content/tone flags a joining stranger can see
  before they're in a horror campaign.
- **Why a table needs it:** The Mission Board invites strangers into each
  other's games; that is precisely where safety tools stop being optional.
  They are also dual-audience: a brand-new player doesn't know they can
  say "not that" until the app shows them the button exists. Every modern
  platform and starter set treats this as standard furniture.
- **Evidence:** Complete absence (searched app, Help, and all design docs).
- **Size:** S (a per-table lines/veils card in Campaign Settings + an
  anonymous X-card moment any player can fire; content flags on listings
  ride along).
- **Verdict:** Worth proposing.

### B6. Private messages and handouts — everything at the table is public
- **What:** There is no way for a DM to hand one player a secret note, a
  map fragment, a letter prop, or for a player to whisper the DM. Help
  (Moments) even states the one-player send "is not a secret… still
  recorded where the whole table can see it."
- **Why a table needs it:** Secret information is half of roleplaying: the
  rogue's note, the cursed letter only one character read, the DM's "only
  you saw this." Tables currently route around the app (texts, DMs in
  another app) and the moment leaves the campaign record entirely. Roll20
  and Foundry both treat whispers/handouts as core.
- **Evidence:** No whisper/handout/private-message path in `app.js` or
  `index.html`; the NPCs tab records places/people but nothing is
  player-revealable on a per-person basis.
- **Size:** M.
- **Verdict:** Worth proposing.

### B7. Character export, import, and a printable sheet
- **What:** A character can be built and played here, and never leave. No
  export (JSON/PDF/print), no import — including no D&D Beyond import,
  which is where most existing characters already live.
- **Why a table needs it:** Two directions of the same door. Inbound: a new
  group arrives with characters already on D&D Beyond; re-typing a level-5
  sheet field by field is the friction that makes them stay there.
  Outbound: players trust a platform with their character when they know
  they can take a copy — and a printable sheet is still how a lot of
  in-person tables play.
- **Evidence:** Zero matches for character import/export/print in the app
  (the only "import" is the Story Creator's paste-an-adventure box).
- **Size:** M (own-format export/print first; D&D Beyond import is the
  larger, separate half).
- **Verdict:** Worth proposing (export/print half); nice-to-have (D&D
  Beyond import half).

### B8. Flash safety and basic accessibility settings
- **What:** Settings → Display offers theme and dice design only. No text
  size, no reduced-motion, no high-contrast option — in an app whose
  signature Moments feature fires full-screen flashes ("a level up, a big
  heal, a hero down" cross the whole screen, and the DM can fire them by
  hand at any time, at one player or everyone).
- **Why a table needs it:** A DM-fired full-screen flash with no
  player-side opt-out is a real photosensitivity/migraine hazard, and the
  player it lands on is the one person who never chose it. A "calm
  moments" per-device setting (fade instead of flash) closes it without
  touching the feature for anyone else. Text size is the same class: the
  audience includes plenty of players reading sheets on phones.
- **Evidence:** Settings/Help text as above; no reduced-motion or font-size
  handling anywhere in `app.js`/`index.html`.
- **Size:** S–M.
- **Verdict:** Worth proposing (the flash opt-out specifically; text size
  is nice-to-have alongside it).

### B9. A party stash — shared loot and party gold
- **What:** Gold and inventory live only on individual character sheets.
  There is no party inventory, no shared loot pile, no "the party's bag
  of holding."
- **Why a table needs it:** Every real party has un-split loot, a shared
  potion stock, and the quest item nobody personally owns. Today it goes
  on someone's sheet (and leaves when they do) or into chat, where it's
  lost. Small feature, constant use.
- **Evidence:** No party-loot structure in `app.js`; Help (Sheet) covers
  personal inventory and personal gold only.
- **Size:** S–M.
- **Verdict:** Nice-to-have.

### B10. A private player journal / my-notes space
- **What:** No per-player, per-campaign notes anywhere. The Campaign Log is
  the shared official record; a player who wants "my theory about the
  mayor, don't share" has nowhere in-app to keep it.
- **Why a table needs it:** Player notes are how mysteries land and how
  quiet players stay engaged between sessions. D&D Beyond and Foundry both
  give players a journal. It also feeds B4: personal notes are what players
  actually re-read before a session.
- **Evidence:** No journal/notes feature in app or Help (the only "journal"
  match is an inventory-word list).
- **Size:** S.
- **Verdict:** Nice-to-have.

### B11. One search across the whole campaign
- **What:** Search exists inside individual tabs (Turn log search + author
  filter, quest search), but there is no single "find anything" search
  across log, quests, NPCs, and State.
- **Why a table needs it:** By month three, "where did we hear that name?"
  is a weekly question, and the answer is currently four separate searches
  in four tabs — if the player remembers which tab it lived in. New
  players, who don't know the app's filing system yet, feel this first.
- **Evidence:** Per-tab searches documented in Help (Logs, Quests); no
  global search in `app.js`.
- **Size:** S–M.
- **Verdict:** Nice-to-have.

### B12. Multiclassing
- **What:** The character system is single-class end to end — zero mentions
  of multiclassing in `app.js`, `index.html`, or `class-data.js`; level-up
  logic assumes one class's track.
- **Why a table needs it:** It's a core 5e option seasoned players reach
  for around levels 5–8, and its absence quietly caps the app at
  starter-campaign depth — which is fine for today's starters but is a
  ceiling a growing table will hit and notice. Listed last honestly: it's
  real, it's table stakes on D&D Beyond, and it's also the biggest build
  on this page for the fewest tables today.
- **Evidence:** Complete absence, as above.
- **Size:** L.
- **Verdict:** Speculative — name it as a known ceiling, don't build it yet.

---

## Summary ranking (all findings, by value to a real table)

1. **B1 Conditions & concentration** — worth proposing
2. **B2 One-tap rests** — worth proposing
3. **A1 Campaign password enforces nothing** — worth proposing (trust bug)
4. **B3 Session scheduling** — worth proposing
5. **B4 "Where we left off" recap** — worth proposing
6. **B5 Safety tools / Session Zero** — worth proposing
7. **B6 Whispers & handouts** — worth proposing
8. **A4 Privacy/terms/account deletion** — worth proposing (gates growth)
9. **B8 Flash opt-out & accessibility basics** — worth proposing
10. **A2 Dead image-generation toggle** — worth proposing (honest label)
11. **B7 Character export/print (+ DDB import later)** — worth proposing / nice-to-have
12. **B9 Party stash** — nice-to-have
13. **B10 Player journal** — nice-to-have
14. **B11 Global campaign search** — nice-to-have
15. **A3 "Other RPGs" copy vs D&D-only build** — nice-to-have (copy scope)
16. **B12 Multiclassing** — speculative
