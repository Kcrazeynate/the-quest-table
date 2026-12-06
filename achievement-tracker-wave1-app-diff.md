# Achievement Tracker — Wave 1 app diff + clone test plan

Status: **DRAFT for Nathan + reviewer review. Nothing built, migrated,
or deployed.** Companion to:
- `achievement-tracker-design.md` (all 9 decisions locked)
- `migrations/achievement-tracker-wave1-chunk1.sql` (the migration)
- `migrations/achievement-backfill-wave1.sql` (backfill, separate file)

## 1. Why the app diff is small

Wave 1 emission is **trigger-based**: the migration adds triggers on
`characters`, `character_changes`, `quests`, `campaigns`, `stories`,
`parties`, `party_members`, `campaign_invites`, `campaign_ratings`,
and `story_ratings`. Those triggers call the security-definer
`record_achievement_event()`, which inserts the event and evaluates
it in the same transaction. No existing RPC body is rewritten, so
there is no hand-copied `spend_spell_slot` / `respond_campaign_invite`
/ `create_party_campaign` to drift out of sync.

That leaves exactly two app changes:

### 1a. Display wording — `ACHIEVEMENT_DEFS` in `app.js`

The badge grid, popup, and scorecard read are unchanged. Only the
`how` text (and one `unit`) changes so the popup tells the truth
about the locked rules:

| Key | Change |
|---|---|
| `treasure_hunter` | `how`: "Save up 500 gold on one character. Higher tiers land every 500 gold, up to 10,000 gold." Add `unit: "gold"` so tier labels read "500 gold", "1000 gold". State the 10,000 cap in the popup (review fix). |
| `table_regular` | `how`: "Complete 3 stories at the same table." (was "multiple stories") |
| `character_for_every_occasion` | `how`: "Create characters from 3 different classes." (was "several different classes") — see assumption A1 below. |
| `first_review` | `how`: "Rate a story or campaign you played." (was "Rate a campaign you played" — Decision 6: either counts) |
| `the_story_continues` | `how`: "Finish a story, then start the next story at the same table with at least 2 of the same players." |

No other `ACHIEVEMENT_DEFS` lines change. `achievementTierLabel`
already handles tiered labels: questing ("5 quests completed"),
seasoned ("Level 10"), and now treasure ("500 gold") via `unit`.

### 1b. Safety-net call — `recheck_achievements()` only

`app.js` calls `db.rpc("check_achievements")` in two places:
`loadProfileRecord()` (profile load, line 3751) and
`noteAchievements()` (campaign events, line 4180). Both gain a
`recheck_achievements()` call — but NOT by blocking on it. There is
NO `reconcile_achievements()` any more — the second hold review
(2026-12-06) deleted it outright, so nothing here chains onto it
and no "recovery" is attempted from source tables.

`recheck_achievements()` re-evaluates the caller's own events from
the last 7 days (bounded, 1–30 days). It is idempotent — awards use
`ON CONFLICT DO NOTHING` — so calling it on every profile load is
safe. It covers a missed insert-time evaluation. It CANNOT recover
an event a disabled trigger never recorded, and nothing else tries
to: a missing event stays missing unless authoritative evidence
reconstructs it (the backfill, with its provable-only rules). It is
strictly event-only: even Treasure Hunter reads the balance from
the event payload (`gold_to`), never the live balance (third hold
review, 2026-12-06).

#### Profile load — render first, stale-guarded, own-profile-only refresh

`loadProfileRecord()` is split: the scorecard fetch + render moves
into a new `refreshProfileScorecard(target, gen)` that NEVER calls
`check_achievements()` or `recheck_achievements()`. That split is
the non-recursion guarantee — the old draft called a
`loadProfileScorecard()` that does not exist in `app.js` (only
`loadProfileRecord()` does, and it re-runs the check, so refreshing
through it would loop back into the achievement calls).

Third hold review (2026-12-06) changes, all in this subsection:
- **Render first.** The scorecard fetch + render runs BEFORE
  `check_achievements` / `recheck_achievements`, not after. Recovery
  never blocks or delays the initial render.
- **Stale-profile guard.** A request-generation token
  (`profileLoadGen`, bumped on every `loadProfileRecord()` call) is
  captured at load start and checked after every await, and
  `refreshProfileScorecard` re-checks it (plus the target) before
  rendering AND before writing the error placeholder. A load that
  finishes after the user navigated to another profile — or signed
  out — renders nothing and blanks nothing.
- **Own-profile-only refresh.** The conditional refetch runs only
  when the profile on screen is the CALLER's own: recheck awards
  the caller, so a new award cannot change someone else's
  scorecard.

```js
// One generation counter for profile loads. Every loadProfileRecord()
// call bumps it; every async step afterwards checks it. A render (or
// an error placeholder) from an older generation is stale — the user
// has navigated to another profile or signed out — and is dropped.
var profileLoadGen = 0;

// Scorecard-only fetch + render. No achievement calls in here, so
// calling it again after a recheck cannot loop back into the check.
// STALE GUARD (third hold review, 2026-12-06): before rendering AND
// before writing the error placeholder, it checks that this call's
// generation is still current AND that target is still the profile
// being viewed. A load that finished after the user moved on must
// not paint the old profile's scorecard — or its error box — over
// the new one.
async function refreshProfileScorecard(target, gen) {
  var res;
  try {
    res = await db.rpc("get_profile_scorecard", { p_user_id: target });
  } catch (e) { res = { error: e }; }
  if (gen !== profileLoadGen) return; // stale: a newer load started
  if (!currentUser) return;
  if (target !== (viewedProfileId || currentUser.id)) return; // viewing someone else now
  if (res.error || !res.data) {
    ["achievements", "completed", "levels", "characters"].forEach(function (n) {
      var box = $("scorecard-" + n);
      if (box) box.innerHTML = '<p class="empty">Could not load the game record. The database update has not run yet.</p>';
    });
    return;
  }
  scorecardData = res.data;
  if (viewedProfileId) {
    var nameEl = $("home-profile-name");
    if (nameEl) nameEl.textContent = scorecardData.display_name || "Profile";
    var otherName = $("profile-other-name");
    if (otherName) otherName.textContent = scorecardData.display_name || "Player";
    var otherBio = $("profile-other-bio");
    if (otherBio) otherBio.textContent = scorecardData.bio || "";
  }
  renderProfileInvite();
  renderScorecardAchievements();
  renderScorecardCompleted();
  renderScorecardLevels();
  renderScorecardCharacters();
}

async function loadProfileRecord() {
  if (!currentUser) return;
  var target = viewedProfileId || currentUser.id;
  var myId = currentUser.id;
  var gen = ++profileLoadGen;
  // RENDER FIRST (third hold review, 2026-12-06): the scorecard
  // fetch + render does not wait on check/recheck. Recovery runs
  // after the render, in the background — a slow or failing
  // achievement call must never delay or block the profile.
  await refreshProfileScorecard(target, gen);
  if (gen !== profileLoadGen || !currentUser || currentUser.id !== myId) return;
  // Returned RPC error vs thrown exception are different things:
  // db.rpc resolves with { error } on a PostgREST error and throws
  // only on a transport failure. Both mean "no new awards" here,
  // and neither blocks anything — the scorecard already rendered.
  var chk;
  try { chk = await db.rpc("check_achievements"); } catch (e) { chk = { error: e }; }
  if (gen !== profileLoadGen || !currentUser || currentUser.id !== myId) return;
  // Recheck AFTER the first fetch: it can award from recent events
  // the first fetch predates.
  var re = null;
  try { re = await db.rpc("recheck_achievements"); } catch (e) { re = { error: e }; }
  // Conditional, single, non-recursive, OWN-PROFILE-ONLY refresh:
  // re-read the scorecard AT MOST ONCE per profile load, and ONLY
  // when recheck actually returned a new award AND the profile on
  // screen is the caller's own — recheck awards the CALLER, so a new
  // award cannot change someone else's scorecard, and refetching
  // theirs would be a wasted (and possibly stale) render. A recheck
  // award is honoured even if check_achievements above returned an
  // error — the two calls are independent, and nothing chains the
  // refresh onto a second call's success. The refresh goes through
  // refreshProfileScorecard, which never calls an achievement RPC,
  // so it cannot recurse; the generation check inside it drops the
  // refresh if the user navigated away while recheck was running.
  if (!re.error && Array.isArray(re.data) && re.data.length
      && currentUser && target === currentUser.id
      && gen === profileLoadGen) {
    await refreshProfileScorecard(target, gen);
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
them does not matter.

```js
// Fire-and-forget: returns immediately; both RPCs run in the
// background and their results are ignored. A returned { error }
// and a thrown exception are both just "no awards" — the .catch
// swallows transport failures so nothing rejects unhandled.
function noteAchievements() {
  if (!configured || !currentUser) return;
  db.rpc("check_achievements").catch(function () {});
  db.rpc("recheck_achievements").catch(function () {});
}
```

`check_achievements` itself is NOT modified in wave 1; the old 7
badges keep their exact current behaviour.

### 1c. Deliberately NOT in wave 1

- **"Achievement earned!" toast.** The evaluator returns newly earned
  `[{key, tier}]`, but triggers do not return values to the app, so
  there is nothing to toast from yet. Badges appear on the next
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
   2026-12-06). Quest completion nests campaign completion: the
   quest trigger locks the quest's members (sorted), then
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
   predecessor.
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
   `joined_at >= responded_at`; story-copy backfill requires the
   campaign's `first_started_at` set AND the starter a member of it.
6e. **Overloads.** `record_achievement_event()` has defaults, so it
   is callable with fewer than 9 arguments, and an earlier draft
   may have left a shorter overload behind. The migration revokes
   EXECUTE on EVERY overload (a `pg_proc` loop, not one signature)
   and the post-check asserts no overload is executable by
   `authenticated`. Same for `evaluate_achievements()`.
   `reconcile_achievements()` must not exist at all — the post-check
   raises if any function by that name is found.
7. **Legacy paths NOT covered** (flagged, not fixed in wave 1):
   - `join_campaign()` in `app.js` / `join_campaign` RPC inserts
     `campaign_members` directly without a `party_members` row, so
     no `table_joined` event fires. Grep shows no live app call site
     (pre-table-model bootstrap code); confirm dead before relying on it.
   - `createCampaign()` in `app.js` inserts into `campaigns`
     directly (pre-table-model). Under Phase B guards this should
     already fail; if it ever succeeds, no `story_started` event
     fires because `parties.active_campaign_id` is never set.
8. **Assumptions, resolved 2026-12-06:**
   - **A1** `character_for_every_occasion` = 3 distinct classes
     (backfill expectation: Nathan earns it with 4 classes).
   - **A2** Treasure tier cap 10,000 GP (20 tiers), stated in the
     popup text.
   - **A3/A4** Live `story_continues` / `table_regular` / `both_sides`
     use snapshots captured at the action, not current membership:
     the completion snapshot is written at completion time and the
     start snapshot at start time; a resume emits no event. Backfill
     writes NO completion snapshots and NO `campaign_completed` /
     `quest_done` events at all (second hold review, 2026-12-06):
     current members, current roles, and current member counts
     cannot prove completion-time facts. `the_story_continues` is
     not backfilled at all.

## 3. Clone test plan (revised 2026-12-06 after the second hold review)

### Step 0 — Refresh the clone from production FIRST

The clone (`quest-table-clone`, ref `yenjnwgshqattyxbsnra`) is a
pre-Phase-B snapshot (2026-12-05 ~18:34 PT). It CANNOT test Phase B
RPCs, guards, trigger ordering, or API permissions. Re-copy prod
to the clone with the Phase B clone-copy procedure
(`~/workspace/dnd-hub/clone/clone-copy.sql`) before anything below.
If the re-copy is skipped, the whole rehearsal is invalid — say so
in the report instead of reporting a pass.

Run via the clone Management API helper
(`~/workspace/custom-connectors/custom.supabase-clone/`), never by
hand in the clone SQL editor with prod credentials. Do NOT run any
of this against production until Nathan + reviewer approve.

### Step 1 — Apply chunk 1 on the refreshed clone
- Run `migrations/achievement-tracker-wave1-chunk1.sql` as one
  transaction. Expect: success + post-check DO block silent
  (it raises only on mismatch, including definition validation
  and the grant assertions) + the §7 NOTICE reporting how many
  pre-launch campaigns were marked as already started.
- Verify:
  - `select count(*), count(*) filter (where active) from
    public.achievement_definitions;` → `22 | 15`.
  - `select key from public.achievement_definitions where active
    order by key;` → the 15 wave-1 keys.
  - RLS enabled on both tables.
  - `select count(*) from public.achievement_events;` → `0`.
  - `select count(*) from public.campaign_completion_snapshots;` → `0`
    (no campaign has completed since the tracker landed).
  - `campaigns.first_started_at` is set for every pre-launch
    campaign the §7 evidence covers (completed, characters
    pointing at it, or currently active); NULL only for campaigns
    with no such evidence.
  - The `validate_achievement_definition` trigger exists on
    `achievement_definitions`.
  - Anon `select` on `achievement_events` → DENIED (42501), not
    silently 0 rows — anon holds no grant at all.
  - Effective EXECUTE on EVERY overload (loop `pg_proc` for
    `record_achievement_event` and `evaluate_achievements`):
    no overload is executable by `authenticated`. Testing only
    the 9-arg signature is not enough — the defaults make shorter
    calls work too. `recheck_achievements(integer)` → true.
  - `reconcile_achievements` does not exist:
    `select count(*) from pg_proc where proname =
    'reconcile_achievements';` → `0`.
  - Validator rejects a threshold-only row: in a scratch
    transaction, `insert into achievement_definitions` with
    `rule_type='threshold'`, `threshold=500`, no `tier_steps` /
    `tier_step` → raises; roll back. (Proves the row trigger
    works, not just migration-time validation.)
  - Validator validates the NEW row (third hold review, 2026-12-06):
    in a scratch transaction, UPDATE an existing valid definition
    to threshold-only (drop its `tier_steps` / `tier_step`) →
    raises; roll back. The old whole-registry trigger would have
    passed this, because the stored row was still the OLD (valid)
    one. Also `insert` a `threshold` definition with
    `value_source = 'max_gold_on_hand'` → raises (retired).
  - `achievement_tracker_launch` has exactly one row (id 1); no
    definition uses `value_source = 'max_gold_on_hand'`:
    `select count(*) from public.achievement_definitions where
    value_source = 'max_gold_on_hand';` → `0`.

### Step 2 — Probe with disposable fixtures through real sessions
Do NOT probe with existing players or quests: restoring a quest's
status or deleting a scratch character does not restore prior
event/award state, and a quest probe can complete its campaign.
Build disposable fixtures instead: a fresh scratch user (new
auth user in the clone), a fresh party + campaign + quest owned
by that user, and scratch characters. Run the actions through
real signed-in sessions (clone-pointed app or PostgREST with the
user's JWT), not privileged SQL — privileged SQL is diagnostics
only and proves nothing about the supported path.

FIRST-BADGE RULE: assertions about `first_character`,
`first_spell`, and any other first-time badge use a FRESH scratch
user with no prior badges — never clone-Nathan, who may already
hold them from earlier rehearsal runs.

ASSERT-BEFORE-RECHECK RULE: for every probe below, assert the
events and tiers IMMEDIATELY after the action's transaction
commits, by direct read of `achievement_events` /
`user_achievements` — BEFORE any `recheck_achievements()` runs.
An award that only appears after a recheck is a missed insert-time
evaluation, not a pass.

1. **first_character:** create a vault character as the FRESH
   scratch user. Expect one `character_created` event and
   `user_achievements` `('first_character', 1)` — asserted
   immediately after commit, before any recheck.
2. **spell_cast:** SEAT that vault character at the table first
   (the seat flow — Phase B spell RPCs require a seated character;
   a vault-only character cannot cast). Then cast a cantrip via
   the app. Expect a `spell_cast` event and `first_spell` tier 1.
3. **quest_done:** complete the scratch quest via the app.
   Expect one `quest_done` event per campaign member and
   `questing` tier 1 for each member (asserted immediately after
   commit). Reopen and re-complete it: expect NO new events (same
   idempotency key) and no double count.
4. **gold / treasure (boundary — all asserted immediately after
   each change, before any recheck):** set the scratch character's
   gold to 499 → no tier. 500 → tier 500. 1200 → tier 1000 as
   well. Spend down to 100 → NO new tiers and NO revocation of
   500/1000. Set gold to 10000 → tiers through 10000; set to
   10500 → no tier above 10000. Two characters holding 300 each
   → NO award (richest character, not the sum). A funded
   character becoming eligible: give a dismissed character 600
   GP, then un-dismiss it → a `gold_gained` eligibility event and
   tier 500. Repeated balance transition, explicit (third hold
   review, 2026-12-06): 100 → 500 (event, tier 500) → 100 (NO
   event — gold only fires on an increase; spending emits nothing)
   → 500 (a NEW event, new from/to key, but NO new award — tier
   500 already held).
4b. **Recheck is strictly event-only (treasure).** Disable the
   character-stats trigger, set a scratch character's gold to 600
   (no event is recorded), re-enable the trigger, call
   `recheck_achievements` → NO `treasure_hunter` award: a current
   balance with no gold event earns nothing. Then raise gold
   through the live path (600 → 700) → one `gold_gained` event and
   tier 500 (the event's `gold_to` is what the evaluator reads).
4c. **Character created at level 5+.** Create a scratch character
   at level 5 holding 600 GP → a `character_created` event AND a
   `gold_gained` event (tier 500 awarded) but NO `level_changed`
   event — creation emits no starting-level event. So
   `seasoned_adventurer` is NOT awarded for it until a later level
   change. (Flagged: a character created at level 5 earns no
   seasoned badge live — confirm this is intended, or the creation
   trigger should emit a level event. The probe asserts the
   current behaviour either way.)
5. **Duplicate safety:** re-run any single probe action. Expect
   zero new `achievement_events` rows and zero new awards.
5b. **Duplicate identity:** cast the SAME spell twice → two
   `spell_cast` events with DIFFERENT keys (each cast logs its own
   `character_changes` row, key `change:<id>`) but ONE `first_spell`
   award — two casts are two events, not a duplicate (third hold
   review, 2026-12-06). Re-complete the SAME quest with an
   UNCHANGED roster → no new event at all. Re-complete it AFTER
   ADDING a member → exactly ONE new event, for the new member only
   (key `quest-done:<quest>:<new-user>`); existing members get none.
6. **Companion safety:** recruit a companion via the supported DM
   path in the app (`recruitNpc` → `create_character_at_table`,
   `player` `npc_*`). Expect NO event. Do NOT test this with a
   browser vault insert of `user_id` NULL — that is not a
   supported path and proves nothing about the real flow.
7. **Denied actions (signed-in session):** direct INSERT into
   `achievement_events` → denied (42501). Direct INSERT into
   `user_achievements` → denied (42501 — RLS: SELECT policy only,
   despite the table grant). Direct INSERT into
   `character_changes` → denied (SELECT only). Anon SELECT on
   `achievement_events` → DENIED (42501), not 0 rows. As the
   scratch user, SELECT shows only own rows; another user's rows
   read as 0 rows (policy filter), never as an error. Effective
   EXECUTE: loop `pg_proc` — no overload of
   `record_achievement_event` / `evaluate_achievements` is
   executable by `authenticated` (call the 7-arg shape too, via
   the defaults). `reconcile_achievements` does not exist.
8. **Five-star, negative + upgrade:** rate a story 4 stars via
   `rate_story` → `review_submitted` event, NO `rating_received`
   five-star event. Change the same rating to 5 → one
   `rating_received` event, `five_star_story` for the author.
   (Note: `can_rate_story` reads legacy `campaign_players`, a
   pre-existing quirk — if the probe rating is rejected there,
   flag it as pre-existing, do not weaken the trigger.)
9. **Invite, three negatives:** (a) an accepted invite whose
   membership insert did not happen must emit NO
   `invite_accepted` event (membership guard in the trigger).
   (b) Invitee ALREADY belongs to the table: send an invite to a
   current party member, have them accept → NO `invite_accepted`
   event and NO `welcoming_table` award for the inviter (the
   acceptance created no membership — the trigger requires
   `joined_at >= responded_at`).
   (c) JOIN-BY-CODE THEN ACCEPT (third hold review, 2026-12-06):
   send an invite to a non-member, have them join the table BY
   CODE first, then accept the invite → NO `invite_accepted` event
   and NO `welcoming_table` award for the inviter. The acceptance
   inserted no membership row (`ON CONFLICT DO NOTHING` — the code
   join already made them a member, with
   `joined_at < responded_at`), so there is nothing to credit.
   Assert the joiner's `party_members.joined_at < invite.responded_at`
   in the probe.
10. **Story Continues, four cases:** (a) genuine start: finish
    story A (all quests Done → auto-complete), then start story B
    at the same table with the same party (player + DM) → the
    `story_started` event carries the predecessor snapshot and
    `the_story_continues` awards (overlap ≥ 2, DM included).
    (b) RESUME (negative): save story B unfinished, start story
    C, COMPLETE story C, then switch BACK to B → NO new
    `story_started` event and NO award — even though the
    predecessor at switch-back time (C) is completed with
    overlap ≥ 2. A resume is not "the next story", whatever
    finished before it. (Third hold review, 2026-12-06: the old
    probe left C unfinished, so the completed-predecessor resume
    was never exercised.)
    (c) PREDECESSOR MUTATION (negative): finish
    A, have a member LEAVE the table, then start B → the award
    still uses A's completion-time roster from the snapshot, not
    the smaller live roster; and a member who JOINED between A's
    completion and B's start does not count toward overlap.
    (d) PRE-LAUNCH AMBIGUOUS (negative, third hold review,
    2026-12-06): take a pre-launch saved campaign and clear its
    `first_started_at` with diagnostic SQL (simulating §7 finding
    no evidence for it), finish story A at the same table, then
    activate the unmarked campaign → a `story_started` event IS
    emitted (the start is recorded, for `story_worth_playing`)
    but `predecessor_campaign_id` is NULL and NO
    `the_story_continues` award fires. The campaign is now marked,
    so switching away and back again is a resume (no event).
11. **Concurrency:** fire two quest completions for the same
    user at once (two sessions, overlapping transactions); after
    BOTH commit, assert the event rows and tier counts are exactly
    right IMMEDIATELY — before any recheck runs. Also fire a quest
    completion that auto-completes its campaign and assert the
    nested `campaign_completed` events land in the same commit
    with no deadlock and no lost tier. OVERLAPPING RECIPIENTS
    (third hold review, 2026-12-06): fire two quest completions in
    DIFFERENT campaigns that share a member, concurrently — the
    shared member's advisory lock is taken in the same
    (ascending `user_id`) order by both, so neither deadlocks and
    both members' tiers are exact. RECIPROCAL RATINGS: have two
    users rate EACH OTHER's stories 5 stars at the same time (two
    sessions, overlapping transactions) → no deadlock (the
    rater + author pair is emitted in ascending `user_id` order in
    both transactions), both `review_submitted` events, both
    `rating_received` events, both `five_star_story` awards —
    asserted immediately after commit, before any recheck.
12. **Recheck only:** disable the quest trigger, complete a
    quest, re-enable it, call `recheck_achievements` → still
    missing (recheck cannot invent the event — it is event replay
    only). There is NO reconcile step any more; the missing award
    stays missing until the event is reconstructed by authoritative
    evidence. Do NOT test a "disable trigger then recover" path —
    that test was deleted with `reconcile_achievements()`.

Delete all fixture rows afterwards (scratch user, party,
campaign, quest, characters, their events and awards) so the
clone stays clean for the next rehearsal.

### Step 3 — Backfill dry-run, then run, on the clone
- Run Part 0a (FREEZE) of
  `migrations/achievement-backfill-wave1.sql` AS ONE SCRIPT,
  BEGIN through COMMIT (the REPEATABLE READ wrapper is part of
  it — third hold review, 2026-12-06). Record the freeze time and
  per-section candidate counts. Run it again: expect the "already
  frozen" NOTICE and zero changes (same set). Verify the seal row
  exists: `select count(*) from public.achievement_backfill_freeze;`
  → `1` — even if the freeze found zero candidates.
- Run Part 0. Record eligible counts (FROM the frozen set) +
  skipped counts per section.
- Run Part 1, then Part 2. Compare against the Part 2 snapshot
  checks in the backfill file (Nathan: `first_character`,
  `seasoned_adventurer` tier 5, `character_for_every_occasion`
  (4 classes), `published_storyteller`; NO `treasure_hunter` for
  Nathan — max gold on hand is 414 GP; NO `questing`,
  `both_sides_of_the_screen`, `the_story_continues`, or
  `table_regular` from clone history — those are not backfilled
  any more; NO `a_story_worth_playing` for anyone — both story
  copies are excluded, one with no campaign, one a self-start;
  NO `welcoming_table` — zero invite rows at all). Verify Part 2's
  numbers come from `achievement_backfill_runs` (actual inserted
  events and new awards per section, counted from the recorder's
  return), not from cumulative `user_achievements` totals.
- Re-run the SAME Part 1 (same frozen set, no re-freeze). Expect
  zero new events and zero new awards in EVERY section's NOTICE
  (`0 events inserted, 0 new awards`), including zero overlap
  with events already recorded live. A new row in
  `achievement_backfill_runs` with all zeros is the proof, not
  the absence of rows.

### Step 4 — App smoke (clone-pointed local build, as in Phase B)
- Point a local copy of the app at the clone (Phase B precedent).
- Sign in as clone-Nathan, open the profile: earned badges show,
  unearned stay hidden (existing display rule, unchanged).
- Create a vault character: `first_character` appears after reload.
- Cast a cantrip as Milo (if clone Milo is seated): `first_spell`
  appears after reload.
- Confirm `recheck_achievements` is called without errors in the
  console, that a returned `error` (not just a thrown exception)
  is handled, and that the scorecard re-fetches AT MOST ONCE and
  ONLY when recheck actually returned a new award AND the profile
  on screen is the caller's own — through the scorecard-only path
  (`refreshProfileScorecard`), never through a call that re-runs
  `check_achievements()`. With no new award, there must be no
  second fetch. Viewing ANOTHER player's profile must never
  trigger a refetch of their scorecard from the caller's recheck
  award. Confirm no `reconcile_achievements` call exists anywhere
  in the app.
- STALE PROFILE (third hold review, 2026-12-06): open your own
  profile, then switch to another player's profile while the first
  load is still in flight — the first load must not paint its
  scorecard (or its "Could not load" placeholder) over the second
  profile. The generation token + target check in
  `refreshProfileScorecard` is what stops it.
- RENDER FIRST + FIRE-AND-FORGET: the scorecard renders before the
  achievement calls return — a slow `check_achievements` must not
  delay the profile appearing. `noteAchievements` returns
  immediately: campaign actions do not wait on the achievement
  RPCs.

### Step 5 — Report
Report to Nathan: clone refresh result, chunk-1 apply result,
probe results per badge (including every negative test),
backfill freeze time + dry-run counts vs the per-section ACTUALS
from `achievement_backfill_runs` (inserted events and new awards,
not pre-insert checks or cumulative totals), idempotency re-run
result (all-zero run row), and the app smoke result.
Production run needs his explicit go-ahead after that report —
same rule as Phase B.

## 4. Files

- [achievement-tracker-wave1-chunk1.sql](sandbox://workspace/dnd-hub/migrations/achievement-tracker-wave1-chunk1.sql)
- [achievement-backfill-wave1.sql](sandbox://workspace/dnd-hub/migrations/achievement-backfill-wave1.sql)
- [achievement-tracker-design.md](sandbox://workspace/dnd-hub/achievement-tracker-design.md) (updated: Q1 locked, wave counts corrected 15/7)
