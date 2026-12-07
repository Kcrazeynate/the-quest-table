ount, and the rerun inserted zero AND awarded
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

## Thirteenth hold review fixes (Perplexity, 2026-12-07 ~14:49 PT)

1. **Backfill evaluation is strict; live gameplay stays
   fail-soft.** The evaluator's per-definition exception guard
   turned a failure into a warning, the recorder still reported
   the event inserted, and on rerun the duplicate key returned
   without reevaluating — so "zero inserts, zero awards" proved
   idempotency, not that every eligible event was evaluated.
   Fix: `evaluate_achievements()` gains `p_strict` (default
   false); in strict mode a definition failure re-raises.
   `record_achievement_event()` gains the same parameter and
   passes it through. The backfill calls the recorder with
   `p_strict = true`, so a failure aborts the whole section
   transaction (no result row, run can never complete clean).
   Live triggers and `recheck_achievements` keep the default
   fail-soft warning. §6 assert (g) checks the parameter exists
   on both functions and is passed through. NARROWED by the
   fourteenth hold review (2026-12-07): a complete run proves
   NEWLY INSERTED events were evaluated successfully; it does
   NOT prove that for pre-existing keys, which the duplicate-key
   path returns without reevaluating. Pre-existing live events
   are covered by the separate Part 1c strict audit
   (`audit_live_events_strict()`), which must pass before Part 2
   acceptance — see "Fourteenth hold review fixes".
2. **`noteAchievements()` must consume each RPC result.**
   `fireAchievementRpc()` did nothing with a return that had
   `.then()` but no `.catch()`; if that return starts the
   request only when consumed, the RPC never executed. Fix:
   `Promise.resolve(makeRpc()).catch(...)` inside the existing
   try, per RPC independently. Step 4 smoke now verifies both
   requests actually EXECUTE (a `.then()`-only stub whose
   `.then` records consumption, plus a synchronous-throw stub),
   not just that `db.rpc()` was called twice.
3. **Step 0b cannot prove a post-migration property from
   pre-migration bodies.** The deployed switch bodies on a clean
   refreshed clone contain no
   `achievement_pre_lock_story_switch_emitters` call, so the
   twelfth-hold Step 0b character-write check would fail every
   clean clone. Fix: Step 0b keeps the nine captures, seven
   diffs, and invite policy checks; mirror-before-Phase-E
   ordering is checked in the PROPOSED replacements at Step 0b
   (chunk text), with the move guards and downstream triggers
   inspected as part of the diff comparison, and verified in
   the INSTALLED bodies after apply (§6 assert (f), Step 1).
   Both checks are now in the respective exit criteria.
4. **Step 3 had one sequence, written three ways.** It
   described executing Part 1 before the Part 0 dry-run review,
   then running Part 1 again, required a completed rerun with 9
   distinct sections (the SQL requires exactly 8), and had a
   test needing two different open runs (forbidden by the
   one-running-run index). Fix: one sequence — freeze → preview
   and review → pause and drain → first run → verified report
   → new run ID against the same seal → verified rerun report.
   The two-open-runs test is replaced by a stale/unknown-ID
   rejection test. Writer pause/drain is an explicit
   operational gate for all of Part 1, INCLUDING the rerun; an
   activity snapshot is a drain check, not a way to prevent new
   writers.
5. **Sign-out must clear ALL account-dependent profile UI.**
   `clearRenderedScorecard()` cleared the four scorecard boxes
   but not the profile name/bio the helper writes, the invite
   controls from `renderProfileInvite()`, or the viewed-profile
   selection. Fix: it now clears those too and resets
   `viewedProfileId` to null. Step 4 smoke extends beyond
   badges/characters to names, bio, and invite controls. The
   marker assertion is reconciled: on token refresh the stored
   render generation may legitimately be older than the current
   one, so the test asserts a rejected response did not CHANGE
   the markers, not that they always equal the current
   generation.
6. **Probes tightened.** "Re-run any single probe action" is
   replaced by identity-specific expectations: two legitimate
   casts are two events, while the same quest + recipient
   deduplicates. First-award assertions use isolated fixtures
   so an earlier gold test cannot mask a later failure. A lock
   timeout (55P03) is a FAILED contention probe to diagnose,
   never proof of deadlock (deadlock is 40P01) and never a
   pass; probe sessions set a `lock_timeout` so a wait
   that never resolves fails fast as 55P03 instead of hanging
   (fourteenth hold review, 2026-12-07: a `statement_timeout`
   expiry is 57014, not 55P03 — the thirteenth-hold text named
   the wrong timeout).
7. **Design backfill table corrected.** The older table still
   called First Spell "Partial"; it now reads "No — earns from
   launch day", matching the twelfth-hold omission, so
   operators have one authoritative eligibility rule.

## Eleventh hold review fixes (Perplexity, 2026-12-07 ~13:19 PT)

The wave 1 draft was held an eleventh time. All fixes below are in
`migrations/achievement-tracker-wave1-chunk1.sql`,
`migrations/achievement-backfill-wave1.sql`,
`achievement-tracker-wave1-app-diff.md`, and this doc; nothing
was run or deployed.

1. **Character stat updates could take parent locks too late.**
   The tenth-hold spell fix closed the RPC paths, but a seated
   character's level/gold/dismissed update whose entry point
   never locked the parents was still open:
   `trg_achievement_character_stats` runs AFTER the UPDATE has
   locked the character row, and `record_achievement_event()`
   inserted the event with campaign_id / party_id FOREIGN KEYS
   (KEY SHARE on the parent rows). The draft's rationale grouped
   creation and stat updates together because the character
   INSERT checks its FKs — that protects the INSERT transaction
   only, not a later update that leaves the FK columns unchanged.
   WRITER INVENTORY (traced against the deployed Phase B bodies
   and `app.js`, 2026-12-07): `apply_character_change` and
   `undo_character_change` lock party `FOR UPDATE`, then
   character — party-first already serializes both against the
   switch RPCs (a switch must hold the party before the
   campaign). Bring/move/leave/kick change the FK columns, so
   the UPDATE itself takes the KEY SHARE on the new parent rows
   before the trigger runs. INSERT paths take the FK KEY SHARE
   at the insert. The uncovered path is direct browser UPDATEs:
   the character editor save (a seated DM/owner can change
   level/gold/dismissed; NPC recruit/dismiss and level sync
   touch `npc_*` rows only and the trigger early-returns; hit
   dice / death saves update columns the trigger does not
   watch). No RPC rewrite can order a write the server never
   sees as an RPC, and a pre-lock helper inside the AFTER
   UPDATE trigger would still be too late. FIX (§5g, the option
   the reviewer offered): remove the event's dependency on the
   parent locks. The recorder now inserts campaign_id /
   party_id as NULL in the FK columns and merges the ids into
   the payload (payload keys win, nulls omitted). The event
   INSERT's only remaining FKs are user_id (auth.users — never
   row-locked by gameplay) and character_id (the character row
   itself, already locked by the triggering write). Audit is
   preserved: the ids stay in the payload
   (`payload->>'campaign_id'` / `'party_id'`); the evaluator
   never reads the columns (verified: zero uses of
   `v_ev.campaign_id` / `v_ev.party_id` /
   `v_ev.character_id`); no other code reads them (no index,
   no Part 2 query); the columns stay, nullable, for backward
   compatibility; the recorder is the sole writer of
   `achievement_events`. `apply_character_change` /
   `undo_character_change` are deliberately NOT rewritten:
   with §5g there is no parent lock left for them