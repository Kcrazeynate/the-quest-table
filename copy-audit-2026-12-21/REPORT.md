# The Quest Table — Full Generic-Copy Sweep (2026-12-21)

**Requested by Nathan, 2026-12-21:** "make sure all the labels and text are directed at anyone not me — I think there is still some stuff that sounds like it's talking to me." Two additions during the sweep: a new flag class, **change-referencing copy** (wording that assumes the reader knew how the site used to work), and a **Required additions** section (a missing line on the character creation screen).
**Audit only — nothing was changed, edited, or deployed.** The only files written are in this folder (`REPORT.md` and the `work/` extraction files). A v510 launch was in flight in parallel; version stamps are not copy and were out of scope.

## Coverage — how "every line" was checked

- Strings were extracted mechanically and read in full:
  - **app.js** (1,887,638 bytes) — **4,855 distinct strings**, read in three chunks, every candidate flag verified by hand against the source (line numbers below are app.js unless stated).
  - **index.html** (195,312 bytes) — **904 distinct strings** (visible text plus `placeholder`/`title`/`aria-label`/`alt`), read in full.
  - **music-player.js** — 98; **dice3d.js** — 61; **levelup-logic.js** — 46; **sw.js** — 2; **config.js** — 2 (keys, not copy); **404.html** — 10.
  - **Total: 5,978 distinct strings examined.**
- Read in full as documents: **ai-guide.txt** and **llms.txt** (both published at the site root for readers and AIs who are not signed in).
- Second net: risk-word search over every served text file — Nathan, Angela, Milo, Sylvie/Sylvara, Kcrazeynate, Djmom, Rick, Bram, Rook, Sera, Lake Elsinore, Pacific, Riverton, Frozen Sick, Valenor, Emberford, plus operator words (migration, SQL, README, config, clone, rehearsal, fix-batch, Supabase, Edge Function, Gemini, deploy). Every hit was classified as rendered copy, code comment, or data.
- Identity logic was traced in code, not only in copy (per the audit skill): sign-in → stored key → record owner → consuming feature.
- Excluded, as in the 2026-12-14 audit: code comments (many name Nathan and past rulings; they never reach a reader — every name/operator hit that lives only in a comment is recorded below as checked, not flagged), pure data (spell/feature text, track titles, starter-catalogue content), and the per-campaign `campaign-state*.json` files (one table's story data by design, served per campaign; the finding about them is how llms.txt presents them — item 2).
- **Protected lines (Nathan's standing ruling — not flagged, not proposed for change):** both were found and verified word-for-word as expected: (1) landing — "Coming: your AI will be able to run the campaign itself, narrating the story for the people you host while the site handles the dice, the maps, and the bookkeeping. That part isn't built yet — today, your AI builds stories and answers questions; the running of the game is still yours." (index.html, landing); (2) Settings — "Custom buttons are a paid feature." (index.html, Settings → Controls → Pinned buttons).

**How to read this report:** each finding gives the exact quoted line, its location, how a reader reaches it (live / dormant / admin-only), why it reads personal, and a proposed generic rewrite. **BORDERLINE** items are judgement calls left for Nathan.

---

## Findings

### 1. HIGH — The DM is recognised by one person's name: "Rick" (identity logic, live, every table)

Six comparisons in app.js test a post's author against the literal name of the DM's AI at Nathan's table:

- app.js:4332, 4334, 4347 — Turn log move narration (`moveOutcome` / `moveNext`): a post authored "Rick" is the DM's reply.
  > `if (move.author === "Rick") return "The DM moved the story.";`
- app.js:15415 — AI Chat rendering: author "Rick" (or the site AI's "AI DM") gets the gold DM bubble and the read-aloud Play button.
  > `var isDmVoice = m.author === "Rick" || m.author === "AI DM";`
- app.js:30224, 30230 — Music Auto: only posts by "Rick" (or "AI DM") count as DM narration and steer the table's music and background.

**Path end to end:** a message's author is a free display string chosen at post time → these features consume it by comparing it to one person's name → the feature fires or not. At any other table, the DM (or the DM's AI, posting under any other name) is never recognised: their players see "Waiting for the DM to answer" after the DM has answered, their DM's chat posts render as ordinary player bubbles with no Play button, and their narration never steers the music. In reverse, any player who happens to post under the name "Rick" is treated as the DM by all three features. This is the same class the v505 names cleanup removed elsewhere; this path was missed because the name never renders as copy — it only decides behaviour.
**Fix direction (for the build, not wording):** recognise the DM by role — the message author's account against the campaign's DM/owner, or a DM flag carried on the post — never by a name match. The "AI DM" half of each test is generic and stays.

### 2. HIGH — llms.txt's front door is one table's campaign shelf (published, live)

`llms.txt` is served at the site root as the front door for any AI reading the site, and the in-app Help points readers to it. Its reading list and examples are the home table's:

- llms.txt:15–19 — the "Start here" links are that table's own files, presented as the site's:
  > "Campaign State, Dragon of Icespire Peak (per-campaign file)" … "Campaign State, Couples Campaign / Frozen Sick (completed 2026-12-05) — the finished story on the same table. Do not mix its facts into the current story."
- llms.txt:33 — a stale-device instruction written for that table's two campaigns:
  > "If the State tab shows a finished campaign (Frozen Sick) while the party is playing Dragon, the device's saved campaign is stale: switch to the party's active campaign (Dragon of Icespire Peak) instead of trusting the finished State."
- llms.txt:47 — one campaign's NPC corrections, verbatim the passage the 2026-12-14 audit removed from the in-app guide (its G4):
  > "What has tripped AIs up before: Ferol is the healer and Dain is the guard; they are not brothers. There is no falling-star prophecy, no heartstone shard, no Crystal of Dawn, and no waking shards in this campaign."
- llms.txt:40 — the worked example names a specific character:
  > "Call for rolls by naming the exact check and modifier (e.g. Milo Perception +4, Investigation +5)."

Why: an AI arriving to help at any other table is handed Nathan & Angela's campaign names, their finished story's plot corrections, and their character as the example. The in-app AI Guide and ai-guide.txt were cleaned of exactly this in v470; llms.txt was outside that audit's named scope and kept the personal version.
**Rewrite:** make the link list generic — the plain `campaign-state.json` and `campaign-state-archive.json` (which mirror the reader's own active campaign) plus ai-guide.txt — and drop the per-campaign links, the Frozen Sick/Dragon stale-device example (state the rule plainly: "If the State tab shows a different campaign than the party is playing, the device's saved campaign is stale: switch to the party's active campaign."), the Ferol/Dain passage, and use a placeholder example ("e.g. {character} Perception +4").

### 3. MEDIUM — "Push hours" Help card: a baked-in timezone, and no longer true (live)

index.html:1163, Help → Notifications, "Push hours" card:
> "Notifications only arrive between 9:00 in the morning and 9:30 at night, Pacific time. Anything that happens overnight is delivered when the window opens at 9:00."

Why: Pacific is the owner's timezone stated as a fact of the site — and since the 2026-12-18 server-side ruling (product pushes send immediately, 24/7), the window itself is stale for the server-side senders. This is the already-logged **fix-batch 176**; it is recorded here because the sweep confirms it is still live and unfixed. It is not a regression of the 2026-12-14 audit (that audit's Pacific findings were the AI Chat hours lines, since fixed to "Times are the host's local time" — verified in place).
**Rewrite (per fix-batch 176's note):** word it without promising a window, e.g. "Notifications are sent as things happen, day or night. Your phone's own settings — silent hours, Do Not Disturb — decide whether they make a sound."

### 4. MEDIUM — A dormant pre-audit copy of the site ships in the deploy tree (dormant)

`ghost-test.html` (422,440 bytes) is an old standalone snapshot of the whole app sitting in the deployed files. Nothing in the app links to it, but it is reachable by URL. It carries the pre-audit personal copy the live site no longer has — including the "Join Nathan & Angela" button (46 "Nathan" hits in the file) and the old Pacific-time lines.
**Fix direction:** remove it from the deploy tree (or exclude it from the upload set). No copy rewrite applies — the live versions of these lines are already fixed; the snapshot is the problem.

### Change-referencing copy (Nathan's new flag class, 2026-12-21)

Wording that assumes the reader knew how the site used to work. A first-time reader never saw the old behaviour. Three instances, two patterns:

### 5. "Level comes from XP now" — two locations (live)

- app.js:25443 — the level field's hover title on an existing character (Nathan's own example):
  > "Level comes from XP now. To correct a level, correct the XP."
- index.html:2556 — the hint under the Level field in the character form:
  > "Level comes from XP now: it fills itself in as XP is awarded. To correct a level, correct the XP."

**Rewrite (Nathan's ruled direction — state how it works, present tense, no history):** "Your level comes from your XP. To correct a level, correct the XP." (Form hint: "Your level comes from your XP: it fills itself in as XP is awarded. To correct a level, correct the XP.")

### 6. "before this system arrived" — Help → Level-ups (live)

index.html:826:
> "A level-up is not a rest: it does not give back hit dice or spent spell slots. And a level never goes down — correcting a character's XP later never lowers a level already gained. If a character earned picks before this system arrived, those catch-up choices are waiting on the card too."

Why: "before this system arrived" and "catch-up choices" only mean something to players whose characters predate the level-up system — the home table. A new reader's characters can also owe choices (any XP award that crosses a threshold creates them), and the sentence hides that plain fact inside the site's history.
**Rewrite:** "…If a character is owed choices — a subclass, an ability increase, new spells — they wait on the card until they are made." (And drop "catch-up" for "owed" wherever the card's own wording uses it the same way.)

*Checked and NOT change-referencing:* "They will no longer be part of that story" and its siblings in the move/leave dialogs (the consequence of an action the reader is taking now, not site history); "is now level X!" moment text (an event announcement); "You are now on the new campaign." (state after the reader's own action); the update notice's "new version" (inherent to an update prompt); the tour's "Now tap Logs." (sequence, not history) and "not pinned on this device right now" (current state). All other "used to / no longer / still" hits in reader-facing text are state descriptions of this kind; the remaining "used to" hits are code comments.

### 7. MINOR — Password-reset note names the backend provider (live)

app.js:2706, shown after a reset request:
> "If that email matches an account, a reset link is on its way from Supabase. Look for the subject \"The Quest Table\". The link expires in about an hour."

Why: "Supabase" is the operator's vendor; a reader has no relationship with it and cannot act on the name. (The subject line it points to is the site's own.)
**Rewrite:** "If that email matches an account, a reset link is on its way. Look for the subject \"The Quest Table\". The link expires in about an hour."

### Borderline items

- **B1. The stock Fighter companion is named "Bram"** — app.js:23641, the ready-made companions list (one per class, offered to any short party). "Bram" is the name of the home table's DM-side AI character. As stock content it reads as an ordinary NPC name, and companion names are data — but this one is a person's character at the home table, and a table that meets the companion and later hears the name elsewhere has met someone's character as a stock extra. **Borderline** — Nathan's call whether stock companions should carry invented names that belong to nobody at any table.
- **B2. Valenor, "(the original world)"** — app.js:9829 (world picker) and app.js:9841 ("Valenor is the original world."). Valenor is the site's built-in world, offered to everyone — product data. The "original world" phrasing is the site's own history (the 2026-12-14 audit's M1, since shortened). **Borderline:** harmless as catalogue copy; the history framing is the only personal note. Suggested tidy: "The Quest Table's built-in world."
- **B3. llms.txt:53 describes the home table's AI arrangement** — "The site's own Gemini connection (Story Creator drafting, DM tools) is separate from any player's personal key in Settings, which is Story Creator only and never updates campaign play or the State." This contradicts the site's generic copy ("One connection for the whole site… powers the story creator and the campaign AI") and describes a two-key arrangement that belongs to one setup. **Borderline** as personal copy; it is also stale, and item 2's rewrite of llms.txt should replace it with the one-connection description.
- **B4. Database column names in the AI-facing battle instructions** — index.html (AI Guide card) and ai-guide.txt: "set that map on battle_state (area_map_url)"; "A token's position lives on its combatant row (grid_x, grid_y)." The audience is an AI acting as the DM's tooling, which is why the 2026-12-14 audit left these; they are operator machinery in reader-visible text all the same. **Borderline** — keep if the AI audience needs the field names to act; the surrounding sentences already say what to do in plain words.
- **B5. "Party of 6"** — companion/recruitment copy states the party cap as a fixed number. It is a system-wide cap (the site copy says "up to six players" throughout), generated from no table's data because there is nothing table-specific to generate from. **Judged clean**, recorded here because a chunk reviewer raised it.

---

## Required additions (Nathan, 2026-12-21)

**The missing line:** the character creation screen must tell the player they can bring in a higher-level character instead of starting at level one. **Absence confirmed** against the live form: the Level field (index.html:2554–2556) carries only the "Level comes from XP now" hint (finding 5), and no text anywhere on the new-character form mentions a higher starting level — even though the field itself accepts one today (a brand-new character picks its starting level; the field only locks once the character exists).

**Draft line for Nathan's ruling** (true of the site as it is today — creation above level 1 is manual), to sit by the Level field on the new-character form:

> "Joining a game already in progress? You can set a higher starting level — fill the sheet in to match it."

(A future build — fix-batch 189 — will route higher-level creation through the level-up system; this line is written for today's manual reality and would be swapped then. That future wording is deliberately not drafted here.)

---

## Settled items from the 2026-12-14 audit — re-verified, NOT re-flagged

The v470 fixes were checked in place; **none has regressed.** Verified fixed: A1 (setup error no longer names config.js), A2 (the join button now renders the campaign's own name — "Join " + the campaign name; the old text survives only in a code comment), A3 (password hint rewritten; the password is now genuinely enforced, v502), B1 ("Gemini is the first AI supported"), C1 (Posting as is built from the table's own people), D1 (Campaign Log cards now read "the AIs at the table" / "where the table talks"), E1 (AI Chat opens on a generic "Chatting as ▾"), E2 (iPhone voice hint conditionally framed), F1 ("A shared campaign"), H1 (map Follow is built from the party's own characters), H2 (no fallback PLAYERS list — the list is gone), H3 (the Sylvie nickname special case is gone from `shortCharName`), H4 (the "Placeholder layout" settlement line is gone), I1 ("No tracks yet for this mood." — no name), I2 (mood descriptions no longer name Riverton; Riverton survives only in song titles, which are library data), I3 (the skip-vote pool and voter label now come from the campaign's own characters, ownership by account — the Milo/Sylvie fallback exists only in comments describing the old bug), J1 (AI Chat hours read "Times are the host's local time" in Help, Settings, and the status lines), J2, J4 (Background test documented in one short line), K1 (device placeholder is "My phone"), K2 (the Angela example is gone), K3, the whole **L family** (every migration/SQL/README fallback now reads in the accepted form — "…is not available / not set up on this site yet" — including the three newest variants: table rename, sharing, device toggles, vote-to-skip), M1 (shortened; see B2 above), M2 ("You are now on the new campaign."), N1 (the "still being gathered" spell-list lines are gone). The two lines the 2026-12-14 audit flagged that Nathan later ruled to keep — the landing "Coming:" line (its B2) and "Custom buttons are a paid feature." (its J3) — are the protected lines above and were not flagged.

**Name/operator hits that live only in code comments** (never rendered; recorded so the sweep's net is evidenced): dozens of comments name Nathan, Angela, Milo, Sylvie, Rick, Kcrazeynate, past rulings and dates, migration files, Supabase, rehearsals, and fix-batch numbers, across app.js, music-player.js, and index.html. Per the standing audit rule they are not findings. If the codebase is ever published or handed to another developer, a comment pass is worth doing then — Rick's name in comments is also what keeps finding 1's pattern looking normal to a reader of the code.

## Sections that came back clean

- **The guided tour (v509) and the notifications ask** — every caption, the offer card, all three notifications-card variants, the per-device closing line, the DM and explorer walks: generic second-person, no names, no baked-in facts, everything actionable. The newest copy on the site is the cleanest.
- **Landing page** (beyond the protected line): hero, feature list, how-it-works, pricing-free claims — all generic; "Gemini is the first AI supported" in the passive form the last audit prescribed.
- **Sign-in / sign-up / password reset** (beyond finding 7), gate and join flows, campaign password copy.
- **How to Play** in full, and **Help** in full beyond findings 3, 5, and 6 — including Home/profile, Tables/parties/campaigns, Characters and the vault, the sheet, Level-ups (beyond finding 6), Dice, Battle Tracker, Maps, the logs and the State, Quests and the Mission Board, NPCs, Companions, Music, Discord, Story Creator, AI at your table, Achievements, Stats, Friends, Notifications (beyond finding 3).
- **ai-guide.txt** in full — the v470 guide fixes landed here too; it is generic throughout (beyond borderline B4).
- **The AI Guide tab in the app** — the G-family cards from the last audit are generic now (beyond B4).
- **Character editor and sheet, dice roller and Dice tab** (dice3d.js carries only colour/design names), **Battle Tracker, Quest logs, NPCs, profile/friends/invites, Mission Board, Story Creator form and checklist, DM controls and moments, Settings** beyond the items above.
- **Music** — empty states, mood descriptions, skip-vote labels (findings I1–I3 verified fixed in copy and in logic).
- **Push notification titles/bodies** (sw.js defaults and the app's payload text — built from the table's own data), **404 page**, **manifest**.
- **Identity logic beyond finding 1:** no hardcoded player/member lists remain; `guessMyPlayerKey` no longer derives identity from email (the stored key is a fallback only, with account ownership by `user_id` as the authority — verified in the claim flow and the music voter path); the tour's device label is built from the player's own gamer tag; character ownership checks read `user_id`/owner fields. The one path that still changes identity form mid-path is finding 1's author-name match.

## Counts

- Coverage: **5,978 distinct strings** across 8 files, plus 2 full-text documents, plus the risk-word net.
- Findings: **7** (2 high, 2 medium, 2 in the change-referencing group counted as findings 5–6, 1 minor) + **1 required addition** + **5 borderline** items (one judged clean on inspection).
- The 57 items from 2026-12-14: all re-verified; **zero regressions**.
