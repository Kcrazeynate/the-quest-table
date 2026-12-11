# Game record "Stats" tab — build report

**Status: built, checked, and rehearsed. NOT shipped.** Nathan approved the design on 2026-12-11 ("Build the Stats tab as proposed"). This job stopped at the rehearsal gate on purpose: a production music flip (v437) is mid-flight on the same files, and launches go through one gate at a time. Everything below is staged in this folder, ready to port the moment Nathan says go.

**What it does, in plain words:** the Game record on a player's profile had a "Highest levels" tab that just listed the player's characters sorted by level — the same roster the Characters tab already shows. That tab is now a **Stats** tab: a grid of eleven tiles, one lifetime number each. The "Completed campaigns" tab is renamed **Completed stories** to match how the site talks now. Characters and Achievements tabs are untouched.

---

## The eleven stats, and where each number comes from

Every number is computed server-side by the existing `get_profile_scorecard` function (extended, see below), so the tile and the matching achievement badge always read the same source. The stats are the same no matter who views the profile — verified on the clone (a stranger sees identical numbers).

| Tile | Source |
|---|---|
| Highest level reached (+ top character's name under it) | The player's own character rows (not dismissed, not NPC rows), highest `level`; ties broken by name A–Z. The name shown is that one top character only — never a list. |
| Characters created | Count of those same character rows, **all statuses** (pending counts — see note 1). |
| Classes played | Distinct **base** classes across the player's `character_created` achievement events, subclass suffix stripped with the exact expression from the 2026-12-11 "Character for Every Occasion" fix, so the tile and that badge can never disagree. |
| Stories completed | The exact formula the live Storyteller badge uses (`check_achievements` in `migrations/profile-friends.sql`): distinct finished campaigns with at least 2 members where the player sat as member or player. |
| Stories published | Count of the player's `stories` rows with `shared = true` — the exact Mission Board rule (the board's list filters only on `shared`). |
| Stories DM'd | Same formula as the Story Master badge: finished campaigns the player owns or DM'd at the table, with the 2-member gate. |
| Stories hosted | Same formula as the Host with the Most badge: finished campaigns the player owns or DM'd — no member-count gate (hosting counts even solo). |
| Quests completed | Count of `quest_done` achievement events (the Questing badge's source). |
| Friends | Count of the player's `friendships` rows (friendships are stored in both directions, so this is the friend count). |
| Lifetime gold earned | Sum of `amount` over `gold_gained` events — the Treasure Hunter badge's aggregate, using the same safe-integer helper. |
| Lifetime HP healed | Sum of `hp_healed` over `heal` events marked healed-other + attributed — the Healing Hands badge's aggregate, verbatim (others only, effective HP). |

**Nothing was dropped.** All eleven approved stats turned out to be honestly computable from data that exists.

Three judgement calls, all flagged rather than hidden:

1. **Characters created counts pending characters.** Rick's Bram is still `pending` on production (Rick created him; Nathan never approved the seat). An approved-only count would show Rick "0 characters created" while his own profile lists Bram — dishonest. The pool is the same one the scorecard already uses for its public character list (the existing `highest_level` field already counts pending the same way). Nathan's expected truths check out under this pool: 4 characters, highest level 5 via Borg Wolfmaw, 4 classes played, 1 story completed.
2. **"Stories published" counts shared story rows, not publish events.** The `story_published` event count would overcount (Nathan has 6 publish events but 7 story rows, 6 of them shared; Rick has 2 rows of the same story, 1 shared). The tile means "your stories listed on the Mission Board", so it counts what the board actually lists.
3. **Stories DM'd / Hosted read the table's *current* seats, because that is what the badges themselves read.** Angela holds the DM'd and Hosted badges (she earned them while she DMed the couples table), but Nathan took the DM seat back on Dec 10, so her tiles read 0 today while her badges stay — badges are permanent once earned; the tiles are current-state counts, computed exactly the way `check_achievements` computes them right now. There is no completion-time record of who DMed Frozen Sick (it finished Dec 5, before event tracking), so no more accurate source exists. If Nathan wants the tiles to mean "ever DM'd", that needs a different data source and a new decision — not smuggled into this build.

One general caveat, same as the badges themselves: the event-based numbers (classes, quests, gold, HP healed) only cover what the achievement system has tracked since it went live. Nathan's lifetime gold reads 0 even though Milo holds 414 GP — that gold predates gold tracking or arrived by untracked paths. Frozen Sick's quests likewise aren't in anyone's quest count (Nathan and Angela each show 1, from Gnomengarde). The tiles show what the system honestly recorded, nothing back-filled.

## The SQL change

`scorecard-stats.sql` (in this folder) replaces `get_profile_scorecard` with the live function **verbatim plus one added `'stats'` key** in its output. The base is `migrations/scorecard-public-characters.sql` (2026-12-05) — I verified the clone's live function body is identical to that file before building on it. (An older draft, `migrations/scorecard-friends.sql`, was never run anywhere; it was not used.) The file keeps the original revoke/grant lines and ends with an assertion block that fails loudly if anon or PUBLIC can execute the function.

Nothing else in the database changes. No new tables, no new columns, no policy changes. The function stays `security definer`, authenticated-only, exactly as today.

## Clone rehearsal results (project yenjnwgshqattyxbsnra)

- **Independent hand-count first:** before touching the function, I counted every stat for the three real accounts with separate SQL written straight from the live tables. Separately, I hand-counted the same stats on **production** from read-only REST reads. The two agree everywhere the clone's snapshot matches production (the clone is an older snapshot: Sylvie is level 2 there vs 3 live, Nathan has 1 shared story there vs 6 live — those differences are the snapshot's age, not errors).
- **Fixtures:** three synthetic users (F1/F2/F3) built to exercise every edge: a dismissed level-9 character and an NPC level-9 row that must NOT win highest level, a pending character that must count, subclass-suffixed class events that must collapse, a class-less event, a DM who isn't a campaign member, a solo completed campaign (counts for Hosted, not for Completed/DM'd), an unfinished campaign (counts nowhere), a self-heal and an unattributed heal that must NOT count, and a gold event with no amount.
- **10 test cases, all pass:** F1 as self, F1 as a stranger (identical stats — viewer-independence), F2 as F1, F2 as self, F3 as self, Nathan as self, Nathan viewed by Angela, Angela as self, Angela viewed by Rick, Rick as self. Every stats object matched the hand-counted expectation exactly.
- **No regressions:** for all three real accounts, the full scorecard output before vs after the migration is byte-identical except the added `stats` key. The function-definition diff is +95 lines (the stats block) and −1 line (a comma). Grants re-verified after applying: anon cannot execute, authenticated can.
- Fixtures were cleaned off the clone afterwards (verified zero rows left). The extended function remains on the clone as the rehearsed ship candidate.

Expected values on **production** after the SQL runs there (hand-counted from production data during this build, for the ship-time post-check):

| Stat | Nathan | Angela | Rick |
|---|---|---|---|
| Highest level / top character | 5 / Borg Wolfmaw | 3 / Sylvara Dawnmere | 1 / Bram Ironwood |
| Characters created | 4 | 1 | 1 |
| Classes played | 4 | 1 | 1 |
| Stories completed | 1 | 1 | 0 |
| Stories published | 6 | 0 | 1 |
| Stories DM'd | 1 | 0 | 0 |
| Stories hosted | 1 | 0 | 0 |
| Quests completed | 1 | 1 | 0 |
| Friends | 1 | 1 | 0 |
| Lifetime gold earned | 0 | 9 | 0 |
| Lifetime HP healed | 0 | 0 | 0 |

## App changes and harness results

`stats-tab.patch` (in this folder) applies cleanly to the current v437 tree — verified by round-trip: applied to a pristine copy, it reproduces the staged `work/` files byte-for-byte. It touches exactly three files:

- **index.html** (4 lines): "Completed campaigns" tab → "Completed stories"; "Highest levels" tab → "Stats" (`data-scorecard-tab="stats"`); panel ids `scorecard-panel-levels`/`scorecard-levels` → `scorecard-panel-stats`/`scorecard-stats`. Tab switching is generic (id-based), so no handler changes were needed; the tab strip keeps the locked switch behaviour — selected tab gold.
- **app.js** (+36/−15): `renderScorecardLevels` replaced by `renderScorecardStats`, which renders the eleven tiles from `scorecardData.stats` and shows an honest "Stats are not available yet." placeholder if the field is ever missing (e.g. app shipped before the SQL). The two panel-name lists switch `"levels"` → `"stats"`; the Completed panel's empty text becomes "No completed stories yet."
- **styles.css** (+52): `.stat-grid` / `.stat-tile` / `.stat-value` / `.stat-label` / `.stat-sub`, mirroring the existing card language (dark: #342f27 on #57503f border; light: #fffdf6 on #e3d6b8; value in gold #d9a441), same 118px auto-fill grid as the Achievements tab.

`node --check app.js` passes. **Harness (`harness.js`): 36/36 pass.** It pulls the real `renderScorecardStats` out of the patched app.js and renders it against the actual stats objects the clone RPC returned for Nathan, Angela, Rick, F1, and F2 — asserting all eleven tile values, labels, and order for each account; that the highest-level tile names only the top character (Nathan's HTML contains no other character's name); the empty-state "-" for a player with no characters; the missing-stats placeholder; and the static wiring in both files.

**Visual check:** headless Chromium at phone width (390px) rendered the tiles from the real styles.css in both themes — 11 tiles, 2 columns, no overflow; dark tiles #342f27/#57503f with gold values, light tiles #fffdf6/#e3d6b8. Screenshots: `shot-dark.png`, `shot-light.png` in this folder. As always, the clone can't replicate Nathan's phone — final look and tap feel end with his device check after shipping.

One thing deliberately left alone: the rows inside the Completed stories list still say "Campaign" in their small print (e.g. "Campaign - Finished Dec 5, 2026") — that's the campaign record's own wording inside the list, pre-existing, and outside the approved rename, which was the tab. Easy follow-up if Nathan wants it changed too.

## What the production ship needs (when Nathan says go)

1. Run `scorecard-stats.sql` once on production (Supabase SQL editor or the connector). Order doesn't matter: the app degrades gracefully without it, and the SQL is invisible without the app.
2. Port the three patched files (`work/app.js`, `work/index.html`, `work/styles.css`) into `~/workspace/dnd-hub` — or apply `stats-tab.patch`. **Do not overwrite blindly if the music flip or anything else landed after v437** — the patch is small; apply it onto whatever the tree is at ship time.
3. Bump the version at ship time in the usual places (app.js `?v=` in index.html, version log) — this build deliberately did not touch the version number or `version-log.md`.
4. Deploy via `upload_hub.py` as usual, then post-check: call `get_profile_scorecard` for the three accounts and compare against the production table above; open each profile's Stats tab on desktop and phone.

## Files in this folder

- `REPORT.md` — this report
- `scorecard-stats.sql` — the rehearsed SQL (production run = this file, unchanged)
- `stats-tab.patch` — the exact app diff vs the v437 tree
- `work/` — the three patched files, ready to copy
- `pristine/` — untouched v437 copies the patch was diffed against
- `harness.js`, `shots.js`, `fixture-dark.html`, `fixture-light.html`, `shot-dark.png`, `shot-light.png` — verification artifacts
- `fixtures/` — `fixture.sql` (synthetic users), `test_cases.sql` + `test_results.json` (the 10-case battery and its captured output), `before_*.json` / `after_*.json` (real-account scorecards around the migration), `cleanup.sql` (already run on the clone)
