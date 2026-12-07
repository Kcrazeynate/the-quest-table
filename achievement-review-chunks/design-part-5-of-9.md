obe's "losing completion is a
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
   logs a passed/failed row per seal hash, and raises on any
   failure; Part 2's DO block requires a passing audit for the
   seal. A controlled pre-existing fail-soft event case is
   added to the test plan; the new-insert rollback case does
   not cover it.
6. **Part 2 acceptance is a named-run check.**
   `verify_backfill_acceptance(first_run, rerun)` raises
   unless both runs are 'complete', eight sections each,
   per-section inserted+skipped equals the sealed candidate
   count, and the rerun inserted zero everywhere. A rerun
   that inserted anything was a recovery run and must be
   reported as one, with the failed run it recovered from —
   not as the idempotency rerun. Part 2's DO block verifies
   the seal only.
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
   with §5g there is no parent lock left for them to take.
   §6 asserts the recorder's INSERT carries no parent FK
   columns and the payload merge is present.
2. **Rehearsal gaps.** Probe 11 gains explicit spell-vs-switch
   cases (slot, cantrip, ritual, each against BOTH switch RPCs)
   with expectations derived from the seat recheck — which is
   party-only, so a same-table switch does NOT reject a cast;
   the cast lands on whichever campaign was active when it
   acquired the party lock (exactly one log row, one event,
   event payload campaign = log row campaign, no deadlock) —
   plus a cast-vs-table-move rejection case (seat recheck
   raises; no log row, no event, no award) and a seated
   stat-update-vs-switch case (direct UPDATE racing a switch:
   no deadlock, both commit, event in payload). Step 0b stays
   a hard pre-apply gate with an explicit exit checklist (all
   nine capture files + all seven diffs + policy gate). Step 4's
   `.catch()` verification is corrected: `.then().catch()`
   proves nothing about `db.rpc()`'s own return — the check is
   now a direct `typeof db.rpc(...).catch` in the console.
3. **Backfill writer pause is a whole-phase requirement.**
   Pause/drain is required for the entire Part 1 write phase
   (every section), not a per-section option. The per-section
   emitter lock orders advisory locks only; it cannot prevent
   conflicts with live transactions that already hold source
   rows. The remaining comments implying safe coexistence with
   live writers are removed.

## Tenth hold review fixes (Perplexity, 2026-12-07 ~09:13 PT)

The wave 1 draft was held a tenth time. All fixes below are in
`migrations/achievement-tracker-wave1-chunk1.sql`,
`migrations/achievement-backfill-wave1.sql`,
`achievement-tracker-wave1-app-diff.md`, and this doc; nothing
was run or deployed.

1. **Manual completion still took the campaign lock before the
   party lock.** The deployed `set_campaign_complete`
   (`phase4-parties.sql`) updated `campaigns.completed_at` with
   NO party lock at all, so its `campaign_completed` trigger
   asked for the party row while already holding the campaign
   row — the reverse of the