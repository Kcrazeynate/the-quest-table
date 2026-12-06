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

### 1b. Safety-net calls — after each `check_achievements()` call

`app.js` calls `db.rpc("check_achievements")` fire-and-forget in two
places (profile load and campaign events, ~lines 3754 and 4182).
Add after each (fire-and-forget — do NOT block profile rendering
on it, and re-fetch the scorecard after it resolves so an award
it creates actually appears):

```js
db.rpc("recheck_achievements").then(async function (res) {
  if (res.error) return;               // returned error, not a throw:
  await db.rpc("reconcile_achievements").then(function (r2) {
    if (!r2.error) loadProfileScorecard();   // re-read after recovery
  });
});
```

Two different safety nets (review fix 2026-12-06 — do not confuse
them):

- `recheck_achievements()` re-evaluates the caller's own events
  from the last 7 days (bounded, 1–30 days). It is idempotent —
  awards use `ON CONFLICT DO NOTHING` — so calling it on every
  profile load is safe. It covers a missed insert-time evaluation.
  It CANNOT recover an event a disabled trigger never recorded.
- `reconcile_achievements()` is the real recovery path: it
  re-evaluates all of the caller's events (all time) and re-derives
  state badges (first character, level tiers, gold tiers, tables,
  classes, published stories, quests, reviews, five-star, invites)
  directly from source tables. Snapshot-only badges (both sides,
  table regular, story continues) are event-only and are not
  derived here. It is also idempotent.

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
3. **Treasure Hunter reads live state.** The `threshold` branch with
   `value_source = 'max_gold_on_hand'` queries
   `max(characters.gold)` for the user's non-dismissed, non-companion
   characters. Tiers are every multiple of 500 up to `tier_cap`
   10,000. Awards never revoke on spending.
4. **Trigger lock safety.** Trigger functions only INSERT into
   `achievement_events` / `user_achievements` and SELECT from source
   tables. They take no locks on parties, campaigns, characters, or
   quests, so they cannot deadlock against the Phase B party-first
   lock order.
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
6b. **Snapshot payloads.** `campaign_completed` carries
   `role` (from `campaign_members.role`) and `member_count` at
   completion time; `story_started` carries `predecessor_members`,
   `new_members`, and `overlap`. The evaluator reads only the
   payload for `both_sides` / `table_regular` / `story_continues`.
   A later roster change cannot rewrite history.
6c. **Five-star.** `rating_received` fires only on a first
   qualifying 5 (insert, or update 4 → 5). The played/non-author
   check is the write path's (`rate_story` + `can_rate_story`),
   not a second check in the trigger.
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
     use snapshots captured at the action, not current membership.
     Backfill quest/completion awards still use CURRENT
     `campaign_members` rows (fail-closed approximation, documented
     in the backfill file); `the_story_continues` is not backfilled
     at all.

## 3. Clone test plan (revised 2026-12-06 after the hold review)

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
  and the grant assertions).
- Verify:
  - `select count(*), count(*) filter (where active) from
    public.achievement_definitions;` → `22 | 15`.
  - `select key from public.achievement_definitions where active
    order by key;` → the 15 wave-1 keys.
  - RLS enabled on both tables; anon `select` on
    `achievement_events` returns 0 rows.
  - `select count(*) from public.achievement_events;` → `0`.
  - `select has_function_privilege('authenticated',
    'public.record_achievement_event(uuid,text,uuid,uuid,uuid,jsonb,text,timestamptz)',
    'execute');` → false. Same for `evaluate_achievements`.
    `recheck_achievements` / `reconcile_achievements` → true.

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

1. **first_character:** create a vault character as the scratch
   user. Expect one `character_created` event and
   `user_achievements` `('first_character', 1)`.
2. **spell_cast:** cast a cantrip as that character via the app.
   Expect a `spell_cast` event and `first_spell` tier 1.
3. **quest_done:** complete the scratch quest via the app.
   Expect one `quest_done` event per campaign member and
   `questing` tier 1 for each member. Reopen and re-complete it:
   expect NO new events (same idempotency key) and no double count.
4. **gold / treasure (boundary):** set the scratch character's
   gold to 499 → no tier. 500 → tier 500. 1200 → tier 1000 as
   well. 100 → NO new tiers and NO revocation of 500/1000.
   Set gold to 10000 → tiers through 10000; set to 10500 → no
   tier above 10000.
5. **Duplicate safety:** re-run any single probe action. Expect
   zero new `achievement_events` rows and zero new awards.
6. **Companion safety:** insert a character with
   `player='npc_test'`, `user_id` null. Expect NO event.
7. **Denied actions (signed-in session):** direct INSERT into
   `achievement_events` → denied (42501). Direct INSERT into
   `user_achievements` → denied (RLS: SELECT policy only, despite
   the table grant). Direct INSERT into `character_changes` →
   denied (SELECT only). Anon SELECT on `achievement_events` →
   0 rows. As the scratch user, SELECT shows only own rows.
8. **Five-star, negative + upgrade:** rate a story 4 stars via
   `rate_story` → `review_submitted` event, NO `rating_received`
   five-star event. Change the same rating to 5 → one
   `rating_received` event, `five_star_story` for the author.
   (Note: `can_rate_story` reads legacy `campaign_players`, a
   pre-existing quirk — if the probe rating is rejected there,
   flag it as pre-existing, do not weaken the trigger.)
9. **Invite with no membership (negative):** an accepted invite
   whose membership insert did not happen must emit NO
   `invite_accepted` event (membership guard in the trigger).
10. **Story resume (negative):** switching back to a saved
    campaign via `set_party_active_campaign` must NOT award
    `the_story_continues` unless a completed predecessor with
    ≥ 2 overlapping players exists in the snapshot.
11. **Concurrency:** fire two quest completions for the same
    user at once; after both commit, the tier count must be
    right (advisory lock) or be repaired by `reconcile_achievements`.
12. **Recheck vs reconcile:** disable the quest trigger, complete
    a quest, re-enable it, call `recheck_achievements` → still
    missing (recheck cannot invent the event). Call
    `reconcile_achievements` → the missing `questing` award
    appears. This proves the recovery path is real.

Delete all fixture rows afterwards (scratch user, party,
campaign, quest, characters, their events and awards) so the
clone stays clean for the next rehearsal.

### Step 3 — Backfill dry-run, then run, on the clone
- Run Part 0 of `migrations/achievement-backfill-wave1.sql`.
  Record eligible + skipped counts per section.
- Run Part 1, then Part 2. Compare against the Part 2
  expectations in the backfill file (Nathan: `first_character`,
  `questing` 1, `character_for_every_occasion` (4 classes);
  NO `treasure_hunter` for Nathan — max gold on hand is 414 GP;
  nobody holds `both_sides_of_the_screen`,
  `the_story_continues`, or `table_regular` from clone history).
- Re-run the SAME Part 1 candidate set. Expect zero new events
  and zero new awards (canonical keys conflict, awards conflict),
  including zero overlap with events already recorded live.
  Every section's NOTICE must read `0 inserted`.

### Step 4 — App smoke (clone-pointed local build, as in Phase B)
- Point a local copy of the app at the clone (Phase B precedent).
- Sign in as clone-Nathan, open the profile: earned badges show,
  unearned stay hidden (existing display rule, unchanged).
- Create a vault character: `first_character` appears after reload.
- Cast a cantrip as Milo (if clone Milo is seated): `first_spell`
  appears after reload.
- Confirm `recheck_achievements` / `reconcile_achievements` are
  called without errors in the console and that a returned
  `error` (not just a thrown exception) is handled — profile
  rendering must not wait on them, and the scorecard must be
  re-fetched after they resolve.

### Step 5 — Report
Report to Nathan: clone refresh result, chunk-1 apply result,
probe results per badge (including every negative test),
backfill dry-run vs actual counts (inserted vs skipped),
idempotency re-run result, and the app smoke result.
Production run needs his explicit go-ahead after that report —
same rule as Phase B.

## 4. Files

- [achievement-tracker-wave1-chunk1.sql](sandbox://workspace/dnd-hub/migrations/achievement-tracker-wave1-chunk1.sql)
- [achievement-backfill-wave1.sql](sandbox://workspace/dnd-hub/migrations/achievement-backfill-wave1.sql)
- [achievement-tracker-design.md](sandbox://workspace/dnd-hub/achievement-tracker-design.md) (updated: Q1 locked, wave counts corrected 15/7)
