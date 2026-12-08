cks inside it drop the refresh if
  // the user navigated away, switched accounts, or got a
  // replacement session while the calls ran.
  var chkAwarded = !chk.error && Array.isArray(chk.data) && chk.data.length > 0;
  var reAwarded = !re.error && Array.isArray(re.data) && re.data.length > 0;
  if ((chkAwarded || reAwarded)
      && currentUser && target === currentUser.id
      && gen === profileLoadGen && auth === authGen && currentUser.id === myId) {
    await refreshProfileScorecard(target, gen, auth, myId);
  }
}
```

#### Campaign events — truly fire-and-forget, no refresh

`noteAchievements()` fires both RPCs without awaiting either, so it
returns immediately and no hook point blocks on the achievement
calls (third hold review, 2026-12-06). The 7 existing call sites
keep their `await noteAchievements()` — awaiting a non-promise
resolves at once, so no call site changes. No scorecard is visible
on the campaign screens, so there is nothing to refresh here — the
refresh lives only in the profile path above. The two RPCs run
concurrently; they are independent (the old-7 state scan vs
recent-event replay) and both are idempotent, so ordering between
them does not matter. No call site depends on the check having
completed before proceeding (verified: the sites await it and then
move on to navigation / notification reloads, none of which reads
awards), so fire-and-forget loses nothing.

Dispatch is verified by CONSUMPTION, not by `.catch` on the
builder — CORRECTED (fourteenth hold review, 2026-12-07): the
eleventh-hold requirement that `db.rpc()` itself expose
`.catch()` is REMOVED. The implementation relies on
`Promise.resolve()` consuming a thenable, so whether the
builder's own return has `.catch` is irrelevant — and §6k1
already tests exactly that behaviour (a `.then()`-only stub
whose `.then` records consumption, plus a synchronous-throw
stub). Requiring `typeof db.rpc(...).catch === "function"`
contradicted the implementation it was meant to verify. The
try/catch belt still covers a SYNCHRONOUS throw from
`db.rpc()` itself (client misconfigured), which no `.catch`
could ever see.

```js
// Fire-and-forget: returns immediately; both RPCs run in the
// background and their results are ignored. A returned { error }
// and a thrown exception are both just "no awards" — the .catch
// swallows transport failures so nothing rejects unhandled.
// FOURTEENTH HOLD REVIEW (2026-12-07): the eleventh-hold
// requirement that db.rpc() itself expose .catch() is REMOVED
// — the implementation relies on Promise.resolve() consuming
// the thenable, and §6k1 tests that behaviour directly (a
// .then()-only stub + a synchronous-throw stub). Whether the
// builder's return has .catch is irrelevant now.
// The try/catch belt is for a synchronous throw from
// db.rpc() itself, which .catch could never see.
// Twelfth hold review (2026-12-07): each RPC gets its OWN
// helper with its OWN try/catch and its OWN .catch() guard, so
// a first builder that lacks .catch() (or throws synchronously)
// cannot swallow the second call. The two dispatches are
// independent: either may fail without suppressing the other.
// THIRTEENTH hold review (2026-12-07): the twelfth-hold form
// still did nothing with a return that has .then() but lacks
// .catch() — and if such a return starts the request only when
// consumed, the RPC would NEVER EXECUTE. Promise.resolve()
// assimilates the thenable (consuming it, so the request
// starts) and returns a real promise, whose .catch() always
// exists; the try/catch still contains a synchronous throw
// from makeRpc() itself.
function fireAchievementRpc(makeRpc) {
  try {
    Promise.resolve(makeRpc()).catch(function () {});
  } catch (e) {}
}
function noteAchievements() {
  if (!configured || !currentUser) return;
  fireAchievementRpc(function () { return db.rpc("check_achievements"); });
  fireAchievementRpc(function () { return db.rpc("recheck_achievements"); });
}
```

`signOut()` invalidation (fourth hold review, 2026-12-06; auth
generation by the fifth, 2026-12-06): bump the generation before
signing out, so any profile load still in flight is stale by the
time it resolves. The reload that follows kills in-flight loads
anyway; this is a belt. The auth-generation check inside
`refreshProfileScorecard` is the load-bearing guard for a sign-in
that replaces `currentUser` without a reload — and `authGen`
itself is bumped by the `onAuthStateChange` listener on
`SIGNED_OUT`, NOT by hand in `signOut()`: the listener is the
single owner of the generation, so a sign-out that never reaches
the listener (or a session replaced by a token refresh) still
invalidates pending loads.

```js
async function signOut() {
  profileLoadGen++; // invalidate pending profile loads (belt; reload follows)
  try { await db.auth.signOut(); } catch (e) {}
  // ... rest unchanged, including location.reload()
}
```

`check_achievements` itself is NOT modified in wave 1; the old 7
badges keep their exact current behaviour.

### 1c. Deliberately NOT in wave 1

- **"Achievement earned!" toast.** The evaluator returns newly earned
  `[{key, tier}]`, but triggers do not return values to the app, so
  there is nothing to toast from yet. Badges earned on the profile
  path appear on the SAME visit, via the coalesced refresh (§1,
  checklist 6j) — the "next profile load" line this bullet used
  to carry contradicted §1b and 6j and is corrected here
  (sixteenth hold review, 2026-12-07). Only the campaign-event
  path stays next-visit: a badge earned mid-campaign, where no
  scorecard is visible, appears on the next profile load. A toast
  needs a "recent awards" read — a small follow-up, not a
  wave-1 blocker.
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
   1. There is NO author event anywhe