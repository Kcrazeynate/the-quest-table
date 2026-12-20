# Already Built — The Quest Table

**What this is:** the index of everything already built and live on the site, so shipped work is never re-pitched as new. Nathan ordered it 2026-12-16 ("you are gonna need a catch on the site so you can remember everything we have already done to it"); build go given 2026-12-17. Backfilled from `version-log.md`, `fix-batch.md`, and the topic files in `~/memory/topics/`, with a spot-verify sample checked against the live code (see the verification note at the end).

**How to use it:** before proposing anything in an area, check here first. If it's in this index, it already shipped — say so instead of pitching it. If a proposal touches something listed, name the version it shipped in.

**Scope note:** entries are feature-level, not every version. `version-log.md` remains the version-by-version record; this index answers "does the site already do X, and since when?"

## Launch paperwork

There is no separate launch checklist (checked 2026-12-17: `version-log.md` carries entries only, no header/checklist; `README.md` is setup docs). So the checklist lives here. Every launch, in order:

1. `version-log.md` entry for the new version.
2. The fix-batch item (if any) marked SHIPPED with the version.
3. The build package's `REPORT.md` launch section (hashes, both origins).
4. **Update this file (`ALREADY-BUILT.md`)** — add or adjust the entry for anything the launch shipped, with its version and record pointer.

If it isn't in this index, it doesn't count as remembered.

---

## Tables & campaigns

- **Table model** — characters live on the table; a campaign is the story placed on the table; "Share this campaign" is "Share this table." Shipped v269 (Phase B cutover, 2026-12-05). Record: `table-model-design.md`; version-log v269.
- **Home tabs + story/table switcher** — on player Home and DM Home alike. Shipped v268, v378. Record: version-log.
- **Tables tab** — one card per table. Shipped v272. Record: version-log.
- **Rename your table** — the DM can rename the table. Shipped v432. Record: version-log.
- **Campaign Settings door for the DM** — button on DM Home and in the menu. Shipped v431. Record: version-log.
- **Completed campaigns sections** — DM Home has a Completed section; ended campaigns live in their own area, not the Story dropdown. Shipped v430, v359. Record: version-log.
- **Start choices** — start with a party pick or "Fresh party, just me," and a "Who can join" public/private choice (default Private). Shipped v218, v205. Record: version-log.
- **"New table…" in start flows** — all three campaign-start flows can start on a brand-new table. Shipped v472 (fix-batch 107). Record: fix-batch 107; package `fix-rehearsal/2026-12-15-start-flow-and-modal/`.
- **Table-card start cleanup** — one "Start a new campaign" button per DM'd table card, opening the shared start window. Shipped v478 (fix-batch 116). Record: fix-batch 116.
- **No "Leave campaign" on ended campaigns** — the button is hidden on ended campaign cards. Shipped v482 (fix-batch 105). Record: fix-batch 105; package `fix-rehearsal/2026-12-16-fix105-ended-campaign-leave/`.
- **Full-exit leave** — leaving with your last character ends your membership too (the table disappears); getting back takes a fresh invite or a seated friend's invite (friend rejoin built in this item — invites were host-only before). Character swapping is the bring-in flow and never touches membership. Shipped v488 (fix-batch 102). Record: fix-batch 102; package `fix-rehearsal/2026-12-16-loop-item102-full-exit/`.
- **Last member can leave a table that has NPCs** — the sole-member table delete cascades to the table's NPCs (npcs_party_id_fkey ON DELETE CASCADE), and the leave flows show plain-language errors instead of raw database text. Shipped v495 (fix-batch 141). Record: fix-batch 141; package `fix-rehearsal/2026-12-17-item141-npc-leave/`.
- **Table host succession** — a departing host hands host-ship to the earliest-joined remaining member; a sole remaining member's leave deletes the empty table. Shipped v459. Record: version-log v459.
- **Kick a character out** — the owner can kick a character back to its owner's vault while the player stays a member; no Kick on the DM's own characters. Shipped v253, v429. Record: version-log.
- **A character is never stuck** — leave-campaign drops the character to its player, never strands it. Shipped v252. Record: version-log.
- **Visibility = membership** — if you can see a campaign you are a member of it (Mission Board join path fixed to match). Shipped v302. Record: version-log.
- **Campaign Settings: selected campaign only, in tabs** — Campaign Settings shows only the campaign picked on Home, grouped into folder tabs (Campaign / People / Table / AI DM / Discord, the AI DM challenges alone in their tab); My campaigns + Start a new campaign live on the profile Tables panel. Shipped v499 (fix-batch 138). Record: fix-batch 138; package `fix-rehearsal/2026-12-17-items138-160-settings-home/`.
- **Home everyday actions** — both Home layouts (player Home and DM screen) carry the table invite (link + join code together, each with a copy button, shown to the same isDm() audience as the Campaign Settings Invite section) and the My character switcher next to the party. Shipped v499 (fix-batch 160). Record: fix-batch 160; package `fix-rehearsal/2026-12-17-items138-160-settings-home/`.
- **Campaign password enforces joining** — a campaign password lives on the server as a bcrypt hash in a locked table (never readable from the API) and is checked server-side inside both join paths (campaign join and table join) after the code check and before any membership is created; wrong or missing password creates no rows, existing members are never re-challenged, and the direct-insert bypass in the campaign_members INSERT policy is closed. Personal invite accepts stay password-free by ruling; a set password can be replaced or removed, never viewed. Set/change/remove lives in Campaign Settings → Invite. Shipped v502 (fix-batch 167; Order-of-Build item 3; sweep Lens 2 A1). Record: fix-batch 167; package `fix-rehearsal/2026-12-19-item3-campaign-password/`; version-log v502.
- **Full-exit confirm counts like the server** — the leave-with-your-last-character confirm counts your characters from a fresh, unfiltered read (pending and dismissed included), mirroring the server's count, with the old count as fallback. Shipped v503 (fix-batch 132; core scenario phone-owed). Record: fix-batch 132; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **Quests tab says who keeps the list** — in player view the Quests hint reads "Your DM keeps this list"; the DM sees how to edit it. Shipped v503 (fix-batch 139, partial: the vault-delete findability half has no change and stays open). Record: fix-batch 139; package `fix-rehearsal/2026-12-19-small-fix-batch/`.

## Characters & sheets

- **Full character sheets** — tabbed sheets (Basics/Combat and more), an editor, portrait upload with self-crop. Shipped v280, v274, v419. Record: version-log.
- **Conditions & concentration on the sheet** — a Conditions section on the Combat panel (chips, add picker, per-chip clear), the collapsed card summary names active conditions, sheet writes ride the revision-checked character-change path (Recent changes, undoable), and the Spells tab tags concentration spells with a Concentrate toggle (casting one starts concentration; a second replaces it). Tapping any chip explains the condition in that character's own numbers. Shipped v504 (Order item 5). Record: version-log; package `fix-rehearsal/2026-12-19-item5-conditions/`.
- **Character Vault** — vault characters are full sheets; a "Questing Characters" section lists characters seated at tables separately. Shipped v418. Record: version-log.
- **Bring-in flow** — vault characters offered first; "Your character for this campaign" is a dropdown; a visible "Change your character" card on the Characters tab. Shipped v351, v303, v358. Record: version-log.
- **DM approval of new characters** — a new character needs DM approval of the full sheet before it can roll, act, or appear in the party; the approval prompt sits with the DM. Shipped v256 (fix-batch 75) and the approval flow in the table model. Record: fix-batch 75; `quest-table-characters-levelup.md`.
- **Approvals on the DM screen + table-owner oversight at AI DM tables** — the "Waiting for DM approval" section now renders on the DM screen under Party status (before v497 it existed only on the player Home, which DM mode never renders, so no DM could approve anyone); at AI DM campaigns the table owner (parties.created_by, via isTableHost()) also sees the section and can Approve/Reject while playing a character, and the heading carries the waiting count. Shipped v497 (fix-batch 159, 158 part (a)). Record: fix-batch 159, 158; package `fix-rehearsal/2026-12-17-item159-owner-approvals/`.
- **Collapsible character cards** — table cards collapse to their summary; the whole bar is the toggle. Shipped v396. Record: version-log.
- **No doubled stats on open cards** — opening a card hides the duplicated compact header until the card is minimized again (pending-approval cards keep their only portrait/name). Shipped v490 (fix-batch 124). Record: fix-batch 124; package `fix-rehearsal/2026-12-16-loop-item124-card-dup-stats/`.
- **Grouped inventory** — inventory is grouped in collapsible sections, two columns on wide screens; the Use button works. Shipped v427, v426. Record: version-log.
- **Spellbook on the sheet** — known vs equipped spells, one row per spell, [Cast] [?] layout, in a floating panel off the card. Shipped v222, v221, v224. Record: version-log.
- **Cards auto-update from play** — combat HP display with an "In combat" marker on the card. Shipped v220. Record: version-log.
- **Creation fields keep line breaks** — multi-line character-creation fields no longer lose them. Shipped v256 (fix-batch 73). Record: fix-batch 73.
- **DM Party status bars** — tapping a portrait opens the character (doesn't zoom the picture). Shipped v401. Record: version-log.
- **"Close sheet" button** — a labelled button at the foot of the open character sheet does exactly what the collapse bar does. Shipped v503 (fix-batch 145, partial: the outside-tap-to-close half is not built). Record: fix-batch 145; package `fix-rehearsal/2026-12-19-small-fix-batch/`.

## Level-up

- **Level-up system** — standard XP thresholds; level-ups fire automatically on crossing, even mid-combat; the DM only awards XP; all 12 classes; no multiclassing. Shipped v443. Record: version-log v443 (full record in the level-up package it names); `quest-table-characters-levelup.md`.
- **Choices from any sheet** — level-up choices work from any sheet that shows them, with an owed-choices indicator on the card. Shipped v444. Record: version-log.
- **Pick-screen "?" help** — every level-up pick carries a "?" saying what the pick would do for this character, in their own numbers. Shipped v446. Record: version-log.
- **"How your character works" panel** — every character card has the panel explaining the character's mechanics in plain words. Shipped v447. Record: version-log. (Spot-verified in code: `how-works` panel + `data-how-works` wiring.)
- **Tap-tick fix for choices** — the iOS tap tick no longer eats level-up choice buttons. Shipped v445. Record: version-log.

## Battle

- **Battle Tracker** — the tracker itself, with turn order and a shared tie-break for combatants. Shipped across the tracker builds; tie-break v254. Record: version-log; `quest-table-characters-levelup.md`.
- **Battle Tracker clarity** — the tracker reads at a glance (v448 pass). Shipped v448. Record: version-log.
- **Automatic Victory!/Defeat!** — battle end fires the result automatically, including for worker-applied changes. Shipped v420. Record: version-log.
- **Decided-battle collapse** — a decided battle collapses to "Victory — that fight is over" with details one tap away and no HP controls in that state. Settled 2026-12-12 (stays as built — do not re-propose tracker healing). Record: `quest-table-design.md` (Characters, level-ups, achievements).
- **Healing & revival tracking** — heals and revivals are tracked with automatic attribution; Healing Hands counts heals of others; Lifesaver counts only attributed heals from zero, never retroactively. Shipped v422 (app half), badge art v428. Record: `healing-tracking-design.md`; version-log.
- **Clear Battle confirm** — Clear Battle is a two-step confirm. Shipped v236. Record: version-log.
- **Battle deletes check their results** — combatant remove and Clear Battle honour the delete's actual result; a refused or partial clear says so plainly and leaves the battle standing at its real round (no round-1 resurrection). Shipped v501 (fix-batch 128). Record: fix-batch 128; package `fix-rehearsal/2026-12-19-items126-128-delete-results/`.
- **Conditions & concentration in the tracker** — combatant rows carry condition chips and concentration; the tracker owns condition state mid-fight (seeded from the sheet on add, written back beside HP at battle end), set/clear runs through the `set_combatant_conditions` RPC for the DM, an admin, or the linked character's own player; dropping to 0 HP ends concentration in the database and the tracker announces it. Shipped v504 (Order item 5). Record: version-log; package `fix-rehearsal/2026-12-19-item5-conditions/`.
- **DM animations** — an animation overlay with real effects per trigger (damage, heal, XP, gold, item, downed, level up), a one-at-a-time queue, built-in presets, the turn-edge vignette while it's your turn, sounds through Web Audio (the recordings Nathan picked), and falling-coins treasure particles. Shipped v225, v227, v230–v238, v391, v399, v400. Record: version-log (fix-batch 51, 52, 56–61 closed by these).
- **Battle Tracker is pinnable** — see Buttons/UI patterns. Shipped v389.

## Dice

- **Dice roller** — the roller panel, streamlined. Shipped v390 (streamlining); roller itself is core since the early builds. Record: version-log.
- **3D dice** — the 3D dice engine exists and loads on first use only (boot diet). Shipped v467 (loading change); engine in `dice3d.js`. Record: version-log v467; `perf-audit-2026-12-14/REPORT.md`.
- **Dice Designer** — felt and die designs (some free, some paid per the business rules), a "My Design" upload, and the Dice Design controls in Settings → Display. Shipped v215 (fix-batch 46). Record: fix-batch 46; `quest-table-business-dm-ai.md` (pricing).
- **Dice Designer is pinnable** — see Buttons/UI patterns. Shipped v395.
- **Manual dice entry** — DM-controlled only, logged as manual with the player's name. Record: `quest-table-business-dm-ai.md` (Player usability).
- **AI DM dice** — the AI DM's rolls use the same dice system of record, written to the rolls list as "AI DM," visible to the whole table. Shipped v477. Record: `ai-dm-phase2-design.md`.
- **Manual means zero** — setting the dice modifier source to Manual zeroes the Modifier field on every path that lands on Manual, so a stale auto-filled bonus can never ride into a hand-typed roll. Shipped v503 (fix-batch 169, the ruled sub-behaviour only; whether "Rolling as" follows a character switch is unruled and unbuilt). Record: fix-batch 169; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **Initiative in the modifier picker** — the dice modifier sources include Initiative (Dexterity modifier plus a numeric initiative_bonus where a character row ever carries one). Shipped v503 (fix-batch 171). Record: fix-batch 171; package `fix-rehearsal/2026-12-19-small-fix-batch/`.

## Maps

- **Eight worlds** — Valenor plus Aethoria, Thalindor, Pyravane, Sylvaris, Caelumere, Kharadune, and Isilmere, each with traced region masks. Shipped v342–v376 series. Record: version-log; `region-masks-*.json`; `world-map-catalog.md`.
- **Map persistence** — a world map persists per world + table; a new story in the same world does not start the map fresh. Shipped v317. Record: version-log. **Superseded in part by v492** (Batch A below): campaign starts no longer inherit the table's explored state — see the character-knowledge entries.
- **Fog of war** — one painted mask (not squares or circles), with a reveal/hide brush. Shipped v326–v332 series. Record: version-log.
- **Markers** — markers stack into a seniority chain only inside the same grid square and fan out biggest-to-smallest; adjacent squares stay separate; one square is 12 miles. Shipped v371, v380. Record: version-log; `quest-table-business-dm-ai.md` (Map markers).
- **Party location** — the party's place is unmistakable on the map (the ★ label shows on tap of the party marker), and the party banner no longer blocks the place it stands on. Shipped v348, v353, v396. Record: version-log.
- **Settlement area maps** — settlements open an area map (from Nathan's Stand-in Maps Gallery); "Places in X" lists only real child places. Shipped v375, v383, v381. Record: version-log.
- **One full-screen control for every map** — and full-screen maps hide the profile pill, bell, and back-to-top. Shipped v386, v349. Record: version-log.
- **World-map picker is one dropdown** — not a row of buttons. Shipped v350. Record: version-log.
- **Maps is pinnable** — see Buttons/UI patterns. Shipped v311.
- **Story-place auto-placement** — tightened so places don't land in the water. Shipped v362. Record: version-log.
- **AI DM party tracking** — AI DM resolutions write the party's location (validated against the campaign's own markers), and a starting location is seeded at campaign start. Shipped v484 (fix-batch 121, folded into Phase 3). Record: fix-batch 121; package `fix-rehearsal/2026-12-16-ai-dm-phase3/`.
- **No cross-table map leak** — `copyTableWorldState` is deleted; a campaign start seeds only its own story's geography plus the seated characters' materialised knowledge, never another table's explored state. The Story Creator's merged view reads a place's visited flag from the canonical campaign's row only. Shipped v492 (Map Overhaul Batch A, fix-batch 122 finding 1). Record: version-log v492; package `fix-rehearsal/2026-12-17-map-batch-a/`.
- **Character map knowledge (the memory layer)** — knowledge lives per character per world in `character_map_knowledge`; `computeMapMemory` sets capacity from the sheet (8 + INT mod + WIS mod, floored at 8, proficiency/trait bonuses), place costs by kind, essentials exempt, overflow demotes to faded and is never deleted, told-about places are always faded and never essential. Materialisation runs at every campaign start and on map switch; visits write back via the log-location save and the DM fog brush; a newly approved character's knowledge joins only on the DM's yes to a by-name prompt. DMs get a "Map memory trait" override select on the character sheet. Shipped v492 (Map Overhaul Batch A). Record: version-log v492; `map-overhaul-design.md` (direction 8); package `fix-rehearsal/2026-12-17-map-batch-a/`.

## Music

- **Music library on Cloudflare R2** — 102 tracks after Nathan's audit, in six moods (Opening, Travel, Combat, Dungeon, Town, Rest); a credits section in the Music tab renders from the track list itself. Shipped v437 (the move), v442 (audit re-sort), v295/v299/v300 (credits). Record: `quest-table-music-cloudflare.md`; version-log.
- **Buffer-based player** — playback runs on decoded buffers (this killed the per-second static click). Shipped v449 (fix-batch 88). Record: fix-batch 88. (Spot-verified: `decodeAudioData` in app.js.)
- **Shared, synced playback** — the table hears the same track at the same offset; the mood label sits under the song title. Shipped v184 and the sync fixes around it. Record: version-log.
- **Pause is per-device** — pausing on your phone never pauses anyone else's. Shipped v304 (and the v258 cross-campaign fix). Record: version-log.
- **Auto mode** — Auto reads the mood tag on posts (the AI DM picks the mood itself) and reads AI-chat narration, so the background follows actual play. Shipped v312, v309, v271/v272. Record: version-log.
- **Direct pick wins** — a direct pick always beats Auto, is shared at table level, and only the campaign DM can set or release it; the mood selector row is visible only to the campaign DM. Shipped v450 (fix-batch 91), v452 (fix-batch 94). Record: fix-batch 91, 94.
- **Vote-to-skip** — majority by character ownership (not unanimous); one player in a solo campaign skips alone; player votes land through the `cast_skip_vote` RPC. Shipped v182/v183, v438, v451 (fix-batch 93). Record: fix-batch 1, 5, 89, 93. (Spot-verified: `cast_skip_vote` in app.js.)
- **Tap-to-play a track** — tapping a song in the Music tab plays it now and pins nothing. Shipped v439. Record: version-log.
- **Battle music flip** — the battle tracker flips the music to combat and back. Record: `quest-table-design.md` (Music and hosting).
- **Recovery instead of stranding** — a dead audio engine recovers (v440); a switch-back start can't strand silent (v453, fix-batch 95); a background return arms the audibility check so the player never lies about playing (v457, fix-batch 97 Part 1); a fresh-context escalation recovers after another app takes the audio session (v462); the resume blip is fenced (v465, fix-batch 103). Record: version-log; fix-batch 95, 97, 99, 103.
- **Pause bookmark survives a discard** — your paused spot is kept in this device's local storage and restored on return (same campaign, under a day old, not past the track's end). Shipped v491 (fix-batch 97 Part B; item 97 fully closed). Record: fix-batch 97; package `fix-rehearsal/2026-12-17-item97-partb/`. (Spot-verified: `hub-music-paused` in app.js.)
- **Music pop-out spacing** — the Music mode row sits clear of the Music credits row below it. Shipped v503 (fix-batch 168). Record: fix-batch 168; package `fix-rehearsal/2026-12-19-small-fix-batch/`.

## AI Chat & AI DM

- **AI Chat panel** — a floating panel rebuilt as a texting screen; it lives on Home and in the Logs menu; opening lands at the newest message, with a round jump-to-current button when scrolled up. Shipped v186, v307, v308, v361. Record: version-log.
- **AI Chat reading behaviour** — the chat doesn't snap to the bottom while you're reading, and the page behind it doesn't scroll. Shipped v316. Record: version-log.
- **AI Chat hours + usage cap** — the watcher hours are a Settings card; the AI usage cap and image permission are per key owner. Shipped v244, v249 (fix-batch 28). Record: fix-batch 28; version-log.
- **Site-wide AI connection ("Your AI")** — connect once in Settings; the same connection serves the Story Creator and the campaign AI, with an on/off switch, one daily cap per key owner, and an image permission. Shipped v192, v249. Record: `quest-table-business-dm-ai.md` (The site-wide AI connection).
- **Host-key resolution** — campaign AI calls run on the campaign owner's key first; the current table owner's key is backstop only when the campaign owner has no key connected at all (never when off or capped, never a person not at the table); the acting player is recorded on every call. Shipped v458 (gemini-ai function v6). Record: version-log v458; `quest-table-business-dm-ai.md`. (Spot-verified: `ai_connections` in app.js.)
- **AI DM Phase 1 — narration** — the connected key can run the story live in AI Chat: narration only, a player's post is the turn, per-campaign switch (DM seat), framework-snapshot campaigns only. Shipped v471. Record: `ai-dm-live-design.md`. (Spot-verified: `ai_dm_enabled` in app.js.)
- **AI DM Phase 2 — the AI keeps the books** — no approval taps: the AI applies effects after its own logic checks against the rules data and live sheets; a turn collects every player's answer (own action, thumbs-up, split action, follow-along) before resolving; absence ladder (30-minute push nudge, DM-seat release, 4-hour answered-player release, 24-hour auto-release); challenges are a flag plus a guided correction; the battle tracker owns HP mid-battle; the bookkeeping switch defaults ON whenever the AI DM is on. Shipped v477 (function v8; webhook door fixed in v9/v10). Record: `ai-dm-phase2-design.md`; `quest-table-business-dm-ai.md`. (Spot-verified: `ai_dm_collection_answers`, `ai_dm_books_enabled` in app.js.)
- **AI DM Phase 3 — starters + Campaign State** — starter campaigns get a framework generated from the premise at start or switch-on; Campaign State lives versioned in the database and is published to the campaign's State file; NPC met flag; the 11 published-adventure starters are flagged always-free. Shipped v484 (function v11). Record: `ai-dm-phase3-design.md`; fix-batch 120. (Spot-verified: `always_free` and framework/handoff code in app.js; State versioning itself is server-side.)
- **Campaign State reads from the database (server-side move Piece 1)** — Home glance and Home campaign cards read an AI DM campaign's State from the database first (`get_campaign_state`, which now also carries the Archive records in the published file's shape); the State tab's Archive renders from the database when the State did; the gemini-ai starter handoff reads `ai_dm_state_versions` directly. The VM State publisher is retired (its watch hook disabled at launch); published files stay served as stale snapshots. Non-AI-DM campaigns still read their files. Shipped v500 (gemini-ai function v12). Record: `server-side-move-design/`; package `fix-rehearsal/2026-12-18-piece1-state-route/`; version-log v500.
- **Campaign State render address** — `campaign-state` Edge Function (public GET, verify_jwt off, like the file it replaces): `?campaign=<uuid>` renders the player-safe State JSON from the database on demand — no stored file, nothing to publish. AI DM campaigns only (404 otherwise; 404 with no State; 400 on a malformed id). Shipped v500 (function v1). Record: package `fix-rehearsal/2026-12-18-piece1-state-route/`; version-log v500.
- **AI front door** — a fresh AI with no backstage access can read the site (front-door files) and run a campaign from them; cold-start fixes followed. Shipped v314, v435. Record: version-log; `llms.txt`.
- **Dictate fix** — the in-app Dictate button is hidden on touch devices (phones use the keyboard's own dictation); desktop dictate is hardened so it can't wedge. Shipped v475 (fix-batch 114). Record: fix-batch 114; package `fix-rehearsal/2026-12-16-dictate-stuck/`.
- **AI DM roll-request marks expire and stay home** — a pending roll-request mark carries its request id, campaign, and timestamp; stale, foreign-campaign, and legacy marks are dropped, the intake is awaited, and the mark is spent only on success. Shipped v503 (fix-batch 127). Record: fix-batch 127; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **State tools on the no-State branch** — the State tab renders the DM State tools even when an AI DM campaign has no database State version yet, with a plain line saying so. Shipped v503 (fix-batch 130). Record: fix-batch 130; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **Campaign Log form is DM-only** — the log composer is hidden in Player mode, and a non-DM submit reached anyway explains itself instead of silently returning. Shipped v503 (fix-batch 133). Record: fix-batch 133; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **Read-aloud survives backgrounding honestly** — read-aloud and Dictate reconcile on visibility change; the playing reply's button wears the gold toggle-ON class in both themes. Dictate stops on leaving the app, with a note, rather than registering as paused (deviation from the original ruling, recorded in fix-batch 146). Shipped v503 (fix-batch 146). Record: fix-batch 146; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **AI Chat jump-to-bottom lands in one tap** — the jump keeps re-setting the scroll until the list height holds still, then syncs the button. Shipped v503 (fix-batch 147). Record: fix-batch 147; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **Turn Log "Posting as" lists the table** — you, your AI, every tablemate, and Guest. Shipped v503 (fix-batch 150). Record: fix-batch 150; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **Campaign Log opens on the newest entry, every time** — opening the Log tab re-lands on the newest entry on every open (standing on the pre-existing overlap math; the docked-composer rebuild, fix-batch 149, is not built). Shipped v503 (fix-batch 151, partial). Record: fix-batch 151; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **AI DM condition effects** — the resolution envelope accepts condition_apply / condition_clear / concentration_set / concentration_clear, applied through the same validated, audited character-change path as human writes; the model is told each character's current conditions and concentration; effects returned during a battle defer to the first post-battle resolution. Shipped v504 (Order item 5). Record: version-log; package `fix-rehearsal/2026-12-19-item5-conditions/`.

## Story Creator

- **Story Creator** — the creator itself: data model, 25 fields, list editors, map picker. Shipped v191. Record: `DM-STORY-CREATOR-DESIGN.md`; version-log.
- **Folder tabs** — Basics, Story, Places and people, Encounters, Secrets and quests, Endings, Checklist. Shipped v214 (fix-batch 45). Record: fix-batch 45.
- **Per-section Save + unsaved-work reminder.** Shipped v196 (fix-batch 27). Record: fix-batch 27.
- **"?" help per field, and map labels.** Shipped v193 (fix-batch 20–22). Record: fix-batch 20–22.
- **Paste-in import** — paste a pre-written adventure; the AI parses it into fields and the DM verifies field by field; import normalization for status/length/structure and robust list parsing. Shipped v276. Record: version-log; `DM-STORY-AI-PROMPTS.md`.
- **Parse with AI from any tab** — and it works on the first tap. Shipped v340, v338. Record: version-log.
- **Image uploads** — story cover, NPC portraits, enemy images (two buckets), with upload hardening (kind checks, strict allowlist, owner-only delete). Shipped v200, v201/v202. Record: version-log.
- **Share and start** — share a Ready story to the Mission Board; start a campaign from a shared story; "Start as a campaign" on every story card. Shipped v198, v204. Record: version-log.
- **Start checklist warns, never gates** — missing elements warn at Start; the DM can start anyway (and the wording doesn't make it feel like a problem — v473, fix-batch 111). Shipped v197, v473. Record: version-log; fix-batch 111.
- **Creator map** — all 8 worlds in the picker, region hover/tap labels and traced masks, an enlarged map with live regions; the small picture only opens the bigger map. Shipped v289, v339–v388 series. Record: version-log.
- **Story Creator is pinnable** — see Buttons/UI patterns. Shipped v392.
- **CR dropdown is clean** — the enemy CR list runs CR 0 to CR 30 with no bogus "_comment" entry (underscore keys are filtered when the options are built). Shipped v489 (fix-batch 104). Record: fix-batch 104. (Spot-verified: the `charAt(0) !== "_"` filter at the CR option build in app.js; the `_comment` key itself lives in `class-data.js`.)
- **Level & party check panel** — stale verdicts fixed. Shipped v450 (fix-batch 92). Record: fix-batch 92.
- **Adventure Check plain wording** — the check always reports its result in plain words. Shipped v275. Record: version-log.
- **Story list loading state** — a large centre-screen overlay with a rolling d20 while stories load, and "Could not load stories" with a Try again button on failure. Shipped v503 (fix-batch 142). Record: fix-batch 142; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **Help "?" buttons are borderless** — no border, fill, or frame shadow in either theme; the open state brightens and bolds; the 40px hit area is kept. Shipped v503 (fix-batch 143; the resting box-shadow clear was added at launch after the checker caught the plaque frame still painting). Record: fix-batch 143; package `fix-rehearsal/2026-12-19-small-fix-batch/`.

## Achievements

- **Achievement tracker, Wave 1** — the tracker itself: earned badges show, unearned ones don't; earned badges open a popup saying how they were got. Shipped v354, on the v266/v267 badge groundwork. Record: `achievement-tracker-design.md`; version-log.
- **Achievement Wave 2** — six new badges. Shipped v415. Record: version-log.
- **Earned pop** — a newly earned achievement pops on screen with its picture, like the DM button effects. Shipped v424. Record: version-log.
- **Tier labels** — Roman numerals for the rank-up badges; a bare tier numeral gets the "Level #" format. Shipped v355, v357. Record: version-log.
- **Healing badges** — Healing Hands artwork and wiring; Lifesaver counts attributed heals only. Shipped v428 (with the v422 tracking). Record: version-log.
- **Character for Every Occasion** — counts genuine creations by base class; the badge dropped its "Level III" label. Shipped v436. Record: version-log.

## Discord

- **Discord connection** — per-table webhook notifications from a Supabase Edge Function: board posts and character approval requests default on; story and music posts default off; the webhook URL is never readable back by clients; a dead webhook auto-disables after 3 failed sends. Shipped v468. Record: `discord-integration-design.md`. (Spot-verified: Discord settings code throughout app.js.)
- **Join Voice button** — in the app header, joining the campaign's Discord voice channel. Shipped v468. Record: `discord-integration-design.md`. (Spot-verified: "Join Voice" in app.js.)
- **Music-start posts** — fire once per session start (an off-to-on, or a fresh track after 15+ idle minutes), never on per-device presses, skips, or track changes. Shipped in discord-notify v2 (2026-12-14). Record: `quest-table-design.md` (Discord entry in Live state).
- **Voice + music instructions** — the Discord section and Help explain that joining voice on the same iPhone stops that phone's site music, and that the site can't feed music into a Discord voice channel. Shipped v469. Record: version-log.

## Notifications

- **Push notifications** — per-user push with a 09:00–21:30 local window; subscriptions are per origin (each person re-subscribes once per site address). The bell and notifications panel shipped v264; the device list is per user (v273). Record: version-log; `quest-table-design.md`.
- **Push spine (server-side)** — the server half of push now exists: `push-notify` Edge Function (v1, verify_jwt on) with recipient resolution ported from the VM senders, the `push_deliveries` table recording every attempted delivery (the send log whose absence was fix-batch 158(b)), the existing VAPID key held as a server secret, and a pg_cron 5-minute sweep (failed-delivery retries + heartbeat). Live 2026-12-18 (server-side move Piece 2; no app version). The VM senders still send — sender kinds move over in Pieces 3–6. Record: package `fix-rehearsal/2026-12-18-piece2-push-spine/` (REPORT §6); `server-side-move-design/PLAN.md`.
- **Board + music push handlers, shadow mode (server-side)** — `push-notify` v2 carries the board-post and music-start handlers ported from the VM senders, running in shadow mode under the per-kind `push_sender_config` switch (board → shadow, music → shadow): they compute recipients and payload exactly as a live send would and record `shadow` rows in `push_deliveries`, never calling the provider. Rick-side live 2026-12-18 (server-side move Piece 3; no app version); Nathan created both dashboard webhooks (`push-messages`, `push-music`) the same day and the shadow window is open; the flip to live sending is a post-window step on his word. Record: package `fix-rehearsal/2026-12-18-piece3-board-music/` (REPORT §8); `server-side-move-design/PLAN.md`.
- **Seat + request push handlers, shadow mode (server-side)** — `push-notify` v3 adds the seat handlers (character seat request / approval / ended / removed, table-member removal — ported from `send-seat-push.js`, incl. the DM-self skip and the member-removal suppression) and the request handlers (friend requests + campaign invites received/answered; cancellations never buzz — ported from `send-requests-push.js`), running in shadow mode under the same switch (seat → shadow, requests → shadow, alongside board/music). The router accepts `characters` INSERT + UPDATE (the §3 widening Nathan ruled at launch: a character created directly at a table is INSERTed already pending, and an Update-only webhook would never see that request). Rick-side live 2026-12-18 (server-side move Piece 4; no app version); the shadow window opens when Nathan's four dashboard webhooks land (`push-characters` Insert + Update, `push-party-members` Delete, `push-friend-requests` Insert + Update, `push-campaign-invites` Insert + Update), and the flip — whose first real `sent` row closes fix-batch 158(b) — is a post-window step on his word. Record: package `fix-rehearsal/2026-12-18-piece4-seat-requests/` (REPORT §7); `server-side-move-design/PLAN.md`.
- **Badge + level-up push handlers, shadow mode (server-side)** — `push-notify` v4 adds the badge handler (achievement awards — ported from `send-badge-push.js`; recipient is the earner, tier labels ported verbatim and verified three ways against the sender and the app's own `achievementTierLabel`) and the level-up handler (ported from `send-levelup-push.js`; recipient is the character's owner, never the XP-awarder), running in shadow mode under the same switch (badges → shadow, levelups → shadow, alongside board/music/seat/requests — all six kinds now in `push_sender_config`). The handler preserves the sender's `push_sent_at` stamping behaviour exactly (never in shadow; in live only after a delivery with no failed outcome) — the stamp is not the sender's already-sent marker (its state file is), a correction of record confirmed by the independent checker. Rick-side live 2026-12-18 (server-side move Piece 5; no app version); the shadow window opens when Nathan's last two dashboard webhooks land (`push-badges` Insert, `push-levelups` Insert), and the flip — which verifies the handler's stamp landing as part of its production proof — is a post-window step on his word. Record: package `fix-rehearsal/2026-12-18-piece5-badges-levelups/` (REPORT §7); `server-side-move-design/PLAN.md`.
- **AI DM nudge in the server sweep (server-side)** — `push-notify` v5 adds the nudge phase to the Piece 2 sweep: the 30-minute rung of the AI DM absence ladder (ported from `send-ai-dm-nudge-push.js` — same rounds query, same payload, same stamp-before-send idempotence via `nudged_user_ids`) now runs on the server's 5-minute pg_cron sweep, 24/7 per Decision 1 = B (the VM sender's 09:00–21:30 window is not carried over). Nudge sends are real sends with `event_kind = 'nudge'` rows in `push_deliveries`; the heartbeat detail carries the nudge counters. Launched 2026-12-18 under Nathan's loop grant (server-side move Piece 6; no app version, no webhooks, no dashboard steps); the `dnd-hub-ai-dm-nudge-watch` hook was disabled in the same launch window (sender script left on disk). No production round was due at launch, so the first-due-round proof rests on the heartbeat + counters evidence and closes with the first due round in play. End state: 2 of 8 Class A hooks off (State publisher, nudge); the six sender hooks stay on pending their shadow-window flips. Record: package `fix-rehearsal/2026-12-18-piece6-nudge/` (REPORT §7); `server-side-move-design/PLAN.md`.
- **Per-device Remove** — a device subscription can be removed for good from Settings → Notifications. Shipped v456 (fix-batch 96). Record: fix-batch 96.
- **Remove is a small trash can** — and removing asks first, naming the device (part of the app-wide delete pattern). Shipped v485 (fix-batch 98). Record: fix-batch 98.
- **AI DM absence nudge** — the push sender for the Phase 2 absence ladder (nudge after 30 minutes), on its own 5-minute watch. Installed with v477. Record: `quest-table-business-dm-ai.md` (Phase 2 launch).

## Settings & account

- **Sign-in** — email and password (Supabase Auth); a gamer tag is required at sign-up and must be unique. Shipped v185, v243 (fix-batch 12, 68). Record: fix-batch 12, 68.
- **Profile gate** — new users land on a styled profile prompt; the profiles row is created for users who confirm by email link. Shipped v241, v240 (fix-batch 67, 66). Record: fix-batch 66, 67.
- **Password reset flow** — the Supabase link recovery flow is wired in the app. Shipped v190 (fix-batch 18). Record: fix-batch 18. (Email *delivery* is a separate open problem — see the account-recovery topic file; the in-app flow is what's built.)
- **Signed-in views gated on a live session; sign-out clears the tab memory** — the gate's floating buttons route by session: signed out or mid-recovery they land on the landing page, never the signed-in shell; signing out forgets the remembered tab and Home sub-view, so a fresh sign-in always lands on Home (a plain reload mid-session still restores your place). Shipped v496 (fix-batch 152, 156). Record: fix-batch 152, 156; package `fix-rehearsal/2026-12-17-items152-156-auth-routing/`.
- **Settings folder tabs** — Settings is organised in folder tabs at the top. Shipped v210 (and fix-batch 40). Record: version-log; fix-batch 40.
- **App-styled dialogs** — the pop-up audit converted the native alert/confirm/prompt dialogs to the app's own design. Shipped v242 (fix-batch 70). Record: fix-batch 70.
- **New-version notice** — when a new version of the page is available, a notice offers a refresh (Supabase-console style). Shipped v404. Record: version-log.
- **Handedness setting** — left/right hand layout choice. Shipped v186. Record: version-log.
- **Confirm dialogs sit clear** — are-you-sure dialogs sit fully below the iOS status strip, opaque, with a full-contrast title. Shipped v486 (fix-batch 100). Record: fix-batch 100; package `fix-rehearsal/2026-12-16-loop-item100-confirm-dialog/`.
- **Change password in Settings** — with the same checks as recovery; on success every other device is signed out and the note says so, or honestly says it could not. Shipped v503 (fix-batch 153). Record: fix-batch 153; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **Sign-up success panel** — a persistent "Account created" panel names the confirm-then-sign-in step, and an unconfirmed sign-in attempt answers in the note voice. Shipped v503 (fix-batch 155, shipped unverified — the clone's auth email rate limit blocked every rehearsal; phone-owed). Record: fix-batch 155; package `fix-rehearsal/2026-12-19-small-fix-batch/`.

## Profiles, friends & Mission Board

- **Profile / trophy room** — the profile is game-related only; profile characters are public, including vault characters, so people looking for a group can see them; the looking-for field is a checklist (Length, Theme, Play style, Content rating), never free text. Shipped v263 (fix-batch 65), v280. Record: fix-batch 65; `quest-table-profiles-mission-board.md`.
- **Friends** — scorecard friends and profile invites. Shipped v263, v274. Record: version-log.
- **Profile picture** — upload plus self-crop, shown in the avatar/gamertag pill. Shipped v273, v419. Record: version-log.
- **Game record / Stats tab** — the profile Game record's tab is a Stats tab (it no longer just re-lists levels). Shipped v441. Record: version-log.
- **Mission Board** — visible signed in or out, with Starters, Most popular, New, Matches for you, and All rows; 13 starters (11 published-adventure starters flagged always-free). Board cards: tapping the cover opens the story. Shipped v218 (starter start) through the board builds; cover-tap fix v393. Record: `quest-table-profiles-mission-board.md`; version-log.
- **Played-it-only ratings** — only people who played a story can rate it; rating writes go through security-definer RPCs. Shipped v198, v237. Record: version-log.
- **Join button honesty** — the join button shows only for players who arrived with a join link. Shipped v239 (fix-batch 63). Record: fix-batch 63.
- **Join character prompt** — joining players get a character prompt; a pending character is held for DM approval. Shipped v277. Record: version-log.
- **Mission Board is pinnable** — see Buttons/UI patterns. Shipped v398.
- **Finished tables read "Finished"** — Profile table cards for a fully finished table show "Finished" and offer no Leave table button. Shipped v503 (fix-batch 131). Record: fix-batch 131; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **Invite pickers list only unfinished campaigns** — and the campaign chooser stays hidden until "Invite to campaign" is tapped. Shipped v503 (fix-batch 135). Record: fix-batch 135; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **Profile tables sort by life** — your current table first, then tables with a running story, then finished tables. Shipped v503 (fix-batch 137). Record: fix-batch 137; package `fix-rehearsal/2026-12-19-small-fix-batch/`.
- **Cancel your own friend request** — a pending outgoing request has a "Cancel request" button (confirm names the target; the delete is result-checked), backed by a production RLS policy scoped to the sender's own pending rows. Shipped v503 (fix-batch 164). Record: fix-batch 164; package `fix-rehearsal/2026-12-19-small-fix-batch/`.

## Buttons / UI patterns

- **The button rule** — three kinds, distinct before you tap: a switch/toggle shows its state by colour; an action button looks pressed while tapped, with its result where it lives (a brief confirmation flip where there's no other visible result); a message-only button doesn't look like an action button. Every tap gives visible feedback; no silent taps. Applied everywhere v207; rule locked 2026-12-01. Record: version-log; `quest-table-design.md` (Buttons and feedback).
- **Tap tick** — haptic feedback on taps: Android vibrates; iOS gets one Taptic tick via a native-switch overlay; the tick is never the only feedback; it also reaches card-style tap targets. Shipped v206 (fix-batch 38), v406. Record: fix-batch 38; version-log.
- **Button style: flat colours on the plaque frame** — flat F colours (muted bronze ordinary, bright gold for the one primary, muted red destructive, dim bronze for OFF) on the Shape 4 plaque frame (outer rim + fine inner frame line), flat letters, no highlighting of any kind; menu rows are fenced out of the button family. Shipped v483 (fix-batch 123), superseding v479 (metal) and v480 (plain flat fills). Record: fix-batch 123; package `fix-rehearsal/2026-12-16-button-plaque-frame/`. (Spot-verified: plaque frame styles in styles.css.)
- **Uniform room for text-style buttons** — every `.link-btn` and the home "Read more" button (10 buttons: hero and inline "Sign in", "Create one", "Forgot password?", "Send a new link", "Back to sign in", "Not now, explore the Table first", "Back to browsing", "Music credits", "Read more") carries the family padding (0.55rem 1rem) with the plaque frame kept and no fill, and the six gate buttons size to their words, centred, instead of stretching full-width. Shipped v493 (fix-batch 134). Record: fix-batch 134; package `fix-rehearsal/2026-12-17-item134-button-sweep/`.
- **Table-card button layout** — table-card buttons sit in an even grid, Transfer DM on one row, Leave apart. Shipped v479. Record: version-log.
- **Delete pattern** — every delete/remove is a small trash-can button, and every destructive action passes an "are you sure" that names the target; no second restating message afterwards. Shipped v485 (fix-batch 98, the sweep), v487 (fix-batch 101, no restating dialog). Record: fix-batch 98, 101; packages `fix-rehearsal/2026-12-16-loop-item98-delete-pattern/`, `…-item101-restate-removal/`.
- **Deletes prove they happened** — the DM animation, quest, NPC, map place, places-list and world-unsave deletes check the delete's result (error or zero rows back both count as failure, because a refused delete can return success with no rows), say plainly when a delete could not be done, and leave the list in the true state. Shipped v501 (fix-batch 126). Record: fix-batch 126; package `fix-rehearsal/2026-12-19-items126-128-delete-results/`.
- **Panel dock** — pop-out panels and both logs can break off into a docked side column (a personal control screen); rebuilt as a two-sided snap grid. Shipped v394, v411, v412. Record: version-log.
- **Pinnable buttons** — Battle Tracker (v389), Story Creator (v392), Dice Designer (v395), Mission Board (v398), and Maps (v311) are pinnable; the general pinning mechanism and custom pinnable buttons (max four) shipped v187. Record: version-log.
- **Modals behave** — modals open above the floating buttons (v472, fix-batch 106); modal content scrolls reset to the top and the background locks while a modal is open (v473, fix-batch 109/110). Record: fix-batch 106, 109, 110.
- **Safe-area top** — in the home-screen app, the header, logo, pill, and bell sit below the iOS frosted status strip; browsers are unchanged. Shipped v476 (fix-batch 115). Record: fix-batch 115. (Spot-verified: `safe-area-inset-top` in styles.css.)
- **Pop-up safe areas** — every pop-up gets the same safe-area treatment, so no pop-up opens in the frosted strip at the top of the home-screen app or the home-indicator zone at the bottom: all 15 shared modals, the lightbox close buttons, the fullscreen map controls, the area popup (incl. its fullscreen card), the spellbook panel's height cap, and the AI Chat panel's top edge (which also closes fix-batch 148). One appended block at the end of styles.css; surfaces already safe were verified, not re-fixed. Shipped v498 (fix-batch 163, 148). Record: fix-batch 163, 148; package `fix-rehearsal/2026-12-17-item163-popup-safe-area/`.
- **Bottom button bar** — one row, ordered and evenly spaced. Shipped v405, v402. Record: version-log.
- **Log views** — the Campaign Log is automatic; log lists are chat-ordered and land on the newest entry; the composer is condensed behind one toggle; search/filter on all three logs; entry boxes follow the AI Chat pattern. Shipped v306, v320, v321, v360, v361, v370. Record: version-log.
- **Roll log** — compact redesign (a roll is one compact line set, not a tall card). Shipped v315. Record: version-log.
- **DM/Player test override** — mode is automatic by default, with buttons to flip to DM view for testing and back. Shipped v334. Record: version-log.
- **Join Voice stays in the campaign** — the button shows only on campaign-context tabs (and on Home only in the campaign view), never on Story Creator or Settings. Shipped v503 (fix-batch 136). Record: fix-batch 136; package `fix-rehearsal/2026-12-19-small-fix-batch/`.

## Performance & hosting

- **Performance Batch A — asset diet + caching** — lazy card renditions, WebP backgrounds, `_headers` caching, dice textures out of the boot path. Cold load 13.4 MB → 2.76 MB (25 requests). Shipped v466, phone-confirmed. Record: `perf-audit-2026-12-14/REPORT.md`; version-log. (Spot-verified: Cache-Control rules in `_headers`; WebP assets in `assets/`.)
- **Performance Batch B — boot diet** — the 3D dice engine and class data load on first use. Cold load 22 requests / 2.36 MB. Shipped v467, phone-confirmed. Record: `perf-audit-2026-12-14/REPORT.md`; version-log.
- **WebP backgrounds** — all 24 mood halves converted to WebP, 87% smaller. Shipped v212. Record: version-log.
- **Cloudflare Pages is home** — the canonical site is https://quest-table.pages.dev; GitHub Pages serves the identical build as fallback; Supabase stays the backend. Shipped v455. Record: `cloudflare-rehearsal/SWITCH-REPORT.md`; version-log.
- **Update notice that can be satisfied** — the "new version awaits" checker reads the running build from a `<meta name="qt-build">` stamp in the page itself, stamped together with version.json at every launch (styles-only included), so the two numbers can never drift apart and Reload always clears a genuine notice. Shipped v494 (fix-batch 125). Record: fix-batch 125; package `fix-rehearsal/2026-12-17-item125-update-notice/`.
- **Anon-all RLS hole closed (server-side, no app version)** — the five tables that carried an always-true `"anon all"` policy (`battle_state`, `log_effects`, `party_locations`, `area_markers`, `music_state`) no longer do: any signed-in account can no longer read/write/delete other campaigns' rows on them. The fix dropped the five policies and added back only the member writes the app needs ("Members insert" on `battle_state`; "Members insert" + "Members update" on `music_state`; drop-only for the other three). Nathan ruled the music-writes change IN at launch (2026-12-19): non-DM players' music writes (shared track, skip claim, mood) now land as the app was designed, instead of being silently denied. Policy count on the five tables 25 → 23, verified byte-identical elsewhere. Launched 2026-12-19 ~19:08 PT. Record: package `fix-rehearsal/2026-12-19-anon-all-policies/` (REPORT.md §7, CHECKER.md PASS); advisor triage 2026-12-17 §1.
- **Manifest scope made explicit** — manifest.json declares scope "./" and start_url "./", so the update notice's ?_v= Reload lands inside the installed app's own context (fix-batch 161's first suspect; the installed iOS app remains the deciding test). Shipped v503 (fix-batch 161). Record: fix-batch 161; package `fix-rehearsal/2026-12-19-small-fix-batch/`.

## Copy & branding

- **Copy audit fix** — every user-facing line made generic for any user; the name-bearing surfaces (Posting as, the AI Chat header, the map Follow picker) are data-driven from the table's own people. Shipped v470. Record: `copy-audit-2026-12-14/REPORT.md`; package `fix-rehearsal/2026-12-15-copy-audit-fix/`. (Spot-verified: Posting-as code in app.js.)
- **Generic branding** — the site's framing is "tabletop roleplaying games," with exactly one D&D mention kept in the landing body copy. The two ruled promise lines stay exactly as they are (landing "Coming: your AI will be able to run the campaign itself" and Settings "Custom buttons are a paid feature") — do not re-flag or remove either without a new ruling. Shipped v474 (fix-batch 113). Record: fix-batch 113; package `fix-rehearsal/2026-12-16-generic-branding/`. (Spot-verified: framing line in index.html and llms.txt; both promise lines present in index.html.)
- **Help** — 22 sections covering everything the app can do; How to Play refreshed. Shipped v454; Discord entry added v469. Record: version-log.
- **Funny loading lines** — one line picked at random per wait from the shared 32-line list; it never changes mid-wait (Story Creator waits keep their own single static line). Shipped v481 (fix-batch 118), superseding v473's rotating lines. Record: fix-batch 118, 112. (Spot-verified: the loading-lines list in app.js.)

---
- **Funny loading lines everywhere** — one shared helper serves the random funny line on every loading surface (lists, sheets, glance, ratings, State, worlds, both Mission Board surfaces), one line per wait, extending the v481 set. Shipped v503 (fix-batch 162). Record: fix-batch 162; package `fix-rehearsal/2026-12-19-small-fix-batch/`.

## NOT built — do not pitch these as shipped

These are designed, ruled, or discussed only. Listing them here so the index isn't read as covering them:

- **Subscriptions engine** — master on/off switch, free-tier limits, promo cohorts, Stripe. Ruled in shape (switch is Site Owner only; Management can only comp); **not built**. Record: `quest-table-business-dm-ai.md`.
- **Admin ladder enforcement + admin UI screen** — the three-level ladder (Tech Support / Management / Site Owner) is ruled; server-side enforcement and the admin screen are **not built**. (Data-level site-admin access for Nathan's account exists.)
- **AI narration voices** — Gemini TTS read-aloud for posts; designed, all 10 recommendations ruled A; **build not started** (needs its own go). Record: `ai-narration-voices-design.md`.
- **Map overhaul batches B–J** — designed and approved ("I want all this," 2026-12-16); **Batch A shipped as v492 on 2026-12-17** (see its entries above); batches B–J not built yet. Record: `map-overhaul-design.md`; fix-batch 122.
- **Multi-provider AI** — provider dropdown for the Your AI slot (one key working at a time); settled shape, **not designed or built**. Record: `quest-table-business-dm-ai.md` (Phase 1 entry).
- **Founders Pass and referral codes** — **not built**; they come with subscription coding. Record: `quest-table-business-dm-ai.md`.
- **Performance Batches C and D** — proposed in the 2026-12-14 audit; **not ruled on, not built**. Record: `perf-audit-2026-12-14/REPORT.md`.
- **DM user guide** — for after the features are final; **not built**. Record: `quest-table-business-dm-ai.md`.
- **Humanoid swarm rules** — Nathan's own swarm rules idea; **not built**. Record: `quest-table-business-dm-ai.md`.
- **"Sign in with email code"** — **not built**; needs Nathan's go-ahead. Record: `quest-table-account-recovery.md`.
- ~~Phase 2's two database webhooks~~ — **DONE 2026-12-17**: Nathan created both dashboard webhooks (`ai-dm-messages`, `ai-dm-collection-answers`, timeout 10000); verified live and enabled. No longer outstanding.

---

## Verification note (2026-12-17)

Built against served version **v491** (`version.json` read at build time). Spot-verify sample: **21 entries** checked against the live code in `~/workspace/dnd-hub/` (app.js, styles.css, index.html, llms.txt, `_headers`, `assets/`, `class-data.js`). **All 21 verified.** Three first-look greps came back empty and resolved on a second look — none was a stale claim:

- "AI DM Phase 3 State" — the literal `ai_dm_state` doesn't appear in app.js; State versioning is server-side (database + function), and the client carries `ai_dm_enabled` / `ai_dm_books_enabled` / `ai_dm_turn_audit` plus the starter-framework code. Entry worded accordingly.
- "CR _comment fix" — the literal `_comment` isn't in app.js; the data key lives in `class-data.js` (`crXp`), and the fix is the `charAt(0) !== "_"` filter where the dropdown options are built. Verified there.
- "Buffer player" — `decodeAudioData` isn't in `music-player.js` (that file is the older extracted music section); the buffer player lives in app.js, where the calls are. Verified there.

Entries not in the spot sample rest on the version-log / fix-batch / topic records named in each entry.
