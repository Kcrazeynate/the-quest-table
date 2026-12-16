s (Perplexity, 2026-12-07 ~15:08 PT)

1. **Pasted-vs-raw reconciliation.** The fourteenth review was
   of pasted text; three syntax claims do not match the raw
   files (verified by grep, 2026-12-07): the §6 registry check
   is `count(*), count(*) filter (where active)` (22
   definitions, 14 active) — no bare `count()` in chunk 1; the
   two `length(...)` expressions have their subtraction
   operators; the app diff uses `!==` throughout and the
   backfill accumulator has its `+` before `coalesce(...)`.
   Those were paste corruption, not file defects — no raw
   change. The one real §6 defect was the comment-sensitive
   author-event check (item 2).
2. **§6 author-event check is behavioural.** The old check
   searched `trg_achievement_story_started`'s body for the
   literal `'story-copy:'`, which also appears in other
   functions' comments — one future comment away from a
   false-failing migration. It now checks what the trigger
   does: exactly one `record_achievement_event` call, keyed
   `'story-start:'`, with `'author_id', null::text` in the
   payload.
3. **Repeat manual completion preserves `completed_at`.**
   `set_campaign_complete` re-stamped `now()` on a repeat
   completion while the trigger suppressed the second event —
   the stored timestamp lied while the event count told the
   truth, and the switch-wins probe's "losing completion is a
   no-op" expectation was false against the deployed body.
   Decided: preserve (`coalesce(completed_at, now())`); §6
   assert (h) enforces it; the probe asserts the stored
   timestamp and the snapshot, not just the event count.
4. **Backfill invite party attribution omitted.** The freeze
   took `party_id` from the campaign's association at freeze
   time. `campaign_invites` has no party column, and
   `campaigns.party_id` was changed once by the Phase A
   backfill with no constraint forbidding a privileged change,
   so it is not acceptance-time evidence. The candidate's
   party_id is NULL and the payload carries no party_id key.
   The live trigger keeps its party — it reads it in the same
   transaction as the acceptance. `welcoming_table` never
   reads party_id, so no award changes.
5. **Strict mode's completion claim narrowed; Part 1c audit.**
   A complete run proves newly inserted events were evaluated
   successfully. Pre-existing keys were not re-evaluated by
   the run — a live event could already exist after a
   fail-soft evaluation warned and skipped a definition.
   `audit_live_events_strict()` (Part 1c) re-evaluates every
   live-origin event in strict mode, repairs missed awards,
   and logs a passed/failed row per seal hash; Part 2's DO
   block requires a passing audit for the seal. SUPERSEDED
   by the fifteenth hold review (2026-12-07): the audit does
   NOT raise on a failure — a raise rolled the log row and
   every repair back. Failures are reported through the
   COMMITTED audit row, and Part 2 requires the LATEST audit
   row for the seal to be 'passed'. A controlled pre-existing
   fail-soft event case is added to the test plan; the
   new-insert rollback case does not cover it.
6. **Part 2 acceptance is a named-run check.**
   `verify_backfill_acceptance(first_run, rerun, audit_id)`
   raises unless both runs are 'complete' and pinned to the
   current seal, the rerun started after the first run
   completed, each run has exactly the eight expected
   sections, per-section inserted+skipped equals the sealed
   candidate count, and the rerun inserted zero AND awarded
   zero everywhere — updated by the fifteenth hold review
   (2026-12-07); the fourteenth-hold form never read
   new_awards and did not check the seal pin, the rerun
   ordering, or the audit. A rerun that inserted or awarded
   anything was a recovery run and must be reported as one,
   with the failed run it recovered from — not as the
   idempotency rerun. Part 2's DO block verifies the seal
   only; the verifier is called in the same snapshot as the
   report.
7. **Test-plan contradictions fixed.** The requirement that
   `db.rpc()` itself expose `.catch()` is removed — the
   implementation relies on `Promise.resolve()` consumption,
   tested by §6k1. Timeout wording corrected: `lock_timeout`
   gives 55P03; a `statement_timeout` expiry is 57014, not
   55P03. The duplicate strict-evaluation probe bullet is
   consolidated into one. Dry-run instructions consistently
   require eight sealed sections. Lock order: the
   refreshed-clone capture-and-diff gate (including downstream
   triggers and guards) and the separate writer pause/drain
   for the entire Part 1 write phase are retained; the
   `pg_stat_activity` query is the check after the pause, not
   the pause itself. Activation audit: the sole copy row in
   `achievement_story_activations` is an audit observation,
   not proof the initiator selected that source — that is why
   no author event is emitted from either path.

## Fifteenth hold review fixes (Perplexity, 2026-12-07 ~15:19 PT)

1. **Part 1c audit reports through a committed row, not a
   raise.** The fourteenth-hold `audit_live_events_strict()`
   inserted a 'failed' row and then raised — the raise rolled
   back the row and every award repair the call had made, so
   a probe expecting both a raised error and a persisted
   'failed' row could never pass, and a passing repair was
   lost with the failure. Decided: failures are reported
   through the COMMITTED audit row (status 'failed', with the
   first_failure text) and the returned failures count; the
   function does not raise on a failed event. Part 2 requires
   the LATEST audit row for the seal hash to be 'passed' —
   an older pass does not survive a failed repeat audit — and
   the report prints that audit's identity, scope, evaluated
   count, and repair count. The audit walks live events in
   recipient order (`user_id, created_at, id`), the same lock
   order live emitters use.
2. **Acceptance is a three-argument named-run check.**
   `verify_backfill_acceptance(first_run, rerun, audit_id)`
   raises unless both runs are 'complete' and pinned to the
   CURRENT seal, the rerun started after the first run
   completed, each run has EXACTLY the eight expected
   sections (no extras, independently re-established, not
   inherited from finish_), per-section inserted+skipped
   equals the sealed candidate count, and the rerun inserted
   ZERO and awarded ZERO in every section. The negative case
   — zero inserts but a nonzero award count — is now a
   rejection; the fourteenth-hold verifier never read
   new_awards. The named audit must be 'passed' AND the
   latest audit row for the seal. Part 2 calls the verifier
   in the same REPEATABLE READ snapshot as the report, so
   acceptance and reporting cannot disagree.
3. **Writer pause covers Part 1c.** The audit writes awards,
   so it is an award-writing path too. The pause/drain stays
   in force through the audit; the gate covers every
   award-writing path, not just source-table mutations. The
   audit is a point-in-time check of live-origin events, not
   proof about future events or skipped keys of other
   origins. The `pg_stat_activity` query is a drain check,
   not a way to prevent new writers.
4. **Audit log is operator-only.** The submitted
   `achievement_live_audit_log` DDL had no RLS and no
   browser-role revocation, while a 'passed' row authorizes
   Part 2 to report and first_failure can expose internal
   diagnostics. The DDL now enables RLS, revokes all from
   public/anon/authenticated, and a DO assert verifies
   effective access for both anon and authenticated before
   the gate is trusted.
5. **§6 lock asserts tightened.** The spell-RPC check could
   pass with the party-lock text absent (`position()` returns
   0, and 0 is not greater than the campaign-lock position).
   The completion-trigger check claimed both orderings but
   its predicate only checked the snapshot anchor. Both are
   fixed, and every anchor is required to exist. The
   capture-and-diff gate stays: substring checks do not prove
   executable control flow or downstream lock order.
6. **Test-plan fixes.** Step 0b's expected diff for
   `set_campaign_complete` lists the
   `coalesce(completed_at, now())` preservation as an
   expected delta when the captured body re-stamps it.
   Same-party races force EACH ordering separately; the
   stat-update probe asserts the event's campaign against
   the campaign at stat-write time; the manual probe captures
   the winner's `completed_at` before releasing the loser.
   The stale sentence treating a lock timeout as an
   undetected deadlock is removed. Step 4's last `.catch()`
   requirement is replaced by the §6k1 thenable-consumption
   and independent-dispatch check. The audit repair case
   uses a fault in a valid, qualifying definition that fails
   during live evaluation, removed without removing the
   definition. Recovery runs are not idempotency reruns, and
   inserted counts alone need not equal sealed counts when
   some candidates already had recorded keys.

## Sixteenth hold review fixes (Perplexity, 2026-12-07 ~15:35 PT)

Verdict: Hold; no production approval. No new evidence-honesty
defects in the backfill's acceptance path; the app diff closes
the session race from the earlier review. Three blockers below,
plus smaller fixes. The reviewer read File 3 Part 1 close,
Part 1c, acceptance and Part 2 in full, and all of File 4; for
File 1, File 2, and File 3 Parts 0–1 builders it had only the
earlier summary and what File 4 says — it did NOT re-verify the
dismissed-gold fix, the `membership_created` write or
`v_def_new` accumulation, the two-phase pre-lock, or the level
and gold candidate filters in the raw SQL. This pass answers
that offer: the excerpts it asked for (chunk-1 §5–§6 and
backfill Parts 0a–1) are prepared as separate paste-ready files
in `achievement-review-chunks/` (extra-chunk1-s5-s6.md,
extra-backfill-p0-p1.md — NOT counted in the four-file prompt),
so the next reviewer can re-check them in full.

1. **Audit scope is now provable, not just point-in-time.**
   The audit was bound only to the seal hash; acceptance never
   required it to postdate the first run, nothing compared its
   scope to the live events at Part 2 time, and the pause left
   no record — a lapse would pass every check. Fix, all in the
   backfill file: `audit_live_events_strict()` now stores the
   live-event scope it covered on the audit row
   (`live_event_count`, plus the (created_at, id) maximum of
   the live events it saw); `verify_backfill_acceptance()`
   requires `audited_at > first run completed_at`, requires
   the live count and max to still equal the audited values
   (checked inside Part 2's REPEATABLE READ snapshot, and
   re-checked in Part 2's DO block against the LATEST audit
   row), and requires a writer-pause attestation row
   (`achievement_writer_pause_attestation`, operator-only like
   the other staging tables) covering [first run started_at,
   audit audited_at]. Part 2's report prints the audit scope
   next to the live counts now, and the attestation row. The
   pause is a HARD GATE in the report, not a note.
2. **Probe 11 forced orderings can actually run.** PostgREST
   commits every RPC as one statement, so "start the winner,
   let it take the party lock, start the loser, commit the
   winner" could not be run as written — and Probe 11 is the
   only evidence for the lock-order claims. Fix: the ONE
   permitted exception to the no-privileged-SQL rule — forced
   orderings run in a direct SQL session with `set role
   authenticated` and `request.jwt.claims` set to the scratch
   user, calling the same RPC bodies under the same role (the
   transport is psql, the code path is unchanged), with the
   commit order recorded in each run. Every other probe still
   goes through real sessions.
3. **Account-switch clear is no longer fragile, and dropped
   loads are retried.** `initAuthGenListener` compared the new
   user to `currentUser.id`, but the listener and the app's own
   sign-in code both write `currentUser` — if the app assigned
   first, the clear never ran. It now compares against
   `goodScorecardUser`, which only the render path writes.
   `refreshProfileScorecard()` now returns a boolean (false =
   dropped as stale); `loadProfileRecord()` retries the INITIAL
   load ONCE when the account is unchanged (a TOKEN_REFRESHED
   / SIGNED_IN re-fire no longer leaves a blank scorecard with
   nothing to reload it). And after a console sign-in as B, the
   listener triggers a fresh load when the profile panel is
   open — `showProfilePanel()` only runs on navigation, so
   nothing u