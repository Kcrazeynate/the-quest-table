 to take.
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
   manually. The clone plan adds a manual-completion vs
   end-and-switch contention probe (probe 11): same party, one
   session completing manually via `set_campaign_complete`,
   the other end-and-switching — winner-dependent expected
   event sets, exactly one `campaign_completed` set either way.
2. **The spell trigger added parent locks after the spell RPC
   had already started its writes.** All three spell RPCs
   locked party, then character, and only then — inside the
   `spell_cast` trigger, on the `character_changes` INSERT —
   asked for the campaign row. A switch holding party +
   campaign `FOR UPDATE` and waiting on the seated character
   while the cast waited on the campaign is a deadlock no
   trigger-local lock can fix: a trigger-local check that the
   helper runs before the first *advisory* lock does not prove
   the transaction-wide order, because the character row lock
   predates the trigger entirely. Fix: chunk 1 rewrites all
   three spell RPCs verbatim from `table-model-phase-b.sql`
   (§5f) plus a campaign `FOR UPDATE` between the party lock
   and the character lock — party, then campaign, then
   character, the same order the switch RPCs and
   `set_quest_status` take. The deployed bodies were verified
   (2026-12-07) to already lock party before character in all
   three (unlocked seat read, parties `FOR UPDATE`, then
   characters `FOR UPDATE`); the missing lock was the campaign
   row. The trigger's chain-helper call stays: a re-entrant
   no-op on the three supported paths, a backstop for any other
   `character_changes` writer. §6 asserts the order in each
   body (campaign lock before the seat recheck that follows
   the character lock; party lock before the campaign lock).
   The pre-apply inspection now covers all three deployed spell
   RPCs (slot, cantrip, ritual) — Step 0b captures and diffs
   all three, and no other `character_changes` writer logs a
   slot/cantrip/ritual kind (verified: only the three RPCs
   insert those kinds; the app never inserts
   `character_changes` directly).
3. **Seven RPCs rewritten, not three.** `set_campaign_complete`
   (§5e) and the three spell RPCs (§5f) join
   `respond_campaign_invite` (§5b) and the two start RPCs
   (§5c/§5d). The "exactly three RPCs" claim is corrected
   everywhere it appeared as live design (app-diff §1, this
   doc's wave-1 draft note); dated hold-review records that
   said three keep their text with a SUPERSEDED annotation.
   Step 0b now captures and diffs all seven bodies before
   chunk 1 runs.
4. **Chain helper rechecks unconditionally.** The old
   `achievement_pre_lock_campaign_chain()` only rechecked the
   campaign's party when the first read saw one, so a null ->
   party transition sailed through with no party row locked,
   and a campaign deleted between the reads was never noticed.
   Fix: the re-read always runs; a missing row (first read or
   re-read) fails closed, and any party change — including
   null -> party — raises instead of emitting against the
   wrong (or unlocked) party. §6 asserts the unconditional
   recheck (regex: no `if v_party is not null` guarding the
   re-read) and the missing-row raise.
5. **Smaller fixes.** (a) Delayed-refetch smoke expectations:
   the Step 4 'after a stale REFETCH is rejected, the
   previously rendered scorecard is still visible and
   unchanged' line is now qualified TOKEN-REFRESH-ONLY — under
   an account switch or sign-out the listener clears it (Step
   4 (d)); the unqualified line contradicted the split
   expectations the ninth hold established. (b) Same-party
   switch-wins quest expectation, derived from the deployed
   `set_quest_status()` guards instead of assuming both
   transactions commit and emit: `set_quest_status` locks
   party -> campaign -> quest, checks DM only
   (`is_campaign_dm`, no active/completed check), and updates
   the status unguarded by completion state; the quest trigger
   fires on a status change to Done regardless of
   `completed_at`; the auto-complete UPDATE is a no-op when
   `completed_at` is already set and the completion trigger
   returns early on it. So in the switch-wins case the quest
   transaction still commits and still emits `quest_done`,
   with exactly one `campaign_completed` set for the
   predecessor — and the probe must re-derive this from the
   deployed `set_quest_status` body captured in Step 0b if
   that body ever gains a completion guard. (c) Event totals
   vs award totals: the backfill operator notes no longer
   present `origin = 'live'` as a count of live awards — it
   counts live EVENTS. Awards are counted only where awards
   are recorded (backfill: `achievement_backfill_runs` per
   run; live awards are not derivable from the event query —
   one event can award zero or several tiers, and recheck
   awards have no new event).

## Ninth hold review fixes (Perplexity, 2026-12-06 ~18:17 PT)

The wave 1 draft was held a ninth time. All fixes below are in
`migrations/achievement-tracker-wave1-chunk1.sql`,
`migrations/achievement-backfill-wave1.sql`,
`achievement-tracker-wave1-app-diff.md`, and this doc; nothing
was run or deployed.

1. **Foreign-key locks are row locks.** The eighth-hold order
   locked the campaign row first in the quest chain, but the
   nested completion's snapshot/event INSERTs still needed a
   KEY SHARE lock on the PARTY row — which conflicts with a
   story switch holding the party FOR UPDATE. The eighth-hold
   order moved the deadlock rather than removing it. Fix: new
   helper `achievement_pre_lock_campaign_chain(p_campaign_id)`
   — plain-read the party id from the campaign, lock the party
   row, then the campaign row, FOR NO KEY UPDATE, verify the
   party id under the campaign lock (fail closed on a move),
   all BEFORE the first advisory lock. FOR NO KEY UPDATE is the
   point: it conflicts with the switch RPCs' FOR UPDATE (order
   established) and is compatible with KEY SHARE (the FK inserts
   the chain makes, and other chains' FK inserts, never wait on
   it). FOR UPDATE would block other chains' FK inserts and
   could deadlock two chains upgrading KEY SHARE to FOR UPDATE
   against each other. The quest trigger, the campaign-completed
   trigger (before its snapshot INSERT — it also fires on the
   manual-complete path, where no quest trigger locked anything),
   `spell_cast`, and `story_published` all call it; the §6
   post-check asserts the call sites and the NO KEY UPDATE mode.
   Chains whose FK locks are already taken by the source-row
   write before any advisory lock is held need no call:
   character_created (characters FKs at the character INSERT),
   table_joined (party_members FK at its INSERT), campaign_ratings
   (campaign_ratings FK at its INSERT), invite_accepted (respond
   RPC already holds party + campaign FOR UPDATE), and
   story_started (the outer parties UPDATE holds the party row,
   the first_started_at UPDATE holds the campaign row, both
   before lock_recipients). (SUPERSEDED IN PART by the eleventh
   hold review, 2026-12-07: character_stats was wrongly grouped
   with character_created here — an UPDATE leaves the FK columns
   unchanged, so the INSERT's KEY SHARE protects nothing on a
   later stat update. §5g removes the parent FKs from event
   inserts instead; the stats trigger needs no pre-lock on any
   writer path. See "Eleventh hold review fixes" item 1.) The recorder
   takes no row locks centrally — in multi-recipient emitters it
   is called after `lock_recipients()`. The clone plan adds
   SAME-PARTY contention: quest auto-completion vs end-and-switch
   on the same party, against BOTH switch RPCs, with
   winner-dependent expected event sets (exactly one
   `campaign_completed` set for the predecessor either way).
2. **Step 0b cannot pass as written on a clean refreshed clone.**
   The CHECK constraint and the flag-specific signed-in write
   probes moved to a new Step 1b, run immediately after chunk 1
   applies: the migration itself adds the column and constraint,
   and the `invite_accepted` event the negative assertion checks
   for does not exist before chunk 1. Step 0b keeps only what can
   pass pre-chunk: the deployed captures/diffs for all three
   rewritten RPCs, and the policy gate (no INSERT / UPDATE /
   DELETE policy, no `FOR ALL` policy, RLS enabled). The §6
   post-check now also requires RLS enabled on
   `campaign_invites` and rejects `FOR ALL` policies (the old
   predicate only rejected explicit INSERT / UPDATE / DELETE
   policies — a single FOR ALL policy would have passed it while
   permitting every write).
3. **Part 2 verifies and reports under one snapshot.** Part 2
   verified the seal in a DO block and then reported in separate
   statements, so the data could change after a successful check
   and before the report printed. Fix: Part 2 is ONE REPEATABLE
   READ transaction (BEGIN ... SET TRANSACTION ISOLATION LEVEL
   REPEATABLE READ ... COMMIT around the verification DO block
   and every report SELECT). Its seal check also requires the
   SET of sealed sections to be exactly the eight expected names
   — counting eight rows and checking each digest does not catch
   an empty expected section replaced by an empty unexpected one
   (both hash the empty set the same way). `finish_backfill_run()`
   now raises on an unknown run id and on a run whose status is
   not 'running', instead of printing a success notice after
   updating zero rows on the mark-failed path.
4. **Smaller fixes.** The tamper probes are split: whole-set
   tamper (the whole-set hash guard fires first) vs
   section-seal-only tamper (only the per-section seal row
   changed, candidates + whole-set seal intact — the test that
   proves the consumed-section guard works on its own).
   Delayed-refetch smoke expectations are split by auth
   transition: a same-account token refresh preserves the good
   render; an account switch or sign-out clears it via
   `clearRenderedScorecard()` (and a same-account fresh sign-in
   clears on the sign-out leg and re-renders on the sign-in
   leg). The present-tense 'earns from live activations only'
   for the deferred badge is removed everywhere — the bad