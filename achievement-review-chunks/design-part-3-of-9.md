,
   and the author-side event is emitted only for a genuine
   post-launch activation, at whichever of (copy, activation)
   happens second, under the shared key
   `story-copy:<source>:<campaign>`. A copy alone never emits
   it. SUPERSEDED by the seventh hold review, 2026-12-06: the
   badge is DEFERRED outright — there is NO author event from
   any activation, the copy trigger is removed, and the
   `story-copy:` key is retired. The backfill omits pre-launch copies (campaign created
   before launch) as unsupported historical candidates. The
   payload's `starter_id` is now the starter USER id (campaign
   owner), not the catalog `campaigns.starter_id` — the
   evaluator compares it against user ids to exclude
   self-starts, and a catalog id never matched, so an author
   starting their own story wrongly earned the badge through
   the party-member loop event.
3. **Transaction-wide lock order + sealed backfill.** (a) The
   joiner-then-inviter sequence is fixed: `respond_campaign_invite`
   takes both advisory locks up front, in ascending user_id
   order, after the party + campaign row locks and before any
   insert; the table_joined and invite_accepted triggers then
   re-acquire already-held locks. (b) The backfill runner
   processes sections in recipient lock order (ORDER BY user_id,
   then source time) instead of source timestamp order, so its
   lock order matches live emitters. (c) `run_backfill_section`
   refuses to run unless the freeze seal row exists — staged
   rows are never consumed from an unsealed set. (d) The
   recorder's awards can no longer include rows rolled back
   inside a definition exception handler: the evaluator collects
   each definition's awards in a per-definition accumulator and
   merges it only if that definition's guarded block completes
   without raising. (e) Gold and level idempotency keys now
   carry the transaction id as well as the from/to values, so a
   repeated identical transition (100 → 500 → 100 → 500) is two
   events with distinct keys and one award — the old from/to-only
   key made the second 100 → 500 a duplicate of the first.
4. **App fixes.** An optional refresh failure never replaces a
   good scorecard: only an initial load failure writes the
   (neutral) error placeholder; a failed refetch keeps the
   rendered scorecard. Legacy badges are no longer
   next-visit-only: `check_achievements()` returns the same
   newly-awarded array as `recheck_achievements()` (verified in
   `profile-friends.sql`), so the two signals are coalesced
   into ONE guarded own-profile refresh after both calls. The
   profile path's call sites were inspected: `loadProfileRecord`
   has exactly one, `showProfilePanel`, which does not await it
   — the awaits inside only gate the conditional refresh, never
   the render. `noteAchievements()`'s `.catch()` dispatch is
   verified, not assumed: the app loads `@supabase/supabase-js@2`
   and already uses `db.rpc("is_admin").then(...).catch(...)` on
   the same client, so `db.rpc()` returns a thenable with
   `.catch` here; a try/catch belt covers a synchronous throw.
5. **Clone-plan fixes.** Gold probes assert no event/no award
   while dismissed, then the qualifying event + award after
   un-dismissal. The 100 → 500 → 100 → 500 probe asserts two
   events (distinct keys) and one award. **DECISION — creation
   at level 5+ DOES qualify for Seasoned Adventurer** (fourth
   hold review, 2026-12-06): the creation trigger emits a
   starting-level event (`level_changed`, key
   `level-start:<id>`) when level ≥ 5, so the tier is awarded
   at creation. First-time badge assertions use a fresh scratch
   user; clone-Nathan is display smoke only. Insert-time probes
   suppress the automatic recheck (drive the action via
   PostgREST/RPC with the scratch user's JWT, not the app UI,
   so no `noteAchievements`/recheck runs before the assert).
   Backfill rerun pass criteria are per-run: 0 inserted events
   AND 0 new awards FOR THAT RUN (skipped may be nonzero).
   Invite probes gain a positive acceptance case (flag TRUE,
   event + award) and a negative where acceptance creates no
   membership (campaign with no party: flag FALSE, no event).

## Fifth hold review fixes (Perplexity, 2026-12-06 ~12:12 PT)

The wave 1 draft was held a fifth time. All fixes below are in
`migrations/achievement-tracker-wave1-chunk1.sql` and
`achievement-tracker-wave1-app-diff.md` (and this doc); nothing
was run or deployed.

1. **Real auth generation, not the user id.** The fourth hold's
   "session id" was `currentUser.id` — an ACCOUNT id. The same
   account getting a replacement session (token refresh, or
   `refreshSession()`) keeps the same id, so a response from the
   OLD session still passed the guard. The app diff now defines
   `authGen`, a counter bumped by ONE `onAuthStateChange`
   listener (registered in `initDb()` right after `createClient`,
   before `initApp`'s session restore) on SIGNED_IN, SIGNED_OUT,
   TOKEN_REFRESHED, USER_UPDATED, and PASSWORD_RECOVERY — every
   event that replaces the session — and NOT on INITIAL_SESSION
   (the session loads start from). Each bump also bumps
   `profileLoadGen`. No token string is ever stored, compared,
   or logged. `loadProfileRecord` captures `authGen` at load
   start; `refreshProfileScorecard(target, gen, auth, myId)`
   checks the generation AND the auth generation AND the account
   inside the helper after its await, before any write, and the
   caller re-checks all three after every achievement await.
   `goodScorecardAuth`/`goodScorecardUser` key the preserved
   render to generation + account, so a different session never
   inherits another session's rendered scorecard. `signOut()`
   bumps `profileLoadGen` as a belt; `authGen` is bumped by the
   listener only — the listener is the single owner of the
   generation.
2. **Story activation lock order, off-roster author — RETIRED
   (seventh hold review, 2026-12-06).** The fifth-hold fix had
   the story_started trigger emit roster + off-roster author in
   ONE ascending pass over roster ∪ {author}. That is gone with
   the author event itself: the trigger now emits roster events
   only, and the transaction-wide order comes from the start
   RPCs' pre-lock (§5c/§5d), which locks party, old campaign,
   and new campaign rows before any emitter fires.
3. **"No RPC body is rewritten" claim removed.** Chunk 1
   rewrites exactly three RPCs: `respond_campaign_invite`
   (§5b), and `create_party_campaign` + `set_party_active_campaign`
   (§5c/§5d, seventh hold review, 2026-12-06); the claim is
   corrected in the app diff §1, the design doc, and the chunk-1
   header. No other RPC body is rewritten. SUPERSEDED by the
   tenth hold review, 2026-12-07: chunk 1 now rewrites SEVEN
   RPCs — `set_campaign_complete` (§5e) and the three spell
   RPCs (§5f) join §5b/§5c/§5d; see "Tenth hold review fixes"
   item 3.
4. **Clone-plan corrections.** Step 4's refresh wording is now
   "when EITHER RPC returned a new award", with all five cases
   (legacy-only, replay-only, both, neither,
   one-success/one-error) and an expected fetch count of one
   optional fetch for a qualifying own-profile load, otherwise
   none. The stale-session test gains two cases: sign-out
   mid-load (no reload) and same-account new session via
   `refreshSession()` with no new profile load. The preserve-
   first-render test is split: refresh failure WITH A VALID
   SESSION (block the RPC in devtools, do NOT revoke the
   session — revoking exercises the stale-session guard, not
   this branch) vs initial failure with no good scorecard.

## Seventh hold review fixes (Perplexity, 2026-12-06 ~16:50 PT)

The wave 1 draft was held a seventh time. All fixes below are in
`migrations/achievement-tracker-wave1-chunk1.sql`,
`migrations/achievement-backfill-wave1.sql`,
`achievement-tracker-wave1-app-diff.md`, and this doc; nothing
was run or deployed.

1. **Transaction-wide lock order, including source rows.**
   The emitter lock serializes participating emitters, but it
   did not establish a transaction-wide lock order: in
   end-and-switch, completion could still take recipient locks
   before activation discovered its recipients, and the
   activation trigger's `first_started_at` UPDATE ran after the
   predecessor's completion emitter. Fix: the start RPCs are
   rewritten verbatim from `table-model-phase-b.sql` (chunk-1
   §5c/§5d) plus ONE change each — a pre-lock call
   (`achievement_pre_lock_story_switch()`) immediately after the
   party lock + DM check, before any write that can emit. The
   canonical protocol, all taken before the first emitter:
   (1) party row FOR UPDATE; (2) OLD campaign row FOR UPDATE
   (even when already completed — the lock is about order, not
   the event); (3) NEW campaign row FOR UPDATE (or, for create,
   the row about to be inserted); (4) emitter lock;
   (5) recipients ascending. The quest chain already has this
   shape (quest row, then campaign row, then emitters). The
   §6 post-check asserts both RPC bodies contain the pre-lock
   call, and the clone plan re-diffs both bodies against
   `table-model-phase-b.sql` — the post-check cannot see drift
   elsewhere in the bodies. The old "pre-lock the predecessor
   members + new roster inside the RPCs" idea was rejected as
   needing both RPCs rewritten; that is now exactly what
   happened, so the open judgment call from the sixth hold is
   closed. Re-diff §5c/§5d before running, same as §5b.
   Refined by the eighth hold review, 2026-12-06: the single
   pre-lock call is SPLIT into two phases
   (`achievement_pre_lock_story_switch_rows()` +
   `achievement_pre_lock_story_switch_emitters()`), because the
   single call took emitter locks before create's new row
   existed; create now INSERTs the new campaign before the
   completed_at block, set verifies its destination before
   locking it, and the quest trigger locks its campaign row
   before any achievement lock. The quest chain does NOT already
   have this shape without that trigger lock — the old claim
   above ("quest row, then campaign row, then emitters") was
   true only of the auto-complete UPDATE, which ran after the
   quest emitter. See "Eighth hold review fixes" item 1.
2. **A Story Worth Playing DEFERRED.** Capturing `auth.uid()` at
   activation fixed the campaign-owner substitution, but a single
   copy linked to a campaign is still not proof the initiator
   SELECTED that story — especially when the copy arrives AFTER
   activation and fills the record in. The exactly-one check
   removed arbitrary selection among multiple rows; it did not
   make the remaining row authoritative. Fix, taking the
   reviewer's defer option: the badge is INACTIVE in wave 1
   (`active = false`, 14 active wave-1 badges, not 15), the copy
   trigger is REMOVED, and the activation trigger emits roster
   events only — no author event anywhere, under any key. The
   activation row is still recorded (audit only), and the
   evaluator's `story_worth_playing` branch stays in place,
   inert while the definition is inactive. The badge returns only
   when the authorized start flow binds the selected source story
   to the campaign + the initiating account at start time (a
   start-flow change, not a tracker change). The Story Continues
   is independent and unaffected. Backfill is unchanged: still no
   `story_started` section.
3. **Backfill run integrity.** `run_backfill_section()` chose
   the newest running run; `begin_backfill_run()` generated its
   own id; `finish_backfill_run()` counted nine result ROWS
   rather than nine DISTINCT sections; and the runner checked
   the current seal without pinning the snapshot the run was
   opened against. Fix: both functions take the run id
   EXPLICITLY from the operator (one id for the whole run);
   begin refuses an id that already exists and refuses while
   another run is 'running' — enforced by a partial unique index
   as well as the check; a run records `freeze_hash`,
   `candidate_count` AND `freeze_frozen_at` at begin, and every
   section re-verifies the current seal against all three pinned
   values plus a recomputed digest; finish requires the eight
   DISTINCT expected sections (set check), and a unique index on
   (`run_id`, `section`) makes a duplicate section result raise;
   Part 2 now actually runs the seal verification the prose used
   to promise (recomputed digest vs seal vs run).
4. **Stable candidate digest.** The digest serialized
   `source_created_at::text`, whose rendering depends on the
   operator session's TimeZone / datestyle. Fix: explicit UTC
   format (`to_char(... at time zone 'UTC',
   'YYYY-MM-DD"T"HH24:MI:SS.US')`). `payload::text` is jsonb
   output (canonical, keys sorted), so it is stable across
   sessions. Event totals in the report stay labelled as events,
   not awards.
5. **Invite boundary, independently verified.** The replacement
   RPC derives `membership_created` from the actual membership
   insert and the post-check asserts the exact writes, but the
   supplied files did not include the extracted deployed
   function or the resulting diff. Fix: the clone plan now
   requires the deployed body to be captured
   (`pg_get_functiondef`) and the unified diff saved to the
   rehearsal report, with the three CHANGE lines stripped — the
   file is the evidence, not a claim a diff was run. The policy
   check now also asserts no `FOR ALL` policy on
   `campaign_invites` (a sing