# Discord Integration — Design

**Status:** LAUNCHED as v468 on 2026-12-14 (Nathan's Go ~15:55 PT) —
schema live on production, discord-notify deployed with verify_jwt ON,
app shipped to both origins hash-verified. One step remains Nathan's:
creating the four database webhooks in the Supabase dashboard (no API
route exists), then his real-Discord end-to-end test. Build/launch
record: fix-rehearsal/2026-12-14-discord-connection/REPORT.md.
**Ruled:** Nathan, 2026-12-10 ~17:54 PT — BOTH flavors (voice link + Discord
notifications), as one phase.
**Queue position:** After the healing-tracking phase (its decisions are still
with Nathan). This doc is written so the phase can start the moment healing
ships, with Nathan's answers to §5 already in hand.
**Source of the voice half:** Nathan's 2026-11-26 usability plan — "Voice/video
is Discord integration, not built in; campaign links to a Discord voice channel
with a join-voice button in the hub." Under the table model, "campaign" in that
sentence now means the **table (party)**: the link belongs to the table, not to
whichever story is currently on it, so it survives story changes.

Out of scope, deliberately: the Discord *handle* on player profiles
(profile-friends-plan.md, "link to Discord eventually"). That is an identity
feature for looking-for-group, not table plumbing, and it is not part of this
phase.

---

## 0. Grounding — how the app actually works today

Everything below is built from the live app and schema, not assumed:

- **Tables are parties.** `parties` (id, name, join_code, is_public,
  active_campaign_id, created_by) + `party_members` (role `dm` / `player`,
  exactly one DM per party enforced). Helpers `is_party_member(party_id)` and
  `is_party_dm(party_id)` already gate nearly every write in the system.
  **All party-row writes go through SECURITY DEFINER RPCs** — clients hold
  SELECT only. Any Discord setting write follows that same pattern.
- **Table settings live in the Campaign Settings tab** (`tab-campaigns`):
  current campaign, campaign name, invite link + join code, Mission Board
  listing. Settings → Table group in the Settings tab mostly links there.
  That tab is the natural home for a Discord section (§3).
- **The secret-handling precedent already exists.** The host's Gemini key is
  entered in Settings → Story ("Your AI"), stored in Supabase Vault, and the
  browser never reads it back — `ai_connections` keeps only flags
  (enabled, daily_cap), and the `gemini-ai` Edge Function is the only path
  that loads the secret. The Discord webhook gets the same treatment, one
  notch simpler (§2.1).
- **The push system is the event-detection precedent.** The 2026-12-10 rebuild
  (`~/workspace/dnd-hub-push/`, `~/hooks/scripts/dnd-hub-push-watch.sh`):
  - Subscriptions belong to the **user, site-wide** (Nathan's ruling); routing
    is by table membership.
  - Watched campaigns are **resolved live** — every party's
    `active_campaign_id`, never hardcoded (the old Frozen Sick hardcode is
    exactly what silently killed pushes).
  - A hook polls every 5 minutes, 09:00–21:30 PT, and wakes a Node sender
    (`send-push.js`) only when a board has a newer post. Per-campaign
    watermarks; a campaign seen for the first time is **baselined silently**
    so a backlog never blasts anyone.
  - Board posts are rows in `messages` (campaign_id, free-text author, body);
    `[AI chat]` rows share the table and are excluded; `[Question]` /
    `[Decision]` prefixes are post types.
  - Music start is detected by a sibling hook watching `music_state`'s
    `playing` flag flip false→true per campaign (track changes don't wake it).
- **During play, the always-visible surface is the app header**: logo,
  "The Quest Table", and `#campaign-subtitle` (the active story's name),
  present on every tab. The Turn log (Board), Battle Tracker, and Maps are
  where play actually happens; Home is a lobby, not a play surface.
- **The site is static** (GitHub Pages) + Supabase. Anything that must *send*
  runs in exactly one of two homes: a worker on Rick's VM woken by a hook
  (the push pattern), or a Supabase Edge Function (the gemini-ai pattern,
  deploy path documented in `EDGE-FUNCTION-DEPLOY.md`).

---

## 1. Flavor A — Voice link

### 1.1 What it is

The table's DM pastes one Discord link — an invite created **from the table's
voice channel** — into the table's settings, once. From then on, every member
of that table sees a **Join Voice** button; tapping it opens Discord in that
voice channel. No voice or video is built into the site, ever (2026-11-26
plan). The link belongs to the table: change the story on the table and the
voice channel comes along.

### 1.2 Data

- One new column: `parties.discord_voice_url text` (nullable).
- It is **not a secret** — every member needs it to join, so it rides the
  existing parties read path (party members already SELECT the party row).
  No new read policy needed.
- Writes go through a new RPC, `set_party_voice_url(p_party_id, p_url)`,
  gated `is_party_dm(p_party_id)` (or admin), following the established
  party-write pattern. Passing NULL clears it.
- Validation in the RPC (and again client-side, for a friendly message):
  accept `https://discord.gg/…` invites and
  `https://discord.com/channels/<guild>/<channel>` links (discordapp.com
  legacy host normalised to discord.com). Anything else is rejected with a
  plain-language error. Store what was pasted (after normalisation); the app
  never tries to resolve or verify the invite — Discord is the judge when
  tapped.

### 1.3 The settings hint matters

A plain server invite lands a member in the server's lobby, not in voice.
An invite created **from the voice channel itself** (right-click / long-press
the voice channel → Invite People) drops an already-member straight into that
voice channel. So the field's hint text does real work:

> "In Discord, open the voice channel your table uses, choose Invite People,
> and paste that link here. An invite made from the voice channel puts
> everyone straight into voice."

The DM should also set that invite to never expire, or the button rots —
the hint says so.

### 1.4 Button placement

**Recommended primary: the app header, beside the campaign subtitle.**
Reasoning:

- During play — live or play-by-message — a member who wants voice is on
  the Turn log, Battle Tracker, or Maps, not on Home. A button that only
  exists on Home is a button that isn't there at the moment it's wanted.
- The header is the one surface visible on every tab, on phone and desktop,
  and it already carries table identity (the story subtitle). A compact
  "Join Voice" button under the subtitle reads as part of the table's
  furniture.
- It follows the locked button rule: it is an action button (it goes
  somewhere), it looks pressed while tapped, and the result shows where it
  lives (Discord opens). Tap tick applies, like every other real tap.

Secondary placements, cheap once the first exists: the same button on the
table's card in the Tables list (profile → Tables), so a member can join
voice before even opening the table. Not proposed for v1's header on other
people's tables — the header button always belongs to the table you're
currently at.

**Empty state:** no link set → **no button, for anyone** (a dead button is
worse than none). The DM is prompted only where prompts belong: the Discord
section in Campaign Settings shows "No voice link yet" with the field right
there. Players are never nagged about a setting they can't change.

### 1.5 Join behaviour

- The button is a plain link (`target=_blank`, `rel=noopener`) to the stored
  URL. On a phone with Discord installed, discord.com / discord.gg links are
  universal links — the Discord app opens directly on the channel. Without
  the app, Discord's web client opens in the browser. No custom-scheme
  (`discord://`) links: they fail hard on devices without the app, and the
  https form already hands off correctly.
- Desktop: opens Discord web or the desktop app per the member's own
  Discord setting — not ours to control, and not ours to break.
- Nothing is tracked: no click logging, no join detection. The site cannot
  know who is in voice, and the design doesn't pretend otherwise.

---

## 2. Flavor B — Discord notifications

### 2.1 Webhook storage & security model

A Discord webhook URL is a **bearer secret**: anyone holding it can post
into that channel as the bot, forever, until it's deleted in Discord. It is
treated with the same discipline as the Gemini key.

- New table `party_discord_settings`, one row per party:
  - `party_id uuid PK → parties`
  - `webhook_url text` — the secret
  - Event toggles (§2.3): `notify_board_posts`, `notify_approvals`,
    `notify_story_start`, `notify_music_start` (booleans)
  - Bookkeeping the sender writes: `consecutive_failures int default 0`,
    `disabled_at timestamptz null`, `last_error text null`,
    `last_sent_at timestamptz null`
  - `updated_by`, `updated_at`
- **RLS: no SELECT, INSERT, UPDATE, or DELETE for `authenticated` or `anon`
  on this table at all** — stricter than ai_connections, because no client
  code ever needs the row. All access is:
  - DM writes via RPCs (below), which never return the URL.
  - The sender, via the service key / service role only.
- DM-facing RPCs (all gated `is_party_dm(p_party_id)` or admin):
  - `set_party_discord_webhook(p_party_id, p_url)` — validates the shape
    (`https://discord.com/api/webhooks/<numeric id>/<token>`, legacy
    discordapp.com host normalised), stores it, resets failure bookkeeping,
    clears `disabled_at`. Returns only `ok`.
  - `clear_party_discord_webhook(p_party_id)` — deletes the row's URL
    (toggles kept, so re-pasting a fresh webhook restores the DM's choices).
  - `set_party_discord_toggles(p_party_id, …)` — the four toggles.
  - `get_party_discord_status(p_party_id)` — returns **status only**:
    `{ configured: bool, disabled: bool, last_error, last_sent_at,
    toggles }`. The URL itself is never returned — not masked, not last-4,
    nothing. The settings UI is write-only for the secret, exactly like the
    AI key field (the input clears after save; the card says "Webhook
    saved").
- The voice URL is deliberately **not** in this table (see §1.2): it is
  member-readable by design, and mixing a public link into a locked table
  would either leak the webhook's table to member reads or hide the voice
  link from the members who need it.

### 2.2 The sender — what runs where

Two honest options; Decision 6 is Nathan's call. Both share one detection
module so the choice is reversible.

**Shared detection (either home).** A `discord-common` sibling of
`push-common.js`: `resolveWatchedCampaigns()` (the same live resolution —
every party's active campaign), party name lookup, author-name handling,
and per-campaign/per-party **watermarks in a separate state file**
(`discord-watermark.json`) — Discord and push keep independent cursors so
neither can starve or double-drive the other. First sight of any source is
**baselined silently**, same rule as push: turning Discord on never replays
history into the channel.

**Option 1 — VM hook + Node sender (the push pattern).**
A `dnd-hub-discord-watch` hook polls on the same 5-minute rhythm as the
push hook, wakes a worker running `send-discord.js` only when something
new exists. Reuses the proven shape end to end (service-key reads via
supabase.py, watermark files, hook state). **Latency: up to ~5 minutes**,
and — if it keeps push hours — **nothing posts between 21:30 and 09:00 PT**
(overnight events go out in a morning batch). Works only while Rick's VM
is the tables' home: fine for Nathan's own tables today, **not** a product
feature other DMs could use on their own.

**Option 2 — Supabase Edge Function + database webhooks (the product
pattern).** A `discord-notify` Edge Function (service role) holds the
send logic; Supabase database webhooks fire it on INSERT to `messages`
(board posts) and on the state changes behind the other events (or a
thin polling variant inside the function for the diff-based events).
**Latency: seconds, around the clock**, and it works for any table on the
site with no VM involved. Cost: more build — a new function to deploy and
keep (deploy path exists: `EDGE-FUNCTION-DEPLOY.md`), database webhook
configuration in the Supabase dashboard, and the diff-based events
(approvals, story start, music start) need care to fire exactly once.

**Recommendation (argued in Decision 6): Option 1 for v1**, with detection
written as the shared module from day one. It ships on machinery that
already survived a production rebuild, it covers the tables that exist,
and the function move stays a lift-and-shift of the sender, not a redesign.
The doc names the move as an explicit later step, not a someday.

### 2.3 Event set — each its own toggle

| Event | Source | Detection | Proposed default |
|---|---|---|---|
| **Board post** (Turn log) | `messages` INSERT, `[AI chat]` rows excluded, same filter as push | watermark per campaign | **ON** |
| **Character approval request** — a character lands pending at the table (brought in or newly joined) | `characters` row at a party with pending status | state diff per party (like the music hook) | **ON** — the DM is the audience, and a pending character is a blocked player |
| **Story placed on the table** — a new story becomes the table's active campaign (published/started) | `parties.active_campaign_id` change | state diff per party | OFF (opt-in) — table members usually already know; it's an announcement for groups that coordinate in Discord |
| **Music / session start** — music starts playing at the table | `music_state.playing` false→true (the existing music hook's signal) | reuse that hook's wake | OFF (opt-in) — it duplicates the music push; groups living in Discord may still want it |

Notes:

- Board posts are the mirror of the push event, but **not** of the push
  audience: a Discord post goes to the table's channel, where the whole
  table (and anyone else in that Discord server) can see it. There is no
  author exclusion — the author seeing their own post in Discord is
  normal. There is also no per-user subscription: the table either has a
  channel connected or it doesn't. That's the point of the flavor.
- Approval requests are DM-actionable, so this event is the one most
  likely to earn its keep: today a pending character can sit unseen until
  the DM happens to open the table.
- Battle start/end, dice rolls, and log entries are **not** proposed:
  rolls are high-volume noise in a chat channel, and the Campaign Log
  already compiles from board activity that is itself posted. If a group
  wants a session journal in Discord, the board mirror already gives
  them the raw material.

### 2.4 Message format in Discord

Sent as the webhook's own identity: username override
**"The Quest Table"** (per-message `username`: `The Quest Table · <Table
name>`), avatar the site's logo mark (a hosted asset on the live site, so
Discord can fetch it). One Discord message per event, plain Markdown,
always with a link back to the table (the live site URL; the app opens on
the member's current table, and the board is one tap from anywhere).

- **Board post:**
  > **Milo Thornwhistle** posted on the Turn log — *Nathan & Angela* (Dragon of Icespire Peak)
  > > First 300 characters of the post, tags shown as labels…
  >
  > [Open the table →](https://kcrazeynate.github.io/the-quest-table/)
  
  `[Question]` / `[Decision]` posts carry their label in the first line
  ("❓ Question" / "⚖️ Decision" as plain text prefixes — wording in the
  doc is illustrative; the build keeps the site's own tag names).
- **Approval request:**
  > **Borg Wolfmaw** (Half-Orc Monk, Level 5) is waiting for DM approval at *new test*.
  > [Open the table →](…)
- **Story placed:**
  > A new story begins at *Nathan & Angela*: **The Toll at Hollow Creek**.
  > [Open the table →](…)
- **Music start:**
  > 🎵 Music is starting at *Nathan & Angela* — open the table and tap Play.
  > (Text mirrors the music push; the emoji is Discord-side decoration,
  > not site UI.)

Hard rules: excerpt capped at 300 characters with an ellipsis (Discord's
own limit is 2,000 per message — we stay far under it); the excerpt is
plain text with Markdown characters in player text escaped enough that a
post can't inject formatting or @mentions into the channel; **mentions are
suppressed outright** (`allowed_mentions: { parse: [] }`) so no board post
can ever ping @everyone through the bot.

### 2.5 Rate, duplicate, and failure behaviour

- **Volume** is inherently tiny (human-paced board posts), far under
  Discord's per-webhook rate limits. Still: one send attempt per event,
  and on a 429 the sender honours `retry_after` with a single retry —
  no retry loops, ever.
- **Duplicates** are prevented by the watermark discipline, not by hope:
  the cursor advances only after a successful send of that event; a crash
  mid-batch re-sends at most the in-flight event, and the baseline rule
  covers every first-sight case (new table, newly pasted webhook,
  re-enabled after disable).
- **Dead webhook** (Discord answers 404/401 — webhook deleted or token
  rotated): the sender marks the row — increments `consecutive_failures`,
  and after **3 consecutive failures** sets `disabled_at` and stops trying.
  The DM finds out where they can act on it: the Discord section in
  Campaign Settings shows "Discord disconnected — the channel didn't
  answer. Paste a fresh webhook to reconnect," via
  `get_party_discord_status`. No board post, no push, no email about it —
  one clear line in the one place the fix lives. A successful send resets
  the failure count to zero.
- **Transient failures** (5xx, network): counted, not disabling until the
  same 3-strike rule; the watermark does not advance past an unsent event,
  so nothing is silently dropped — it goes out on the next wake instead.
- If Discord itself is down for hours, events queue behind the watermark
  and post late, in order. Acceptable for a chat mirror; stated here so
  nobody mistakes it for loss.

---

## 3. Shared setup — one "Discord" section

Both flavors are configured in **one place**: a **Discord** section in the
**Campaign Settings tab** (the table's settings surface), with a summary
card in Settings → Table that links to it — the same pattern as the
existing "Campaign Settings" card. The section is per-table: switch
tables, and you're configuring that table's Discord.

What each person sees there:

- **The table's DM sees:**
  - *Voice* — the voice-link field (current link shown, since it's not a
    secret), Save / Clear, and the §1.3 hint.
  - *Notifications* — the webhook field (password-style input, **write-only**:
    after save it clears and the card shows "Webhook saved" + status from
    `get_party_discord_status`), Save / Clear, a **Send test message**
    button (posts one line — "The Quest Table is connected to this
    channel" — so the DM sees it land in Discord before relying on it),
    and the four event toggles as gold-on / muted-off switches per the
    locked button rule.
  - A disconnected warning line when the webhook has been auto-disabled
    (§2.5).
- **Other members see:** the voice link state only ("Voice: set — use the
  Join Voice button in the header"), or nothing at all if no link is set.
  The webhook field, toggles, and status are never rendered for them — and
  because the settings table has no client SELECT at all, there is nothing
  for a curious member's browser to fetch. The DM-only RPCs are the only
  door, and they check `is_party_dm`.
- **Saving gives visible feedback** (the app's confirmation pattern), and
  every control follows the button rule: toggles show state by colour,
  action buttons confirm where the result lives.

Setup order for a DM, start to finish: create the webhook in Discord
(§5.3) → paste it here → Send test message → see it in Discord → paste the
voice invite → tap Join Voice once to prove the handoff. Under two
minutes, all of it taps and pastes.

---

## 4. Build order

Same discipline as Wave 2: decisions first, clone rehearsal, Nathan's Go,
then production. **Nothing in this section runs until healing-tracking has
shipped and Nathan says go on this phase.**

0. **Nathan's inputs:** answers to §5, and the §5.3 Discord-side pieces
   (test channel + webhook) created under his account.
1. **Migration (clone first):** `parties.discord_voice_url`;
   `party_discord_settings` with deny-all client RLS; the five RPCs
   (set/clear voice, set/clear webhook, set toggles, get status);
   post-check assertions (non-DM RPC calls rejected, status RPC returns
   no URL substring, member read of the settings table denied). Idempotent,
   applied twice on the clone like every Wave 2 chunk.
2. **App (staged patches):** Discord section in Campaign Settings +
   Settings → Table link card; Join Voice header button (hidden when
   unset); DM-only rendering; test-message button wired to a sender
   dry-run endpoint/path. Harness pass at phone widths, both themes,
   DM and player views.
3. **Sender:** `discord-common.js` (shared resolution + watermarks) and
   `send-discord.js` with `--dry-run` and `--baseline` modes mirroring the
   push sender's; the watch hook extended (or a sibling hook) to wake it.
   Failure bookkeeping writes back through the service key.
4. **Clone rehearsal, end to end, against the throwaway channel:**
   one real Discord post per event type (board, approval, story placed,
   music start), excerpt/mention-suppression check with a hostile test
   post (`@everyone` + Markdown in the body), duplicate check (re-run the
   sender — nothing reposts), backlog check (old posts never appear),
   dead-webhook check (delete the test webhook in Discord, fire again —
   strikes accrue, disable lands, status RPC reports it), voice button
   tap test on Nathan's phone (the app handoff is device behaviour; only
   his check settles it). Push regression: the push sender's dry-run
   output is unchanged.
5. **Production run:** migration on production (Nathan runs the SQL or
   approves the established path, as with prior phases), app deploy,
   then per table he wants connected: he pastes the real webhook + voice
   invite, sends the test message, and the phase closes with his
   on-device check of one real board post landing in Discord.
6. **Named later step (not v1):** lift the sender into the
   `discord-notify` Edge Function (Option 2, §2.2) when tables beyond
   Nathan's own need it — detection module carries over unchanged.

---

## 5. Decisions for Nathan

Answer by number, as usual. Recommendations are mine; the call is yours.

**1. Which events are ON by default when a table connects Discord?**
The four toggles (§2.3) exist either way; this sets their starting state.
Options: (a) Board posts + character approval requests on; story placed and
music start off — the two that carry news a table can act on, the two that
are announcements opt-in; (b) Board posts only; (c) All four on.
**Recommendation: (a).** Approval requests are the sleeper feature — a
pending character is a player who can't play, and today nothing surfaces it
outside the table itself. Story and music starts duplicate things the table
usually already knows (and music already has its own push).

**2. Who can configure a table's Discord (voice link, webhook, toggles)?**
Options: (a) The table's DM only; (b) DM or the table's creator, if
different; (c) Any member.
**Recommendation: (a) DM only.** It matches how every other table write in
the app is gated (`is_party_dm`), and the webhook is a secret — the fewer
hands, the better. Your own tables are covered either way: Angela is DM of
the Nathan & Angela table, you are DM of new test. (b) exists for tables
where the creator handed DM duties to someone else and still runs the
group's Discord — say the word if that's a real case for you.

**3. Where does the Join Voice button live?**
Options: (a) In the app header beside the story subtitle — visible on every
tab during play; (b) On the Home tab's table view only; (c) Header + the
Tables list card.
**Recommendation: (a).** Play happens on the Turn log, Battle, and Maps —
Home is a lobby. The header is the only surface that's always there when
someone thinks "let's get on voice." (c) is a small add if you want to
join voice before opening the table.

**4. Board posts in Discord: how much of the post?**
Options: (a) Author + table + a ~300-character excerpt + link back;
(b) Author + table + first line only; (c) Author + table + link only, no
post text at all.
**Recommendation: (a).** The excerpt is what makes the channel useful — you
can read the game from Discord and only open the site to answer. (c) is
the privacy-conservative choice for tables whose Discord server includes
people not in the game; pick it if your server is public-ish. Note the
excerpt goes to everyone in that Discord channel, not just table members —
worth one thought before choosing (a) for a shared server.

**5. Music / session start as a Discord event: in or out?**
Options: (a) In, as a toggle, default off; (b) In, default on for tables
with Discord connected; (c) Out entirely — the music push already does
this job.
**Recommendation: (a).** It costs one toggle on machinery the music hook
already built, and groups that coordinate in Discord will want their
"session starting" signal where they actually are. Default off because it
duplicates the phone push for everyone else.

**6. Where does the sender live in v1?**
Options: (a) On Rick's VM, extending the push hook pattern — up to ~5
minutes behind, silent between 21:30 and 09:00 PT with a morning catch-up,
works for your tables now, detection module shared so it can move later;
(b) A Supabase Edge Function fired by database webhooks — seconds, around
the clock, works for any DM's table, but a bigger build and a new moving
part to maintain.
**Recommendation: (a) for v1.** It ships on the pattern that just survived
the push rebuild, and nothing about (a) is throwaway — the Edge Function
move is step 6 of the build order, not a rewrite. Choose (b) now only if
near-instant Discord posts matter more than shipping sooner.

**7. If the webhook dies (channel deleted, webhook removed in Discord)?**
Options: (a) Auto-disable after 3 failed sends; the DM sees "Discord
disconnected" in the Discord settings section and pastes a fresh webhook
to reconnect; (b) Keep retrying forever, silently; (c) Auto-disable + also
post a note on the table's board so the DM sees it during play.
**Recommendation: (a).** (b) hides a dead connection indefinitely — that's
the Frozen Sick push failure all over again, and we just dug out of that
one. (c) puts plumbing noise in front of players for a DM-only fix; the
settings line is enough, and it's where the fix happens anyway.

### 5.3 What you'll need to provide at build time

Nothing now — this is design only. When the phase builds, these need your
Discord account, so only you can make them:

1. **A throwaway test channel** in a Discord server you control (a private
   channel in your own server is perfect) for the clone rehearsal.
2. **A webhook URL for that channel**: in Discord — Edit Channel →
   Integrations → Webhooks → New Webhook (name it "The Quest Table"),
   Copy Webhook URL. You'll paste it into the *clone's* test table, never
   into chat.
3. **Later, for production:** one webhook per real table channel you want
   mirrored, created the same way, pasted into that table's Discord
   section in the app — plus, per table, a **voice-channel invite link**
   (right-click the voice channel → Invite People, set to never expire).

Webhook URLs are secrets: they get pasted into the app's write-only field
and nowhere else — not chat, not a doc, not a ticket.

---

*Design ends. Next step is Nathan's answers to §5 — after healing-tracking
ships, per the queue.*
