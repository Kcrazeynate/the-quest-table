# Sweep 2026-12-17 — Lens 3: Connection / Automation Gaps

Scope checked: `app.js` (v490, 32,500 lines), `music-player.js`, and the AI DM Edge
Function source `fix-rehearsal/2026-12-16-ai-dm-phase3/function/gemini-ai-index.ts`.
Where a connection lives in server SQL (RPC bodies are not in this repo) or in the
external watcher scripts (`~/workspace/dnd-hub-push/`, `~/hooks/scripts/`), that is
stated explicitly — a gap is only claimed for the code actually read. Report only;
no code was changed.

The type specimen (party_locations, fixed in v484/fix-batch 121) was the pattern:
two built systems, no write path between them. Its cousins, ranked by user impact:

---

## Gaps

### 1. Discord event toggles have no sender in the product code — only the test button fires
- **Systems:** Discord notifications (`party_discord_settings` toggles) ↔ board posts / character approvals / story placement / music start.
- **Expected:** With a webhook saved and toggles on (board and approvals default ON), events post to the table's Discord channel.
- **Actual:** The only `discord-notify` invocation in `app.js` is the test message (`loadDiscordSection`'s test button, app.js:29335, `body: { action: "test", … }`). No client code path calls it for board, approvals, story, or music events. There is no `discord-notify` source in the repo (`supabase/functions/` contains only `gemini-ai`), and there is no Discord watcher among the `~/hooks/scripts/dnd-hub-*` scripts that drive every push sender. The design doc's own header (`discord-integration-design.md`, status line) says the launch (v468) left one step undone: *"creating the four database webhooks in the Supabase dashboard (no API route exists)"* — i.e. the event path depends entirely on dashboard webhooks that are not in code and, per that record, had not been created.
- **Impact:** A DM can configure everything, send a successful test, tick the toggles — and then hear silence forever. This is the specimen shape exactly: a settings surface fully built, feeding nothing.
- **Size:** M (the function exists deployed; the missing piece is the four webhooks / a sender path, plus verification).

### 2. Achievements are only *checked* on profile/campaign-admin paths — play itself never triggers a check
- **Systems:** Achievements (`check_achievements` / `recheck_achievements` RPCs, `user_achievements`) ↔ quests, battles, XP/level-ups, Campaign Log, AI DM.
- **Expected:** Finishing a quest, clearing a battle, levelling up, or an AI DM turn applying those same effects evaluates achievements then, and the award pop (`pollMyAchievements`, app.js:19477) shows it in the moment.
- **Actual:** The client's only awarding entry point is `noteAchievements()` (app.js:5912). Its complete call-site list is: campaign create (2689), friend-request accept (6154), campaign mark-complete (7215), and four story/starter start flows (12229, 12493, 12827, 13200) — plus the full check/recheck inside the profile load. It is **not** called by: the quest toggle handler (`bindQuestButtons`, app.js:23228 — flips status, reloads the list, nothing else), `clearBattle()` / `offerBattleXpAward()` (24634–24711), `applyLogEffect()` (log XP/gold, 16520+), level-up choice submission, or after an AI DM turn (`maybeAiDmTurn`, app.js:14828, only reloads chat + collection line). The Edge Function contains **zero** references to achievements — no check call after `apply_ai_dm_effect_group` lands XP, quest changes, or level-ups server-side.
- **Impact:** Achievement-worthy play (notably the "Questing" badge, whose source is quests completed, app.js:5227) sits unawarded until someone happens to open their Profile. The in-the-moment pop machinery exists and polls every 3 s, but it can only pop rows a check has already created. Caveat: the bodies of `record_combat_outcome` / `apply_ai_dm_effect_group` are server SQL not in this repo; if either awards internally, this gap narrows to the human quest/log/level-up paths, which are fully visible and definitely unchecked.
- **Size:** S (sprinkle `noteAchievements()` at the existing play-path endpoints; one call in the Edge Function's turn close).

### 3. Every push sender — and the Campaign State publisher — lives outside the product, on one VM, on a clock
- **Systems:** Push notifications, music-start push, badge/level-up/request/seat pushes, Campaign State file publishing ↔ the site itself.
- **Expected:** A table on the live site gets notifications because the site sends them.
- **Actual:** `app.js` only *registers* subscriptions (`push_subscriptions` upsert, app.js:15920). Every sender is a Node script in `~/workspace/dnd-hub-push/` (`send-push.js`, `send-music-push.js`, `send-badge-push.js`, `send-levelup-push.js`, `send-requests-push.js`, `send-seat-push.js`, `send-ai-dm-nudge-push.js`) woken by shell watchers in `~/hooks/scripts/`, all gated to 09:00–21:30 PT (e.g. `dnd-hub-push-watch.sh`, `dnd-hub-badge-watch.sh`). The Phase 3 State publisher is the same shape: `publish-ai-dm-state.js`'s own header says it is *"NOT deployed by the build, and nothing in the build registers its hook."*
- **Impact:** Two-fold. (a) Scale: per the site's own design-for-hundreds-of-tables rule, notifications and State-file freshness are features of this one VM being awake, not of the product — any other host/deployment silently gets subscriptions that never fire. (b) Freshness, next gap.
- **Size:** L (moving senders into Edge Functions / database webhooks is the discord-notify Option-2 pattern, already designed once).

### 4. Home reads the Campaign State *file*, the State tab reads the *database* — they can disagree
- **Systems:** Campaign State (`ai_dm_state` DB vs published `campaign-state-<id>.json`) ↔ Home.
- **Expected:** For an AI DM campaign, every surface shows the DB State, which is the declared source of truth.
- **Actual:** `loadState()` does this correctly (DB via `get_campaign_state` when `ai_dm_enabled`, app.js:16095). But `loadHomeGlance()` (app.js:3997) and the Home campaign cards (app.js:5842) call `fetchCampaignState()` — the file — unconditionally, with no DB path; their fallback is the latest log entry, not the DB State. The file only updates when the external publisher in Gap 3 runs.
- **Impact:** After an AI DM session, the State tab is current while Home's "Where / Situation / Current goal" can be a publisher-cycle (or a VM outage) behind — two different "where we are" answers on two tabs of the same app.
- **Size:** S (route Home through `fetchDbCampaignState()` first for AI DM campaigns, like `loadState`).

### 5. Human DM play is largely invisible to the AI DM: the Campaign Log and NPC "met" never cross over
- **Systems:** Campaign Log (`log_entries`/`log_effects`) and NPCs (`npcs.met`) ↔ AI DM / Campaign State (`ai_dm_state`).
- **Expected:** What a human DM records in the Log — the campaign's canonical record — informs the AI DM's State and turns; NPCs the party met at a human-run table count as met.
- **Actual, log side:** A regular AI DM turn's context (Edge Function, ~line 903 and the Phase 2 context builder ~line 2195) loads framework, State, party sheets, quests, NPCs, battle, rolls, and the `messages` chat — but **not** `log_entries`. Log entries reach the model only inside `p3MaybeConsolidate` (reads the 15 newest, Edge Function:3597), and consolidation only runs *after an AI turn*, at a scene boundary or every 8 AI deltas (Edge Function:1166–1180). A stretch of human-DM play with no AI turns therefore never consolidates at all. (The starter-framework handoff does read the log, Edge Function:4138 — a one-time bridge, not a standing one.) In the other direction the human Log save (`addLogEntry`, app.js:16580) writes entries/effects/locations but touches no State version, even for an AI DM campaign.
- **Actual, NPC side:** `npcs.met` has exactly one writer in the codebase — the Edge Function (`p3ApplyDelta`, Edge Function:3485, flips `met`/`met_where` from `state_delta.npcs_met`). `app.js` contains **no** write of `met` anywhere (human play only ever sets `visited`, and only for Place NPCs, in `addLogEntry`). There is no UI for a human DM to mark an NPC met. Since the State's `npcs_met` data field is rebuilt from `met = true` rows (Edge Function:3115), a campaign played by a human and handed over reports "People met: nobody," however many NPCs the party knows.
- **Impact:** Mixed human/AI tables — the stated normal case — accumulate a record the AI half cannot see, and the handoff/State quietly under-reports the campaign's social history.
- **Size:** M (turn-context log read + a consolidation trigger on human log saves; a met toggle on the NPC card).

### 6. Battle endings are inconsistent, and no human battle ever writes to the Campaign Log
- **Systems:** Battle tracker (`battle_state`/`combatants`) ↔ XP, Campaign Log.
- **Expected:** However a battle ends, its XP is offered once, and the fight lands in the Log the way an AI DM turn's effects do (the AI path's apply RPC returns a `log_entry_id` — human battles have no equivalent).
- **Actual:**
  - `offerBattleXpAward()` is called from exactly one place: `clearBattle()` (app.js:24711). The other battle-ending path — deleting the last combatant (app.js:~24321) — runs write-back, `battleTerminalCheck()`, and `recordCombatOutcome()`, but **never offers XP**.
  - The offer prices only enemies *still in the tracker* at clear time with `hp <= 0` (`offerBattleXpAward`, app.js:24638). An enemy the DM removed mid-fight (the normal cleanup for the dead) is gone from `combatants` and contributes nothing — silently; the "no CR on file" warning only covers enemies still present.
  - `clearBattle()` creates no `log_entries`/`log_effects` row. In the client, `log_entries` is inserted only by the hand-written `addLogEntry` form (app.js:16580). Victory/defeat, rounds, and the XP just awarded exist only in `character_changes` and the transient tracker; if the DM doesn't retype the fight into the Log, the campaign's journal — and everything that reads it (music Auto keywords, State consolidation, the outside-AI path) — never knows it happened.
- **Impact:** XP quietly depends on *how* the DM tidies the tracker, and the Log — the input to at least three other systems — systematically misses the most eventful scenes.
- **Size:** M (shared end-of-battle routine for both paths; remember defeated enemies as they're removed; an optional pre-filled log entry on clear, mirroring the XP prompt's shape).

### 7. Marking a quest Done is a dead end
- **Systems:** Quests ↔ XP/rewards, Campaign Log, achievements, campaign completion, Discord/push.
- **Expected:** Completing a quest pays its reward, records itself, and counts toward finishing the campaign.
- **Actual:** The toggle handler (`bindQuestButtons`, app.js:23223) calls `set_quest_status` and reloads the list. Nothing else. No XP prompt (contrast the battle path, Gap 6), no log entry, no `noteAchievements()` (Gap 2), no notification path. The framework's structured quest data doesn't survive to be paid out anyway: quests are created with title + description only (`create_quest` call sites app.js:13220, 23250), so the Story Creator fields for a quest — giver, goal, completion test, **reward** (app.js:8359, 8791–8793) — have no column and no reader at completion time. Campaign completion is likewise manual-only (the owner presses Mark Complete, which is the one place `noteAchievements` *is* called, app.js:7215); "every quest Done" exists in the code only as a *rating-eligibility* test inside `can_rate_campaign`, never as a completion trigger or even a prompt.
- **Impact:** The single most common "we did the thing" moment in play produces no mechanical consequence anywhere else in the app.
- **Size:** M (a completion flow mirroring `offerBattleXpAward`, plus surfacing all-quests-Done on the campaign card).

### 8. The AI DM's mood reaches the music only if a privileged human device is in the room
- **Systems:** AI DM ↔ music (`music_state`).
- **Expected:** The AI DM returns a mood per turn; the table's music follows it, as it does for a human DM's `[mood:…]` narration.
- **Actual:** The Edge Function never touches `music_state` (zero references). Its mood travels only as a `[mood:…]` tag prefixed onto its `messages` post (`p2PostNarration`, Edge Function:1983). On the client, that tag is honoured by `maybeAutoMoodFromAll()` (app.js:27166) only on a device where `canControlMusic()` is true, no manual mood is standing, and no battle is driving — and only that device calls `setMusicMood()` to write `music_state` for everyone else. This is the pre-121 party_locations pattern in a new place: the server-side actor's signal depends on a particular client happening to be present and authorised.
- **Impact:** An AI DM session played from player devices (or with the DM seat's phone closed) narrates scene changes the music never hears; with a manual mood standing, the AI's mood is dropped by design and nothing says so.
- **Size:** S–M (Edge Function writes the mood to `music_state` on turn close, respecting the same manual-pick rule the client applies).

### 9. AI DM play is invisible to push and Discord by construction
- **Systems:** AI DM (`messages` rows with the `[AI chat]` prefix) ↔ push notifications, Discord board event.
- **Expected:** "The AI DM just replied / the quest just finished" is at least as notifiable as a human board post.
- **Actual:** The push watcher deliberately excludes `[AI chat]` rows (`dnd-hub-push-watch.sh`: *"Board posts only: [AI chat] rows share the messages table but are chat, not board posts"*), and the Discord design's board event uses the same exclusion (`discord-integration-design.md` §2.3). AI DM narration, AI-applied quest completions, and AI-run battle resolutions therefore generate no push and no Discord post under any toggle. (Level-up and badge pushes do exist — but only via the external VM senders of Gap 3.)
- **Impact:** The tables most likely to play asynchronously — AI DM tables — are the ones whose activity no one outside the app ever hears about.
- **Size:** M (a distinct AI-turn event in the senders, not just removing the exclusion — raw chat volume would spam).

### 10. Quest ↔ map link is a name-string match, with no real key
- **Systems:** Quests ↔ maps (`map_markers`).
- **Expected:** A quest points at its destination marker; the gold quest ring follows it.
- **Actual:** The code says it itself (`loadMapView`, app.js:27647): *"There is no quests.marker_id column yet, so a marker counts as a quest destination when its label matches an Active quest title"* (`normName` equality, applied in `renderMapMarkers`, app.js:28386, including chain descendants). The AI DM's party-move matching has the same shape (exact normalised destination name, Edge Function `p121MatchMarker`).
- **Impact:** Rename a quest *or* a marker and the ring silently vanishes; a quest whose destination is worded differently from the place ("Find the miller's daughter" vs marker "Old Mill") can never ring; two same-named places/quests collide. It works today only because nobody has renamed anything yet.
- **Size:** M (`quests.marker_id` + a picker, with the name match kept as the seeding fallback — the same migration the code comment already anticipates).

### 11. Arriving somewhere doesn't reveal it: party movement never lifts fog
- **Systems:** Party locations (`party_locations`) ↔ map fog (`map_cells`).
- **Expected:** When the party's location is recorded at a marker — by a human log entry or by the AI DM — the map around that place is uncovered, the way auto-placement reveals around a settlement it seeds.
- **Actual:** Both location writers perform exactly three writes — `party_locations` insert, `map_markers.visited`, Place-NPC `visited` (human: `addLogEntry`, app.js:16603–16610; AI: `p121WriteLocationRow`, Edge Function:3753, whose comment confirms *"exactly the human save's three writes"*). Neither touches `map_cells`. Fog changes only from the DM's reveal brush (`app.js:28757`), marker creation inside explored ground (28828), and world seeding (9998, 10066).
- **Impact:** The "Party here" banner can sit on a place the players still see under 90% fog, and every arrival costs the DM a manual painting step that the app already knows the destination of.
- **Size:** S (reveal the destination cell — or a small radius — in both writers).

### 12. Even a working Discord would hear about almost nothing that matters
- **Systems:** Discord ↔ level-ups, achievements, quest completions, battle victories, campaign completion, friend/invite activity.
- **Expected:** The channel a group "plans in" hears the headline events.
- **Actual:** The entire Discord event vocabulary in code and design is the four toggles rendered in `loadDiscordSection` (app.js:29270): board, approvals, story, music. No other event type exists anywhere in `app.js` or the design's event table (§2.3 explicitly declines battle/rolls/log). Level-ups and achievements — which do have push senders (Gap 3) — have no Discord counterpart at all.
- **Impact:** Low today (subsumed by Gap 1), but it bounds what fixing Gap 1 delivers: a connected Discord still misses every milestone event.
- **Size:** S per event, once Gap 1's sender exists.

---

## Verified connected (checked, and the path exists)

- **AI DM → party_locations / map visited** (the specimen, fixed): Edge Function `p121ApplyPartyMove` → `p121WriteLocationRow` writes `party_locations` + `map_markers.visited` + Place-NPC `visited`, attached to the turn's own log entry; the client's `loadPartyLocations` renders it. ✔
- **AI DM → Campaign Log + sheets + quests:** `apply_ai_dm_effect_group` (called Edge Function:2449) applies sheet effects and quest effects and returns a `log_entry_id`; the audit view in `app.js` (15274+) reads those changes back, including undo limits. ✔ (RPC body is server SQL, not in repo.)
- **AI DM → Campaign State:** every resolved turn runs `p3ApplyDelta` (new version, NPC met flips, scene archive) and boundary consolidation `p3MaybeConsolidate`; DM-seat edit/history/restore via `update_campaign_state` / `get_campaign_state_history` / `restore_campaign_state` (app.js:16212–16279). ✔
- **Campaign State file → readers besides the tab:** Home glance and Home campaign cards (Gap 4 — connected, just to the stale source), the Edge Function's handoff seeding (`p3FetchStateFile`, Edge Function:4035), and the outside-AI front door (`llms.txt` / `ai-guide.txt`). ✔
- **Battle → music:** `battleDrivesMood()` flips the shared mood to combat while a battle is undecided and restores the pre-fight/manual mood when it is decided or cleared (app.js:24032–24065), including for AI-run battles, since the client observes the same `battle_state`. ✔
- **Battle → achievements (event layer):** both ending paths call `recordCombatOutcome()` (+ `recordHealAttribution()`), and `battleTerminalCheck()` fires the once-per-battle Victory/Defeat animation via `fire_battle_terminal_once`. The *awarding* step is Gap 2; the event reporting itself is wired. ✔
- **Battle → character sheets:** HP write-back with conflict protection (`writeBackBattle`), and tracker heals feed heal attribution. ✔
- **Human Log → almost everything downstream:** `addLogEntry` applies `log_effects` through `award_xp`/`apply_character_change`, writes `party_locations` + visited mirrors, and its entries feed music Auto (`maybeAutoMoodFromAll` reads board + AI-chat narration, mood tags first) and the DM screen's quest/latest-log view. The Log is the best-connected writer in the app — which is why Gap 6 (battles bypassing it) matters. ✔
- **Log/quest data → AI DM prompt:** the *outside*-AI / DM-assistant prompt (`dmAiChatPrompt`, app.js:3768) and the Phase 1/2/3 turn contexts all include active quests; the DM screen renders quest state from the same rows. ✔
- **Quests → ratings:** `can_rate_campaign` treats "every quest Done" as a campaign-ended signal for rating eligibility (app.js:6843ff). Connected — but only for ratings (see Gap 7). ✔
- **Friends/invites → in-app notifications:** the notifications panel reads live `friend_requests` and campaign invites with accept/decline (app.js:6087ff), and accepting a friend fires `noteAchievements()`. Push for requests exists via the external requests watcher (Gap 3's caveat). ✔
- **Music → background art:** the shared mood drives the page background (`applyBackground`, app.js:16868), and music start/track/vote-skip sync across devices through `music_state` rows including the dedicated skip-vote row. ✔
- **Character changes → everyone:** `character_changes` drives the damage/heal/down/level-up animations via Realtime plus a 3 s poll fallback (`pollCharacterChanges`), whoever caused the change — human, log, battle, or AI DM. This is the one event bus that all four writers already share. ✔
