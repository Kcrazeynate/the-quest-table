# Server-Side Move — Design (Order of Build item 4)

Designer pass, 2026-12-18. **Design only — no code, no production changes, no deploys.**
Nathan's direction (2026-12-17, restated 2026-12-18): "Then we need to make the site
not dependent on you." Target state: the product depends on nothing running on Rick's
VM. Rick's machine only does development work — writing and updating code, running
rehearsals, deploying. If the VM is off, every table's site works whole.

Everything below was verified against the live system on 2026-12-18 (files read,
hooks listed, production database queried read-only), not taken from older notes.

---

## 1. Census — everything that runs on, or depends on, this VM

### Class A — product machinery (serves every user; must move)

Eight systems, each a hook (poller) that wakes a worker to run a Node script in
`~/workspace/dnd-hub-push/`. All eight share `push-common.js` (routing, membership,
subscription resolution) and read the database through the VM-held service-key
helper (`custom.supabase/bin/supabase.py`). All push senders sign with the VAPID
private key, which exists **only** on this VM (`vapid-private-key.json`, mode 600).

| # | System | What it does | Trigger | Reads / writes | If it silently stopped, we'd know by… |
|---|--------|--------------|---------|----------------|----------------------------------------|
| A1 | Board-post push (`dnd-hub-push-watch` hook, 5 min, 09:00–21:30 PT → `send-push.js`) | Pushes every table member (except the author) when a board post lands | Hook poll vs per-campaign watermark (`watermark.json` + hook state file) | Reads `messages`, `parties`, `campaigns`, `party_members`, `push_subscriptions`; prunes dead subscriptions | Nothing. No send log exists. A post simply never buzzes anyone. |
| A2 | Seat pushes (`dnd-hub-seat-watch`, 5 min → `send-seat-push.js`) | Five pushes: seat requested (→ DM), seat approved (→ player), seat ended, seat removed, member removed | Hook state-diff poll vs `seat-state.json` | Reads `characters`, `party_members`, `parties`; writes only its local state file | Nothing — this is fix-batch 158(b), proven live 2026-12-17: Bram's approval push was designed, the state file recorded him pending, no push arrived, and **no record exists anywhere to check**. |
| A3 | Request pushes (`dnd-hub-requests-watch`, 5 min → `send-requests-push.js`) | Friend requests and campaign invites, received and answered | Hook state-diff poll vs `requests-state.json` | Reads `friend_requests`, `campaign_invites` | Nothing. No send log. |
| A4 | Badge pushes (`dnd-hub-badge-watch`, 5 min → `send-badge-push.js`) | "Achievement earned" push on every new award row / tier-up | Hook diff vs `badge-state.json` | Reads `user_achievements`, `achievement_definitions` | Nothing. No send log. (The in-app award pop covers only players with the app open.) |
| A5 | Level-up pushes (`dnd-hub-levelup-watch`, 5 min → `send-levelup-push.js`) | Push to the character's owner when `award_xp` writes a level-up row | Hook diff vs `levelup-state.json` | Reads `character_level_ups`, `characters`, `character_owed_choices`; best-effort stamps `push_sent_at` on the row | The `push_sent_at` stamp — the **only** delivery record any sender keeps, and it is best-effort. |
| A6 | Music-start push (`dnd-hub-music-start`, 60 s → `send-music-push.js`) | "Music is starting" push to the table when `playing` flips false→true | Hook poll of `music_state` per active campaign (own state file) | Reads `music_state`, `parties` | Nothing. No send log. |
| A7 | AI DM nudge push (`dnd-hub-ai-dm-nudge-watch`, 5 min → `send-ai-dm-nudge-push.js`) | The 30-minute rung of the Phase 2 absence ladder: nudges players who haven't answered a collecting round; stamps `nudged_user_ids` (the ladder reads that stamp) | Hook poll of `ai_dm_collection_rounds` past `nudge_due_at` | Reads/writes `ai_dm_collection_rounds` | The stamp: a round whose `nudged_user_ids` never fills is visible in the data — but only if someone goes looking. |
| A8 | Campaign State publisher (`dnd-hub-ai-dm-state-watch`, 5 min, no time window → `publish-ai-dm-state.js`) | Renders each AI DM campaign's DB State to `campaign-state-<id>.json` + archive file in the site tree and deploys the tree via `upload_hub.py` | Hook compares newest `ai_dm_state_versions` row vs `publish-ai-dm-state-watermark.json` | Reads `campaigns`, `ai_dm_state_versions`; writes files into `~/workspace/dnd-hub/`; deploys via the GitHub walk | **It has already silently failed**: the watermark file does not exist (never advanced), Emberford's State v3 has been unpublished to the main site for over a day while the hook kept reporting interruptions. We know only because the hook's worker reports landed in chat. |

Also in Class A, as shared plumbing rather than systems of their own:
- **The VAPID private key's custody** (see §3.4 — it must move into a Supabase secret
  without changing the key pair, or every existing subscription dies).
- **The deploy walk as a runtime dependency**: A8's deploy step is `upload_hub.py`,
  a development tool. A development tool being load-bearing at runtime is part of
  why A8 fails — the walk takes ~30 minutes and keeps getting killed mid-run.

### Class B — Rick-as-DM tooling for Nathan's own tables (VM-resident, not product machinery)

Four hooks wake Rick-the-agent to do judgment work at Nathan & Angela's own tables.
They are not features other users get; they are how Rick personally DMs and assists,
under Nathan's standing rulings (the couples campaign stays outside-AI; Rick does
not DM for other groups).

| # | Hook | What it does | Status |
|---|------|--------------|--------|
| B1 | `dnd-hub-scene-end` (5 min, 09:00–23:30) | Watches the Nathan & Angela table's board/AI-chat; Rick keeps the campaign log, Campaign State **files**, and maps current | Enabled |
| B2 | `dnd-hub-battle-update` (2 min) | During a battle, Rick applies DM narration to the tracker. Still points at the **completed** Frozen Sick campaign | Enabled (its campaign is finished; it can only ever wake on a battle that no longer happens) |
| B3 | `dnd-hub-auto-map` (2 min) | Nathan's 2026-11-25 trial: generate an area map on the party's next arrival at an unmapped place, once | Enabled, trial unused |
| B4 | `dnd-hub-ai-chat` (10 s) | Rick replies as DM in AI Chat | **Disabled** — superseded at Emberford by the site AI DM |

Class B writes product-visible data in exactly one place: B1 keeps the State **files**
for the campaigns the site AI does not DM (the couples/Dragon campaigns), and the app
reads those files for non-AI-DM campaigns. If the VM is off, those files simply go
stale — the app still works; the State shown is the last one written. That is game
content going stale, not a product outage. Recommendation: Class B stays on the VM,
scoped out of this move, with Nathan confirming the boundary (Decision 2).

### Class C — checked, and NOT dependent on the VM (the pattern already exists)

- **Discord notifications** — `discord-notify` Edge Function fired by four database
  webhooks Nathan created in the dashboard. Verified live in production on
  2026-12-18: triggers `discord-messages`, `discord-characters`, `discord-parties`,
  `discord-music` all present.
- **AI DM turns** — `gemini-ai` Edge Function (v11) fired by database webhooks
  `ai-dm-messages` and `ai-dm-collection-answers`, verified live the same day. The
  absence ladder's later rungs are evaluated inside the function at intake; only
  the 30-minute nudge (A7) is a clock that lives on the VM.
- **Hosting and data** — Cloudflare Pages (+ GitHub Pages fallback), Supabase,
  Cloudflare R2 for music. None of it touches this VM.
- **No product crons exist.** The full cron list was checked: every job is personal,
  guide, or novel work. No crontab entries or systemd timers serve the site either.
- **pg_net 0.20.4 is already installed** in the production database (that's what
  makes database webhooks fire, and its `net._http_response` table is already a
  firing record). **pg_cron is not yet enabled** — the one new extension this
  design needs (see §3.3).

**Census total: 8 product systems in Class A (7 push senders + 1 publisher, driven
by 8 hooks), 4 Rick-DM hooks in Class B, 0 product crons.** The sweep's Gap 3 found
the same eight Class A systems; nothing in Class A was missed by the sweep. What
the sweep did not enumerate: the Class B hooks (out of its scope, listed here so
the boundary is explicit) and B2's stale pointer at a completed campaign.

---

## 2. Design — the State publisher (A8): delete the file route, read the database

The publisher exists to carry DB State to readers that fetch a file. Every one of
those readers can read the database instead — one already does. Replacing the
*reads* deletes the publisher, the watermark, the hook, and the Home-vs-State-tab
disagreement (sweep Gap 4) in one move. No server-side renderer is needed.

### The file's consumers, and what each does instead

1. **Home glance** (`loadHomeGlance`, app.js:4042) and **Home campaign cards**
   (app.js:5881) call `fetchCampaignState()` — the file — for every campaign.
   → For `ai_dm_enabled` campaigns, read the DB through the existing
   `get_campaign_state` RPC, the same read the State tab uses
   (`fetchDbCampaignState`, app.js:16377, today scoped to the open campaign;
   generalise it to take a campaign id — the cards already fetch per campaign).
   Non-AI-DM campaigns keep the file read exactly as today (their files are
   Class B content, written by B1).
2. **The State tab's Archive section** (`fetchCampaignArchive`, app.js:16366)
   reads `campaign-state-archive-<id>.json` for every campaign.
   → For AI DM campaigns, render the archive from `get_campaign_state_history`,
   which already exists and already returns the version rows the DM seat's
   history tools use. (Build step: confirm field parity between the archive
   file's shape and the history rows, and adapt the renderer — the archive file
   is itself rendered from those same versions.)
3. **The AI DM function's starter-framework handoff** (`p3FetchStateFile`,
   deployed gemini-ai v11) fetches `campaign-state-<id>.json` from the live
   site to seed a handoff.
   → Read the newest `ai_dm_state_versions` row directly. The function already
   runs with service-role database access and already writes those rows
   (`p3ApplyDelta`); the whitelist of player-safe keys it applies to the file
   applies unchanged to the row's `state` jsonb. During transition the file
   URLs stay as a last-resort fallback; they come out at switch-off.
4. **The outside-AI front door** (`ai-guide.txt`) points outside AIs at
   `campaign-state.json` — the legacy mirror for the couples table, a Class B
   artifact. It does not reference the per-campaign AI DM files. → Unchanged.
   (Whether outside AIs should also be able to read a *site-AI* campaign's
   State by URL is Decision 3 — nothing reads it that way today.)

### What this does to the failure mode

"Published" stops being a state the system can be in or out of. A State version
exists the moment `ai_dm_state_versions` gains the row — that table **is** the
record, checkable by anyone with database access, and Home's freshness becomes
the database's freshness. The watermark file, the state-watch hook, and the
publisher script all become switch-off steps, not things that can fail quietly.
Emberford's current unpublished v3 heals itself the moment the app ships:
Home will read v3 from the database on the next load, no publish required.

---

## 3. Design — the push senders (A1–A7): one server-side spine

All seven senders become one Edge Function plus database events, following the
Discord pattern Nathan already proved (function + dashboard webhooks). The
pollers, their state files, and the wake-a-worker step all disappear: the event
*is* the trigger, and classification comes from the event's old/new rows instead
of a diff against a file on the VM.

### 3.1 The spine (built once, in PLAN Piece 2)

- **One Edge Function, `push-notify`** (Deno, deployed through the established
  Management-API deploy route, same as `gemini-ai`). It routes on the webhook's
  table + event type and contains the ported routing logic from `push-common.js`
  (recipients are the table's members' subscriptions; author exclusion by user
  identity, never by name string; dead subscriptions — 410/404 — are pruned,
  as today).
- **Web Push from Deno**: primary candidate `jsr:@negrel/webpush` (RFC 8291/8292,
  WebCrypto-based, already used inside Supabase Edge Functions elsewhere).
  This is the one genuinely new technical risk in the whole move, so the plan
  puts a **delivery spike** at the head of Piece 2: before any sender logic is
  ported, the function must deliver one encrypted payload to a real test
  subscription and the test device must display it. If the library fails that
  spike, the fallback is hand-rolled RFC 8291/8292 over WebCrypto (every
  primitive needed exists in Deno) — decided by the spike, not by opinion.
- **A delivery record for every attempt** — new table `push_deliveries`:
  event kind, source table + row id, campaign/table where relevant, recipient
  user, subscription endpoint, status (`sent` / `failed` / `pruned` /
  `held`), the push service's HTTP status, error text, timestamps. The function
  writes one row per attempted delivery, including held ones. This is the send
  log fix-batch 158(b) asked for: "did the seat push fire?" becomes a query,
  not a shrug. (Admin UI for it is out of scope here; the record existing and
  being queryable is the fix. It also gives the VM-off test in the PLAN its
  audit trail.)

### 3.2 The window rule, preserved server-side

Today nothing buzzes outside 09:00–21:30 PT, and overnight events go out at the
09:00 run. Database webhooks fire immediately, around the clock — so the
function keeps the rule itself: inside the window it sends at once; outside
it writes the delivery as `held`, and the sweep (§3.3) sends held deliveries
when the window opens. Behaviour identical to today, unless Nathan rules
otherwise (Decision 1).

### 3.3 The one clock: pg_cron + pg_net sweep

Two things genuinely need a clock rather than an event: draining held
deliveries at 09:00, and the AI DM nudge (A7 — a round becomes due 30 minutes
after it opens, whether or not anything else happens). One pg_cron job, every
5 minutes, uses pg_net to call `push-notify` with a sweep action that does
both, and stamps `nudged_user_ids` exactly as the VM sender does today.
- pg_net is already installed; **pg_cron is not** — enabling it is one
  `create extension` through the established production SQL route (dashboard
  Extensions page as fallback). Listed in the PLAN as a setup step.
- Every sweep firing leaves a row in `net._http_response`, and the sweep
  updates a heartbeat row when it completes — so a stopped clock is itself
  visible in the data, unlike today's hooks.

### 3.4 VAPID custody — move the key, don't change it

Every existing subscription is bound to the current VAPID **public** key. The
design moves the **existing** private key into an Edge Function secret
(`WEBPUSH_VAPID_PRIVATE_KEY`, plus the public key and subject), set by a script
that reads `vapid-private-key.json` directly and never prints, logs, or
transcribes the value. Subscriptions keep working untouched; the VM file
becomes a cold backup until Nathan says otherwise. (Generating a fresh pair
instead would kill every subscription on every phone — Decision 4 exists only
so the trade-off is his, with the recommendation stated.)

### 3.5 Per-sender mapping

| Sender | Server-side trigger | Classification (no state file needed) |
|--------|--------------------|----------------------------------------|
| A1 Board | DB webhook: `messages` INSERT → `push-notify` | The row carries its campaign; `[AI chat]` rows excluded in the function, as today. Recipients resolved live from `party_members`. No watermark, no baseline problem — a new table's backlog can't blast anyone because only new rows fire. |
| A2 Seat | DB webhooks: `characters` UPDATE + `party_members` DELETE → `push-notify` | Old vs new row gives the transition directly: →pending = request (DM-self skip preserved), pending→approved = approved, `party_id` → null from pending/seated = ended/removed. Member removal: on a `party_members` DELETE, the member push fires; character pushes for that user are suppressed if they are no longer a member at send time — the poller's same-run rule, expressed as a live check. A character row deleted outright stays silent, as today. **This is the piece that closes 158(b).** |
| A3 Requests | DB webhooks: `friend_requests` INSERT+UPDATE, `campaign_invites` INSERT+UPDATE → `push-notify` | New pending row = received; status change = answered (requester is pushed); `cancelled` never buzzes. All from old/new rows. |
| A4 Badges | DB webhook: `user_achievements` INSERT → `push-notify` | Every new row is an earn or tier-up; the tier-label logic ports from the VM sender (which itself mirrors `achievementTierLabel` in app.js). |
| A5 Level-ups | DB webhook: `character_level_ups` INSERT → `push-notify` | Push to the character's owner; the function also stamps `push_sent_at`, keeping today's one existing record and making it reliable instead of best-effort. |
| A6 Music start | DB webhook: `music_state` UPDATE → `push-notify` | The payload's old/new `playing` gives the false→true flip; the skip-votes row is excluded by its mood, as today. |
| A7 Nudge | pg_cron sweep (§3.3) | Same query the VM sender runs (collecting rounds past `nudge_due_at`, participants minus answerers minus already-nudged), same stamping. |

Notes on fit, plainly: webhooks fire per row event and carry old + new records,
which is *more* precise than the 5-minute diff polls they replace — pushes get
faster (seconds, not up-to-5-minutes) with no behaviour change beyond that.
Where the pattern does **not** fit: nothing in Class A needs the VM's filesystem
or an agent's judgment; the only awkward fit is A7's clock, handled by pg_cron
rather than a webhook. Class B is the opposite — those hooks wake an agent
because the work *is* judgment, which is why they stay.

### 3.6 Nathan's dashboard steps (complete list for the whole move)

Database webhooks, created in the Supabase dashboard exactly as he created the
Discord and AI DM ones — eight, all pointing at `push-notify`:

1. `messages` — INSERT
2. `characters` — UPDATE
3. `party_members` — DELETE
4. `friend_requests` — INSERT + UPDATE
5. `campaign_invites` — INSERT + UPDATE
6. `user_achievements` — INSERT
7. `character_level_ups` — INSERT
8. `music_state` — UPDATE

That is the entire list. The function deploy, the `push_deliveries` table,
the VAPID secret, and the pg_cron job all go through the established
Management-API / production-SQL routes Rick already uses — no dashboard work
for Nathan beyond the eight webhooks, and they can be created piece by piece
as each PLAN piece reaches its flip step, not all at once.

---

## 4. Decisions for Nathan

**Decision 1 — Push hours. RULED B (Nathan, 2026-12-18): send immediately, 24/7 — "People can turn do not disturb on their own phone." The in-function hours window and the 09:00 flush are therefore NOT built; the sweep keeps only its remaining jobs (held/failed delivery retries and the AI DM nudge clock).**
The senders today only buzz between 09:00 and 21:30 PT; overnight events wait
for the 09:00 run. Server-side, events fire the moment they happen.
- **A. Keep the hours exactly as today** — the function holds overnight
  deliveries and the morning sweep sends them at 09:00. Nothing about how
  pushes feel changes. *(Recommended — the move shouldn't smuggle in a
  behaviour change.)*
- **B. Send immediately, 24/7** — simpler, but phones buzz at 2 AM when a
  tablemate posts.
- **C. Split** — approvals and requests (time-sensitive, someone is waiting)
  send immediately; board, music, badge, and level-up pushes keep the hours.

**Decision 2 — The boundary of "not dependent on you." RULED A (Nathan, 2026-12-18): out of scope — the Class B Rick-as-DM hooks stay on the VM as Rick's own tools; the move covers the product only.**
The Class B hooks (scene-end, battle-update, auto-map, ai-chat) are Rick
personally DMing and assisting at your own tables — including keeping the
couples campaign's State file current. They are not product features other
users get.
- **A. Out of scope** — they stay on the VM as Rick's own tools; the move
  covers everything the *product* needs. If the VM is off, your couples
  game's State file goes stale until Rick is back, but the site itself is
  whole for every user. *(Recommended — moving them would mean the site AI
  DM taking over tables you've ruled stay outside-AI.)*
- **B. In scope** — they move too, which in practice means retiring the
  outside-AI arrangement for those tables.

**Decision 3 — A public State address for site-AI campaigns. RULED B (Nathan, 2026-12-18): build the on-demand render address. His stated principle: "the site needs to do that by itself without you for everyone else too" — the capability belongs to the site, not to Rick by hand. (Confirmed after clarification that Piece 1 already makes the site self-sufficient for its own users; B adds the outside-reader address as a site feature.)**
After Piece 1, an AI DM campaign's State lives only in the database, read by
the app and the function. Nothing outside reads its file today (the
outside-AI guide points only at the couples table's file).
- **A. Skip it** — no public address; if an outside-AI need ever appears,
  it's a small add-on then. *(Recommended.)*
- **B. Build an on-demand render address** — a small Edge Function that
  serves the same player-safe State JSON by URL, so an outside AI could
  read a site-AI campaign's State the way it reads the couples one now.
  One more public surface to keep honest.

**Decision 4 — The push key's custody. RULED A (Nathan, 2026-12-18): move the existing private key into a Supabase secret; every existing subscription keeps working; the VM file stays as a cold backup until Nathan says otherwise.**
Every phone's subscription is tied to the current VAPID public key.
- **A. Move the existing private key into a Supabase secret** — custody
  moves server-side; every existing subscription keeps working; the VM
  file stays as a cold backup until you say otherwise. *(Recommended.)*
- **B. Generate a fresh key pair server-side** — cleaner break, but every
  existing subscription on every phone dies, and everyone has to
  re-enable notifications.

**Decision 5 — How each push piece changes over. RULED A (Nathan, 2026-12-18): shadow first — the server sender records what it would send while the VM sender keeps sending; flip each piece only after a clean comparison window.**
- **A. Shadow first** — the server-side sender records what it *would*
  send in `push_deliveries` (without sending) while the VM sender keeps
  sending for real; after a comparison window with no disagreements, the
  server side starts sending and the VM hook switches off. Slower, and no
  one can get a doubled or missed buzz during the changeover.
  *(Recommended.)*
- **B. Flip directly** — server side sends and the VM hook switches off
  the same day, piece by piece. Faster; a small risk of one doubled or
  one missed push per piece while it settles.
