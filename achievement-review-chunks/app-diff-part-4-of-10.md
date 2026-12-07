fied by consumption
   (fourth hold review, 2026-12-06; CORRECTED eleventh, then
   fourteenth hold review, 2026-12-07).** The fourth-hold
   evidence (`.then().catch()`) proved nothing about
   `db.rpc()`'s own return, and the eleventh-hold correction
   (requiring `typeof db.rpc(...).catch === "function"`) is
   REMOVED by the fourteenth hold review: the implementation
   relies on `Promise.resolve()` consuming a thenable, so
   whether the builder's return has `.catch` is irrelevant.
   The real test is §6k1 — a `.then()`-only stub whose `.then`
   records consumption, plus a synchronous-throw stub. The
   try/catch belt covers a synchronous throw from `db.rpc()`.
6l. **Dismissed gold + distinct keys + starting level (fourth
   hold review, 2026-12-06).** No gold event fires for a dismissed
   character (creation branch and increase branch both gated);
   the eligibility event on un-dismissal is the awardable one,
   keyed by balance + transaction id. Gold and level keys carry
   `txid_current()`, so a repeated 100 → 500 → 100 → 500 is two
   events, not a duplicate. Creation at level 5+ emits a
   `level_changed` event (`level-start:<id>`) and awards
   Seasoned Adventurer at creation.
6m. **Invite proof + story author gates (fourth hold review,
   2026-12-06; invite boundary strengthened by the sixth,
   2026-12-06).** `campaign_invites.membership_created` exists;
   the §6 post-check asserts the live `respond_campaign_invite`
   body sets it from the insert result — exact strings, not a
   column-name match (`membership_created =
   (v_party_inserted > 0)` on accept, `= false` on decline,
   `GET DIAGNOSTICS` after the party_members INSERT) — plus that
   exactly two functions mention the flag at all, that
   `send_campaign_invite` never sets it, and that no INSERT /
   UPDATE / DELETE policy exists on `campaign_invites` (a table
   grant is not the effective privilege under RLS). A CHECK
   constraint backstops it: TRUE only on an accepted invite,
   NULL while pending, so a stale TRUE can never be carried into
   a later acceptance. The §5b copy was RE-DIFFED against the
   deployed body in `profile-friends.sql` on 2026-12-06 (sixth
   hold review): the bodies match apart from the three CHANGE
   additions — re-diff again before running if
   `profile-friends.sql` has moved since. The invite trigger
   reads the flag, never timestamps. The author-side
   `story_started` event is emitted only for a genuine
   post-launch activation, at whichever of (copy, activation)
   happens second, under the canonical `story-copy:` key (see
   6p). SUPERSEDED by the seventh hold review, 2026-12-06:
   there is NO author-side event at all — the badge is deferred,
   the copy trigger is removed, and the `story-copy:` key is
   retired. Ambiguous activations carry `author_id` NULL; the
   payload's `starter_id` is the INITIATING account recorded in
   `achievement_story_activations`, not the campaign owner and
   not the catalog starter id.
6n. **Evaluator awards + backfill runner (fourth hold review,
   2026-12-06).** The evaluator merges each definition's awards
   only if its guarded block completes — a rolled-back award
   cannot appear in the recorder's return. `run_backfill_section`
   refuses without the freeze seal row and processes rows in
   `ORDER BY user_id, source_created_at` (recipient lock order),
   not source timestamp order.
6o. **Fifth hold review fixes (2026-12-06).** (a) The session
   guard uses a real auth generation (`authGen`, bumped by the
   single `onAuthStateChange` listener on session-replacing
   events), not the user id — see 6h. (b) The story_started
   trigger emits roster events ONLY in ONE ascending pass, and
   the start RPCs pre-lock party + old + new campaign rows
   before any emitter fires — see checklist item 4 (seventh
   hold review, 2026-12-06; the fifth-hold off-roster author
   pass is retired with the deferred author event; two-phase
   pre-lock by the eighth hold review, 2026-12-06). (c) The
   "no RPC body is rewritten" claim is REMOVED: chunk 1
   rewrites exactly three RPCs, `respond_campaign_invite`
   (§5b) plus `create_party_campaign` +
   `set_party_active_campaign` (§5c/§5d); see §1. SUPERSEDED
   by the tenth hold review, 2026-12-07: chunk 1 now rewrites
   SEVEN RPCs — `set_campaign_complete` (§5e) and the three
   spell RPCs (§5f) join §5b/§5c/§5d; see 6s. (d) Step 4's
   refresh wording is "when EITHER RPC returned a new award",
   with legacy-only / replay-only / both / neither /
   one-success-one-error cases.
6p. **Sixth hold review fixes (2026-12-06).** (a) Emitter lock:
   every multi-recipient emitter takes `achievement:emitter`
   first, then its full recipient list sorted, before its first
   event — the end-and-switch transaction (completion, then
   activation in one RPC) is what per-emitter sorting alone
   could not order. (b) Server-recorded story association:
   `achievement_story_activations` (source story + campaign +
   initiating account `auth.uid()`), written by the activation
   trigger; the source is resolved by an exactly-one-copy count,
   never an unordered LIMIT 1; the backfill `story_started`
   section is deleted. (c) One gold event per character update:
   the stats trigger is a single decision with one final-row
   eligibility check; an undismiss + gold increase in one update
   emits one eligibility event, and an npc-slot exit while still
   dismissed emits none. (d) Backfill audit: the seal stores
   `candidates_hash` + `candidate_count`; Part 1 is one run
   (`begin_backfill_run` / `finish_backfill_run`, one `run_id`,
   `complete` only when every section has a row); Part 2 reports
   per `run_id`; the freeze timestamp is read from the seal;
   live skip diagnostics are labelled live and never compared
   against frozen counts; no cumulative-totals subtraction.
   (e) Canonical author key: `story-copy:<source>:<campaign>`
   whether the author is on or off the roster; roster events
   carry `author_id` NULL. SUPERSEDED by the seventh hold review,
   2026-12-06: there is NO author event at all in wave 1 — the
   `story-copy:` key is retired and the copy trigger is removed.
   (f) Clone plan: same-account fresh
   sign-in tested separately from token refresh, responses
   delayed at both the initial fetch and the optional refetch,
   UI verified after the auth transition (see Step 4).
6q. **Open judgment call (sixth hold review, 2026-12-06).**
   Pre-locking the union (predecessor members + new roster +
   author) inside `create_party_campaign` /
   `set_party_active_campaign` before the end step is the
   cleaner long-term form of the transaction-wide lock order,
   but it requires rewriting both RPCs, so it is NOT done in
   this chunk; the emitter lock is what makes their
   end-and-switch transaction safe for now. CLOSED by the
   seventh hold review, 2026-12-06: both RPCs ARE rewritten in
   this chunk (§5c/§5d) with the pre-lock; two-phase by the
   eighth hold review, 2026-12-06.
6r. **Ninth hold review fixes (2026-12-06).** (a) FK locks are
   row locks: every INSERT into `achievement_events`,
   `campaign_completion_snapshots`, or
   `achievement_story_activations` referencing a party or
   campaign takes a KEY SHARE lock on that row, which conflicts
   with the switch RPCs' FOR UPDATE. The quest/completion
   chains now pre-lock party, then campaign, FOR NO KEY UPDATE
   via `achievement_pre_lock_campaign_chain()` — it conflicts
   with FOR UPDATE (order established) and is compatible with
   KEY SHARE (the FK inserts never wait on it) — before any
   advisory lock; `spell_cast` and `story_published` pre-lock
   the same way in their triggers. The recorder takes no row
   locks centrally (it is called after `lock_recipients` in
   multi-recipient emitters). Chains whose FK locks are already
   taken by the source-row write before any advisory lock
   (character, table join, campaign rating) need no extra call.
   (b) Step 0b is now only what can pass on a clean refreshed
   clone: deployed captures/diffs + the policy gate (no write
   policy, no `FOR ALL` policy, RLS enabled). The CHECK
   constraint and the flag write probes moved to new Step 1b,
   after chunk 1. The §6 post-check now also requires RLS
   enabled on `campaign_invites` and rejects `FOR ALL`
   policies. (c) Part 2 runs as ONE REPEATABLE READ transaction
   (verification + reporting, one snapshot) and its seal check
   requires the exact eight expected section names. (d)
   `finish_backfill_run()` raises on an unknown or non-running
   run id instead of printing a success notice after updating
   zero rows. (e) Tamper probes are split: whole-set tamper
   (whole-set hash guard) vs section-seal-only tamper (the
   consumed-section guard, candidates + whole-set seal intact).
   (f) Delayed-refetch smoke expectations are split by auth
   transition: token refresh preserves the good render,
   switch/sign-out clears it via `clearRenderedScorecard()`.
   (g) The present-tense 'earns from live activations only'
   for the deferred badge is removed everywhere.
6t. **Eleventh hold review fixes (2026-12-07).** (a) Character
   stat updates need no parent lock at all (§5g): the recorder
   inserts campaign_id / party_id as NULL in the FK columns and
   merges the ids into the payload (payload keys win, nulls
   omitted), so the stats trigger's event insert cannot wait on
   a parent row on any writer path — including direct browser
   UPDATEs (character editor save), which take no locks before
   the character row and cannot be fixed by rewriting RPCs.
   Writer inventory traced against deployed Phase B bodies and
   `app.js`: `apply_character_change` / `undo_character_change`
   are already party-first (party `FOR UPDATE`, then character)
   and are deliberately NOT rewritten; bring/move/leave/kick
   take the FK KEY SHARE in the UPDATE itself; INSERT paths
   take it at the insert. Audit preserved in payload; the
   evaluator never reads the columns; §6 asserts the recorder
   shape. (b) Probe 11 gains spell-vs-switch cases (slot,
   cantrip, ritual × both switch RPCs) with seat-recheck-derived
   expectations (same-table switch does NOT reject a cast), a
   cast-vs-table-move rejection case, and a seated
   stat-update-vs-switch case. (c) Step 0b keeps its hard-gate
   status with an explicit exit checklist. (d) Step 4's
   `.catch()` check is now the §6k1 consumption test
   (`Promise.resolve()` on a `.then()`-only stub + a
   synchronous-throw stub) — the eleventh-hold `typeof
   db.rpc(...).catch` requirement is removed by the
   fourteenth hold review, it contradicted the implementation.
   (e) Backfill pause/drain is a requirement for the
   entire Part 1 write phase; coexistence-with-live-writers
   comments removed.
6u. **Twelfth hold review fixes (2026-12-07).** (a) Switch
   RPCs lock characters before Phase E: the campaign_id mirror
   UPDATE moves to between Phase R and Phase E in both switch
   RPCs (§5c (3b)), closing the stat-update cycle §5g left
   open; §6 assert (f) and a new Step 0b gate item check the
   deployed bodies for any character UPDATE after Phase E.
   (b) `first_spell` backfill omitted: the spell_cast section
   is deleted — the cast log has no cast-time actor, so it
   cannot prove the recipient; the seal now expects EIGHT
   sections. (c) `noteAchievements()` dispatches each RPC
   through its own `fireAchievementRpc()` helper, and Step 4
   smoke proves both dispatch even when one rejects. (d)
   Cast-vs-move probe is order-specific (rejection only when
   the move wins between the cast's seat read and its locked
   recheck). (e) The emitter-lock deadlock claim is marked
   SUPERSEDED in the backfill file; writer pause/drain for
   the whole Part 1 write phase stays a requirement.
6w. **Fourteenth hold review fixes (2026-12-07).** (a)
   PASTED-VS-RAW RECONCILIATION: the fourteenth review was of
   pasted text, and three of its syntax claims do NOT match the
   raw files (verified 2026-12-07 by grep against the raw
   sources — paste corruption, not file defects, so no raw
   change): the §6 registry check is `count(*), count(*)
   filter (where active)` (22 definitions, 14 active) — no
   bare `count()` anywhere in chunk 1; the two `length(...)`
   expressions DO have their subtraction operators; the app
   diff's JS blocks use `!==` throughout (`gen !==
   profileLoadGen`, never `gen ! profileLoadGen`); and the
   backfill award accumulator DOES have its `+` before
   `coalesce(...)`. The one real §6 defect was the
   comment-sensitive author-event check (below). (b) §6
   author-event check is now behavioural: the trigger emits
   exactly one `record_achievement_event` call, keyed
   `story-start:`, with `author_id` NULL — the old
   `position('story-copy:'...)` check searched a literal that
   also appears in other functions' comments. (c) Repeat
   manual completion now PRESERVES `completed_at`
   (`coalesce(completed_at, now())` in `set_campaign_complete`,
   §6 assert (h)); the switch-wins probe asserts the stored
   timestamp and the snapshot, not just the event count. (d)
   Backfill invite party attribution is OMITTED: the candidate
   used the campaign's party at freeze time, which is not
   acceptance-time evidence (`campaign_invites` has no party
   column; `campaigns.party_id` was changed once by the Phase
   A backfill and no constraint forbids a privileged change).
   The candidate's party_id is NULL and the payload carries no
   party_id