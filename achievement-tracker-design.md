# Achievement Tracker — Extensible Design

Status: **Design only. Nothing built, migrated, or deployed.**
Date: 2026-12-06
Author: Rick (for Nathan's approval)

## Locked decisions (Nathan, 2026-12-06)

- **Q2 — Questing tiers: LOCKED.** Tiers 1, then every 5 to 100.
- **Q3 — Table Regular: LOCKED.** 3 stories at the same table.
- **Q4 — The Story Continues: LOCKED.** Same table + at least 2 of the same players.
- **Q5 — Natural 20 / Natural 1: LOCKED.** Add `rolls.natural` column.
- **Q6 — First Review: LOCKED (clarified).** A story is the template (the written adventure in Story Creator / on the Mission Board); a campaign is the played instance of that story on a table. A rating is a rating: either a story rating or a campaign rating counts as a review.
- **Q7 — Back from the Brink: LOCKED.** 3 death-save successes after at least 1 failure.
- **Q8 — Boss definition: LOCKED.** DM-flagged `combatants.is_boss` checkbox.
- **Q9 — Launch scope: LOCKED.** Waves, whichever is easiest: wave 1 first (15 designed, 14 active, 1 deferred — stated once, sixteenth hold review, 2026-12-07: the summary said "15", the Files note said "14/7", and the registry check is 22 total definitions and 14 active; the one count is 15 designed = 14 active + 1 deferred (`a_story_worth_playing`), with 7 in Wave 2, so the registry holds 15 + 7 = 22 definitions, 14 active), then wave 2 (7 combat / rolls ones).
- **Q1 — Treasure Hunter: LOCKED (Nathan, 2026-12-06).** Current gold on hand only (not lifetime earned, not a single gain), tiered every 500 GP: 500, 1000, 1500, … The tier is the highest multiple of 500 the player's richest character currently holds. Awards are permanent once earned — spending the gold afterwards does not take the badge away.

## The problem

Today only 7 of 29 achievements are awarded, by one big function,
`check_achievements()` in `migrations/profile-friends.sql`. It is a
state scan: every call re-counts campaigns, friends, and completions
for the caller, then inserts tier rows into `user_achievements`. That
works for "how many campaigns have I completed?" but it cannot answer
the other 22, because most of them are *moments*, not totals:

- A natural 20 happened in a roll that is already gone.
- A spell was cast, a quest finished, a boss fell, a party member was
  healed from 0 HP, a combat ended flawlessly, one person was left
  standing, someone survived death saves.
- A story was published, rated five stars, or started by someone else.

Once the moment passes with no record, it cannot be reconstructed.
That is why the 22 badges exist as art and app definitions
(`ACHIEVEMENT_DEFS` in `app.js`, images in `assets/achievements/`)
but never appear: there is no tracking underneath them.

## The goal (Nathan, 2026-12-06)

Build the tracker so **adding a new achievement later is data, not
code**: add one row to a definitions table, emit (or reuse) one event
type, and the badge works. No new `if key = ...` branch per badge, no
new hand-written counting function per badge.

## Review fixes (Perplexity hold review, 2026-12-06)

The wave 1 draft was held, not rejected. All fixes below are in
`migrations/achievement-tracker-wave1-chunk1.sql` and
`migrations/achievement-backfill-wave1.sql`; nothing was run or
deployed.

1. **Canonical event keys.** One key per real occurrence, the same
   key in live triggers and backfill (`quest-done:<quest>:<user>`,
   `character:<id>`, …). The old `bf:` backfill prefix is gone —
   it let the same quest count twice (once live, once backfilled).
   Provenance is the `origin` column (`live` / `backfill`), not
   the key. A backfill snapshot (current gold/level) is a different
   occurrence from a live gain, so it gets its own key
   (`gold-snapshot:<id>`).
2. **Snapshot at the action.** `both_sides_of_the_screen`,
   `table_regular`, and `the_story_continues` now read facts
   captured in the event payload at the moment they happened —
   completion role (from `campaign_members.role`), member count at
   completion, predecessor campaign + both rosters — never mutable
   current membership. The predecessor roster is captured at
   COMPLETION into `campaign_completion_snapshots` (second hold
   review, 2026-12-06) and read from there at story start, so
   members leaving or joining between a completion and the next
   start cannot rewrite it. `the_story_continues` counts
   people at the table, DM included (a player + DM duo must be
   able to earn it). `table_regular` has the promised ≥ 2-member
   gate (member_count ≥ 2 per completed campaign).
3. **First qualifying five-star.** `rating_received` is emitted
   only when a rating is 5, on insert and on a 4 → 5 upgrade
   (key `rating-story-5:<story>:<rater>`). Played / non-author
   enforcement lives at the write path (`rate_story` RPC +
   `can_rate_story`), inherited by the trigger. A rating later
   lowered 5 → 4 does not retract the award.
4. **Gold snapshots and eligibility.** Backfill gold/level are
   snapshots dated at backfill time, not gains from zero dated to
   the last sheet edit. A character that becomes eligible (undismissed,
   or moved off an `npc_*` slot) while already holding 500+ GP
   emits a gold event. Starting gold counts — it is gold on hand.
   Sixth hold review (2026-12-06): the stats trigger is a single
   gold decision, so one update that both restores eligibility and
   increases gold emits ONE event, and the npc-slot exit branch
   applies the same final-row eligibility check as the others.
   `earned_at` on `user_achievements` is the award time (when the
   tracker learned of it), never the historical event time.
5. **Recheck is not a recovery path — and there is no reconcile.**
   `recheck_achievements()` only re-evaluates recent events (bounded,
   1–30 days) and cannot recover an event a disabled trigger never
   recorded. There is NO `reconcile_achievements()` any more: the
   second hold review (2026-12-06) had it deleted outright, because
   deriving awards from current source tables credited quests to
   members who joined later, roles and member counts as they stand
   now, and invites with no membership proof. A missing historical
   event stays missing unless authoritative evidence reconstructs
   it (that is the backfill's job, with its provable-only rules).
   The only current-state derivations the tracker allows are the
   explicitly approved ones, and they run at event/backfill time,
   never in a reconcile scan: treasure_hunter (the rule IS current
   gold on hand — but only as RECORDED in the gold event's payload,
   `gold_to` at the moment the balance changed; the evaluator never
   re-reads live balances, so recheck is strictly event-only —
   third hold review, 2026-12-06), seasoned_adventurer tiers (current level >= tier
   proves the threshold holds now), first_character (a character
   row proves creation), character_for_every_occasion (current
   classes prove creation), new_tables_new_friends (a
   party_members row proves joining), published_storyteller /
   first_review / five_star_story (a shared-story / rating row
   proves the act). NOT approved from current state: questing (no
   completion time on quests), welcoming_table (an accepted row
   does not prove the membership was created), both_sides /
   table_regular (current role / count are not the role / count at
   completion), the_story_continues (needs start sequence and
   rosters at two moments). Concurrent events for one user are
   serialized with a per-user advisory lock, so two simultaneous
   completions cannot both miss a tier. Locks across a transaction
   are taken in ascending `user_id` order, including the two
   recipients of a story rating (rater + author, third hold review,
   2026-12-06) and the joiner + inviter pair of an invite
   `respond_campaign_invite` takes up
   front in sorted order (fourth hold review, 2026-12-06 — the
   triggers alone fire joiner-then-inviter, which is unsorted
   when joiner > inviter); the story_started trigger's `first_started_at`
   UPDATE takes a row lock on the newly active campaign (one row,
   after that campaign's own party row lock). (Eighth hold review,
   2026-12-06: it is NOT the tracker's only source-row lock any
   more — the start RPCs lock the party row, the old campaign row,
   and the new campaign row, and the quest trigger locks its
   campaign row, all before any emitter fires.) Sixth hold review
   (2026-12-06): per-emitter sorting is not enough for a
   transaction that runs two emitters (end-and-switch), so every
   multi-recipient emitter now takes the transaction-scoped
   emitter lock first, via `achievement_lock_recipients()`,
   which locks the emitter's full recipient list, sorted, before
   recording anything; see "Sixth hold review fixes" item 1.
   Seventh hold review (2026-12-06): the emitter lock alone is
   still not a transaction-wide order — completion could lock
   recipients before activation discovered its own, and the
   `first_started_at` UPDATE ran after the completion emitter.
   The start RPCs (`create_party_campaign` /
   `set_party_active_campaign`, chunk-1 §5c/§5d) now pre-lock
   the whole chain BEFORE the first emitter: party row, old
   campaign row, new campaign row, emitter lock, recipients
   ascending. See "Seventh hold review fixes" item 1. Eighth hold
   review (2026-12-06): the pre-lock is TWO PHASES — phase R
   (source rows only) and phase E (emitter lock + recipients) —
   because create's new row does not exist when the transaction
   starts: phase R locks the old row, the INSERT creates and locks
   the new row, phase E follows, and only then does the old
   campaign's completed_at UPDATE fire the completion emitter.
   `set_party_active_campaign` verifies the destination belongs
   to the locked party BEFORE locking it (check, lock, re-check
   under lock). The quest trigger locks its party row, then its
   campaign row, FOR NO KEY UPDATE before taking any achievement
   lock — see "Ninth hold review fixes" item 1 for why NO KEY
   UPDATE and not FOR UPDATE. FOREIGN-KEY LOCKS ARE ROW LOCKS
   TOO (ninth hold review, 2026-12-06): every INSERT into
   `achievement_events`, `campaign_completion_snapshots`, or
   `achievement_story_activations` that references a party or a
   campaign takes a KEY SHARE lock on that referenced row, and
   KEY SHARE conflicts with SELECT ... FOR UPDATE — which the
   story-switch RPCs hold on the party row. A chain that only
   locked the campaign row could still deadlock: its snapshot /
   event INSERTs need a KEY SHARE on the party while the switch
   waits on the campaign row. The chain helper
   `achievement_pre_lock_campaign_chain()` locks party, then
   campaign, FOR NO KEY UPDATE before the first advisory lock:
   NO KEY UPDATE conflicts with the switch's FOR UPDATE (so
   order is established — whoever holds a row lock first, the
   other waits before taking any advisory lock) and is
   compatible with KEY SHARE (so the FK inserts the chain
   itself makes never wait on a lock the chain holds). The
   recorder takes no row locks centrally — in multi-recipient
   emitters it is called after `lock_recipients()`, so a
   recorder-side row lock would come after the advisory locks.
   See "Eighth hold review fixes" item 1 for the two-phase
   pre-lock, and "Ninth hold review fixes" item 1 for the FK
   rule.
6. **Evaluator validation.** Definitions are validated at migration
   time (`validate_achievement_definitions()`): rule-specific
   fields, positive ascending tier steps, tier_step/tier_cap
   sanity. A malformed definition cannot abort a gameplay write.
   The unused `scope` column was removed. A row trigger validates
   the NEW row on later edits (third hold review, 2026-12-06 —
   the old trigger validated the stored registry, which never
   contained the row being written).
7. **Clone must be refreshed.** The clone is a pre-Phase-B snapshot
   (2026-12-05 ~18:34 PT). It must be re-copied from production
   before testing — it cannot prove Phase B RPCs, guards, trigger
   ordering, or API permissions. Probes use disposable fixtures
   (fresh scratch user/party/campaign/quest), never existing
   players or quests, and run through real signed-in sessions.
8. **Decided, not deferred.** An undone spell cast still counts
   (the cast happened; undo restores the slot). A quest
   re-completed after reopening credits the members present at
   re-completion, and never double-counts the same user + quest.
   Joining a table counts as playing at it for
   `new_tables_new_friends` (membership is the table-model proxy).
   `the_story_continues` is NOT backfilled — surviving data cannot
   prove start sequence or rosters.

## Second hold review fixes (Perplexity, 2026-12-06 ~11:23 PT)

The wave 1 draft was held a second time. All fixes below are in
`migrations/achievement-tracker-wave1-chunk1.sql`,
`migrations/achievement-backfill-wave1.sql`, and
`achievement-tracker-wave1-app-diff.md`; nothing was run or deployed.

1. **No reconcile.** `reconcile_achievements()` deleted outright
   (function, grants, post-check assert, app calls). The app's only
   safety net is event-replay-only `recheck_achievements()`. The
   approved current-state rules are listed in Review fixes §5 and
   in the chunk-1 header; every other derivation from current state
   is gone.
2. **Scorecard refresh is conditional and non-recursive.** The app
   re-fetches the scorecard at most once per profile load, only
   when `recheck_achievements()` actually returned a new award,
   through a scorecard-only fetch that does NOT re-run
   `check_achievements()` (the old snippet called a
   `loadProfileScorecard()` that does not exist in `app.js` — only
   `loadProfileRecord()` does, and it re-runs the check). Returned
   RPC errors and thrown exceptions are handled separately; a
   recheck award is honoured even if a later step fails. Campaign
   events run the check + recheck with no refresh (no scorecard is
   visible there). See the app-diff §1b.
3. **Story Continues is genuine-start-only, snapshot-rostered.**
   A switch back to a campaign that already started at its table is
   a resume (`campaigns.first_started_at` is set) and emits no
   `story_started` event at all, even with overlap ≥ 2. The
   predecessor is the campaign active immediately before the switch
   (`old.active_campaign_id`), not the latest completed campaign at
   the party. Its roster + roles come from a
   `campaign_completion_snapshots` row written at completion time,
   never from live `campaign_members`. Overlap counts people at the
   table, DM included (≥ 2). Welcoming Table awards only when the
   invite acceptance created the membership — the live trigger
   requires the joiner's `party_members` row, and the backfill
   enforces the same proof. No completion snapshots are backfilled.
4. **Concurrency: sorted lock order.** Every multi-recipient emitter
   loops recipients in ascending `user_id` order, so concurrent
   emitters take the same users' advisory locks in the same order.
   Quest completion nests campaign completion in one transaction,
   re-locking the same members in the same order (advisory xact
   locks are re-entrant within a transaction). The old "triggers
   take no locks" claim is withdrawn: `record_achievement_event()`
   takes a per-user advisory lock for every recipient. Tests assert
   correct events/tiers immediately after commit, BEFORE any
   recheck runs. The "disable the trigger, then recover" test is
   deleted — it tested a recovery path that no longer exists.
5. **Backfill: provable history only.** Removed: credit for old
   quests to current members (`quest_done` backfill deleted —
   quests have no completion time) and credit from current roles /
   member counts for completions (`campaign_completed` backfill
   deleted — `campaign_members.role` is updated by DM handoff
   paths). Invite backfill requires the joiner's membership row;
   story-copy backfill requires a non-null campaign with at least
   one campaign member (prod has a copy with `campaign_id` NULL).
   SUPERSEDED by the sixth hold review, 2026-12-06: the
   `story_started` backfill section is DELETED entirely — no copy
   row can prove the initiating account, so no copy gate, however
   strong, makes a copy a candidate. The seventh hold review,
   2026-12-06, then deferred the badge outright.
   One frozen candidate set (`achievement_backfill_candidates`)
   serves preview, write, and rerun; Part 1 reports actual
   committed inserts and new awards per section into
   `achievement_backfill_runs`; player expectations in Part 2 are
   snapshot checks only. Treasure Hunter wording, the 10,000 GP
   cap, and the boundary probes stay (499/500/1200/10000/10500 +
   spending, two characters at 300 each, a funded character
   becoming eligible, repeated balance transitions); backfill gold
   comes from the reviewed balance snapshot.
6. **Smaller fixes.** Clone fixtures: vault character, then seat an
   eligible character before the cantrip/spell test (Phase B spell
   RPCs require seated characters). Companions are recruited via
   the supported DM path (`recruitNpc` → `create_character_at_table`),
   not a browser vault insert with `user_id` NULL. First-badge
   assertions use a fresh scratch user. Duplicate-identity tests:
   two casts = two events, one award; re-complete a quest with an
   unchanged roster = no new event; re-complete after adding a
   member = exactly the new member's event. RLS/evaluator tests:
   anonymous SELECT expects permission denial (42501), not zero
   rows; authenticated cross-user reads are denied (0 rows by
   policy); denied source/award writes; effective EXECUTE is
   checked on every overload of the recorder (defaults make
   shorter calls work too). The validator rejects threshold-only
   definitions (a bare threshold can never award) and any
   definition the evaluator cannot run; a row trigger re-validates
   the registry on later edits, and the evaluator has a runtime
   guard (safe integer reads, text boolean compare, per-definition
   exception guard) so a malformed payload can never abort a
   gameplay write. (Third hold review, 2026-12-06: the row trigger
   validates the NEW row, not the stored registry — the old version
   never saw the row being written.)

## Third hold review fixes (Perplexity, 2026-12-06 ~11:39 PT)

The wave 1 draft was held a third time. All fixes below are in
`migrations/achievement-tracker-wave1-chunk1.sql`,
`migrations/achievement-backfill-wave1.sql`, and
`achievement-tracker-wave1-app-diff.md`; nothing was run or deployed.

1. **Section 6 compile blocker.** The §6 post-check DO block now
   declares `v_fn record` explicitly (matching the §4 revoke loop),
   so the privilege loop's variable is declared in the block that
   uses it.
2. **Registry trigger validates NEW.** `validate_achievement_definition_row(p_def)`
   validates one row; the BEFORE trigger calls it with NEW. The old
   trigger validated the stored registry, which never contained the
   row being written (INSERT) or held the OLD row (UPDATE) — so a
   malformed NEW row sailed through.
3. **Recheck is strictly event-only.** The evaluator's threshold
   branch reads the value from the event payload only (`gold_to`
   for Treasure Hunter) — the live `max(characters.gold)` read is
   gone, and `value_source 'max_gold_on_hand'` is retired (the
   validator and the post-check both reject it). A balance that
   reached 500 GP with no gold event earns nothing, on insert or
   on recheck. Every other rule already read only the event log /
   the event payload.
4. **Ambiguous pre-launch activations are ineligible for Story
   Continues.** A new `achievement_tracker_launch` row marks the
   launch moment. A campaign created before launch with
   `first_started_at` still NULL (§7 found no evidence for it) may
   already have started pre-launch; its first post-launch
   activation is recorded but with NO predecessor, so
   `the_story_continues` cannot fire from it. Only a post-launch
   campaign, whose first activation the trigger witnesses, gets a
   predecessor. A missing launch marker fails closed (ambiguous).
   (A Story Worth Playing used to be ineligible here too — fourth
   hold review, 2026-12-06 — but it is now DEFERRED outright by
   the seventh hold review, 2026-12-06, and earns from no
   activation at all; see "Seventh hold review fixes" item 2.)
5. **Welcoming Table needs acceptance-created membership.** Live:
   the invite trigger now requires `campaign_invites.membership_created`
   IS TRUE — the flag `respond_campaign_invite` sets from the
   party_members INSERT's actual row count (fourth hold review,
   2026-12-06; the third hold review's `joined_at >= responded_at`
   timestamp check is retired — a timestamp is not proof of an
   insert). `respond_campaign_invite` inserts the membership with
   ON CONFLICT DO NOTHING and records whether it inserted a row;
   an acceptance that inserted nothing (already a member, joined
   by code first, no party) earns nothing. The backfill requires
   the same flag and omits invites without it (pre-flag historical
   invites have NULL and are unprovable).
6. **Whole-transaction sorted advisory locks.** The story-rating
   trigger emits for two users (rater + author) and orders the pair
   by `user_id`, so concurrent reciprocal ratings take the same two
   locks in the same order. The lock order is now stated for the
   whole transaction, not per emitter. The fourth hold review
   (2026-12-06) fixed the remaining unsorted pair: an invite
   acceptance fires the table_joined trigger (joiner) before the
   invite_accepted trigger (inviter), so `respond_campaign_invite`
   now takes both advisory locks up front, in ascending `user_id`
   order. Corrected: the
   `first_started_at` UPDATE in the story_started trigger DOES take
   a row lock on the newly active campaign — the tracker's only
   source-row lock, a single row that always follows that
   campaign's own party row lock, so it cannot deadlock.
7. **Backfill hardening.** Staging tables are operator-only (RLS
   with no policies + all grants revoked). The freeze seals even
   when it finds zero candidates (`achievement_backfill_freeze`
   seal row). The freeze runs in one REPEATABLE READ transaction,
   so every section reads the same source snapshot. Part 1 counts
   inserted events from `record_achievement_event`'s own return
   (`{"inserted": bool, "awards": [...]}`), not from before/after
   key probes. Story copies need stronger evidence: the copy's
   campaign must have `first_started_at` set (activated) AND the
   starter must be a campaign member of it — a copy + a current
   member does not prove a qualifying start. Verified on prod
   2026-12-06: the only non-null copy is Rick starting his own
   story, so `a_story_worth_playing` earns NOBODY from backfill.
   SUPERSEDED by the sixth hold review, 2026-12-06: the
   `story_started` backfill section is DELETED entirely — no copy
   gate, however strong, can prove the initiating account, so the
   stronger-evidence rule is moot. The badge is deferred outright
   by the seventh hold review, 2026-12-06.
8. **App: stale-profile guard, render-first, true fire-and-forget.**
   `loadProfileRecord` takes a request-generation token (bumped per
   load) and a target check: a stale render or error placeholder
   never lands on a profile the user has navigated away from. The
   scorecard renders FIRST, before `check_achievements` /
   `recheck_achievements` run — recovery never blocks the initial
   render. `noteAchievements` is truly fire-and-forget (no awaits
   inside; call-site `await`s resolve at once). The conditional
   refetch runs only for the caller's OWN profile and only when
   recheck actually returned a new award.
9. **Clone tests extended.** Negative invite test (join-by-code
   after invite, then accept = no award); resume negatives (switch
   back to a saved campaign from a completed predecessor with
   overlap ≥ 2 = no award; pre-launch saved campaign with no
   evidence = no award, predecessor null); concurrency with
   overlapping recipients + reciprocal ratings, asserted before
   recheck; idempotency probes corrected (two casts = two events /
   one award; gold 100→500→100→500 explicit; a character created
   at level 5+ emits a gold event but no starting-level event —
   SUPERSEDED by the fourth hold review, 2026-12-06, Decision 10:
   creation at level 5+ DOES qualify, and the creation trigger
   now emits the starting-level event).

## Fourth hold review fixes (Perplexity, 2026-12-06 ~11:54 PT)

The wave 1 draft was held a fourth time. All fixes below are in
`migrations/achievement-tracker-wave1-chunk1.sql`,
`migrations/achievement-backfill-wave1.sql`, and
`achievement-tracker-wave1-app-diff.md`; nothing was run or deployed.

1. **Session-boundary generation guard.** `refreshProfileScorecard`
   now takes the captured AUTH GENERATION as well as the
   generation, and checks it INSIDE the helper, after every await,
   BEFORE any DOM write or `scorecardData` assignment — a load
   started as A can never paint after B signs in, even if the
   generation was never bumped. The caller-side check after
   `await` was too late: the helper itself wrote first.
   `signOut()` bumps the generation as a belt (the reload kills
   in-flight loads anyway); the auth-generation check is the
   load-bearing guard, because sign-in paths replace `currentUser`
   without a reload. Clone test: a delayed-response test that
   switches accounts while keeping the same target profile open.
   SUPERSEDED IN PART by the fifth hold review, 2026-12-06: the
   fourth hold passed `currentUser.id` as the "session id" — an
   account id, not a session. The fifth hold replaces it with a
   real auth generation (`authGen`, bumped by the single
   `onAuthStateChange` listener on session-replacing events), so
   a replacement session for the SAME account also invalidates a
   pending load; see "Fifth hold review fixes" below.
2. **Event evidence, tightened.** (a) Live gold emitters are
   eligibility-gated: no gold event fires for a dismissed
   character — not at creation (gold ≥ 500 branch), not on a
   gold increase while dismissed. The awardable event is the
   eligibility event on un-dismissal. (b) Welcoming Table now
   uses the actual membership INSERT result, not timestamp
   equality: `respond_campaign_invite` (chunk-1 §5b — a verbatim
   copy of `profile-friends.sql`'s function plus the flag and
   the lock lines, with a re-diff warning and a §6 post-check
   asserting the live body sets it) captures the party_members
   INSERT's row count with GET DIAGNOSTICS into
   `campaign_invites.membership_created`, and the invite trigger
   reads that flag. A timestamp can be equal by coincidence or
   by a manual write; the row count is the insert result. The
   backfill requires the flag too, so pre-flag historical
   invites are omitted as unprovable. (c) The launch marker now
   also gates A Story Worth Playing: an ambiguous pre-launch
   activation carries no author_id and earns the author nothing,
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
   `campaign_invites` (a single `FOR ALL USING (true)` row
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
   candidate count, and the rerun inserted zero AND awarded
   zero everywhere — updated by the fifteenth hold review
   (2026-12-07); the fourteenth-hold form never read
   new_awards and did not check the seal pin, the rerun
   ordering, or the audit. A rerun that inserted or awarded
   anything was a recovery run and must be reported as one,
   with the failed run it recovered from — not as the
   idempotency rerun. Part 2's DO block verifies the seal
   only; the verifier is called in the same snapshot as the
   report.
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

## Fifteenth hold review fixes (Perplexity, 2026-12-07 ~15:19 PT)

1. **Part 1c audit reports through a committed row, not a
   raise.** The fourteenth-hold `audit_live_events_strict()`
   inserted a 'failed' row and then raised — the raise rolled
   back the row and every award repair the call had made, so
   a probe expecting both a raised error and a persisted
   'failed' row could never pass, and a passing repair was
   lost with the failure. Decided: failures are reported
   through the COMMITTED audit row (status 'failed', with the
   first_failure text) and the returned failures count; the
   function does not raise on a failed event. Part 2 requires
   the LATEST audit row for the seal hash to be 'passed' —
   an older pass does not survive a failed repeat audit — and
   the report prints that audit's identity, scope, evaluated
   count, and repair count. The audit walks live events in
   recipient order (`user_id, created_at, id`), the same lock
   order live emitters use.
2. **Acceptance is a three-argument named-run check.**
   `verify_backfill_acceptance(first_run, rerun, audit_id)`
   raises unless both runs are 'complete' and pinned to the
   CURRENT seal, the rerun started after the first run
   completed, each run has EXACTLY the eight expected
   sections (no extras, independently re-established, not
   inherited from finish_), per-section inserted+skipped
   equals the sealed candidate count, and the rerun inserted
   ZERO and awarded ZERO in every section. The negative case
   — zero inserts but a nonzero award count — is now a
   rejection; the fourteenth-hold verifier never read
   new_awards. The named audit must be 'passed' AND the
   latest audit row for the seal. Part 2 calls the verifier
   in the same REPEATABLE READ snapshot as the report, so
   acceptance and reporting cannot disagree.
3. **Writer pause covers Part 1c.** The audit writes awards,
   so it is an award-writing path too. The pause/drain stays
   in force through the audit; the gate covers every
   award-writing path, not just source-table mutations. The
   audit is a point-in-time check of live-origin events, not
   proof about future events or skipped keys of other
   origins. The `pg_stat_activity` query is a drain check,
   not a way to prevent new writers.
4. **Audit log is operator-only.** The submitted
   `achievement_live_audit_log` DDL had no RLS and no
   browser-role revocation, while a 'passed' row authorizes
   Part 2 to report and first_failure can expose internal
   diagnostics. The DDL now enables RLS, revokes all from
   public/anon/authenticated, and a DO assert verifies
   effective access for both anon and authenticated before
   the gate is trusted.
5. **§6 lock asserts tightened.** The spell-RPC check could
   pass with the party-lock text absent (`position()` returns
   0, and 0 is not greater than the campaign-lock position).
   The completion-trigger check claimed both orderings but
   its predicate only checked the snapshot anchor. Both are
   fixed, and every anchor is required to exist. The
   capture-and-diff gate stays: substring checks do not prove
   executable control flow or downstream lock order.
6. **Test-plan fixes.** Step 0b's expected diff for
   `set_campaign_complete` lists the
   `coalesce(completed_at, now())` preservation as an
   expected delta when the captured body re-stamps it.
   Same-party races force EACH ordering separately; the
   stat-update probe asserts the event's campaign against
   the campaign at stat-write time; the manual probe captures
   the winner's `completed_at` before releasing the loser.
   The stale sentence treating a lock timeout as an
   undetected deadlock is removed. Step 4's last `.catch()`
   requirement is replaced by the §6k1 thenable-consumption
   and independent-dispatch check. The audit repair case
   uses a fault in a valid, qualifying definition that fails
   during live evaluation, removed without removing the
   definition. Recovery runs are not idempotency reruns, and
   inserted counts alone need not equal sealed counts when
   some candidates already had recorded keys.

## Sixteenth hold review fixes (Perplexity, 2026-12-07 ~15:35 PT)

Verdict: Hold; no production approval. No new evidence-honesty
defects in the backfill's acceptance path; the app diff closes
the session race from the earlier review. Three blockers below,
plus smaller fixes. The reviewer read File 3 Part 1 close,
Part 1c, acceptance and Part 2 in full, and all of File 4; for
File 1, File 2, and File 3 Parts 0–1 builders it had only the
earlier summary and what File 4 says — it did NOT re-verify the
dismissed-gold fix, the `membership_created` write or
`v_def_new` accumulation, the two-phase pre-lock, or the level
and gold candidate filters in the raw SQL. This pass answers
that offer: the excerpts it asked for (chunk-1 §5–§6 and
backfill Parts 0a–1) are prepared as separate paste-ready files
in `achievement-review-chunks/` (extra-chunk1-s5-s6.md,
extra-backfill-p0-p1.md — NOT counted in the four-file prompt),
so the next reviewer can re-check them in full.

1. **Audit scope is now provable, not just point-in-time.**
   The audit was bound only to the seal hash; acceptance never
   required it to postdate the first run, nothing compared its
   scope to the live events at Part 2 time, and the pause left
   no record — a lapse would pass every check. Fix, all in the
   backfill file: `audit_live_events_strict()` now stores the
   live-event scope it covered on the audit row
   (`live_event_count`, plus the (created_at, id) maximum of
   the live events it saw); `verify_backfill_acceptance()`
   requires `audited_at > first run completed_at`, requires
   the live count and max to still equal the audited values
   (checked inside Part 2's REPEATABLE READ snapshot, and
   re-checked in Part 2's DO block against the LATEST audit
   row), and requires a writer-pause attestation row
   (`achievement_writer_pause_attestation`, operator-only like
   the other staging tables) covering [first run started_at,
   audit audited_at]. Part 2's report prints the audit scope
   next to the live counts now, and the attestation row. The
   pause is a HARD GATE in the report, not a note.
2. **Probe 11 forced orderings can actually run.** PostgREST
   commits every RPC as one statement, so "start the winner,
   let it take the party lock, start the loser, commit the
   winner" could not be run as written — and Probe 11 is the
   only evidence for the lock-order claims. Fix: the ONE
   permitted exception to the no-privileged-SQL rule — forced
   orderings run in a direct SQL session with `set role
   authenticated` and `request.jwt.claims` set to the scratch
   user, calling the same RPC bodies under the same role (the
   transport is psql, the code path is unchanged), with the
   commit order recorded in each run. Every other probe still
   goes through real sessions.
3. **Account-switch clear is no longer fragile, and dropped
   loads are retried.** `initAuthGenListener` compared the new
   user to `currentUser.id`, but the listener and the app's own
   sign-in code both write `currentUser` — if the app assigned
   first, the clear never ran. It now compares against
   `goodScorecardUser`, which only the render path writes.
   `refreshProfileScorecard()` now returns a boolean (false =
   dropped as stale); `loadProfileRecord()` retries the INITIAL
   load ONCE when the account is unchanged (a TOKEN_REFRESHED
   / SIGNED_IN re-fire no longer leaves a blank scorecard with
   nothing to reload it). And after a console sign-in as B, the
   listener triggers a fresh load when the profile panel is
   open — `showProfilePanel()` only runs on navigation, so
   nothing used to load B's profile at all. Step 4 asserts the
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
   for the deferred badge is removed everywhere — the badge
   earns from NO activation in wave 1.

## Sixth hold review fixes (Perplexity, 2026-12-06 ~12:24 PT)

The wave 1 draft was held a sixth time. All fixes below are in
`migrations/achievement-tracker-wave1-chunk1.sql`,
`migrations/achievement-backfill-wave1.sql`,
`achievement-tracker-wave1-app-diff.md`, and this doc; nothing
was run or deployed.

1. **Transaction-wide recipient lock order.** Per-emitter sorting
   was not enough: the end-and-switch transaction runs TWO
   emitters (completion, then activation) in one RPC
   (`create_party_campaign` / `set_party_active_campaign` with
   `p_old_action = 'end'`), and the second emitter's recipients
   are not known when the first locks. Fix: a single
   transaction-scoped emitter lock (`achievement:emitter`).
   Every multi-recipient emitter takes it FIRST, before its first
   per-user lock, via `achievement_lock_recipients()`, which
   takes the emitter lock and then the emitter's FULL recipient
   list, sorted, before recording anything. Two multi-recipient
   transactions serialize on it; single-recipient emitters never
   take it. The backfill runs each section in its OWN transaction
   and takes the emitter lock per section -- and still requires
   the operator to pause writers and drain in-flight transactions
   before Part 1; if pause/drain cannot be established, the
   backfill does not run concurrently with live play.
2. **A Story Worth Playing needs a server-recorded association.**
   The author award is now awarded ONLY from
   `achievement_story_activations`, one row per campaign written
   by the activation trigger: source story + campaign +
   INITIATING account (`auth.uid()` at activation time, never
   `campaigns.owner_id`, never the catalog `starter_id`). The
   source is resolved deterministically -- exactly one copy row
   may point at the campaign; zero means no board start, more
   than one means ambiguous and no author event fires, never an
   unordered LIMIT 1 pick. The backfill's `story_started`
   section is DELETED: no copy row can prove the initiating
   account, so the badge earns NOTHING in wave 1 — it is
   DEFERRED outright (seventh hold review, 2026-12-06: no author
   event is emitted from any activation, live or backfilled).
   `the_story_continues` stays separate and roster-based; roster
   events carry `author_id` NULL and can never earn the author
   badge. SUPERSEDED by the seventh hold review, 2026-12-06: the
   badge is DEFERRED outright — no author event is emitted from
   any activation, live or otherwise.
   `achievement_story_activations` is now an AUDIT row only; the
   association it records is kept for the day the badge returns
   with a start-flow binding.
3. **Dismissed-character gold is one event per update.** The
   stats trigger is a single gold decision: final-row eligibility
   (owned, not `npc_*`, not dismissed after the update) is
   computed once, and at most ONE `gold_gained` event fires -- the
   eligibility event when eligibility was restored (carrying the
   old balance as `gold_from` and the new balance as `gold_to`,
   so an increase in the same update is inside it), otherwise
   the gain event when gold increased while eligible. The
   npc-slot exit branch now applies the same final-row check as
   creation and increases: leaving an `npc_*` slot while still
   dismissed earns nothing.
4. **Backfill audit: sealed contents, one run id, per-run report.**
   The freeze seal now stores `candidates_hash` (a deterministic
   hash of the whole frozen candidate set) and `candidate_count`;
   Part 1 and Part 2 refuse to proceed when the candidate table
   no longer hashes to the sealed value. Part 1 is one RUN:
   `begin_backfill_run()` opens it (one `run_id`, status
   `running`), every section row carries that `run_id`, and
   `finish_backfill_run()` closes it (`complete` only when every
   section has a row, otherwise `failed`). Part 2 reports each
   section UNDER ITS RUN ID, and the rerun criterion (0 inserted,
   0 new awards) is judged per `run_id`. The operator report
   reads the freeze timestamp from the SEAL row (an empty freeze
   still reports when it froze); live skip diagnostics are
   labelled as live reads at report time and are never compared
   against frozen counts; the cumulative-totals query is deleted
   -- live awards are never derived by subtracting section totals
   from cumulative badge totals.
5. **Invite flag write boundary.** The migration post-check no
   longer settles for a column-name match: it asserts the exact
   writes (`membership_created = (v_party_inserted > 0)` on
   accept, `= false` on decline, `GET DIAGNOSTICS` after the
   party_members INSERT), that exactly two functions mention the
   flag at all (`respond_campaign_invite`, the invite trigger),
   that `send_campaign_invite` never sets it, and that no
   INSERT / UPDATE / DELETE policy exists on `campaign_invites`
   (a table grant is not the effective privilege under RLS -- the
   behavioural probe, a signed-in session actually attempting
   the write and being denied, is in the clone plan). A CHECK
   constraint backstops it in the database: `membership_created`
   may be TRUE only on an accepted invite, and must be NULL
   while the invite is pending, so a stale TRUE can never sit
   on a pending row and be carried into a later acceptance.
   The section 5b copy was re-diffed against the deployed
   `respond_campaign_invite` in `profile-friends.sql` on
   2026-12-06: the bodies match apart from the three CHANGE
   additions (flag, locks, diagnostics).
6. **Canonical author-award event identity.** The author event's
   key is ALWAYS `story-copy:<source>:<campaign>`, whether the
   author is on the roster or off it. The old on-roster
   roster-keyed event carrying `author_id` is gone: it let the
   copy path emit a second, copy-keyed event for the same author
   + campaign when the copy arrived after the activation.
   Exactly one `story_started` event per (campaign, author) ever
   carries `author_id`; whichever of (copy, activation) runs
   second dedupes on the key. SUPERSEDED by the seventh hold
   review, 2026-12-06: there is NO author event at all in wave 1
   — the `story-copy:` key is retired, the copy trigger is
   removed, and no event per (campaign, author) carries
   `author_id`.
7. **Clone plan: fresh sign-in vs token refresh, both fetches
   delayed, UI after the transition.** The stale-session tests
   now cover same-account fresh sign-in separately from token
   refresh, delay the scorecard response at BOTH the initial
   fetch and the optional refetch, and verify the UI after the
   auth transition: a stale refetch rejection must not clear the
   rendered scorecard, and a stale initial-load rejection must
   not drop the fresh load that follows under the new session.

Open judgment call (sixth hold review, 2026-12-06): pre-locking
the union (predecessor members + new roster + author) inside
`create_party_campaign` / `set_party_active_campaign` before
the end step is the cleaner long-term form of the
transaction-wide lock order -- it would establish the full
recipient order before the first live emitter in those RPCs
instead of relying on the emitter lock. It requires rewriting
both RPCs, so it is NOT done in this chunk; the emitter lock
is what makes their end-and-switch transaction safe for now.
Nathan / reviewer to decide whether the rewrite is wanted.
CLOSED by the seventh hold review, 2026-12-06: both RPCs ARE
rewritten in this chunk (§5c/§5d) with the pre-lock — the
"requires rewriting both RPCs" objection is exactly what
happened. The eighth hold review, 2026-12-06, then split that
pre-lock into two phases (source rows before the new row exists,
emitter lock + recipients after) and moved the INSERT in create
above the completion block; see "Eighth hold review fixes" item 1.

## The 22 unbuilt achievements

From `ACHIEVEMENT_DEFS` in `app.js` (the 7 already awarded are
`campaign_created`, `campaign_completed`, `campaign_dm`,
`campaign_hosted`, `friends`, `played_with_friend`,
`played_full_party_friends`):

| Key | Badge | What should earn it (proposed — see Decisions) |
|---|---|---|
| `first_character` | First Character | Create your first character |
| `seasoned_adventurer` | Seasoned Adventurer | A character reaches level 5 (tiers 10 / 15 / 20) |
| `published_storyteller` | Published Storyteller | Publish a story to the Mission Board |
| `both_sides_of_the_screen` | Both Sides of the Screen | Complete one campaign as a player and one as DM |
| `the_story_continues` | The Story Continues | Finish a story, then start the next story at the same table with the same party |
| `welcoming_table` | Welcoming Table | Someone you invited joins your table |
| `natural_20` | Natural 20 | Roll a natural 20 |
| `first_spell` | First Spell | Cast your first spell (slot, cantrip, or ritual) |
| `questing` | Questing | Complete quests (tiered: 1, then every 5 to 100 — LOCKED) |
| `boss_slayer` | Boss Slayer | Defeat a boss |
| `treasure_hunter` | Treasure Hunter | Hold 500+ GP on one character (tiered every 500 GP — LOCKED) |
| `lifesaver` | Lifesaver | Heal or revive a downed party member |
| `flawless_victory` | Flawless Victory | Win a combat without anyone dropping to 0 HP |
| `first_review` | First Review | Rate a campaign you played |
| `five_star_story` | Five-Star Story | Receive a five-star rating on a story you published |
| `a_story_worth_playing` | A Story Worth Playing | Other people start your published story | **DEFERRED — seventh hold review, 2026-12-06: inactive in wave 1, no author event emitted.** | **DEFERRED — seventh hold review, 2026-12-06: inactive in wave 1, no author event emitted.** |
| `new_tables_new_friends` | New Tables, New Friends | Play at five different tables |
| `table_regular` | Table Regular | Complete 3 stories at the same table (LOCKED) |
| `character_for_every_occasion` | Character for Every Occasion | Create characters from several different classes |
| `natural_1` | It Could Have Gone Better | Roll a natural 1 |
| `back_from_the_brink` | Back from the Brink | Survive death saving throws: 3 successes after at least 1 failure (LOCKED) |
| `last_one_standing` | Last One Standing | Be the only party member still conscious at the end of a fight |

## Design: three pieces

### 1. An event log — `achievement_events` (append-only)

One row per thing that *could* earn an achievement. The log is the
memory; the evaluator reads it. Nothing is ever updated or deleted
in it (corrections are new rows, e.g. an undone character change
emits a compensating event, it does not erase the original).

```sql
create table public.achievement_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  event_type text not null,          -- e.g. 'roll', 'spell_cast'
  campaign_id uuid references public.campaigns(id) on delete set null,
  party_id uuid references public.parties(id) on delete set null,
  character_id uuid references public.characters(id) on delete set null,
  payload jsonb not null default '{}'::jsonb,  -- event facts, see below
  idempotency_key text,              -- one event per real moment
  origin text not null default 'live'
    check (origin in ('live', 'backfill')),
                                        -- provenance, stored separately
                                        -- from the key (review fix 2026-12-06)
  created_at timestamptz not null default now(),
  unique (idempotency_key)           -- where not null
);
```

- `payload` carries the facts the rule needs, nothing more:
  `roll` → `{"die": 20, "natural": 20, "label": "Attack"}`;
  `spell_cast` → `{"spell": "Fireball", "kind": "slot"|"cantrip"|"ritual", "level": 3}`;
  `quest_done` → `{"quest_id": ..., "title": ...}`;
  `combat_ended` → `{"anyone_dropped": false, "survivors": ["Milo"], "boss_defeated": true}`;
  `heal` → `{"target_character_id": ..., "target_was_down": true, "hp_before": 0, "hp_after": 8}`;
  `gold_gained` → `{"amount": 40, "gold_to": 540, "gold_from": 500}` — the
  evaluator reads **current gold on hand** as recorded in the event
  (`gold_to`), not the gain — and never a fresh read of the live
  character balance, so recheck is strictly event-only (third hold
  review, 2026-12-06).
  `death_save` → `{"successes": 3, "failures": 1, "stabilized": true}`.
- RLS: no direct browser writes at all. Only `security definer`
  functions write it (same pattern as `character_changes`: the app
  reads, RPCs write). Reads: own rows only; the scorecard never
  needs to read the log, it reads `user_achievements` as today.
- Indexes: `(user_id, event_type, created_at)`,
  `(user_id, event_type, (payload->>'...'))` only where a rule
  needs it — keep the index list short and add per rule.
- Retention: no expiry in v1. At Quest Table scale (hundreds of
  events per active player per year) this is cheap; revisit if a
  player passes ~100k rows. Old events are still the audit trail
  for "how did I earn this?" so do not delete them to save space.

### 2. A rule registry — `achievement_definitions` (data, not code)

One row per achievement. Adding a badge = one `INSERT` here (+ art
+ one line in the app's `ACHIEVEMENT_DEFS`, which stays the display
list). No migration, no new function.

```sql
create table public.achievement_definitions (
  key text primary key,              -- matches app ACHIEVEMENT_DEFS key
  name text not null,
  image text not null,               -- assets/achievements/<image>.webp
  how text not null,                 -- popup text, matches app def
  rule_type text not null,           -- see rule types below
  event_type text,                   -- which event this rule listens to
  threshold integer,                 -- count / level / gold, per rule
  tier_steps integer[] ,             -- e.g. {1,5,10,...100} or {5,10,15,20}
  active boolean not null default true,
  created_at timestamptz not null default now()
);
```

Rule types — a fixed, small set. Every current and foreseeable badge
fits one of these; a badge that fits none is a design smell, not a
reason to add a one-off branch:

| `rule_type` | Meaning | Example |
|---|---|---|
| `first_event` | First time this event happens for this user | `first_character`, `first_spell`, `natural_20`, `natural_1`, `published_storyteller`, `first_review` |
| `count_events` | Nth event of this type (tiered) | `questing` (quests done), `new_tables_new_friends` is `count_distinct` instead |
| `count_distinct` | N distinct values of a payload field | `new_tables_new_friends` (distinct `party_id`), `character_for_every_occasion` (distinct `class`) |
| `threshold` | A payload value reaches a number | `seasoned_adventurer` (`level >= 5`, tiers 5/10/15/20), `treasure_hunter` (current gold on hand, tiers every 500 GP — LOCKED) |
| `event_flag` | An event arrives with a flag true | `boss_slayer` (`boss_defeated`), `flawless_victory` (`anyone_dropped = false`), `last_one_standing` (`survivors = [me]`), `lifesaver` (`target_was_down`), `back_from_the_brink` (`stabilized`) |
| `state_check` | A state condition, evaluated on a trigger event | `both_sides_of_the_screen` (on `campaign_completed`: have I completed one as player AND one as DM?), `the_story_continues`, `table_regular`, `five_star_story`, `welcoming_table` (plus `a_story_worth_playing`, DEFERRED — seventh hold review, 2026-12-06) |

The evaluator is one generic function, `evaluate_achievements(p_event_id)`:

1. Load the event.
2. Load all `active` definitions whose `event_type` matches it
   (plus `state_check` definitions triggered by that event type).
3. For each, run the matching rule-type query — a count, a distinct
   count, a threshold compare, a flag check — against the event log
   (and, for `state_check`, against the existing tables: campaigns,
   parties, stories, ratings).
4. Insert any newly earned `(user_id, key, tier)` into
   `user_achievements` with `on conflict do nothing`, and return the
   newly earned rows (so the app can toast "Achievement earned!"
   — display only, the badge grid already shows earned badges).

No `if key = 'boss_slayer'` anywhere in the evaluator. The `key`
only appears in the definitions table and in the app's display list.

### 3. Event sources — emit at the point the thing already happens

Events are emitted **server-side, inside the RPC / trigger that
already performs the action** — never by trusting the browser to
report its own achievement. Where the action is a direct table
write today, a trigger emits the event.

| Event | Source (existing code) | Notes |
|---|---|---|
| `character_created` | `create_character_at_table` RPC (Phase B) + vault insert trigger on `characters` | Vault creation counts too; a character is a character. Companion rows (`player` like `npc_*` / no owner) do not emit — companions are not a player's character. |
| `level_changed` | `apply_character_change` RPC, kind `level` | Payload: new level. Fires `seasoned_adventurer` thresholds. |
| `spell_cast` | `spend_spell_slot`, `log_cantrip_cast`, `log_ritual_cast` RPCs | One event per cast; `first_spell` is first of any kind. |
| `roll` | Trigger on `rolls` insert | `rolls` is a direct browser insert today, so only a trigger can see it reliably. Payload needs the natural d20 value: the app must store it (see Decision 5 — the current `result` column may be total-with-modifier). |
| `quest_done` | `set_quest_status` RPC | Only on transition to `Done` (not on every status write, not on reopen). |
| `campaign_completed` | The existing auto-complete path (quest Done → all Done → `completed_at`) | One event per user in the campaign, with `role` (`player` / `dm` / `owner`) in payload — feeds `both_sides_of_the_screen`, `table_regular`, `the_story_continues`. |
| `story_published` | `share_story` RPC | `stories.shared` flips to true. |
| `story_started` | Party activation trigger (start RPCs `create_party_campaign` / `set_party_active_campaign`, chunk-1 §5c/§5d) | Roster events feed `the_story_continues` (snapshot rosters, `author_id` NULL — sixth hold review, 2026-12-06). There is NO author event in wave 1 — `a_story_worth_playing` is DEFERRED (seventh hold review, 2026-12-06): a copy row cannot prove the initiator SELECTED that story, so no author event is emitted from either path, and the copy trigger is removed. The activation row is still recorded in `achievement_story_activations` (source story + campaign + initiating account `auth.uid()`, never the campaign owner) as an audit record for the day the badge returns with a start-flow binding. A copy alone never emits anything; an ambiguous pre-launch activation carries no author_id (fourth hold review, 2026-12-06). |
| `rating_received` | Trigger on `story_ratings` insert/update | Payload: rating value, story author. Only 5-star counts for `five_star_story`. |
| `review_submitted` | Trigger on `campaign_ratings` insert | `first_review`. (Story ratings are a separate table; a story rating is also a review — see Decision 6.) |
| `table_joined` | Join RPC / `party_members` insert trigger | Payload: party id, join method (`invite` / `code` / `board`). Feeds `new_tables_new_friends` and `welcoming_table` (inviter gets the event, not the joiner). |
| `invite_accepted` | `respond_campaign_invite` RPC (accept path) | The inviter is the earner for `welcoming_table`; store `inviter_user_id` in payload. Proof is `campaign_invites.membership_created` (the party_members INSERT's actual row count), never a timestamp comparison (fourth hold review, 2026-12-06). |
| `gold_gained` / `item_gained` | `apply_character_change` RPC, kinds `gold` / `item` | Payload: amount / item rarity if known. Feeds `treasure_hunter` (see Decision 1 — current gold on hand, tiered every 500 GP, LOCKED). |
| `heal` | `apply_character_change` RPC, kind `hp`, positive delta | Only earns when the target was at 0 HP before the heal (payload `target_was_down`). A heal on a healthy ally is not a lifesave. |
| `death_save` | `apply_character_change` / death-save setter | Payload: successes/failures after the change, `stabilized` flag. |
| `combat_ended` | **New** RPC `record_combat_outcome`, called by the app when a battle is cleared/ended | The app already knows the combatants and who dropped; the RPC records one event per surviving player character with `anyone_dropped`, `survivors`, `boss_defeated`. This is the one genuinely new call site. DM-only (or acting DM), one event per combat per campaign — idempotency key `combat:<campaign_id>:<battle_state round/ended_at>` so double-taps and retries cannot farm it. |

**What is deliberately NOT an event:** anything the browser could
fake for free (a button that says "I did it"), and anything with no
server-side record (a roll that was never saved, a combat the app
never ended). If it is not in the log, it did not happen.

## Combat achievements need two small facts the app does not store today

`boss_slayer`, `flawless_victory`, and `last_one_standing` all hang
off the `combat_ended` event, and that event needs to know:

1. **Was there a boss?** `combatants` has no boss flag today.
   Proposal: add `combatants.is_boss boolean default false`, set by
   the DM when adding a combatant (or by the encounter import when
   an encounter names a boss). `boss_defeated` is true when the
   combat ends with every `is_boss` combatant at 0 HP / removed.
   Alternative: infer "boss" from max HP or CR — rejected, it
   would misfire on every big brute.
2. **Did anyone drop?** The app tracks HP live but does not keep a
   per-combat "anyone hit 0 HP" flag. Proposal: the app keeps a
   per-battle flag (set whenever a player character's HP hits 0
   during the battle, cleared on battle start) and sends it in
   `record_combat_outcome`. If the flag is lost (page reload mid
   battle), the combat simply does not award `flawless_victory` —
   fail closed, no free badge. `last_one_standing` needs the
   survivor list at end: characters with HP > 0 when the battle
   ends; exactly one survivor who is the earner.

## Backfill: what history can (and cannot) give us

Backfill runs once, at migration time, by replaying existing tables
into `achievement_events` (with `created_at` = the original row's
time, so `earned_at` ordering stays honest), then running the
evaluator over them. Only events with a trustworthy source row are
backfilled.

| Achievement | Backfillable? | Source |
|---|---|---|
| `first_character`, `character_for_every_occasion` | Yes | `characters` rows (owner, class, created_at). Companions excluded. |
| `seasoned_adventurer` | Yes | Snapshot at backfill time from current `characters.level` (a character now at 7 was once at 5, so tier 5 is earned; tiers above current level are not). Live: a character CREATED at level 5+ emits a starting-level event and earns the tier at creation (fourth hold review, 2026-12-06 — creation at level 5+ DOES qualify). |
| `first_spell` | No — earns from launch day | The cast log (`character_changes` kind `slot` / `cantrip` / `ritual`) proves a cast happened but has no cast-time actor column: it cannot prove who owned the character or whether it was a companion at the time, and the backfill assigned it to the character's CURRENT `user_id` and current player slot. Omitted by the twelfth hold review (2026-12-07); `first_spell` now earns from launch only. Prod has 0 logged casts, so nobody's prod awards change. |
| `questing` | No — earns from launch day | `quests` has no completion time, so current membership cannot prove who was a member when a Done quest completed. Removed by the second hold review (2026-12-06). |
| `published_storyteller` | Yes | `stories` with `shared = true` (`shared_at`). |
| `five_star_story` | Yes | `story_ratings` rating 5, author via story owner. |
| `first_review` | Yes | `campaign_ratings` rows (and `story_ratings` — see Decision 6). |
| `a_story_worth_playing` | No — DEFERRED (seventh hold review, 2026-12-06): inactive in wave 1, no live award either | NOT backfilled at all (sixth hold review, 2026-12-06) and now not awarded live either (seventh hold review, 2026-12-06): no copy row can prove the initiator SELECTED the story, so there is no author event from either path. The `story_started` backfill section stays deleted. Verified on prod: the only non-null copy is Rick starting his own story, so this earns NOBODY from backfill in any case. |
| `new_tables_new_friends` | Yes | `party_members` / `campaign_players` distinct parties per user. |
| `welcoming_table` | Partial | `campaign_invites` with `status = 'accepted'` and an inviter, AND `membership_created` IS TRUE — the flag `respond_campaign_invite` sets from the party_members INSERT's actual row count (fourth hold review, 2026-12-06: a timestamp comparison is not proof of the insert). Invites answered before the flag existed (NULL) are omitted as unprovable. Only invites that went through the invite table (join-code joins have no inviter). PARTY ATTRIBUTION OMITTED (fourteenth hold review, 2026-12-07): the backfill candidate's party_id is NULL — the campaign's party at freeze time is not acceptance-time evidence (`campaign_invites` has no party column; `campaigns.party_id` was changed once by the Phase A backfill and no constraint forbids a privileged change). `welcoming_table` never reads party_id. |
| `both_sides_of_the_screen`, `table_regular` | No — earn from live events only | Both need completion-time facts (role, member count) and the surviving tables hold only CURRENT role / count. `campaign_members.role` is updated by DM handoff paths. Removed by the second hold review (2026-12-06). |
| `the_story_continues` | **No — earns from launch day** | Surviving data cannot prove start sequence or the roster at each start. The backfill writes no generic `story_started` events. An unmarked pre-launch campaign's first post-launch activation is ambiguous too: recorded with no predecessor and no author, so it cannot earn this badge (third hold review, 2026-12-06; author blanked by the fourth, 2026-12-06; `a_story_worth_playing` itself is deferred outright by the seventh, 2026-12-06). |
| `natural_20`, `natural_1` | Partial | `rolls` rows — **only if** the natural die value is recoverable (see Decision 5). Rolls saved as totals cannot be un-mixed from their modifier. |
| `treasure_hunter` | Yes, from live balances | Snapshot at backfill time (created_at = backfill run, payload `snapshot: true`), not a gain from zero dated to the last sheet edit. Current `characters.gold` per user (richest non-companion, non-dismissed character). No one reaches 500 on live data (max: Nathan 414, Angela 19, Rick 15), so backfill awards no Treasure Hunter. |
| `lifesaver`, `back_from_the_brink` | No | No historical record of "was at 0 HP then healed" or death-save sequences survives in a queryable form (`characters` holds current death-save counts, not the moment of stabilizing). These start earning from launch day. |
| `boss_slayer`, `flawless_victory`, `last_one_standing` | No | No boss flag and no per-combat drop record exist historically. Start from launch day. |

Backfill rule: **never award on a guess.** If the source row does
not prove the moment happened, no event is written. A player who
actually did it before launch and gets no badge is annoying; a
player who gets a badge they did not earn breaks trust in every
badge. The backfill report lists per-achievement counts so Nathan
can see exactly what was and was not recovered.

## Keeping the old 7 working

`check_achievements()` stays as the entry point the app already
calls (fire-and-forget after profile loads and campaign events).
Inside, it becomes a thin shim:

1. Run the state-derived rules that need no event (the existing 7
   are all state-derived: counts of campaigns / friends /
   completions). These stay exactly as they are — same anti-farm
   rules (campaign awards need ≥ 2 members; hosted is exempt;
   tiers 1 then every 5 to 100).
2. Call the generic evaluator for the caller's most recent
   unprocessed events (or simply: the evaluator runs on event
   insert, and `recheck_achievements` re-evaluates recent events
   in case an insert-time evaluation was missed). `recheck` is
   event replay only — strictly event-only: even Treasure Hunter
   reads the balance from the event payload (`gold_to`), never the
   live balance (third hold review, 2026-12-06) — and it is NOT a
   recovery path for events that were never recorded, and there is
   no reconcile to fall back on (deleted by the second hold review,
   2026-12-06; see Review fixes §5). A missing event stays missing
   unless authoritative evidence reconstructs it.

Either way, the app does not change its call, the scorecard does
not change its read (`user_achievements` via `get_profile_scorecard`),
and earned-only display is untouched. The 7 existing badges keep
their exact current behaviour; their definitions can move into
`achievement_definitions` as `state_check` rows in a later pass,
but that migration is optional — do not churn working code to
prove a point.

## Anti-farm / trust rules (carried over + new)

- Campaign-based awards keep the ≥ 2 member rule; a solo table
  cannot farm completions, stories, or tables.
- `five_star_story`: the rater must not be the author (already
  enforced by `can_rate_story`) and must have played the story.
- `a_story_worth_playing`: DEFERRED (seventh hold review, 2026-12-06) — the starter-must-not-be-author rule is moot until the badge returns with a start-flow binding.
- `welcoming_table`: the joiner must not be the inviter, and the
  join must be a real join (membership row created).
- `natural_20` / `natural_1`: only rolls saved through the dice
  roller / 3D dice count. A hand-typed roll row inserted directly
  is still a `rolls` row — the trigger cannot tell them apart
  today; if farming becomes a problem, add a `source` column to
  `rolls` (`roller` vs `manual`) and only count `roller` rows.
  Flagged, not built in v1.
- One combat = at most one `combat_ended` event set, enforced by
  the idempotency key. Replaying the same battle (clear, re-add,
  clear again) creates a new battle only if the app starts a new
  battle; a DM clearing the same battle twice does not double-award.
- `flawless_victory` requires at least one enemy combatant and at
  least 2 player characters in the battle — a solo "fight" against
  nothing is not a victory.
- Events are server-written only. The browser can request
  `record_combat_outcome`, but the RPC re-checks DM authority and
  that the combatants actually exist in that campaign.

## Adding a new achievement later (the test)

1. Make the badge art, drop it in `assets/achievements/`.
2. Add one line to `ACHIEVEMENT_DEFS` in `app.js` (display only).
3. `insert into achievement_definitions (...) values (...)` —
   pick a `rule_type`, an `event_type`, a threshold. No code.
4. If the moment has no event yet, add the emission at the one
   place that already performs the action (one RPC or one trigger).
   That is the only code change, and it is the same change any
   logging feature would need.
5. Backfill if the history supports it; if not, it earns from
   launch day and the design says so in the row's `how` text.

If step 3 ever needs a new `rule_type`, that is a deliberate
extension of the evaluator — one new generic rule, usable by every
future badge, not a per-badge branch.

## Decisions — all 10 locked (Nathan, 2026-12-06; Decision 10 decided in the fourth hold review, 2026-12-06)

### Decision 1 — Treasure Hunter threshold
**LOCKED (Nathan, 2026-12-06): current gold on hand, tiered every 500 GP (500, 1000, 1500, …).**
Not lifetime earned, not a single gain. The badge is about what the
player has saved up and is holding: the richest character's current
gold balance. Tiers are every multiple of 500 GP, capped at 10,000 GP
(20 tiers) in the evaluator so the tier list stays bounded. Awards are
permanent once earned — spending the gold afterwards does not remove
the badge. The evaluator reads the balance from the gold event's
payload (`gold_to`), never a fresh read of live balances — so
recheck is strictly event-only (third hold review, 2026-12-06).
Backfill is honest from live balances: any player whose
richest character holds 500+ GP today earns the matching tiers.

### Decision 2 — Questing tiers
`questing` is the only tiered badge in the 22. Options: tiers at
1, 5, 10, 15, 20… (matching the existing tiered keys), or 1, 10,
25, 50, 100. **LOCKED (Nathan, 2026-12-06):** match the existing pattern (1, then
every 5 to 100) so the tier label code already in the app works
unchanged.

### Decision 3 — Table Regular threshold
"Complete multiple stories with the same party." How many is
"multiple"? Options: 2 stories, 3 stories. **LOCKED (Nathan, 2026-12-06): 3 stories.** The third completed
story at the same table earns it; a tier at 5 could follow later.

### Decision 4 — The Story Continues, exact trigger
"Finish a story, then start the next story at the same table with
the same party." Does the next story have to start *after* the
previous one completed (yes, by definition), and does the party
have to be identical, or just the same table with at least the
same players? **LOCKED (Nathan, 2026-12-06): same table + at least 2 of the same
players** (parties change; the table is the continuity). Strict
identity would almost never fire.

### Decision 5 — Natural 20 / Natural 1: what is a "roll"?
The `rolls` table stores `result` — is that the natural die, or
the total with modifier? The dice roller saves both in `detail`
text today, which is not queryable. Options: (a) add a
`natural` integer column to `rolls` and have the app save it
(small app + migration change, backfill only for rolls whose
`detail` parses cleanly); (b) count only 3D-dice rolls, which
already log the die faces. **LOCKED (Nathan, 2026-12-06): (a) — add the `rolls.natural` column,**
and the trigger reads it. Without this, nat 20 / nat 1 cannot be
tracked honestly at all.

### Decision 6 — Does a story rating count as a "review"?
**LOCKED (Nathan, 2026-12-06, clarified): either counts.**
A story is the template — the written adventure in Story Creator /
on the Mission Board. A campaign is the played instance of that
story on a table. So they are not the same thing, but a rating is
a rating: `first_review` ("Rate a campaign you played") is earned
by either a campaign rating or a story rating. Story authors need
the feedback loop. The `how` text should say a rating of a story
or a campaign counts.

### Decision 7 — Back from the Brink: what counts as surviving?
Options: (a) reach 3 death-save successes after having at least
1 failure; (b) stabilize from 0 HP by any means (including being
healed — but that overlaps Lifesaver for the healer, not the
patient, so no double-count problem); (c) succeed on a death save
while at 2 failures (the closest call). **LOCKED (Nathan, 2026-12-06): (a) — 3 successes with at least 1
failure on the way.** It is checkable from the death-save counts
the app already keeps.

### Decision 8 — Boss definition
Is a boss a DM-flagged combatant (`is_boss`, Decision: add the
column and a toggle in the combatant form), or is it "any
combatant the DM names as the boss in the encounter"? 
**LOCKED (Nathan, 2026-12-06): the flag.** One checkbox on the
combatant form, explicit, and the only definition that cannot be
gamed by renaming a goblin "Boss".

### Decision 9 — Launch scope: all 22 at once, or in waves?
Options: (a) all 22 in one build (bigger review, one launch);
(b) wave 1 = the 14 that need no new app data (character, level,
spell, quest, story, review, rating, tables, invites, gold) and
wave 2 = the 7 that need the `rolls.natural` column, the boss flag,
and the combat-outcome call (natural 20, natural 1, boss slayer,
flawless victory, lifesaver, back from the brink, last one
standing). **LOCKED (Nathan, 2026-12-06): waves, whichever is easiest — (b).**
Wave 1 proves the event log + evaluator on real data before the
combat plumbing lands.

### Decision 10 — Creation at level 5+: does it qualify for Seasoned Adventurer?
The third hold review (2026-12-06) flagged it as an open question:
a character created at level 5+ emitted a gold event but no
starting-level event, so no Seasoned Adventurer until a later
level change. **DECIDED (fourth hold review, 2026-12-06): YES, it
qualifies.** A starting level is a level reached. The creation
trigger emits a `level_changed` event (`level-start:<id>`,
`level_from` null) when level ≥ 5, and the threshold evaluator
awards tier 5 (and 10/15/20 for a higher starting level) at
creation. See Fourth hold review fixes §5.

## Build order (after approval)

1. Migration chunk 1: `achievement_events`, `achievement_definitions`
   (22 rows), `campaign_completion_snapshots`,
   `campaigns.first_started_at`, `achievement_tracker_launch`,
   `record_achievement_event` /
   `evaluate_achievements` / `recheck_achievements` /
   `validate_achievement_definitions` /
   `validate_achievement_definition_row`, RLS + grants. (No
   `reconcile_achievements` — deleted by the second hold review,
   2026-12-06.)
   **Clone-test first on a clone freshly re-copied from production**
   (the existing clone is pre-Phase-B and cannot prove Phase B
   behaviour). Migrations go to Nathan + a reviewer before anything
   runs on production.
   **Wave 1 draft note (2026-12-06; RPC count corrected by the
   tenth hold review, 2026-12-07):** emission is trigger-based (see
   `migrations/achievement-tracker-wave1-chunk1.sql` §5), so exactly
   SEVEN existing RPC bodies are rewritten in chunk 1:
   `respond_campaign_invite` (§5b, fourth hold review, 2026-12-06),
   which is replaced verbatim from `profile-friends.sql` plus the
   `membership_created` flag and the upfront sorted advisory locks;
   `create_party_campaign` + `set_party_active_campaign`
   (§5c/§5d, seventh hold review, 2026-12-06), replaced verbatim
   from `table-model-phase-b.sql` plus the story-switch pre-lock;
   `set_campaign_complete` (§5e, tenth hold review, 2026-12-07),
   replaced verbatim from `phase4-parties.sql` plus the
   party-first lock; and `spend_spell_slot` +
   `log_cantrip_cast` + `log_ritual_cast` (§5f, tenth hold
   review, 2026-12-07), replaced verbatim from
   `table-model-phase-b.sql` plus the campaign lock before the
   character lock. No other RPC body is rewritten. Only the app
   changes are display wording + the `recheck_achievements` call
   (see `achievement-tracker-wave1-app-diff.md`).
   `check_achievements` is left untouched.
2. Emission points: add event writes inside the existing RPCs
   (spell, quest, character, story, invite) + triggers on `rolls`,
   `story_ratings`, `campaign_ratings`. Small, reviewable diffs.
3. Backfill script (read-only dry run first, counts per
   achievement, then the real run) + report.
4. Migration chunk 2 (wave 2, if approved): `rolls.natural`,
   `combatants.is_boss`, `record_combat_outcome`, app combat flag
   + call site, app saves `natural` on rolls.
5. App: nothing except the `natural` save, the combat-outcome
   call, the boss checkbox, and (optionally) an "Achievement
   earned!" toast from the evaluator's return value. The badge
   grid, popup, and scorecard read are unchanged.

## Open risks / notes

- `rolls` history: **verified in code** — `saveRoll` stores
  `result = natural + modifier` (e.g. kept d20 + mod) and the raw
  faces only inside the free-text `detail` string (`[rolls 20, 4,
  kept 20]`). So `result` is *not* the natural die, and nat 20/1
  backfill from history would need fragile text parsing of
  `detail`. The `rolls.natural` column (Decision 5) is required;
  do not promise historical nat 20/1 awards.
- `character_changes` history only goes back to when the log
  table was created (Step 3, late November); spell/gold backfill
  is bounded by that.
- The evaluator runs on event insert (inside the same transaction
  as the action, so an event and its award are atomic). If the
  evaluator ever gets slow, move it to a deferred call — but at
  one event at a time with indexed counts, it will not be slow at
  this scale. Do not pre-optimise it.
- `user_achievements` primary key `(user_id, key, tier)` already
  makes awards idempotent; the evaluator's `on conflict do
  nothing` is the second layer, and the event idempotency key is
  the third. Three layers is deliberate: a double-award bug would
  be visible on profiles.
