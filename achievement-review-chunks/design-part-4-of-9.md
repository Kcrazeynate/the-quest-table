le `FOR ALL USING (true)` row
   would satisfy 'no INSERT/UPDATE/DELETE policy' while
   permitting every write). The same capture-and-diff treatment
   now applies to the §5c/§5d start RPCs.
6. **Story tests: the app's real order + no-source.** The old
   test described copy-before-activation twice. Fix: the clone
   plan now tests activation-then-copy (the app's shared-story
   order), a normal activation with NO source selected, and
   copy-without-activation — all asserting roster events only
   and NO author event, since the badge is deferred.
7. **Auth smoke: old scorecard cleared on switch.** A stale
   response writing nothing does not by itself clear an old
   account's already-rendered scorecard. Fix: the auth listener
   now calls `clearRenderedScorecard()` on any account change
   (sign-out, or sign-in as a different account), clearing the
   data, the good-render markers, and the four scorecard boxes.
   Token refresh (same account) does NOT clear — the rendered
   scorecard is still that account's, and clearing it would
   blank a good render on an hourly rotation. The clone plan
   asserts the old account's badges are gone from the screen
   after a switch/sign-out, and that the good render survives a
   token refresh.

## Eighth hold review fixes (Perplexity, 2026-12-06 ~17:58 PT)

The wave 1 draft was held an eighth time. All fixes below are in
`migrations/achievement-tracker-wave1-chunk1.sql`,
`migrations/achievement-backfill-wave1.sql`,
`achievement-tracker-wave1-app-diff.md`, and this doc; nothing
was run or deployed.

1. **Source-row lock order across the full transaction.** The
   seventh-hold pre-lock still took emitter/recipient locks
   before the new campaign row existed, and before the nested
   auto-complete UPDATE locked the campaign row. Fix, in three
   parts: (a) `create_party_campaign` INSERTs the new campaign
   BEFORE the old campaign's completed_at UPDATE, and the
   pre-lock is TWO PHASES — phase R locks source rows only
   (party, old campaign, new campaign when it exists), phase E
   takes the emitter lock + recipient union — so no emitter or
   recipient lock is ever taken before the new campaign row
   exists and is locked. (b) The quest trigger locks its campaign
   row FOR UPDATE before taking any achievement lock, so the quest
   chain matches the story-switch order: campaign row first,
   emitters after; the nested auto-complete UPDATE re-locks the
   already-locked row. SUPERSEDED IN PART by the ninth hold review, 2026-12-06: locking only the campaign row left the party KEY SHARE gap — the nested completion's snapshot/event INSERTs need a KEY SHARE on the party row, which conflicts with a switch holding the party FOR UPDATE. The quest trigger now locks party, then campaign, via `achievement_pre_lock_campaign_chain()`, FOR NO KEY UPDATE. See "Ninth hold review fixes" item 1. (c) `set_party_active_campaign` verifies
   the destination belongs to the locked party BEFORE locking it
   — check (plain read), lock, re-check under the lock — via
   `achievement_check_story_switch_destination()`, called twice.
   The seventh-hold single helper
   `achievement_pre_lock_story_switch(uuid, uuid, uuid)` is
   retired and dropped; the §6 post-check asserts both phase
   helpers are called in both RPCs, the destination check
   precedes the row lock in set, and the quest trigger's row lock
   precedes its first achievement lock. The §5c/§5d re-diff now
   expects exactly these changes on top of the verbatim Phase B
   bodies: the two-phase pre-lock calls, the moved INSERT block
   in create, and the check-lock-recheck in set — anything else
   is drift. The clone plan rehearses quest auto-completion
   against end-and-switch, not just two switches against each
   other.
2. **Backfill integrity.** `run_backfill_section()` verified the
   seal in separate statements before opening the candidate query,
   so the verification did not cover what the section consumed,
   and its 'running' check could pass while another operator
   marked the run failed. Fix: the section holds the run row
   FOR UPDATE for its duration (serializing with finish /
   mark-failed — `finish_backfill_run()` takes the same lock),
   pins the candidate table with a SHARE lock, materializes its
   section's rows ONCE into a temp snapshot (the single locked
   read, pinned at section start), and recomputes the digest FROM
   THE CONSUMED ROWS against a per-section digest sealed at
   freeze time (`achievement_backfill_freeze_sections`, one row
   per expected section, including empty sections). Part 2 now
   FAILS on a missing or mismatched seal: its verification DO
   block raises (whole-set hash/count, per-section digests,
   run pins vs seal) and, run with ON_ERROR_STOP, suppresses the
   report below it — a report printed under a failed verification
   is void.
3. **Clone plan: capture-and-diff is a gate, not a check.**
   The deployed bodies of all three rewritten RPCs
   (`respond_campaign_invite`, `create_party_campaign`,
   `set_party_active_campaign`) are captured via
   `pg_get_functiondef` and diffed against the chunk-1
   replacements BEFORE chunk 1 is applied on the refreshed clone
   (app-diff Step 0b), with the diffs saved to the rehearsal
   report. Effective browser privileges are verified
   behaviourally: a denied or RLS-filtered write must leave the
   row unchanged and emit no event — an explicit permission
   error is sufficient but NOT required (a 0-row filtered write
   with no error is also a pass, provided the row is unchanged
   and no event fired). The activation-then-copy probe asserts
   the audit row stays UNCHANGED after the later copy
   (source/author stay NULL — the removed copy trigger fills
   nothing in). Backfill negative tests use states the schema
   can represent: a second running run and a duplicate section
   result fail at their unique indexes; finish is tested with
   eight DISTINCT section names, one unexpected and one expected
   missing. A successful rerun must itself finish 'complete'
   under a NEW run id with 0 inserted / 0 new awards in every
   expected section (nonzero skips fine).
4. **Counts corrected, superseded text swept.** Q9 said 15 wave-1
   badges; wave 1 is 14 active (7 wave 2, 1 deferred —
   `a_story_worth_playing`). All four files were swept for
   superseded text: the retired live author path (the
   `story-copy:` canonical key, the copy-second author event, the
   copy trigger filling in the audit row, the story-copy backfill
   gates) is now marked SUPERSEDED / RETIRED wherever it appears
   in a dated hold-review record, and corrected outright wherever
   it appeared as live design.

## Twelfth hold review fixes (Perplexity, 2026-12-07 ~13:27 PT)

1. **Switch RPCs lock characters before Phase E (§5c (3b)).**
   The twelfth hold found the cycle §5g left open: a direct
   stat update holds the character row and waits for the
   recipient advisory lock, while the switch RPCs took the
   recipient locks in Phase E and THEN updated seated
   characters (the campaign_id mirror UPDATE, after Phase E).
   The proof the reviewer asked for is whether either switch
   body locks or updates a shared character after Phase E —
   and both did. Fix: the mirror UPDATE moves to between
   Phase R and Phase E in both `create_party_campaign` and
   `set_party_active_campaign`. It changes only campaign_id /
   updated_at, so the stats trigger emits nothing for it, and
   the switch now serializes on the character row before any
   advisory lock is taken. §6 assert (f) checks each switch
   body has exactly one `update public.characters` and that it
   comes before the Phase E call; §6 assert (f) checks the
   INSTALLED bodies after chunk 1 applies. CORRECTION
   (thirteenth hold review, 2026-12-07): Step 0b CANNOT run
   that check on the DEPLOYED bodies — a clean refreshed clone
   has no Phase E call and no pre-lock helper in them, so
   grepping deployed bodies for mirror-before-Phase-E would
   fail every clean clone. Step 0b instead checks the ordering
   in the PROPOSED replacements (chunk text) and records the
   deployed mirror's position for the diff review; the
   installed-body check lives in §6 after apply.
2. **First Spell backfill omitted — ownership unprovable.**
   The backfill assigned each logged cast to the character's
   CURRENT `user_id` and current player slot, but
   `character_changes` has no actor column, and the live
   trigger reads the owner AT CAST TIME — which the backfill
   cannot replicate. No supported path changes `user_id`
   after creation and none converts player/companion, but
   neither is provable from the surviving tables. Precedent:
   questing, both_sides, table_regular, story_continues were
   all removed for the same reason. `first_spell` now earns
   from launch only; the seal expects EIGHT sections, not
   nine. Prod has 0 logged casts, so nobody's prod awards
   change.
3. **`noteAchievements()` is independent per RPC.** Each call
   now goes through its own `fireAchievementRpc()` helper with
   its own try/catch and its own `.catch()` guard, so a first
   builder lacking `.catch()` cannot swallow the second call.
   Step 4 smoke gains a runtime check: count dispatched RPCs
   with a wrapped `db.rpc` and force one to reject, and assert
   the other still fires.
4. **Cast-vs-move probe is order-specific.** Rejection is
   expected only when the move wins AFTER the cast read the
   old seat but BEFORE its locked recheck; a cast that locks
   first legitimately commits. The probe asserts no log /
   event / award for the rejected cast and must not require
   an uncontrolled race to reject every time.
5. **Emitter-lock deadlock claim superseded.** The old note
   that the emitter lock prevents deadlocks with live
   multi-recipient play is marked SUPERSEDED in the backfill
   file: the lock orders advisory locks only. Writer
   pause/drain for the whole Part 1 write phase stays a
   requirement.

## Fourteenth hold review fixes (Perplexity, 2026-12-07 ~15:08 PT)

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
   candidate c