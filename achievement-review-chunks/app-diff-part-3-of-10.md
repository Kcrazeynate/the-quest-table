m yet. Badges appear on the next
  profile load (via the recheck call). A toast needs a "recent awards"
  read — a small follow-up, not a wave-1 blocker.
- **Boss checkbox, `rolls.natural` save, combat-outcome call.** Wave 2.
- **Moving the old 7 into `achievement_definitions`.** Optional later
  pass; do not churn working code to prove a point.

## 2. Reviewer checklist (things to verify before clone-testing)

1. **Partial unique index + ON CONFLICT.** `achievement_events` uses
   a partial unique index (`where idempotency_key is not null`) and
   `record_achievement_event` names the predicate in its
   `ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL`
   clause. Without the predicate Postgres rejects the statement.
2. **Evaluator has no per-badge branches.** Dispatch is on
   `rule_type` (+ `state_rule` for the four named state checks).
   `state_rule` values are a closed enum; a new one is a deliberate
   evaluator extension, not a per-badge `if`.
3. **Treasure Hunter reads the event payload, never live state.**
   The `threshold` branch reads `gold_to` from the gold event's
   payload (the balance at the moment it changed) — there is NO live
   `max(characters.gold)` read anywhere in the evaluator, and
   `value_source = 'max_gold_on_hand'` is retired (validator +
   post-check reject it). Tiers are every multiple of 500 up to
   `tier_cap` 10,000. Awards never revoke on spending. Recheck is
   strictly event-only: a balance that reached 500 GP with no gold
   event earns nothing on recheck (third hold review, 2026-12-06).
4. **Trigger lock safety — corrected twice.** The old "triggers take
   no locks" claim was WRONG and is withdrawn:
   `record_achievement_event()` takes a per-user advisory lock
   (`pg_advisory_xact_lock` on `'achievement:<user_id>'`) for EVERY
   recipient, so a multi-recipient emitter DOES take locks. The
   deadlock rule is the ORDER, for the WHOLE TRANSACTION, not per
   emitter: every advisory lock in a transaction is taken in
   ascending `user_id` order (`ORDER BY user_id` in
   `trg_achievement_quest_done`,
   `trg_achievement_campaign_completed`, and
   `trg_achievement_story_started`, plus the story-rating trigger's
   rater + author pair, sorted by `user_id` — third hold review,
   2026-12-06). SIXTH HOLD REVIEW (2026-12-06): per-emitter
   sorting alone is NOT enough for a transaction that runs TWO
   emitters — end-and-switch (`create_party_campaign` /
   `set_party_active_campaign` with `p_old_action = 'end'`) completes
   the predecessor and then activates the new campaign in one
   transaction, and the activation recipients are not known when
   the completion emitter locks. Every multi-recipient emitter
   therefore takes a single transaction-scoped EMITTER LOCK
   (`achievement:emitter`) FIRST, via
   `achievement_lock_recipients()`, which takes the emitter lock
   and then the emitter's FULL recipient list, sorted, before
   recording anything — so the full recipient order is
   established before the first live emitter acquires its locks.
   Single-recipient emitters never take the emitter lock. The story_started trigger emits the roster ONLY, in ONE
   ascending pass (seventh hold review, 2026-12-06 — the author
   event is deferred, so the roster is the whole recipient list;
   the fifth-hold "one pass over roster ∪ {author}" is retired
   with it). The copy trigger is gone, so there is no
   copy-second path. EIGHTH HOLD REVIEW (2026-12-06): the
   pre-lock is TWO PHASES — phase R (source rows only) and phase
   E (emitter lock + recipients). `create_party_campaign` locks
   the old campaign row, INSERTs the new campaign (which locks
   its row), then takes phase E, and only then does the
   completed_at UPDATE fire the completion emitter — no emitter
   or recipient lock is taken before the new campaign row exists
   and is locked. `set_party_active_campaign` verifies the
   destination belongs to the locked party BEFORE locking it
   (check, lock, re-check under lock). Quest completion nests campaign completion: the
   quest trigger locks its campaign row FOR UPDATE first (eighth
   hold review, 2026-12-06 — campaign row before any achievement
   lock, the same order as the story switch), then locks the
   quest's members (sorted), then
   `maybe_auto_complete_campaign` sets `completed_at` and the
   campaign-completed trigger re-locks the SAME members in the SAME
   order, in the SAME transaction — advisory xact locks are
   re-entrant within a transaction, so the nested completion cannot
   deadlock against the quest that caused it. CORRECTION (third hold
   review, 2026-12-06): the "achievement work never locks a source
   row" claim was also wrong. The story_started trigger's
   `first_started_at` UPDATE locks the newly active campaign's row —
   the tracker's ONLY source-row lock, a single row that always
   follows that campaign's OWN party row lock (Phase B party-first
   order; one party per campaign), so it cannot deadlock against
   another party's chain.
5. **Trigger firing order on quests.** `achievements_quest_done`
   (alphabetically before `quests_auto_complete_campaign`) fires
   first; the auto-complete trigger then sets `completed_at`, which
   fires `achievements_campaign_completed`. Order does not affect
   correctness either way.
6. **`story_started` timing (verified in source).**
   `create_party_campaign` inserts `campaign_members` BEFORE
   updating `parties.active_campaign_id`, but
   `set_party_active_campaign` updates the party FIRST and inserts
   members after. The `story_started` snapshot therefore reads the
   new roster from `party_members` (correct on both paths) and the
   predecessor roster from `campaign_members` — it never reads the
   new campaign's `campaign_members` at trigger time. If either RPC
   is ever reordered, the snapshot still holds because it does not
   depend on that insert.
6b. **Snapshot payloads + resume rule.** `campaign_completed` carries
   `role` (from `campaign_members.role`) and `member_count` at
   completion time, and the trigger also writes the roster + roles
   into `campaign_completion_snapshots`. `story_started` carries
   `predecessor_members`, `predecessor_roles`, `new_members`, and
   `overlap` — the predecessor roster comes from the snapshot row,
   never from live `campaign_members`, and the predecessor is the
   campaign active immediately before the switch
   (`old.active_campaign_id`). A switch back to a campaign whose
   `first_started_at` is already set is a RESUME: no
   `story_started` event at all, even with overlap ≥ 2. The
   evaluator reads only the payload for `both_sides` /
   `table_regular` / `story_continues`. A later roster change
   cannot rewrite history. AMBIGUOUS PRE-LAUNCH (third hold review,
   2026-12-06): a campaign created before
   `achievement_tracker_launch.launched_at` with `first_started_at`
   still NULL gets its start recorded with NO predecessor —
   `the_story_continues` cannot fire from it. Only a post-launch
   campaign, whose first activation the trigger witnesses, gets a
   predecessor. SEVENTH HOLD REVIEW (2026-12-06): roster events
   carry `author_id` NULL — the roster event is for
   `the_story_continues` only and can never earn
   `a_story_worth_playing`, which is deferred and inactive in wave
   1. There is NO author event anywhere (the sixth-hold canonical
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
   clone-pointed app console: (a) wrap `db.rpc` with a counter,
   call `noteAchievements()`, assert BOTH
   `check_achievements` and `recheck_achievements` were
   dispatched; (b) stub `db.rpc` to return a `.then()`-ONLY
   object (has `.then`, NO `.catch`) whose `.then` records
   when it is consumed — assert BOTH stubs are consumed, i.e.
   both requests actually EXECUTE, and no unhandled rejection
   escapes; (c) stub `db.rpc` to THROW SYNCHRONOUSLY for the
   first name only — assert the second RPC STILL dispatches
   and executes; (d) force one to reject (rejected promise for
   one name only) and assert the other STILL dispatches.
   Either call failing, lacking `.catch()`, or throwing
   synchronously must not suppress the other. The
   `Promise.resolve(makeRpc()).catch(...)` helper (one
   try/catch per call) is what makes this true; the smoke
   proves it.
6k. **`noteAchievements()` dispatch is veri