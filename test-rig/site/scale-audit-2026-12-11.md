# The Quest Table — Whole-Site Scale Audit

**Date:** 2026-12-11 (~00:06 PT directive from Nathan)
**Scope:** Read-only audit. Nothing was built or changed.
**Question:** The site was built for 2 real players. What breaks, degrades, or holds when there are hundreds of players and tables?

## Method and baseline

Inspected the live systems directly: `app.js` / `index.html` in `~/workspace/dnd-hub/`, the migration corpus, the `gemini-ai` Edge Function source, the push senders and watchers in `~/workspace/dnd-hub-push/` and `~/hooks/scripts/`, the upload script `~/workspace/upload_hub.py`, and the published GitHub tree via the GitHub API. Provider limits were checked against Supabase and GitHub documentation during the audit; anything that could not be verified is flagged **UNVERIFIED** rather than guessed.

Production baseline at audit time (counts only, via the Supabase service connector):

| Table | Rows |
|---|---|
| parties (tables) | 4 |
| campaigns | 5 |
| profiles | 3 |
| characters | 6 |
| messages | 178 |
| user_achievements | 22 |
| achievement_events | 35 |
| push_subscriptions | 3 |
| music_state | 7 |
| map_cells | 235 |

Everything below is measured against that near-zero baseline. The systems were never designed to be load-tested, and it shows in specific, fixable places — not everywhere. Several core patterns (per-campaign Realtime filters, indexed watermark polls, per-user achievement evaluation) are genuinely sound.

**Unverified items (need a dashboard/config check before anyone acts on the numbers):**

1. **Current Supabase plan.** No read-only route to it was available from here. Realtime ceilings differ sharply by plan (Free: 200 concurrent connections, 100 messages/sec; Pro/Team: 10,000 connections, 2,500 messages/sec — Supabase Realtime docs). Which ceiling applies to this project is unknown.
2. **Whether custom SMTP is configured for Supabase Auth.** See BREAKS #1 — the observed evidence matches the built-in provider's documented behaviour, but the dashboard setting itself was not visible from here.
3. **PostgREST `max-rows` setting.** Supabase's default caps any single REST response at 1,000 rows. Whether this project changed it was not verified. See BREAKS #4.
4. **Exact Gemini quotas for `gemini-3.5-flash-lite`** on the tier a typical host would hold. Third-party mirrors disagreed; not quoted. The structural point (quotas are per Google Cloud project, i.e. per host key) is from Google's own rate-limit documentation.

---

# BREAKS — will fail, ranked by what breaks first

## B1. Auth email: sign-ups and password resets ride on Supabase's built-in mailer (breaks at ~2 emails/hour, project-wide — already observed)

- **Evidence:** The app uses Supabase Auth email/password (`app.js` `tryAuth` ~2123: `signUp`, `signInWithPassword`; recovery at ~2257–2387: `resetPasswordForEmail` → link → `updateUser`). There is no email-code (`signInWithOtp`) path anywhere in `app.js` or `index.html`.
- **Provider limit (verified, Supabase Auth SMTP docs):** the built-in email provider is a test service — **2 messages per hour for the whole project, on every plan**, deliverable only to project-team addresses, no SLA. Custom SMTP raises this (30/hour default, adjustable). Upgrading the Supabase plan does **not** raise the built-in limit.
- **Already bitten:** Rick's password-reset email never arrived (2026-12-03) and the account has been pinned since. That is exactly the built-in provider's failure shape. If custom SMTP is in fact configured, this finding drops to "verify and move on" — but nobody has verified it, and the symptom says otherwise.
- **Scale point:** breaks at the **third auth email in any hour** — i.e. effectively at the first handful of public sign-ups, long before "hundreds of players."
- **Remedy direction:** Configure custom SMTP for the project and raise the auth email rate limit; add the email-code sign-in option already identified as the long-term fix for Rick's account.

## B2. GitHub Pages published site is already over the 1 GB size limit (breaks now; next asset growth risks failed publishes)

- **Evidence (verified via GitHub API, 2026-12-11):** the published tree of `Kcrazeynate/the-quest-table` totals **1,084,286,244 bytes (1.084 GB)** across 1,354 files. `assets/` alone is **1,015,002,913 bytes (1.015 GB)** across 396 files. `assets/music/` is **822,118,554 bytes across 128 MP3s** (average ~6.4 MB; largest single track 11.4 MB). The repository itself reports **1,180,297 KB (~1.18 GB)**.
- **Provider limits (verified, GitHub Pages docs):** published sites may be no larger than **1 GB**; source repos have a recommended limit of **1 GB**; soft bandwidth limit **100 GB/month**; deployments time out after 10 minutes.
- **Scale point:** **already crossed** on size, with zero headroom. Every new music track, portrait set, or map pushes it further past the line, and Pages' repeated build failures on 2026-12-10 show the pipeline is already fragile at this weight.
- **Remedy direction:** Move music (822 MB, the bulk of the overage) off Pages to object storage/CDN hosting and stream from there; Pages keeps the app and light images.

## B3. Client polling: every open client hammers the database ~1.5 times per second, forever (degrades from ~100 clients, breaks in the low hundreds)

- **Evidence:** `app.js` init starts two unconditional interval groups (they run whether or not Realtime is healthy — they are additive, not a fallback):
  - Every **3 s**: `pollDmEvents()`, `pollCharacterChanges()`, `pollMyAchievements()`, `pollBattleState()` (paused only when the tab is hidden).
  - Every **15 s**: `loadMessages()`, `loadAiChat()`, `refreshRollsList()`, `musicResyncTick()`.
  - `visibilitychange` / window `focus` immediately re-fire all four 3-second polls, so a room full of players tabbing back in sync produces bursts.
- **The math** (one database request per poll function, minimum):

  | Visible clients | 3 s group | 15 s group | Total |
  |---|---|---|---|
  | 100 | ~133 req/s (8,000/min) | ~20 req/s | **~153 req/s (~9,200/min)** |
  | 500 | ~667 req/s (40,000/min) | ~100 req/s | **~767 req/s (~46,000/min)** |
  | 1,000 | ~1,333 req/s (80,000/min) | ~200 req/s | **~1,533 req/s (~92,000/min, ~5.5M/hour)** |

- **Cascade multiplier:** these are not cheap no-ops when something changed. A single new `character_changes` row makes every affected client run full `loadCharacters()` + `loadHomeParty()` + `refreshDmScreen()`; a battle-state change triggers a full combatant reload. During an active battle — exactly when the most clients are watching — each change multiplies into several full reloads per client.
- **Scale point:** the individual queries are indexed and tiny (see FINE), so this is a volume problem, not a query-shape problem. It degrades from roughly **100 simultaneous visible clients** and becomes the dominant database load — crowding out real work — in the **300–500** range, well before the per-query cost matters.
- **Remedy direction:** Retire the 3-second polls in favour of the already-working filtered Realtime channel; keep a slow (60 s+) poll as fallback only when Realtime reports disconnected.

## B4. Board and AI Chat load their entire history, unpaginated, every 15 seconds (breaks per-campaign at ~1,000 messages; payload growth makes it worse before that)

- **Evidence:** `loadMessages()` (`app.js` ~12969): `select("*")`, one campaign, `created_at` descending, **no limit, no range** — then re-renders the whole list. `loadAiChat()` (~13157) is the same, ascending. `loadLogEntries()` likewise fetches all `log_entries` and `log_effects` for the campaign (not on the 15 s loop, but on every log view).
- **The cap problem:** if the project keeps PostgREST's default `max-rows` of 1,000 (**UNVERIFIED**, see header), the failure is silent and asymmetric: the board (descending) quietly loses everything older than the newest 1,000 posts, and **AI Chat (ascending) freezes at the first 1,000 rows — new chat messages simply never appear.** Current total across all campaigns is 178 messages, so this has never been exercised.
- **Even without the cap:** a busy table produces hundreds of posts per session. At 5,000 posts, every member's client downloads and re-renders the full history every 15 seconds — megabytes per poll per client, on phones, during play.
- **Scale point:** first busy campaign at **~1,000 messages** (cap) or a few thousand (payload/render cost). This is a per-campaign break, so it arrives with the first long-lived table, not with total user count.
- **Remedy direction:** Paginate both loads (latest N with load-older), and confirm the project's PostgREST `max-rows` setting either way.

## B5. Push pipeline: one VM, global scans, serial delivery, 5-minute cadence (breaks at a few hundred tables / a few thousand subscriptions)

- **Evidence:** `~/workspace/dnd-hub-push/push-common.js` + five senders; hooks in `~/hooks/scripts/`.
  - `resolveWatchedCampaigns()` — run by senders on every run — reads **all parties with an active campaign, all campaigns, and all enabled subscriptions**.
  - Board sender (`send-push.js`) then loads **all subscriptions, all party members, all profiles**, and queries new posts **per watched campaign**. Seat sender fetches **all seated characters, all characters, all party members, all parties, all subscriptions, all profiles**. Requests sender fetches **all friend requests and all campaign invites, no limit**. Badge sender fetches **all `user_achievements`, no limit**.
  - Every `sbGet` spawns a **fresh Python process** running the Supabase connector (60 s timeout) — each query pays full process startup.
  - Deliveries are **sequential**, subscription by subscription.
  - All state is **local JSON files on this one VM** (`watermark.json`, `seat-state.json`, `requests-state.json`, `badge-state.json`). No locking, no second writer possible, no failover: VM down = no pushes, anywhere.
  - The watcher hooks **duplicate the senders' state-diff work** in bash just to decide whether to wake, looping over IDs with repeated `jq` invocations (seat/request watchers) — shell work that grows quadratically-ish with row counts.
- **The math:** the board watcher alone issues one latest-post query **per watched campaign every 5 minutes** (500 tables → 500 queries/poll, before the sender repeats the global resolution and per-campaign work). The music hook queries `music_state` **once per active campaign every 60 seconds** (500 tables → ~8.3 queries/sec, forever, even when nobody is playing). Serial delivery at an estimated 150–300 ms per web-push send means ~1,000 subscriptions ≈ 2.5–5 minutes and **~5,000 subscriptions ≈ 12–25 minutes — longer than the 5-minute cadence**, so runs overlap, duplicate, or fall behind (delivery timings are estimates; the serial structure is not).
- **Scale point:** senders get slow in the **~100-table** range; the cadence collapses in the **~300–500 table / few-thousand subscription** range. The single-VM, single-state-file design is a hard ceiling regardless of tuning.
- **Remedy direction:** Move push to a database-fired sender (webhook/queue → Edge Function) that fans out per affected user from the changed row, retiring the global-scan watchers and local state files.

## B6. AI front door still assumes exactly one table (breaks functionally at table #2 that wants an AI)

- **Evidence:**
  - `llms.txt` hardcodes links to the Nathan & Angela table's campaigns (Dragon of Icespire Peak `be05183e…`, Frozen Sick `a752cf4c…`) and states the plain `campaign-state.json` "always mirrors **the** table's active campaign" — with hundreds of tables there is no "the" table. It closes with "The Nathan & Angela table is playing Dragon of Icespire Peak."
  - `ai-guide.txt` (and the in-app guide, `index.html` ~615) carries **campaign canon for one campaign** (Ferol/Dain, the anti-invention list) and that table's current story — global guide files are the wrong home for per-campaign facts, and they go stale (they already have once: the level-2 Milo claim the cold-start test caught).
  - `campaign-state.json` itself is a **single global mirror**; the per-campaign files exist but are undiscoverable except through the hardcoded `llms.txt` links. **No `index.json` exists** — the discovery layer in `state-file-upgrade-design.md` is specced, not built.
  - The state file still lacks the structured fields the upgrade spec calls for: no `quests`, no `npcs_met` (both verified absent), party entries without `class` / `played_by`, and `key_facts` (42 entries) mixes current and superseded facts.
  - **Privacy flips at scale:** state and archive files are readable **with no sign-in** (stated proudly in `llms.txt`). For one friendly table that's a feature; as a platform pattern it publishes every table's party, location, and open threads to anyone who can guess or enumerate a campaign UUID.
  - `app.js` still carries one-table scaffolding: a hardcoded `COUPLES_CAMPAIGN_ID` (`a752cf4c…`, line 29) with special paths — the "Join Nathan & Angela" bootstrap button (shown only for that campaign's join link), couples-only roller names (~21589), and couples-campaign branches at lines 340, 5963, 15422, 21637.
- **Scale point:** **table #2.** The second table with an AI of its own gets the wrong front door, the wrong canon, and no discoverable state file.
- **Remedy direction:** Ship the specced `index.json` discovery file plus per-table/per-campaign state as the only front door; strip all campaign canon and current-story content out of the global guide and `llms.txt`.

## B7. The shared host-key AI model is documented but not actually implemented in the Edge Function (breaks for the first table whose players rely on the host's key)

- **Evidence:** `supabase/functions/gemini-ai/index.ts`. The header comment and the guide promise that campaign calls run on the **host's** key for everyone at the table. The code does something else:
  - The connection row is always the **caller's own**: `.eq("owner_id", user.id)` (~line 209).
  - When `campaign_id` is supplied, the function checks the caller is a campaign member (~322) — and then still uses **the caller's** key and logs usage against **the caller**. No host resolution exists anywhere in the function.
  - The app's two `generate` call sites (`app.js` ~3430, ~12459) don't pass `campaign_id` at all, so today the function is purely a personal-key path (Story Creator drafting) wearing host-key documentation.
  - Consequence as written: a player with no key of their own gets "No AI key is saved on your account" — the exact outcome the host-covers-the-table model exists to prevent.
- **Secondary flaw in the same function:** every `generate` call runs a **global** prune — `delete from ai_usage_log where created_at < now() - 2 days` with **no owner filter and no index on `created_at`** (~393–399). Every AI call by anyone triggers a full-table scan/delete against everyone's rows; under concurrent load this is a lock-contention generator inside the request path.
- **Scale point:** the host-key gap breaks at the **first non-host player** who tries to use campaign AI through this path; the prune degrades with total platform AI volume, not per-table volume.
- **Remedy direction:** Resolve the campaign's host connection server-side for campaign calls (key, cap, and usage all charged to the host, as documented), and scope the usage-log prune by owner or move it to a scheduled job.

## B8. Operations are one person, one VM, and hand-run SQL (breaks organisationally, not technically)

- **Evidence:**
  - Schema changes run **by hand in the Supabase SQL editor** — the Supabase connector doc states this outright ("Schema changes still run in the Supabase SQL editor"), and the recent table-rename migration followed exactly that path (Nathan ran the production SQL himself, 2026-12-10 23:01 PT). Every migration is a manual, unreviewed-by-CI paste with a human as the deploy pipeline.
  - The `admins` table "only the service key or a future admin UI manages it" (`migrations/phase1-step3-flip-part3.sql` ~365) — there is no admin UI. Adding an admin, fixing an account, revoking a bad award (cf. the pending Character for Every Occasion revocation) all mean SQL or service-key work by hand.
  - Rick's account has been unrecoverable since 2026-12-03 through the self-serve flow alone (see B1) — there is no support path between "user fixes it by email" and "someone with the service key fixes it in the database."
  - The entire push system, all watcher hooks, and the scene-end state writer run on **this one VM** under one person's care.
- **Scale point:** not a number of users — it's the **first week of real support load**. A few hundred users generate password, account, and data-fix requests at a rate a hand-SQL process cannot serve and should not have to.
- **Remedy direction:** A minimal admin/support surface (account lookup, password-reset assist, award revoke, admin management) plus a scripted, rehearsed migration path — the clone-rehearsal habit already exists; the hand-paste step is the part to retire.

---

# DEGRADES — gets slow, costly, or fragile as scale grows

## D1. Mission Board resolves the whole catalogue in the browser

- `loadBoardData()` (`app.js` ~5944) fetches **all campaigns** visible through RLS with no limit, then — for a signed-in user — **all `campaign_ratings`, all `starter_ratings`, all `campaign_players`, and all `profiles`**, aggregating ratings and player counts client-side.
- Fine at 5 campaigns. At hundreds of public campaigns and thousands of ratings/profiles, every board visit downloads and crunches the entire catalogue on a phone. Degrades from ~100 campaigns; remedy direction: server-side aggregation (a board view/RPC returning pre-counted rows) with paging.

## D2. Achievement evaluator rescans a user's history on every event — O(history²) over a prolific user's life

- `evaluate_achievements(p_event_id)` (wave-1 migration; healing replacement) loops the active definitions for the event's type, and `count_events` / `count_distinct` / `sum_payload` rules **rescan all prior `achievement_events`** for that user and type each time. The `(user_id, event_type, created_at)` index keeps each scan per-user rather than global, and `first_event` still counts all matching history when it only needs existence.
- A user with 10,000 heal events pays a 10,000-row scan on every subsequent heal; lifetime cost grows quadratically per event type. `recheck_achievements` replays events and multiplies the same scans. Degrades per prolific user, not per platform — the busiest players hit it first. Remedy direction: maintain running counters per (user, event_type) updated incrementally instead of rescanning history per event.

## D3. Realtime handlers reload whole datasets per event — reload storms inside a busy table

- The `hub-live` channel's subscriptions are correctly campaign-filtered (see FINE), but handlers respond to a single changed row by reloading everything: any `map_cells` change → full `loadMapView()`; any `combatants` change → `loadCombatants()` + `loadCharacters()` + `loadHomeParty()`; any `characters` change → two full loads.
- During token-dragging on an area map or a fast battle, one table's clients can be issued dozens of full reloads per minute. Cross-table impact is nil (filters), but the busiest table's own experience — and its share of database load — degrades exactly at peak excitement. Remedy direction: apply the changed row from the payload for the hot tables (map cells, combatants) and reserve full reloads for rare events.

## D4. Version-update checker: a no-store fetch of the whole page from every client, every 4 minutes

- `app.js` version check: first run 20 s after boot, then every **4 minutes**, plus on visibility/focus (60 s minimum gap). It fetches `index.html?_vcheck=<timestamp>` with `cache: "no-store"` and compares the served `app.js?v=` to the running build.
- 1,000 concurrent clients ≈ 4.2 fetches/sec of a 136 KB page (~32 KB gzipped) — modest bandwidth, but it is pure overhead that scales linearly with connected clients, focus events can synchronise it into bursts, and it counts against the same 100 GB/month Pages budget as everything else. The behaviour itself (notice, never auto-reload) is right for mid-session play. Remedy direction: check a tiny version file instead of the full HTML, on a longer interval.

## D5. Music streaming against the 100 GB/month Pages bandwidth budget

- 128 self-hosted MP3s, ~6.4 MB average. The 100 GB soft monthly budget buys roughly **15,000 average track plays** before anything else (app files, images, version checks) is counted.
- Scenario: 500 players × 10 sessions/month × 10 track plays ≈ 50,000 plays ≈ **320 GB uncached**. Browser caching cuts repeat plays on the same device substantially, so the real figure lands lower — but a popular table's looping playlists make music the dominant bandwidth consumer by an order of magnitude, and the soft limit is exactly the kind that gets enforced after a warning nobody is watching for. Same remedy as B2: stream music from object storage/CDN, not Pages.

## D6. Deploy pipeline: one commit per file, one writer, no lock (already collided)

- `upload_hub.py` walks the local tree and PUTs each changed file through the GitHub Contents API — **one commit per file** — after a per-file GET to compare blob SHAs. There is no locking and no coordination between concurrent build agents; version numbers in `index.html` are bumped by hand in the same files everyone edits.
- Observed 2026-12-10: concurrent builds racing on the same tree (version numbers overtaking each other), repeated Pages build failures requiring Nathan-approved "shake-loose" commits, against Pages' soft limit of **10 builds/hour**. Each upload run of N changed files creates N commits and a build queue the platform was never sized for.
- At one developer this is friction; with any second contributor or automated build it becomes lost updates. Remedy direction: single-commit deploys (one tree, one commit per release) through a scripted pipeline with an exclusive lock.

## D7. Hook menagerie: two watchers watch a finished campaign; the state writer serves exactly one party

- `dnd-hub-battle-update.sh` (120 s) and `dnd-hub-auto-map.sh` (120 s) still hardcode the **completed** Frozen Sick campaign (`a752cf4c…`). They run forever, check a dead campaign, and can never serve any other table. The auto-map trial is spent; the battle hook's campaign ended 2026-12-05.
- `dnd-hub-scene-end.sh` (300 s) — the hook that compiles scenes and writes Campaign State — resolves the active campaign live **but only for one hardcoded party** (Nathan & Angela, `a84ec9c9…`). Every other table gets no state compilation at all (this is the operational twin of B6).
- `dnd-hub-ai-chat.sh` is **disabled** and, as written, fetches only the single latest AI-chat message across all campaigns — simultaneous chats at multiple tables and any backlog are outside its shape.
- `dnd-hub-music-start.sh` resolves live (good) but pays one `music_state` query per active campaign per minute (see B5).
- Cost per run today is trivial; the degradation is in **coverage and correctness**, plus a growing pile of per-campaign scripts someone must remember to hand-edit. Remedy direction: one generic, party-parameterised state/battle worker driven by the parties table, or retire the dead two outright.

## D8. RLS breadth note: achievements are readable by every signed-in user

- In `migrations/profile-friends.sql`, the `user_achievements` read policy is `auth.uid() is not null` — any signed-in account can read **all** users' achievement rows through the API, even though the app only ever displays its own (plus public profile badges by design). Not a performance problem; a privacy posture that was invisible at 3 users and is a real exposure at hundreds. Remedy direction: scope the policy to own rows plus the specific public-profile read path.

## D9. One 1.4 MB `app.js` for everything

- Initial load: `index.html` 136 KB, `app.js` **1,425,648 bytes (~385 KB gzip)**, `styles.css` 220 KB, plus `dice3d.js`, `music-player.js`, and the Supabase CDN script — roughly **1.94 MB raw / ~511 KB gzip** before images or music. There is no code splitting: the Story Creator, map tooling, and every tab ship to every phone on first load, and the `?v=` cache-buster means **every release re-downloads the whole bundle for every client**.
- Survivable on good connections; a real tax on the rural/mobile connections players actually have, multiplied by release frequency (dozens of versions on busy weeks). Remedy direction: split rarely-used surfaces (Story Creator, admin-ish tools) into lazily loaded chunks.

## D10. Gemini quotas are per host — by design, but the free tier will bite individual tables

- The Edge Function centralises the app-side rules well: per-caller burst limit of **30 calls/minute** enforced insert-then-count (concurrency-safe), daily cap from the owner's `ai_connections.daily_cap` (default 500), 100,000-char prompt cap, Gemini 429 never retried, 503 retried once. Platform-side, 200 hosts calling at once is 200 separate Google Cloud projects' quotas, not one shared pool — so there is no platform-wide Gemini cliff. The cliff is **per table**: a host on a free-tier key shares that project's quota across their whole table's drafting, and the exact limits for `gemini-3.5-flash-lite` by tier are **UNVERIFIED** (see header).
- Two smaller notes: the daily cap is a **rolling 24 hours**, not a calendar day (fine, but not what "Today's AI limit" wording implies), and if `daily_cap` is missing or non-positive the code enforces **no cap at all** — deliberate per the code comments, worth Nathan knowing it's a fail-open.
- The paid-host gate remains **open by design** (`PAID_CHECK_OPEN = true`) until subscriptions exist — correct for today, but it is a flag someone must remember to close, and nothing will remind them. Remedy direction: surface both (cap-missing = fail-open, paid check open) on an admin/status view rather than in code comments.

---

# FINE — scales as-is (verified in the code, keep these patterns)

- **Realtime subscriptions are campaign-filtered.** The single `hub-live` channel (`app.js` ~24482) subscribes ~19 tables with `campaign_id=eq.<active>` filters (characters by `party_id`, plus the between-story `character_changes` party filter). One table's activity never fans out to another table's clients. The documented Realtime ceilings (connections, messages/sec, single-threaded per-event RLS authorisation — Supabase docs) still apply and the project's plan is **UNVERIFIED**, but the app's own pattern is the right one.
- **The watermark poll queries themselves are well-shaped.** `pollDmEvents` (campaign + `created_at >= watermark`, limit 10, composite index present), `pollMyAchievements` (per-user, limit 10), `pollBattleState` (single-row by campaign) are all indexed, bounded reads. It is their **cadence × clients** (B3), not their shape, that fails.
- **RLS helpers are the right pattern.** `is_campaign_member` / `is_party_member` are stable SECURITY DEFINER functions doing indexed EXISTS checks; policies call them rather than open scans. (Migration-corpus grep counts — 219 `create policy` statements — are file counts, not a live policy census.)
- **The achievement evaluator is per-user scoped** with a supporting `(user_id, event_type, created_at)` index and an idempotency-key unique partial index — no global scans, no cross-user work per event. Its problem is only the per-user history rescan (D2).
- **Push content rules are scale-safe:** quiet hours 09:00–21:30 PT with morning catch-up, self-notification suppression, per-campaign watermarks as a concept, and the deliberate exclusions (no dice/chat/log spam). It's the transport (B5), not the policy, that breaks.
- **Edge Function request hygiene:** verified-JWT-only identity, service client scoped by the verified id, key in Vault with a one-transaction save/clear wrapper, image generation default-off and server-gated, membership check present for campaign calls (even though B7's host resolution is missing).
- **Auth core flow:** standard Supabase Auth with self-serve reset-link recovery handled in-app, gamer-tag uniqueness via RPC with a database unique index as backstop. The failure is the mail transport (B1), not the flow.
- **Per-campaign state/archive file pattern** — one state file and one archive per campaign, lean current-affairs state, superseded facts retired to the archive — is exactly the right shape. What's missing is only discovery and de-canonising the global docs (B6).
- **Static hosting for the app shell** is fine in principle: a CDN-served static SPA is the cheapest thing that scales. The failures are the asset weight parked on it (B2, D5) and the commit-per-file pipeline feeding it (D6), not static hosting itself.

---

# The five highest-leverage fixes, in order

1. **Get music off GitHub Pages** (B2 + D5). Move the 822 MB of MP3s to object storage/CDN streaming. This single move brings the published site back under the 1 GB limit, removes the bandwidth cliff, and shrinks every deploy. Nothing else on this list matters if the site itself stops publishing.
2. **Fix auth email** (B1). Configure custom SMTP, raise the auth email rate limit, and add email-code sign-in. This is already breaking real account recovery today (Rick), and it is the gate every future player walks through first.
3. **Retire the 3-second polls and paginate the board/chat loads** (B3 + B4). Lean on the filtered Realtime channel that already works; polls become a slow disconnected-fallback; message/chat loads take the latest page with load-older. Together these remove the largest self-inflicted database load and the first per-campaign hard break. (While in there: verify the project's PostgREST `max-rows` and Supabase plan — both are one dashboard look each.)
4. **Rebuild push as a database-fired, per-user fan-out** (B5). A webhook/queue-fed Edge Function sender keyed off the changed row replaces five global-scan senders, five bash watchers, and four local JSON state files on one VM.
5. **Ship the AI front door from the existing spec** (B6 + B7). `index.json` discovery, per-table state as the only door, campaign canon out of the global guide/`llms.txt`, and host-key resolution implemented in the Edge Function to match the documented model. Until this lands, every new table with an AI starts from the wrong map.

---

## Appendix: key quantities used above

| Quantity | Value | Source |
|---|---|---|
| Published site size | 1,084,286,244 B (1.084 GB), 1,354 files | GitHub tree API, 2026-12-11 |
| Published `assets/` | 1,015,002,913 B, 396 files | GitHub tree API |
| Published `assets/music/` | 822,118,554 B, 128 MP3s | GitHub tree API |
| Repo size | 1,180,297 KB (~1.18 GB) | GitHub repo API |
| Local `assets/` (incl. unpublished) | 1,036,989,700 B, 515 files | local tree |
| `app.js` | 1,425,648 B (~385 KB gzip) | local file |
| Initial app payload (HTML+CSS+JS) | ~1.94 MB raw / ~511 KB gzip | local files |
| Poll load per visible client | ~1.53 req/s sustained | `app.js` interval groups |
| Supabase built-in auth email | 2 messages/hour, project-wide, all plans | Supabase Auth SMTP docs |
| GitHub Pages limits | 1 GB site, 100 GB/mo soft bandwidth, 10 builds/hr soft, 10-min deploy timeout | GitHub Pages docs |
| Realtime ceilings | Free 200 conn / 100 msg/s; Pro 10,000 conn / 2,500 msg/s | Supabase Realtime docs (project plan UNVERIFIED) |
| Edge Function quotas | Free 500k invocations; Pro 2M then $2/1M; 256 MB; 150 s (Free) / 400 s (Pro) wall clock | Supabase Edge Function docs |
