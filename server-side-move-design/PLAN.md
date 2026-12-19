# Server-Side Move — Build Plan (Order of Build item 4)

Companion to `DESIGN.md` in this folder. **Plan only — nothing here is built.**
Each piece is independently shippable, in this order, through the usual assembly
line (builder → independent checker → clone rehearsal → plain report → Nathan's
Go → launch). Launches serialize as always. A piece's switch-off step happens
only after its replacement is verified live — the VM originals are never
deleted in this plan, only switched off, and they stay in place as cold
fallback until Nathan says otherwise.

Decisions referenced (D1–D5) are the numbered decisions at the end of
`DESIGN.md`. Pieces that depend on a decision say so; the rest can start on a
plain build go.

---

## Piece 1 — State publisher: delete the file route (fixes the live failure) — ✅ LAUNCHED as v500 on 2026-12-18

Shipped per this plan (package `fix-rehearsal/2026-12-18-piece1-state-route/`, all five checker parts PASS, app rebased onto v499 at launch). One design-vs-build difference of record: the Archive rides on `get_campaign_state`'s new additive `archive` key, not `get_campaign_state_history` (DM-seat-only; the Archive is member-visible) — see the package REPORT §2.2. The Decision 3 render address shipped with the piece (`campaign-state` function v1, public GET, verify_jwt off). Switch-off done: the `dnd-hub-ai-dm-state-watch` hook is disabled; the publisher script stays on disk unused. Standing follow-up (REPORT §6g, not yet done): remove the handoff's file-URL fallback and point the outside-AI guide text at the render address.

**Ships:** app reads + one function change. No new server objects; **zero
Nathan dashboard steps.**
- App: Home glance and Home campaign cards read DB State first for
  `ai_dm_enabled` campaigns (generalised `fetchDbCampaignState` over the
  existing `get_campaign_state` RPC); the State tab's Archive for AI DM
  campaigns renders from `get_campaign_state_history`. Non-AI-DM campaigns
  keep reading their files, untouched.
- `gemini-ai`: the starter-framework handoff reads the newest
  `ai_dm_state_versions` row instead of fetching the published file (file
  URLs kept as fallback until switch-off).
- Depends on: Decision 3 only for whether the optional render address is
  added later — Piece 1 itself ships either way.

**What could break:** Home showing a wrong or stale State if the per-campaign
RPC read mishandles the found:false case (a campaign with a file but no DB
version yet must fall back to the file, as the State tab already does); the
archive renderer if the history rows' shape differs from the archive file's;
the handoff seeding if the row read misses the file's whitelist discipline.

**Clone rehearsal:** on the clone, seed an AI DM campaign with DB State
versions and no published file: Home glance + cards show the DB State; a
campaign with a file and no DB version still shows the file; archive renders
from history and matches the old file's rendering for the same versions;
a starter-framework handoff seeds from the DB row. Then the same pass on
production Emberford post-launch: Home shows State v3 with the publisher
never having run.

**Switch-off (after production verification):** disable the
`dnd-hub-ai-dm-state-watch` hook. `publish-ai-dm-state.js` and its watermark
stay on disk, unused. The published files stay where they are (the app no
longer reads them for AI DM campaigns); nothing is deleted.

---

## Piece 2 — The push spine (no sender behaviour changes yet) — ✅ LAUNCHED on 2026-12-18 (no app version)

Shipped per this plan (package `fix-rehearsal/2026-12-18-piece2-push-spine/`, independent check all-PASS; REPORT §6 is the launch record). Production now has: the `push_deliveries` + `push_sweep_heartbeat` tables (RLS on, no policies), the `push-notify` function v1 ACTIVE (verify_jwt on), the three `WEBPUSH_*` secrets set from the VM file (never printed/logged; Decision 4), the two Vault entries, and the pg_cron `push-notify-sweep` job (`*/5`, self-firing verified). Nathan authorized one test invocation at launch: both of his own subscriptions recorded `sent` — the spike's last hop (real device delivery) is proven through the full production path. Built to the Decision 1 = B ruling (immediate, 24/7; no window/hold — the "window/hold rule" wording in the Ships list below predates the ruling). No webhooks, no sender behaviour changes, no switch-off; Pieces 3–6 still to come.

**Ships:** server plumbing only; no user-visible change.
- Migration: `push_deliveries` table (the delivery record, DESIGN §3.1).
- Edge Function `push-notify` deployed with: the Web Push delivery spike
  result baked in (library or hand-rolled, per the spike), routing and
  recipient resolution ported from `push-common.js`, the window/hold rule
  (Decision 1), per-attempt delivery rows, dead-subscription pruning.
- VAPID: existing key pair's private key set as an Edge Function secret by
  script, straight from the VM file, never printed or logged (Decision 4).
- pg_cron enabled; one 5-minute sweep job calling `push-notify` via pg_net
  (held-delivery drain + heartbeat row; the nudge joins it in Piece 6).

**What could break:** nothing user-visible — no webhooks point at the
function yet, so it can only be invoked by test calls and the sweep. The
real risk is the spike failing late; that's why the spike is first, before
any sender logic is ported.

**Clone rehearsal:** on the clone project, with a dedicated test
subscription (a browser profile subscribed on the clone origin, pointing at
a real device the builder controls): the spike delivery displays on the
device; window/hold logic records a held row outside the window and the
sweep sends it inside; a 410 endpoint is pruned and recorded; every attempt
leaves exactly one `push_deliveries` row with the provider's status.

**Switch-off:** none — nothing on the VM changes in this piece.

---

## Piece 3 — Board + music pushes move (A1, A6) — 🔶 RICK-SIDE LAUNCHED 2026-12-18; shadow window opens on Nathan's two webhook steps

Built + independently checked (all-PASS, one mandatory §6 correction applied) and Rick-side launched 2026-12-18 on Nathan's go (package `fix-rehearsal/2026-12-18-piece3-board-music/`, REPORT §8 is the launch record): migration 03 applied to production (`push_deliveries` status admits `shadow`; `push_sender_config` seeded board → shadow, music → shadow) and `push-notify` v2 ACTIVE with the board + music handlers aboard, both kinds in shadow mode; Piece 2's sweep verified intact on v2. No webhooks exist yet — **the shadow window opens when Nathan creates `push-messages` (messages Insert) and `push-music` (music_state Update)** per `launch/WEBHOOK-STEPS.md`. The flip + VM hook switch-off remain a separate post-window step needing Nathan's word.

**Ships:** two database webhooks (**Nathan dashboard steps 1 and 8**:
`messages` INSERT, `music_state` UPDATE → `push-notify`) and the function's
board + music handlers going live, first in shadow mode (Decision 5):
recording would-send rows while the VM senders keep sending for real.
After the comparison window agrees, the flip: server sends, VM hooks off.

**What could break:** double buzzes if both sides send (shadow mode exists
precisely to prevent this); the `[AI chat]` exclusion or author exclusion
ported wrong (a player buzzed for their own post); music flip detection
firing on the skip-votes row.

**Clone rehearsal:** clone webhooks on the clone's tables → post as one
fixture account, confirm the other fixture's test device is buzzed and the
author's is not; `[AI chat]` post buzzes nobody; music false→true flip
buzzes the table, a track change while playing does not.

**Switch-off (after the flip verifies on production):** disable
`dnd-hub-push-watch` and `dnd-hub-music-start`. Senders and watermarks stay
on disk.

---

## Piece 4 — Seat + request pushes move (A2, A3) — closes fix-batch 158(b) — 🔶 RICK-SIDE LAUNCHED 2026-12-18 (with the §3 Insert widening, as Nathan ruled); shadow window opens on Nathan's four webhook steps

Built + independently checked (all seven parts PASS) and Rick-side launched 2026-12-18 on Nathan's go — "Launch Piece 4, with the Insert widening" (package `fix-rehearsal/2026-12-18-piece4-seat-requests/`, REPORT §7 is the launch record): SQL 04 applied to production (`push_sender_config` now holds seat → shadow, requests → shadow alongside board/music) and `push-notify` v3 ACTIVE with the seat + requests handlers aboard, both kinds in shadow mode; Piece 2's sweep verified intact on v3 (hand-invoke 200, heartbeat advanced) and the delivery record untouched by the launch. The §3 widening Nathan ruled is in the deployed bundle (router accepts `characters` INSERT + UPDATE, verified in the eszip body; the checker had confirmed the handler derives the request transition from a null old row and the widening fires it for the directly-created-pending shape alone). No webhooks exist yet — **the shadow window opens when Nathan creates `push-characters` (characters, Insert + Update), `push-party-members` (party_members, Delete), `push-friend-requests` (friend_requests, Insert + Update) and `push-campaign-invites` (campaign_invites, Insert + Update)** per `launch/WEBHOOK-STEPS.md`. The flip + VM hook switch-off remain a separate post-window step needing Nathan's word; the flip's first real `sent` row is the production proof that closes fix-batch 158(b).

**Ships:** four database webhooks (**Nathan dashboard steps 2–5**:
`characters` UPDATE, `party_members` DELETE, `friend_requests` and
`campaign_invites` INSERT+UPDATE → `push-notify`), the seat + request
handlers live, shadow-then-flip as Piece 3.

**What could break:** transition misclassification (an approval read as a
removal, a withdrawal buzzed as a rejection — the wording rules in the VM
sender's README are the spec and port verbatim); the member-removal
suppression rule; a DM buzzed about their own character's request (today's
skip must survive).

**Clone rehearsal:** the full seat taxonomy on clone fixtures — request,
approve, reject-while-pending, remove-while-seated, member removal with
characters, DM's own character — each producing exactly the pushes the VM
sender produces for the same moves, compared row-by-row in
`push_deliveries`; friend request and invite received/answered/cancelled
likewise. Production proof after flip: the next real seat request's
delivery is a queryable `push_deliveries` row — the exact check that was
impossible for Bram.

**Switch-off:** disable `dnd-hub-seat-watch` and `dnd-hub-requests-watch`.

---

## Piece 5 — Badge + level-up pushes move (A4, A5) — 🔶 RICK-SIDE LAUNCHED 2026-12-18; shadow window opens on Nathan's last two webhook steps

Built + independently checked (all six parts PASS) and Rick-side launched 2026-12-18 on Nathan's go — "Launch Piece 5 — start its shadow window" (package `fix-rehearsal/2026-12-18-piece5-badges-levelups/`, REPORT §7 is the launch record): SQL 05 applied to production (`push_sender_config` now holds badges → shadow, levelups → shadow alongside board/music/seat/requests — all six kinds shadow) and `push-notify` v4 ACTIVE with the badge + level-up handlers aboard; Piece 2's sweep verified intact on v4 (hand-invoke 200, heartbeat advanced) and the delivery record untouched by the launch (still only the 2 Piece 2 `test` rows; production `character_level_ups` was empty at launch and remains unstamped — no events fired). One correction of record from the build (REPORT §3, checker-confirmed): `push_sent_at` is **not** the VM sender's already-sent marker (its state file is) and nothing reads it; the handler preserves the sender's observable stamping behaviour exactly (never in shadow; in live only after a delivery with no failed outcome). No webhooks exist yet — **the shadow window opens when Nathan creates `push-badges` (user_achievements, Insert) and `push-levelups` (character_level_ups, Insert)** per `launch/WEBHOOK-STEPS.md` — the last two webhooks of the move. The flip + VM hook switch-off remain a separate post-window step needing Nathan's word.

**Ships:** two database webhooks (**Nathan dashboard steps 6 and 7**:
`user_achievements` INSERT, `character_level_ups` INSERT → `push-notify`),
handlers live, shadow-then-flip as before.

**What could break:** tier-label wording drifting from the app's badge list
(the labels port from the VM sender, which mirrors the app — the rehearsal
compares strings); level-up pushes going to the XP-awarder instead of the
character's owner.

**Clone rehearsal:** earn a badge and a tier-up on fixtures; award XP across
a level threshold from a *different* account and confirm the push targets
the owner; `push_sent_at` stamped on the level-up row.

**Switch-off:** disable `dnd-hub-badge-watch` and `dnd-hub-levelup-watch`.

---

## Piece 6 — The AI DM nudge joins the sweep (A7), and the VM-off test — ✅ LAUNCHED 2026-12-18 (no app version)

Built + independently checked (all six parts PASS, one wording correction
in CHECKER.md part 6) and launched 2026-12-18 under Nathan's loop grant —
"run the loop on the rest of 5 and then 6" (package
`fix-rehearsal/2026-12-18-piece6-nudge/`, REPORT §7 is the launch record):
`push-notify` v5 ACTIVE with the nudge phase in the sweep; the sweep
verified on production (hand-invoke 200, heartbeat advanced, detail now
carries the `nudge` counters; one self-fired cron tick confirmed the
same). No production collection round was due at launch (zero collecting
rounds existed), so the first-due-round proof rests on the interim
heartbeat + counters evidence per §6 step 3 — the first due round in
Emberford play closes it when it happens. In the same launch window the
`dnd-hub-ai-dm-nudge-watch` hook was disabled and verified
(`enabled: false`); the sender script stays on disk untouched. End-state
picture after this launch: of the eight Class A hooks, exactly **2 are
off** (the State publisher, Piece 1; the nudge, this piece) and the six
sender hooks (board, music, seat, requests, badge, level-up) stay **on**,
pending their shadow-window flips on Nathan's word — the plan text below
("all eight Class A hooks are off" at Piece 6) assumed the flips would
precede it; they did not, and the VM-off end-state test below runs once
the flips are done.

**Ships:** the sweep action gains the nudge query + stamping (same rules as
the VM sender). No new webhooks, no Nathan steps.

**What could break:** double-nudging if the VM sender and the sweep overlap
(switch the hook off in the same launch window — the nudge is idempotent
per round via `nudged_user_ids`, so a single overlap can at worst stamp
twice, never buzz twice, provided the sweep checks the stamp before
sending, as the sender does today); the ladder misreading the stamp.

**Clone rehearsal:** a collecting round past `nudge_due_at` with an
unanswered participant: the sweep nudges once, stamps, and a second sweep
sends nothing; a round inside the window vs outside behaves per Decision 1.

**Switch-off:** disable `dnd-hub-ai-dm-nudge-watch`. At this point **all
eight Class A hooks are off** and nothing in Class A runs on the VM.

### The end-state test — proving the product runs with this VM off

Run once, after Piece 6, on production, over a normal play weekend:

1. Confirm all eight Class A hooks are disabled and no VM process touches
   the product (the Class B hooks, if Decision 2 is A, are named as the
   only VM activity left, and they serve Rick's own DMing, not the site).
2. Play normally — board posts, a seat request and approval, music, an AI
   DM session at Emberford, badges/level-ups as they come.
3. Audit afterwards, from records that live server-side: every event in
   `messages` / `characters` / `user_achievements` / `character_level_ups`
   for the window has matching `push_deliveries` rows with sent status;
   `net._http_response` shows the webhook and sweep firings; Home at
   Emberford showed the live DB State throughout with the publisher off.
4. Any event without a delivery row is a named failure with a record to
   investigate — the audit is possible at all only because the delivery
   log exists, which is the point of the move.

Passing that audit is the definition of done for item 4: the site ran a
weekend on its own servers, with the proof in its own database.

---

## Sequencing notes

- Piece 1 is first because it's the live failure and needs no decisions and
  no dashboard steps. Pieces 2–6 follow in order; 3–5 can overlap in build
  but flip one at a time.
- Nathan's eight webhook steps arrive with Pieces 3, 4, and 5 — never more
  than four at a time, each with the exact dashboard path used for the
  Discord webhooks.
- The interim direct push of Emberford's State file (already approved and
  handled separately) is a stopgap for today only; Piece 1 makes the route
  it patches unnecessary.
- Nothing in this plan deletes a VM file or a hook. Switch-offs are
  disables; deletion, if ever, is a later word from Nathan.
