sed to load B's profile at all. Step 4 asserts the
   fresh load under B renders, not just that the stale load
   wrote nothing.
4. **Smaller fixes.** Pause enforcement: the attestation makes
   it a hard gate (item 1). Fault-injection wording: ONE form
   — separate transactions with an explicit cleanup step
   (a committed fault needs one); the "rolled-back transaction"
   and "or use a savepoint" alternatives are removed. Console
   tests need a reachable `db`: verified in live app.js that
   `var db` is IIFE-scoped, NOT global (classic script, no
   `window.db`) — `initDb()` now sets `window.db = db` after
   createClient, and Step 4 asserts it exists and uses
   `window.db.*` in its snippets. `begin_backfill_run` takes
   `FOR UPDATE` on the freeze row for the in-call race; the
   cross-call protection is still the pinned-values check.
   Candidate filters confirmed in raw SQL: level and gold
   builders exclude `npc_*` companions and dismissed
   characters (backfill Part 0a, stated in Step 3). Probe 9
   re-lettered (positive first, (a)–(f) in order); probe 10(d)
   garbled clause rewritten. §1c corrected: profile badges are
   same-visit via the coalesced refresh (§1b, 6j); only the
   campaign-event path stays next-visit. Counts stated once:
   15 designed, 14 active, 1 deferred, 7 in Wave 2; registry
   22 definitions, 14 active. Part 2's header comment fixed
   ("Part 2 runs as-- ACCEPTANCE" paste damage).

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
   row — the reverse of the switch RPCs (party first, then
   campaign). `FOR NO KEY UPDATE` in the trigger is compatible
   with the switch's `FOR UPDATE`, but compatibility is not
   order: it cannot fix a reversed acquisition. Fix: chunk 1
   rewrites `set_campaign_complete` verbatim from
   `phase4-parties.sql` (§5e) plus a party-first lock — party
   `FOR UPDATE`, party re-read under the lock (fail closed on a
   move), then the `completed_at` UPDATE — so the trigger's
   chain-helper call is a re-entrant no-op. The other two
   supported completion paths were already party-first and are
   now asserted in §6 instead of assumed: auto-complete runs
   under `set_quest_status`, which locks party, then campaign,
   then quest before the UPDATE that fires the quest trigger
   (the quest trigger chain-locks before any emitter, and
   `maybe_auto_complete_campaign`'s campaign `FOR UPDATE` is a
   re-entrant upgrade on that already-locked row); the switch
   RPCs' end flow is phase-R locked (§5c/§5d). A direct
   privileged/SQL-editor `UPDATE` of `completed_at` is NOT a
   supported app path: the migration cannot order a write it
   never sees, so the operator must lock the party first,
   man