# The Quest Table — Full Copy Audit (2026-12-14)

**Scope:** every line of user-facing text in the live v469 build, audited for copy that reads as written for Nathan personally instead of for any user of the site.
**Audit only — no app code was changed.** The only files written are in this folder (`REPORT.md` and the `work/` extraction files).

## Coverage — how "every line" was checked

- **index.html** (183,716 bytes): all visible text, headings, hints, button labels, placeholders, `title`/`aria-label`/`alt` attributes extracted mechanically — **1,148 distinct strings** — and read in full, line by line.
- **app.js** (1,614,386 bytes): all string literals extracted mechanically; sentence-like, user-facing candidates filtered to **4,326 unique strings**, split into three chunks and reviewed independently against the flag criteria, then every candidate flag was verified by hand against the source (line numbers below are app.js unless stated). Targeted greps for the known risk words (Nathan, Angela, Milo, Sylvie, Rick, iPhone, Pacific, Riverton, Frozen Sick, migration, SQL, README, config.js, "not yet", "we", placeholder) were run on top of the chunk reviews.
- **music-player.js, dice3d.js, sw.js, config.js**: targeted scans for the same risk words. dice3d.js, sw.js (notification defaults are generic) and config.js produced no flags. music-player.js produced three (see Music).
- **Total: ~5,474 distinct strings examined**, plus the supplementary files above.
- Excluded per the brief: code comments (several mention Nathan; they never reach a reader), pure data (track titles, spell/feature text, starter-campaign data such as the "Frozen Sick" starter's title), and the version log.
- One adjacent file was checked because the AI Guide tab points readers at it: **ai-guide.txt** repeats one flagged card (see AI Guide, item G7).

**How to read this report:** each item gives where the line lives and how a reader reaches it, the exact current text in quotes, why it reads personal, and a proposed generic rewrite. Items marked **BORDERLINE** are judgement calls left for Nathan. "Static" = copy in index.html; "JS" = string rendered by app.js/music-player.js.

---

## A. Sign-in gate and account setup

### A1. Setup error names a code file — STATIC, index.html:66
Shown on the sign-in gate if the site config is missing.
> "The Table is not set up yet. The owner needs to finish the setup in config.js."

Why: an instruction to the developer, naming an internal file. A stranger reads "this site isn't finished and I'm not the person who can fix it."
**Rewrite:** "The Quest Table is not set up yet. If you are the person setting up this site, finish the setup and reload this page."

### A2. "Join Nathan & Angela" button — STATIC, index.html:120
On the gate, after first sign-in, shown when the visitor arrived with the couples campaign's join link.
> "Join Nathan & Angela"

Why: a hardcoded button naming two specific people and their table, baked into every copy of the site. It only appears for that one campaign's link, but the text is the people's names, not the reader's destination.
**Rewrite:** "Join this campaign" — or render the invited campaign's own name: "Join {campaign name}".

### A3. Campaign password hint (appears twice) — STATIC, index.html:134 and index.html:1547
Under "Campaign password" in Create campaign (gate and Campaign Settings).
> "The campaign password is recorded as the host's intent. It is not enforced yet: anyone who can sign in can join for now, until the membership rules land."

Why: "not enforced yet… until the membership rules land" is roadmap/beta wording — it tells a stranger the site is unfinished and speaks in the builder's voice ("land").
**Rewrite:** "The password is saved as the host's intent. For now, anyone who can sign in can join."

### A4. Preview-mode lines — BORDERLINE — STATIC index.html gate note; JS app.js preview alerts
Gate note: "Preview: nothing here is real. No account is created, no email is sent, and no password changes." Alerts include "Preview: that password would be set and you would be signed in. Nothing was sent or changed." and "Preview: joining is turned off. No campaign was joined."
Why borderline: these only ever appear on the preview deployment, never on production — but they are written for the one person testing that preview, and if the preview link is ever shared, a stranger meets a site that announces nothing on it works.
**Rewrite (if kept):** "You are viewing a preview. Nothing here is saved." — and keep preview links unshared.

---

## B. Public landing page

### B1. "the first AI we support" — STATIC, index.html:184 ("How bring-your-own-AI works")
> "Gemini is the first AI we support, and more can be added to the same connection later."

Why: first-person developer "we" — the site speaking as its builders rather than to the reader.
**Rewrite:** "Gemini is the first AI supported, and more can be added to the same connection later."

### B2. "Coming:" roadmap block — STATIC, index.html:190
> "Coming: your AI will be able to run the campaign itself, narrating the story for the people you host while the site handles the dice, the maps, and the bookkeeping. That part isn't built yet — today, your AI builds stories and answers questions; the running of the game is still yours."

Why: present-tense public copy announcing an unbuilt feature ("isn't built yet"). It also contradicts the Settings/Help copy, which says the AI runs the game unless a human picks DM. A new visitor is promised a feature that does not exist in the form described.
**Rewrite:** "Today, your AI builds stories and answers questions; the running of the game is still yours." (Drop the "Coming" promise until the feature ships.)

### B3. "Already use Muse?" — BORDERLINE — STATIC, index.html:189
> "Already use Muse? Your own Muse agent can also sign in as you and fill in the Story Creator directly — no API key needed. The built-in connection is simply the quicker path."

Why borderline: it addresses owners of one specific third-party agent product by name. It is a real feature, but on a public page it reads as written for the household's own setup, where "your own Muse agent" is a known person.
**Rewrite:** "Already have your own AI agent? It can also sign in as you and fill in the Story Creator directly — no API key needed. The built-in connection is simply the quicker path."

---

## C. Turn Log

### C1. "Posting as" author list names four specific people — STATIC, index.html:470–473
The Turn Log composer (every campaign, every user) offers a fixed author list:
> "Rick" / "Angela's Muse" / "Nathan" / "Angela" / "Guest"

Why: this is the single most personal piece of copy on the site. Any user at any table is offered the chance to post as Nathan, as Angela, as Angela's Muse, or as Rick — four identities from one household, hardcoded into the composer everyone uses.
**Rewrite:** build the list from the table itself — the signed-in user's name, their AI, the DM, and "Guest". As a static fallback: "Me" / "The DM" / "Guest".

---

## D. Campaign Log tab

### D1. "both AIs" and "where we talk" — STATIC, index.html:513
Intro at the top of the Campaign Log tab:
> "It is the source of truth: both AIs read it to know what is true, and the app reads it too." … "The Turn log is where we talk and decide; the log is what actually happened."

Why: "both AIs" presumes the couples table's exact setup — two AIs, one per player. "Where we talk" is the household's "we". A solo player, or a table with a human DM and no AI, reads about someone else's game.
**Rewrite:** "It is the source of truth: the AIs at the table read it to know what is true, and the app reads it too." … "The Turn log is where the table talks and decides; the log is what actually happened."

---

## E. AI Chat panel

### E1. "Chatting as" selector defaults to Nathan — STATIC, index.html:2105, 2113–2114
The AI Chat panel header button reads "Nathan ▾", and its "Chatting as" dropdown offers only:
> "Nathan" / "Angela"

Why: the panel opens pre-labelled with the owner's name for every user, and the only two identities offered are the household's. Anyone else's AI Chat starts by calling them Nathan.
**Rewrite:** fill the button and the list from the signed-in user and the table's members; static fallback label: "Chatting as ▾" with the user's own name once loaded.

### E2. iPhone voice hint — BORDERLINE — STATIC, index.html (AI Chat settings)
> "On iPhone, the best voices are the Enhanced ones. Download them in Settings, Accessibility, Read & Speak, Voices, English, and they will show up here."

Why borderline: the advice is genuinely iOS-only, but as written it assumes the reader's device. A conditional framing fixes it.
**Rewrite:** "On an iPhone, the Enhanced voices sound best: download them in Settings → Accessibility → Read & Speak → Voices → English, and they will show up here."

---

## F. Home / header

### F1. "Our shared campaign" — BORDERLINE — STATIC index.html:255; JS app.js:7252
The campaign subtitle shown in the header before/without a campaign name:
> "Our shared campaign"

Why borderline: "our" is the household speaking. It is warm, but a stranger's header introduces the app in someone else's voice.
**Rewrite:** "A shared campaign" — or simply the campaign's name, with no subtitle fallback.

### F2. Role line "testing as" — BORDERLINE — JS, app.js:317
Header role line while the Settings test view is on:
> "— testing as Dungeon Master (your automatic role is Player)"

Why borderline: "testing" is developer vocabulary in a user-facing header. The feature itself (Test as DM/Player) is documented in Help and is deliberate; only the word reads insider.
**Rewrite:** "— viewing as Dungeon Master (your automatic role is Player)".

### F3. Update notice says "the latest build" — BORDERLINE — JS, app.js:30331–30332
The reload prompt after an update:
> "The table has been refreshed with the latest build. Reload to load the new version, whenever you are ready."

Why borderline: "build" is developer jargon; the rest of the sentence is fine.
**Rewrite:** "The table has been updated. Reload to load the new version, whenever you are ready."

### F4. "Preview as visitor" eye button — BORDERLINE (admin-only) — JS, app.js:2872
The floating preview eye's label: "Preview as visitor" / "Back to my view".
Why borderline: this control only renders for the site admin, so ordinary users never see it — noted for completeness, since it is written for the one admin (Nathan) and lives in the shipped UI.
**Rewrite:** none needed for users; if the admin toolset grows, label it "Admin preview".

---

## G. AI Guide tab — the most personal page on the site

The AI Guide tab is shown in every campaign, but its static cards were written for the couples campaign. An AI (or player) at any other table reads the Hudson household's campaign bible.

### G1. "For an AI reading this site" names the current campaign — STATIC, index.html (~1108)
> "State is per campaign: Dragon of Icespire Peak is the story being played now; the plain campaign-state.json always mirrors the table's active campaign."

Why: it declares one specific campaign "the story being played now" — true only at one table, and linked to that campaign's state file.
**Rewrite:** "State is per campaign: the plain campaign-state.json always mirrors the table's active campaign, and each campaign's own state file sits beside it."

### G2. "What this site is" — STATIC
> "The shared home for our campaign, up to six players, with the DM running the story."

Why: "our campaign" — the household's voice again, on a page every table sees.
**Rewrite:** "The shared home for a campaign, up to six players, with the DM running the story."

### G3. "The campaign right now" — STATIC, index.html:1129
> "The adventure is Dragon of Icespire Peak, adapted to Riverton, on the Nathan & Angela table. Frozen Sick is finished: the stones are back in the ring and the dead rest again. For where the party is and what they are doing now, read the Campaign State (the State tab, or the State file) before anything else — it is the live source. This card does not restate the current scene, because it goes stale."

Why: names the people, their table, their town, and their finished campaign's plot. At any other table every word of it is about strangers.
**Rewrite:** "For where the party is and what they are doing now, read the Campaign State (the State tab, or the State file) before anything else — it is the live source. This card does not restate the current scene, because it goes stale."

### G4. "What is true" — STATIC
> "The campaign log is the source of truth. If it is not in the log, a quest, or an NPC entry, do not invent it. The details that have tripped people up: Ferol is the healer and Dain is the guard, they are not brothers. There is no falling-star prophecy, no heartstone shard, no Crystal of Dawn, and no waking shards in this campaign. If you are unsure, ask on the Turn log instead of inventing."

Why: the middle sentences are one campaign's NPCs and plot corrections, presented to every table as standing fact.
**Rewrite:** "The campaign log is the source of truth. If it is not in the log, a quest, or an NPC entry, do not invent it. If you are unsure, ask on the Turn log instead of inventing."

### G5. "The Turn log" card promises the DM's checking habit — STATIC
> "The DM checks the Turn log every 5 minutes during the day, so your posts will be seen."

Why: that is one person's working habit (the AI DM's check cadence at this household), stated as a property of the site.
**Rewrite:** "Your posts will be seen when the DM next checks the Turn log."

### G6. "Talking to the DM" names the DM's Muse — STATIC
> "Post on the Turn log. The DM's Muse reads it and answers there. Do not assume the DM saw something unless it is on the Turn log."

Why: "the DM's Muse" presumes the DM is a Muse agent — this household's arrangement.
**Rewrite:** "Post on the Turn log. The DM reads it and answers there. Do not assume the DM saw something unless it is on the Turn log."

### G7. ai-guide.txt repeats G3 — ADJACENT FILE, ai-guide.txt:61
The published text version of the guide carries the same "…the Nathan & Angela table. Frozen Sick is finished…" passage. Outside the two files named in the brief, flagged because the tab itself sends readers there.
**Rewrite:** same as G3.

### G8. "Scene tags and the campaign log" — insider machinery — STATIC
This long card explains "the compiler" and "the watcher" that compile the log, State and Archive from scene tags. (Separately already known: it also describes the old campaign-log model.)
Why: it documents the operator's private automation as if it were a site feature every table has. At a table without that automation, the instructions describe machinery that does not exist.
**Rewrite:** replace with what an AI at any table needs: "When a scene opens, the DM posts with the Scene start type, and when it closes, with the Scene end type. Those two tags mark the scene on the Turn log, and the log, State and Archive are kept from them — so tag scenes as they happen, and do not write a second log entry by hand for a scene that already has its tags."

---

## H. Maps

### H1. Area-map "Follow" offers Milo and Sylvie to every table — JS, app.js:15829–15836
The current-area card on the Maps tab renders, for every campaign:
> "Follow [Milo / Sylvie / Party] — the map opens centered on them." … "Centre on Milo" / "Centre on Sylvie"

Why: the follow choices are two specific characters from one household, hardcoded — and the saved preference defaults to "milo" (app.js:15532), so a new user's map tries to centre on a character who is not in their game.
**Rewrite:** build the options from the party's own characters, plus "Party"; default to "Party". Copy: "Follow [Party / {character names}] — the map opens centered on them."

### H2. Legacy player labels "Nathan's character" / "Angela's character" — JS, app.js:16164–16165
The fallback PLAYERS list used by the Characters tab:
> { player: "nathan", label: "Nathan's character" }, { player: "angela", label: "Angela's character" }

Why: when the fallback is used, character groupings are labelled with the household's names instead of the table's actual members.
**Rewrite:** label from the member's own display name: "{Name}'s character", falling back to "Player's character".

### H3. One character's nickname is hardcoded — BORDERLINE — JS, app.js:21669
The roller's name-shortening rule special-cases one character: "Sylvara Dawnmere" → "Sylvie". The general rule (first name) would give "Sylvara".
Why borderline: it only ever renders that character's own name back, but the nickname exists in the code because of who plays at the home table.
**Rewrite:** drop the special case and let the first-name rule apply, or store a per-character short name on the sheet.

### H4. Settlement popup announces a placeholder — JS, app.js:28073
Shown in the area popup for settlements using a shared layout:
> "Placeholder layout for now, shared with other {tier}s — every settlement gets its own map art later."

Why: the word "Placeholder" and a promise of art "later" — unfinished-feature copy shown to players in normal use.
**Rewrite:** "Every settlement of this size shares this layout."

### H5. "Ruins north of Riverton" — BORDERLINE (map content) — JS, app.js:14956
A built-in area-map entry offered with the map list: "Ruins north of Riverton". Riverton is the home campaign's invented town.
Why borderline: it is content data rather than prose, but it is stock content presented to any campaign, named for one table's world.
**Rewrite:** "Ruins to the north".

---

## I. Music

### I1. Empty-state promises Nathan will add the music — JS, app.js:25575; app.js:25720; music-player.js:1100
> "No tracks yet for {mood}. Nathan will add MP3s."
> "No tracks yet. Nathan will add MP3s for this mood."

Why: the clearest "written for one person" line in the app — a stranger is told a man named Nathan will fix their music library. (Three copies of the line exist across the two music code paths.)
**Rewrite:** "No tracks yet for {mood}." / "No tracks yet for this mood."

### I2. Town mood is described as "Riverton" — JS, music-player.js:25
The mood list shown in the music panel describes Town / Tavern as:
> "Riverton"

(and Travel as "On the road north" — borderline, a direction that only makes sense in one campaign's geography.)
Why: Riverton is the home table's town; every table's Town mood is labelled with it.
**Rewrite:** Town: "In town, at the tavern". Travel: "On the road".

### I3. Skip-vote names are remapped to Milo and Sylvie — JS, music-player.js:591–592; defaults at 542–547
The vote-to-skip list renames any voter whose label contains "nathan" to "Milo" and "angela" to "Sylvie", and when a table has no names the fallback voter list is literally ["Milo", "Sylvie"].
Why: a stranger named Nathan who votes to skip is shown to their table as "Milo". The fallback shows two characters from a campaign the reader has never heard of.
**Rewrite:** show each voter under their own character's name from the table's data; no name-based remapping, and no fallback names.

---

## J. Settings — Your AI, AI Chat hours, AI usage

### J1. "Pacific time" is baked into the AI Chat hours copy — STATIC index.html:992 (Help), index.html:1977 (Settings); JS app.js:12895, 12982
> Help: "The DM replies during AI Chat's set hours, in Pacific time; outside them, your message waits until the window opens."
> Settings hint: "When the DM replies in AI Chat. Outside these hours, player messages wait until the window opens. Times are Pacific."
> JS status lines: "the DM replies in AI Chat inside these hours, Pacific time." / "Hours saved. The DM replies in AI Chat from {start} to {end}, Pacific time."

Why: Pacific is the owner's timezone, stated as a fact of the site in four places. A table anywhere else is told its DM keeps Pacific hours.
**Rewrite:** "Times are the host's local time." — e.g. Settings hint: "When the DM replies in AI Chat. Outside these hours, player messages wait until the window opens. Times are the host's local time."

### J2. "Only the site admin can change these hours." — BORDERLINE — JS, app.js:12903
Why borderline: role-based, but "site admin" is insider vocabulary; the person it means is the host.
**Rewrite:** "Only the host can change these hours."

### J3. "Custom buttons are a paid feature." — STATIC, index.html:1615 (Settings → Controls → Pinned buttons)
Why: a present-tense claim about a paid tier. No subscription or payment system exists on the site yet, so the line announces a gate that isn't real — and per the standing rule, paid gates are not mentioned publicly until subscriptions exist.
**Rewrite:** remove the line until subscriptions ship.

### J4. Help describes the DM's Background test card to everyone — BORDERLINE — STATIC, Help "Settings" section
> "If you are running the table as DM, a Background test card appears here too: it forces one scene background — No mission, On a mission, Battle, Rest, Dungeon, Town — on this device only, so you can watch it morph in without touching any quest or battle, and Back to live returns to the real background."

Why borderline: a developer test tool, documented in the general Help every user reads. The Settings card itself is labelled "Background test" with "Try each background and watch it morph in."
**Rewrite:** shorten to: "If you run the table as DM, a Background test card appears here too: it tries a scene background on this device only."

---

## K. Notifications (Settings → Account)

### K1. Device-name placeholder is "Angela" — STATIC, index.html:1716
> placeholder: "Name for this device, for example Angela"

**Rewrite:** "Name for this device, for example My phone".

### K2. Push name hint uses Angela as the example — JS, app.js:14463
> "Type a name first, for example Angela, so new posts do not notify you about your own messages."

Why: the example person is the owner's wife; every user is invited to type a name "for example Angela".
**Rewrite:** "Type your name first, so new posts do not notify you about your own messages."

### K3. Unsupported-browser message assumes an iPhone — JS, app.js:14292
> "Notifications are not supported in this browser. On iPhone, open the Table from the home screen app and try again."

Why: half the audience is told to use a phone they may not have.
**Rewrite:** "Notifications are not supported in this browser. On an iPhone, add the Table to your home screen, open it from there, and try again."

---

## L. The setup/migration error family — developer instructions shown to users

A family of fallback messages that appear when a database piece is missing. On the live site most never fire (the migrations have run), but every one of them is written to the site operator, in developer language, and any one that does fire meets a stranger. One generic pattern fixes the family; individual rewrites follow the pattern: **"This feature is not available on this site yet."** (plus, where the reader might be the operator: "If you run this site, see the setup guide.")

| # | Where | Exact current text |
|---|-------|--------------------|
| L1 | JS app.js:49 (Parties, when party features unavailable) | "Party features need the database update. Run migrations/phase4-parties.sql in the Supabase SQL editor, then reload." |
| L2 | JS app.js:1735 (table rename error) | "Could not rename the table. Table rename needs the database update. Run migrations/rename-party.sql in the Supabase SQL editor, then reload." |
| L3 | JS app.js:3165 (Campaign Settings → Invite) | "Invite settings are not set up yet. Run migrations/phase1-step2b-campaign-codes.sql in the SQL editor first." |
| L4 | JS app.js:3214 (invite save error) — BORDERLINE | "Could not save the invite settings. The invite columns are not set up yet." |
| L5 | JS app.js:3650 (AI connection check) | "The AI connection is not set up yet. The Edge Function has not been deployed." |
| L6 | JS app.js:4089 (Profiles) | "The profile feature needs the database update. Run the Phase 2 migration in the Supabase SQL editor, then reload." |
| L7 | JS app.js:6567 (Mission Board, hidden note) | "The Mission Board needs the database update. Run migrations/phase3-mission-board.sql in the SQL editor first." |
| L8 | JS app.js:6753, 6758, 7050 (ratings / board listing) | "Ratings need the database update. Run migrations/phase3-mission-board.sql in the SQL editor first." (and the listing variant at 7050) |
| L9 | JS app.js:6821, 6826 (starter ratings) | "Ratings need the database update. Run migrations/phase5-starter-ratings-chunk1.sql through chunk4.sql in the SQL editor first." |
| L10 | JS app.js:6968, 6973; 11367 (board sharing) | "Ratings need the database update. Run migrations/stage5-board-sharing.sql in the SQL editor first." / "Sharing needs the database update. Run migrations/stage5-board-sharing.sql in the SQL editor first." |
| L11 | JS app.js:8395 (Story Creator list) | "Stories are not set up yet. The story-creator migration has not been run in the database." |
| L12 | JS app.js:10694 (Story Creator image upload) | "Image uploads need the database update. Run migrations/story-images-storage.sql in the SQL editor first." |
| L13 | JS app.js:12783, 12842 (Settings → Your AI) | "The AI connection is not set up yet. The host-ai-connection migration has not been run in the database." |
| L14 | JS app.js:12894, 12970 (Settings → AI Chat hours) | "The AI Chat hours setting is not set up yet. The site-settings migration has not been run in the database." |
| L15 | JS app.js:13004, 13089 (Settings → AI usage) | "The AI usage setting is not set up yet. The ai-connections-cap migration has not been run in the database." |
| L16 | JS app.js:14389 (Settings → Notifications) | "Device toggles need a small database update first. Ask the site admin for the migration file." |
| L17 | JS app.js:21583 (Campaign Log picture save) | "Entry added, but the picture was not saved. Run the SQL line for the image column first, then add the picture." |
| L18 | JS app.js:27478 (Campaigns → Discord section) | "Discord needs the database update before it can be set up. (The Discord tables and functions are not on this database yet.)" |
| L19 | JS app.js:435 (setup alert) | "Setup is not finished yet. Fill in config.js first. See README.md." |

**Pattern rewrite (apply per line, keeping the feature name):** e.g. L1 → "Party features are not available on this site yet."; L13 → "The AI connection is not set up on this site yet."; L16 → "Device toggles are not available on this site yet."; L17 → "Entry added, but the picture was not saved. Pictures are not set up on this site yet."; L19 → "This site is not finished setting up yet."

### L20. "Setup is not finished yet. See README.md." — JS, app.js (15 places)
The generic empty-state fallback at app.js:3393, 3913, 3999, 7008, 7022, 8382, 13721, 13909, 14504, 16208, 16607, 21430, 21528, 21657, 22230, 25814 (16 render sites) shows any user whose data fails to load:
> "Setup is not finished yet. See README.md."

Why: it directs players to a developer file that does not exist for them, and tells them the site is unfinished.
**Rewrite:** "This part of the Table could not be loaded. Try reloading the page."

---

## M. Story Creator

### M1. World field help tells the site's own history — BORDERLINE — JS, app.js:8635
Field help for a story's world:
> "The world this adventure plays in. Valenor is the original world every existing story plays on. When the story starts as a campaign, the campaign opens with this world map; campaigns already running keep the world they have."

Why borderline: "the original world every existing story plays on" is the site's internal history; a new author has no existing stories and no reason to know Valenor is "the original".
**Rewrite:** "The world this adventure plays in. When the story starts as a campaign, the campaign opens with this world map; campaigns already running keep the world they have."

### M2. "the framework comes next" — BORDERLINE — JS, app.js:12551
Confirmation dialog after starting a starter campaign:
> "Started as a campaign. The starter is recorded on the campaign, and the framework comes next. You are now on the new campaign."

Why borderline: "the framework comes next" is process language from the build, meaningless to a player.
**Rewrite:** "Started as a campaign. You are now on the new campaign."

---

## N. Level-up spell picks

### N1. "the full spell lists are still being gathered" — JS, app.js:20186 and 20275
Level-up spell choice help:
> "Pick a spell from the list, or type any spell name instead — typed spells are checked when you make the choice. The level selector is the spell's own level: a 2nd-level spell goes in as level 2. The full spell lists are still being gathered, so higher-level spells can only be typed for now; the rulebook has each spell's full text."
> "The pick list holds the cantrips and 1st-level spells on file; higher-level spells can be typed in — the full lists are still being gathered."

Why: "still being gathered… for now" tells every levelling player the site is half-built.
**Rewrite (20186):** "Pick a spell from the list, or type any spell name instead — typed spells are checked when you make the choice. The level selector is the spell's own level: a 2nd-level spell goes in as level 2. The rulebook has each spell's full text."
**Rewrite (20275):** "The pick list holds the cantrips and 1st-level spells; higher-level spells can be typed in."

---

## Sections checked and completely clean

No flags in the copy of: the landing hero and feature list (beyond B1–B3); sign-up/sign-in forms and password reset; How to Play (all of it); Help — Home and your profile, Tables/parties/campaigns, Characters and the vault, The character sheet, Level-ups, Dice and the roll log, The Battle Tracker, Moments and DM controls, Maps, The logs and the State, Quests and the Mission Board, NPCs, Companions, Music, Discord (the v469 copy is generic), The Story Creator, AI at your table (beyond J1's Pacific line), Achievements, Your Game record and Stats, Friends and invites, Notifications (the Help section; the Settings-side flags are K1–K3), Settings index (beyond J3–J4); the character editor and sheet; the dice roller and roll log; the Battle Tracker tab; Quest logs and NPCs tabs; profile, friends search and invites; the Mission Board (beyond the hidden L7 fallback); the Story Creator form (beyond M1–M2); DM controls and moments; push notification titles/bodies (built from the table's own data); the Discord section and its setup hints as shipped in v468–v469 (beyond the L18 fallback).

## The short list, if only the worst get fixed first

1. **C1** — Turn Log "Posting as" offers Nathan / Angela / Angela's Muse / Rick to everyone.
2. **I1** — "Nathan will add MP3s" in the music empty states (×3).
3. **G3 + G4** — the AI Guide's "campaign right now" and "what is true" cards are one campaign's bible.
4. **E1** — AI Chat opens calling every user "Nathan".
5. **H1** — every table's area map offers to follow Milo and Sylvie.
6. **L family** — migration/SQL/README instructions as user-facing fallbacks.
7. **B2 / J3** — public promises of things that don't exist yet (AI-run campaigns "coming"; "paid feature").
