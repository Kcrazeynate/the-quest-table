the union (predecessor members + new roster +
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
   keeps fa