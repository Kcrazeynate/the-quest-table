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
- **Q9 — Launch scope: LOCKED.** Waves, whichever is easiest: wave 1 first (14 needing no new app data — eighth hold review, 2026-12-06: the locked line used to say 15, but `a_story_worth_playing` is deferred, so wave 1 is 14 active, wave 2 is 7, and 1 is deferred), then wave 2 (7 combat / rolls ones).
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
   `loadProfileScorec