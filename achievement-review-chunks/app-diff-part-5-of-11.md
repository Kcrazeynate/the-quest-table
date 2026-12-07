was of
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
   party_id key; `welcoming_table` never reads it. (e) Strict
   mode's completion claim is NARROWED and a Part 1c live-event
   strict audit (`audit_live_events_strict()`) is the separate
   path for pre-existing events, with a Part 2 gate requiring
   a passing audit for the seal; a new acceptance function
   (`verify_backfill_acceptance(first, rerun, audit)` — three
   arguments by the fifteenth hold review, 2026-12-07; the
   fourteenth-hold form took only the two run ids) is the
   named-run check Part 2's seal verification is not. (f) The
   `db.rpc()` itself must expose `.catch()` requirement is
   REMOVED — the implementation relies on `Promise.resolve()`
   consumption, tested by §6k1. (g) Timeout wording corrected:
   `lock_timeout` gives 55P03; a `statement_timeout` expiry is
   57014. The duplicate strict-evaluation probe bullet is
   consolidated into one, plus a pre-existing fail-soft event
   audit case. Lock order: the capture-and-diff gate (Step 0b,
   including downstream triggers and guards) and the separate
   writer pause/drain for the whole Part 1 write phase are
   retained; the `pg_stat_activity` query is the check after
   the pause, not the pause itself. Activation audit: the sole
   copy row in `achievement_story_activations` is an audit
   observation, not proof the initiator selected that source —
   that is why no author event is emitted from either path.
6x. **Fifteenth hold review fixes (2026-12-07).** (a)
   Part 1c audit reports through a COMMITTED row, not a raise:
   `audit_live_events_strict()` inserts the 'passed'/'failed'
   row and RETURNS its counts — it never raises on a failed
   event — so repairs for events that passed before the
   failure are kept, and the audit log DDL now enables RLS
   and revokes all browser-role privileges (operator-only,
   verified by a DO assert in the backfill file). Part 2
   requires the LATEST audit row for the seal hash to be
   'passed'; an older pass does not survive a failed repeat
   audit, and the report prints that audit's id, scope,
   evaluated count, and repair count. The audit walks live
   events in recipient order (`user_id, created_at, id`) and
   runs under the same writer pause/drain as Part 1 — the
   pause covers every award-writing path, not just
   source-table mutations; `pg_stat_activity` is the drain
   check, not the pause. The audit is a point-in-time check
   of live-origin events only. (b) Acceptance is a
   three-argument named-run check:
   `verify_backfill_acceptance(first, rerun, audit)` — both
   runs pinned to the current seal, rerun started after the
   first completed, exactly the eight expected sections each,
   per-section inserted+skipped = sealed count, rerun
   inserted ZERO and awarded ZERO everywhere; the negative
   case (zero inserts, nonzero awards) is now a rejection.
   Part 2 calls it in the same REPEATABLE READ snapshot as
   the report. (c) §6 lock asserts tightened: the spell-RPC
   party-lock check now requires the party-lock text to
   exist (position() returns 0 for a missing lock, and 0 is
   not greater than the campaign-lock position), and the
   completion-trigger check verifies the chain helper before
   BOTH the snapshot insert and the first recipient lock.
   The capture-and-diff gate stays: substring checks do not
   prove executable control flow or downstream lock order.
   (d) Step 0b's expected diff for `set_campaign_complete`
   lists the `coalesce(completed_at, now())` preservation
   as an expected delta when the captured body re-stamps.
   (e) Same-party races force EACH ordering separately
   (quest-vs-switch, manual-vs-switch, stat-update-vs-
   switch); the stat-update probe asserts the event's
   campaign against the campaign at stat-write time, and
   the manual probe captures the winner's `completed_at`
   before releasing the loser. The stale sentence treating
   a lock timeout as an undetected deadlock is removed;
   the diagnostic rule (55P03 = failed probe, diagnose and
   re-run) stands. (f) Step 4's last `.catch()` requirement
   is replaced by the §6k1 thenable-consumption and
   independent-dispatch check. (g) The audit repair case
   uses a fault in a VALID, QUALIFYING definition that
   fails during live evaluation, removed without removing
   the definition, asserting the exact award absent before
   the audit and present after — plus a repeat-audit case
   where an older pass must not satisfy the gate after a
   failed repeat audit. Recovery runs are not idempotency
   reruns, and inserted counts alone need not equal sealed
   counts when some candidates already had recorded keys.
6v. **Thirteenth hold review fixes (2026-12-07).** (a)
   `fireAchievementRpc()` now consumes each result with
   `Promise.resolve(makeRpc()).catch(...)` inside its own try:
   a `.then()`-only return can no longer silently skip its RPC,
   and a synchronous throw still cannot suppress the second
   call; Step 4 smoke proves both requests EXECUTE (then-only
   stub + sync-throw stub), not just that `db.rpc()` was called
   twice. (b) Step 0b no longer asks deployed bodies to prove a
   post-migration property: mirror-before-Phase-E is checked in
   the PROPOSED replacements at Step 0b and in the INSTALLED
   bodies after apply (§6 assert (f), Step 1); the move guards
   and downstream triggers are inspected as part of the diff
   comparison. (c) Step 3 is one sequence (freeze → preview and
   review → pause and drain → first run → verified report →
   new run ID against the same seal → verified rerun report);
   the two-open-runs test is replaced by a stale/unknown-ID
   rejection test, and the rerun criterion is 8 sections, not
   9. (d) Backfill evaluation is strict (`p_strict = true`):
   an evaluation failure raises and aborts the section, so a
   clean completion proves evaluation succeeded; live gameplay
   keeps fail-soft. A controlled failure test distinguishes
   "no award due" from "evaluation failed". (e)
   `clearRenderedScorecard()` now clears name, bio, invite
   controls, and the viewed-profile selection too, and Step 4
   smoke checks them; the marker assertion is reconciled
   (a rejected response must not CHANGE the markers, not
   equal the current generation). (f) Probes tightened:
   identity-specific duplicate expectations, isolated
   first-award fixtures, lock timeout (55P03) as a failed probe
   to diagnose, never proof of deadlock. (g) Design backfill
   table: First Spell now "No — earns from launch day".
6s. **Tenth hold review fixes (2026-12-07).** (a) Manual
   completion is party-first: chunk 1 rewrites
   `set_campaign_complete` verbatim from
   `phase4-parties.sql` (§5e) plus a party `FOR UPDATE`
   before the `completed_at` UPDATE; the auto-complete path
   was already party-first (`set_quest_status` locks party,
   then campaign, then quest) and the switch end flow was
   already phase-R locked — both are now asserted in §6
   instead of assumed. A direct privileged/SQL-editor
   `completed_at` UPDATE is not a supported app path. (b)
   Spell RPCs lock the campaign before the character: chunk
   1 rewrites `spend_spell_slot` + `log_cantrip_cast` +
   `log_ritual_cast` verbatim from
   `table-model-phase-b.sql` (§5f) plus a campaign `FOR
   UPDATE` between the party lock and the character lock;
   the trigger's chain-helper call is a re-entrant no-op on
   those paths and a backstop for other writers. (c) The
   chain helper rechecks the campaign's party
   unconditionally (null -> party included) and fails closed
   on a missing campaign row; §6 asserts both. (d) Step 0b
   now captures and diffs all SEVEN rewritten RPC bodies,
   and also captures `set_quest_status` +
   `maybe_auto_complete_campaign` read-only (derivation
   source for the switch-wins expectation, not rewritten).
   (e) Probe 11 gains a manual-completion vs
   end-and-switch contention probe, and the same-party
   switch-wins expectation is derived from the deployed
   `set_quest_status()` guards. (f) The Step 4 delayed-refetch
   'previous render remains visible' line is qualified
   token-refresh-only. (g) Backfill operator notes keep
   event totals and award totals distinct: `origin =
   'live'` counts live events, not live awards.
6e. **Overloads.** `record_achievement_event()` has defaults, so it
   is callable with fewer than 9 arguments, and an earlier draft
   may have left a shorter overload behind. The migration revokes
   EXECUTE on EVERY overload (a `pg_proc` loop, not one signature)
   and the post-check asserts no overload is executable by
   `authenticated`. Same for `evaluate_achievements()`.
   `reconcile_achievements()` must not exist at all — the post-check
   raises if any function by that name is found.
7. **Legacy paths NOT covered** (flagged, not fixed in wave 1):
   - `join_campaign()` in `app.js` / `join_campaign` RPC inserts
     `campaign_members` directly without a `party_members` row, so
     no `table_joined` event fires. Grep shows no live app call site
     (pre-table-model bootstrap code); confirm dead before relying on it.
   - `createCampaign()` in `app.js` inserts into `campaigns`
     directly (pre-table-model). Under Phase B guards this should
     already fail; if it ever succeeds, no `story_started` event
     fires because `parties.active_campaign_id` is never set.
8. **Assumptions, resolved 2026-12-06:**
   - **A1** `character_for_every_occasion` = 3 distinct classes
     (backfill expectation: Nathan earns it with 4 classes).
   - **A2** Treasure tier cap 10,000 GP (20 tiers), stated in the
     popup text.
   - **A3/A4** Live `story_continues` / `table_regular` / `both_sides`
     use snapshots captured at the action, not current membership:
     the completion snapshot is written at completion time and the
     start snapshot at start time; a resume emits no event. Backfill
     writes NO completion snapshots and NO `campaign_completed` /
     `quest_done` events at all (second hold review, 2026-12-06):
     current members, current roles, and current member counts
     cannot prove completion-time facts. `the_story_continues` is
     not backfilled at all.

## 3. Clone test plan (revised 2026-12-06 after the second hold review)

### Step 0 — Refresh the clone from production FIRST

The clone (`quest-table-clone`, ref `yenjnwgshqattyxbsnra`) is a
pre-Phase-B snapshot (2026-12-05 ~18:34 PT). It CANNOT test Phase B
RPCs, guards, trigger ordering, or API permissions. Re-copy prod
to the clone with the Phase B clone-copy procedure
(`~/workspace/dnd-hub/clone/clone-copy.sql`) before anything below.
If the re-copy is skipped, the whole rehearsal is invalid — say so
in the report instead of reporting a pass.

Run via the clone Management API helper
(`~/workspace/custom-connectors/custom.supabase-clone/`), never by
hand in the clone SQL editor with prod credentials. Do NOT run any
of this against production until Nathan + reviewer approve.

### Step 0b — Capture-and-diff gate (BEFORE chunk 1 is applied)

Eighth hold review (2026-12-06): the capture-and-diff is a GATE,
not a check buried under 'Apply chunk 1'. NOTHING in Step 1 runs
until this gate passes — the deployed bodies must be captured from
the REFRESHED clone (Step 0) and diffed BEFORE chunk 1 replaces
them, or there is nothing left to diff against.

- Capture the DEPLOYED body of each rewritten RPC from the clone:
  `select pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure);`
  → save as `deployed-respond_campaign_invite.sql`;
  `select pg_get_functiondef('public.creat