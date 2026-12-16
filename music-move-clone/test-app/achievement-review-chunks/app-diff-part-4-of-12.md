re (the sixth-hold canonical
   key `story-copy:<source>:<campaign>` is retired, see 6p).
   The payload's `starter_id` is the INITIATING account
   (`auth.uid()` at activation time), recorded in
   `achievement_story_activations` — never the campaign owner.
6c. **Five-star.** `rating_received` fires only on a first
   qualifying 5 (insert, or update 4 → 5). The played/non-author
   check is the write path's (`rate_story` + `can_rate_story`),
   not a second check in the trigger. The insert trigger emits the
   rater + author pair in ascending `user_id` order (lock order,
   third hold review, 2026-12-06).
6d. **Validator + runtime guard.** `validate_achievement_definitions()`
   rejects a threshold-only definition (a bare `threshold` with no
   `tier_steps` / `tier_step` can never award), a `count_distinct`
   without `distinct_field`, an `event_flag` without `flag_field`,
   and any definition without `event_type`. A row trigger on
   `achievement_definitions` validates the NEW row on every later
   insert/update (third hold review, 2026-12-06 — the old trigger
   re-validated the stored registry, which never contained NEW).
   `validate_achievement_definition_row(p_def)` holds the per-row
   checks; `validate_achievement_definitions()` loops the registry
   through it. A `threshold` definition needs a payload
   `value_field`; `value_source 'max_gold_on_hand'` is retired and
   rejected. The evaluator has a runtime guard on top:
   payload integers go through `achievement_safe_int()` (NULL on a
   malformed value, never a raise), flag checks compare text
   (`= 'true'`, not a `::boolean` cast), and each definition
   evaluates inside its own exception guard — one bad definition
   or payload warns and is skipped instead of aborting the
   gameplay transaction.
6f. **Recorder return + backfill counts.** `record_achievement_event()`
   returns `{"inserted": bool, "awards": [...]}` — the backfill
   counts its inserted events from that return, not from
   before/after key probes (third hold review, 2026-12-06).
6g. **Launch marker + backfill staging.** `achievement_tracker_launch`
   has one row (id 1); the post-check raises if it is missing.
   Backfill staging (`achievement_backfill_candidates`,
   `achievement_backfill_runs`, `achievement_backfill_freeze`) is
   operator-only (RLS, no policies, grants revoked). The freeze
   seals even when it finds zero candidates (seal row), and PART 0a
   runs inside one REPEATABLE READ transaction — run it as the whole
   BEGIN ... COMMIT block. Invite backfill requires
   `membership_created` IS TRUE (fourth hold review, 2026-12-06 —
   the third hold's `joined_at >= responded_at` is retired);
   story-copy backfill requires the campaign's `first_started_at`
   set AND the starter a member of it AND the campaign created
   after launch (`created_at >= launched_at`). SUPERSEDED by the
   sixth hold review, 2026-12-06: the `story_started` backfill
   section is deleted entirely — no copy gate, however strong,
   makes a copy a candidate.
6h. **Session guard lives inside the helper (fourth hold review,
   2026-12-06; REAL auth generation by the fifth, 2026-12-06).**
   `refreshProfileScorecard(target, gen, auth, myId)` checks the
   captured AUTH GENERATION after its await and BEFORE any DOM
   write or `scorecardData` assignment — including before the
   error placeholder. `auth` is NOT the user id: it is the
   `authGen` counter, bumped by the single `onAuthStateChange`
   listener on SIGNED_IN / SIGNED_OUT / TOKEN_REFRESHED /
   USER_UPDATED / PASSWORD_RECOVERY, so a replacement session
   for the SAME account invalidates a pending load. No token
   string is stored, compared, or logged. A caller-side check in
   `loadProfileRecord` alone is not enough. `signOut()` bumps
   `profileLoadGen`; `authGen` is bumped by the listener only.
6i. **Preserve the first successful render (fourth hold review,
   2026-12-06; keyed to the auth generation by the fifth,
   2026-12-06).** A failed OPTIONAL refresh keeps the rendered
   scorecard; the error placeholder appears only on an initial
   load failure, and it is neutral ("Could not load the game
   record. Try again later."), not a claim about a database
   update. The "already rendered" key is target + auth
   generation + account, so a different session never inherits
   another session's rendered scorecard.
6j. **Legacy badges are same-visit (fourth hold review,
   2026-12-06).** The refresh is driven by EITHER
   `check_achievements` or `recheck_achievements` returning a new
   award, coalesced into ONE guarded own-profile refresh —
   `chk` is no longer ignored. `check_achievements` returns the
   newly-awarded array (verified in `profile-friends.sql`), so
   its signal is reliable. `loadProfileRecord` has exactly one
   call site (`showProfilePanel`, unawaited); no call-site change.
6k1. **`noteAchievements()` dispatches BOTH RPCs independently
   AND both requests actually EXECUTE (twelfth hold review,
   2026-12-07; EXECUTION proof by the thirteenth, 2026-12-07).**
   Step 4 smoke, runtime evidence — not wording: counting two
   `db.rpc()` calls is NOT enough — a builder return that is
   never consumed may never start its request. In the
   clone-pointed app console (via `window.db` — sixteenth hold
   review, 2026-12-07: bare `db` is IIFE-scoped, not global):
   (a) wrap `window.db.rpc` with a counter,
   call `noteAchievements()`, assert BOTH
   `check_achievements` and `recheck_achievements` were
   dispatched; (b) stub `window.db.rpc` to return a `.then()`-ONLY
   object (has `.then`, NO `.catch`) whose `.then` records
   when it is consumed — assert BOTH stubs are consumed, i.e.
   both requests actually EXECUTE, and no unhandled rejection
   escapes; (c) stub `db.rpc` to THROW SYNCHRONOUSLY for the
   first name only — assert the second RPC STILL dispatches
   and executes; (d) force one to reject (rejected promise for
   one name only) and assert the other STILL dispatches.
   Either call failing or throwing synchronously must not
   suppress the other — there is no `.catch()` requirement on
   the builder's return any more (fifteenth hold review,
   2026-12-07; the implementation relies on
   `Promise.resolve()` consumption, tested by §6k1). The
   `Promise.resolve(makeRpc()).catch(...)` helper (one
   try/catch per call) is what makes this true; the smoke
   proves it.
6k. **`noteAchievements()` dispatch is verified by consumption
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
   Pre-locking 