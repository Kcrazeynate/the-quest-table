ard()` that does not exist in `app.js` — only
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
   activation carries no author_id and earns the author nothing