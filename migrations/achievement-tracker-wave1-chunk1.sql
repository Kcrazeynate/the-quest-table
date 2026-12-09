-- ============================================================================
-- Achievement Tracker — Wave 1, chunk 1
-- ============================================================================
-- Status: DRAFT for Nathan + reviewer review. DO NOT RUN ON PRODUCTION.
-- Clone-test first, per the Phase B rule. Backfill is a separate file:
--   migrations/achievement-backfill-wave1.sql (dry-run counts, then run)
--
-- Seventh hold review fixes (2026-12-06, this revision):
--   (1) CANONICAL LOCK PROTOCOL (§5c/§5d): the start RPCs
--       create_party_campaign / set_party_active_campaign are
--       rewritten verbatim from table-model-phase-b.sql plus a
--       pre-lock step — party row, old campaign row, new campaign
--       row, emitter lock, recipients ascending — taken BEFORE
--       the first emitter in the transaction. The emitter lock
--       alone did not order the full chain: completion could lock
--       recipients before activation discovered its own, and the
--       first_started_at UPDATE ran after the completion emitter.
--       Now every source-row lock precedes every emitter.
--   (2) A STORY WORTH PLAYING DEFERRED: no copy row proves the
--       initiator selected that story, so the badge is inactive
--       in wave 1 and no author event is emitted anywhere (the
--       copy trigger is removed; the activation trigger emits
--       roster events only). It returns only when the start flow
--       binds source story + campaign + initiator at start time.
--   (3) Backfill (separate file): explicit run ids, one active
--       run enforced by a partial unique index, one result row
--       per DISTINCT expected section, the run pinned to the
--       sealed snapshot (hash + count + freeze time), Part 2
--       re-verifies the seal, and the candidate digest uses an
--       explicit UTC timestamp format.
--   (4) Invite boundary: the deployed RPC is captured and
--       diffed as a clone-plan step (app-diff §3), including a
--       FOR ALL policy check — the §6 post-check alone cannot
--       prove the replacement dropped nothing.
--   (5) App smoke (app-diff §4): an already-rendered scorecard
--       must not stay visible under a new account after a
--       switch/sign-out; the auth listener now clears it.
--
-- Eighth hold review fixes (2026-12-06 ~17:58 PT, this revision):
--   (1) SOURCE-ROW LOCK ORDER, FULL TRANSACTION (§5c/§5d + quest
--       trigger). The seventh-hold pre-lock still took
--       emitter/recipient locks before the new campaign row
--       existed (create calls the helper with a NULL destination)
--       and before the nested auto-complete UPDATE locked the
--       campaign row (the quest trigger emits before that UPDATE
--       runs). Fix: the pre-lock is TWO PHASES — phase R locks
--       source rows only (party, old campaign, new campaign when
--       it exists), phase E takes the emitter lock + recipient
--       union — and create_party_campaign INSERTs the new campaign
--       (which locks its row) BEFORE the old campaign's
--       completed_at UPDATE, so no emitter fires before the new
--       row exists and is locked. set_party_active_campaign
--       verifies the destination belongs to the locked party
--       BEFORE locking it (check, lock, re-check under lock).
--       The quest trigger locks its campaign row FOR UPDATE
--       before taking any achievement lock, so the quest chain
--       matches the story-switch order: campaign row first,
--       emitters after. The §5c/§5d re-diff now expects exactly
--       these changes on top of the verbatim Phase B bodies: the
--       two-phase pre-lock calls, the moved INSERT block in
--       create, and the check-lock-recheck in set — anything else
--       is drift.
--   (2) BACKFILL INTEGRITY (separate file). run_backfill_section
--       holds the run row FOR UPDATE for the section's duration
--       (serializing with finish/mark-failed), pins the candidate
--       table with a SHARE lock, materializes the section's rows
--       ONCE into a temp snapshot, and recomputes the digest from
--       the consumed rows against a per-section digest sealed at
--       freeze time (achievement_backfill_freeze_sections). Part 2
--       raises — and the report is suppressed — on a missing or
--       mismatched seal.
--   (3) CLONE PLAN (app-diff): the capture-and-diff of the three
--       rewritten RPCs is a GATE BEFORE chunk 1 is applied, not a
--       check under 'Apply chunk 1'; quest auto-completion is
--       rehearsed against end-and-switch; the activation-then-copy
--       probe asserts the audit row stays unchanged; backfill
--       negative tests use states the schema can represent.
--
-- Tenth hold review fixes (2026-12-07, this revision):
--   (1) MANUAL COMPLETION, PARTY FIRST (§5e). The deployed
--       set_campaign_complete updated campaigns.completed_at
--       with NO party lock at all, so its campaign_completed
--       trigger asked for the party row while already holding
--       the campaign row — the reverse of the switch RPCs
--       (party first, then campaign). FOR NO KEY UPDATE in the
--       trigger could not fix a reversed acquisition order.
--       Fix: chunk 1 rewrites set_campaign_complete verbatim
--       from phase4-parties.sql plus a party-first lock (party
--       FOR UPDATE, party re-read under the lock, then the
--       UPDATE). The auto-complete path was already party-first
--       (set_quest_status locks party, then campaign, then
--       quest; the quest trigger chain-locks before any
--       emitter), and the switch RPCs' end flow was already
--       phase-R locked — both are now asserted in §6 instead of
--       assumed. A direct privileged/SQL-editor UPDATE is not a
--       supported app path and stays the operator's
--       responsibility (lock party first, manually).
--   (2) SPELL RPCs LOCK THE CAMPAIGN BEFORE THE CHARACTER
--       (§5f). spend_spell_slot / log_cantrip_cast /
--       log_ritual_cast locked party, then character, and only
--       then — inside the spell trigger, on the
--       character_changes INSERT — asked for the campaign row.
--       A switch holding party + campaign and waiting on the
--       character while the cast waited on the campaign is a
--       deadlock no trigger-local lock can fix. Fix: chunk 1
--       rewrites all three verbatim from
--       table-model-phase-b.sql plus a campaign FOR UPDATE
--       between the party lock and the character lock (party,
--       then campaign, then character — the same order the
--       switch RPCs and set_quest_status take). The trigger's
--       chain-helper call stays as a re-entrant no-op on these
--       paths and a backstop for any other character_changes
--       writer. §6 asserts the order in each body.
--   (3) CHAIN HELPER RECHECKS UNCONDITIONALLY. The old
--       achievement_pre_lock_campaign_chain() only rechecked
--       the campaign's party when the first read saw one, so
--       a null -> party transition sailed through with no
--       party row locked, and a campaign deleted between the
--       reads was never noticed. Fix: the re-read always runs
--       and any party change (including null -> party) or a
--       missing row fails closed. §6 asserts the unconditional
--       recheck and the missing-row raise.
--   (4) REHEARSAL EXPECTATIONS (app-diff): the delayed-refetch
--       'previous render remains visible' line is now
--       qualified token-refresh-only (switch/sign-out clears
--       it — see Step 4 (b)/(d)); the same-party switch-wins
--       quest expectation is derived from the deployed
--       set_quest_status() guards instead of assuming both
--       transactions commit and emit; a manual-completion vs
--       end-and-switch contention probe is added (probe 11).
--   (5) EVENT TOTALS vs AWARD TOTALS (backfill file): the
--       operator notes no longer present origin = 'live' as a
--       count of live awards — it counts live EVENTS. Awards
--       are counted only where awards are recorded.
--
-- Eleventh hold review fixes (2026-12-07, this revision):
--   (1) CHARACTER STAT UPDATES NEED NO PARENT LOCK AT ALL
--       (§5g). The tenth-hold spell fix closed the RPC paths,
--       but the reviewer found the remaining hole: a seated
--       character's level/gold/dismissed update whose entry
--       point never locked the parents. trg_achievement_
--       character_stats runs AFTER the UPDATE has locked the
--       character row, and record_achievement_event() inserted
--       the event with campaign_id / party_id FOREIGN KEYS —
--       KEY SHARE on the parent rows. The header rationale
--       grouped creation and stat updates together because the
--       character INSERT checks its FKs; that protects the
--       INSERT transaction only, not a later gold/level/
--       eligibility update that leaves the FK columns
--       unchanged. WRITER INVENTORY (traced against the
--       deployed Phase B bodies and app.js, 2026-12-07):
--       apply_character_change locks party FOR UPDATE, then
--       character, and undo_character_change does the same —
--       party-first already serializes both against the
--       switch RPCs (a switch must hold the party before the
--       campaign, so it cannot hold a campaign row while
--       either RPC holds the party); their own
--       character_changes FK insert is ordered the same way.
--       bring/move/leave/kick change the FK columns, so the
--       UPDATE itself takes the KEY SHARE on the new parent
--       rows before the trigger runs (recorder FKs on the
--       same rows are KEY SHARE-compatible). INSERT paths
--       (create_character_at_table, vault insert) take the
--       FK KEY SHARE at the insert, before the trigger.
--       The UNCOVERED path is direct browser UPDATEs
--       (app.js, PostgREST, no locks at all before the
--       character row): the character editor save — a seated
--       DM/owner can change level/gold/dismissed there —
--       while recruit/dismiss NPC and syncNpcLevels touch
--       npc_* rows only (the trigger early-returns) and hit
--       dice / death saves update columns the trigger does
--       not watch. No RPC rewrite can order a write the
--       server never sees as an RPC. FIX (§5g, the option
--       the reviewer offered): remove the event's
--       dependency on the parent locks instead of chasing
--       every writer. record_achievement_event() now inserts
--       campaign_id / party_id as NULL in the FK columns
--       and merges the ids into the payload (payload keys
--       win on conflict, so an existing payload
--       campaign_id — e.g. campaign_completed — is never
--       overwritten; null ids are omitted). The event
--       INSERT's only remaining FKs are user_id (auth.users
--       — never row-locked by any gameplay RPC) and
--       character_id (the character row itself, already
--       locked by the UPDATE/INSERT that fired the trigger,
--       or locked by the RPC on spell paths; NULL
--       elsewhere). AUDIT IS PRESERVED: the ids stay in
--       the payload, queryable as payload->>'campaign_id' /
--       'party_id'; the evaluator never reads the columns
--       (verified 2026-12-07: evaluate_achievements()
--       selects them into v_ev but uses only user_id,
--       event_type, payload — zero uses of
--       v_ev.campaign_id / v_ev.party_id /
--       v_ev.character_id); no other code reads the
--       columns (no index, no Part 2 query — Part 2 reads
--       origin / event_type / user_id / idempotency_key
--       only); the columns stay in the table, nullable,
--       for backward compatibility; the recorder is the
--       SOLE writer of achievement_events. The stats
--       trigger therefore needs no pre-lock on ANY writer
--       path — including direct browser UPDATEs and any
--       future writer — and a pre-lock helper inside the
--       AFTER UPDATE trigger would still be too late, so
--       none is added. apply_character_change /
--       undo_character_change are deliberately NOT
--       rewritten: with §5g there is no parent lock left
--       for them to take, and their party-first order
--       already stands. §6 asserts the recorder's INSERT
--       carries no parent FK columns and the payload
--       merge is present.
--   (2) REHEARSAL GAPS (app-diff): probe 11 gains explicit
--       spell-vs-switch cases (slot, cantrip, ritual, each
--       against BOTH switch RPCs) with expectations derived
--       from the seat recheck — which is party-only, so a
--       same-table switch does NOT reject a cast; the cast
--       lands on whichever campaign was active when it
--       acquired the party lock — plus a cast-vs-table-move
--       rejection case (no log row, no event, no award)
--       and a seated stat-update-vs-switch case (direct
--       UPDATE racing a switch: no deadlock, event in
--       payload). Step 0b stays a hard pre-apply gate with
--       an explicit exit checklist (all nine capture files
--       + all seven diffs + policy gate). Step 4's
--       .catch() verification is corrected: .then().catch()
--       proves nothing about db.rpc()'s own return — the
--       check is now a direct typeof on db.rpc(...).catch.
--   (3) BACKFILL WRITER PAUSE (backfill file): pause/drain
--       is a REQUIREMENT for the entire Part 1 write phase
--       (every section), not a per-section option; the
--       per-section emitter lock orders advisory locks
--       only and cannot prevent conflicts with live
--       transactions that already hold source rows. The
--       remaining comments implying safe coexistence with
--       live writers are removed.
--
-- What this does
--   * achievement_events: append-only server-written event log.
--   * achievement_definitions: 22 badge rules as data (14 wave-1 active,
--     7 wave-2 inactive until wave 2 lands). Adding a badge later is one
--     INSERT here (+ art + one app display line), not a code change.
--   * record_achievement_event() / evaluate_achievements(): one generic
--     evaluator dispatched on rule_type. No `if key = ...` branches.
--   * recheck_achievements(): the ONLY safety net the app calls, after
--     check_achievements(); re-evaluates the caller's recent events
--     (event replay only, bounded 1-30 days). There is NO
--     reconcile-from-source-tables function in this chunk: the second
--     hold review (2026-12-06) removed reconcile_achievements()
--     outright. A missing historical event stays missing unless
--     authoritative evidence reconstructs it (see the backfill file);
--     a reconcile that derived awards from current source tables
--     credited quests to members who joined later, roles and member
--     counts as they stand now, and invites with no membership proof.
--     The only current-state derivations the tracker allows are the
--     explicitly approved ones, and they run at event/backfill time,
--     never in a reconcile scan (see "Approved current-state rules"
--     below).
--   * campaign_completion_snapshots: roster + roles + member count
--     captured at completion time by the campaign_completed trigger.
--     The story_started trigger reads the PREDECESSOR's snapshot,
--     never live campaign_members, so membership changes between a
--     completion and the next start cannot rewrite history.
--   * campaigns.first_started_at: set by the story_started trigger
--     on a campaign's first genuine start at its table. A later
--     switch back to the same campaign is a resume, not a start,
--     and emits no story_started event. An unmarked PRE-LAUNCH
--     campaign's first post-launch activation is ambiguous: it is
--     recorded, but with no predecessor, so the_story_continues
--     cannot fire from it (third hold review, 2026-12-06).
--     a_story_worth_playing is deferred outright (seventh hold
--     review, 2026-12-06) and earns from no activation at all.
--   * achievement_tracker_launch: one row, the moment the tracker
--     went live. The story_started trigger uses it to tell a
--     pre-launch campaign (which may have started before the
--     tracker existed, with no surviving proof) from a post-launch
--     one (whose first activation the trigger itself witnesses).
--   * achievement_story_activations: one server-recorded row per
--     campaign, written by the story_started trigger at genuine
--     first activation (sixth hold review, 2026-12-06): the
--     campaign, the party, the INITIATING account (auth.uid() at
--     activation time -- NOT campaigns.owner_id), and the single
--     source story / author when exactly one copy row proves them.
--     This row is an AUDIT record only in wave 1 (seventh hold
--     review, 2026-12-06): a_story_worth_playing is DEFERRED and
--     no author event is emitted from it. The activation trigger
--     never picks a copy with an unordered LIMIT 1, and the
--     backfill writes no story_started events at all
--     (see achievement-backfill-wave1.sql).
--
-- Approved current-state rules (second hold review, 2026-12-06).
-- These are the ONLY derivations from current state the tracker
-- allows, and each is provable from the state it reads:
--   * treasure_hunter — the rule IS current state, but only as
--     RECORDED IN THE EVENT: the evaluator reads gold_to from the
--     gold event's payload (the balance at the moment it changed),
--     never a fresh max(gold) over live characters. A gold event
--     is the only thing that can award it, so recheck is strictly
--     event-only: a balance that reached 500 GP with no gold event
--     earns nothing on recheck. The backfill reads the same balance
--     as a snapshot dated at run time. value_source
--     'max_gold_on_hand' is RETIRED (third hold review,
--     2026-12-06): no definition may use it, and the validator
--     rejects it.
--   * seasoned_adventurer tiers — a character currently at level L
--     proves the level >= tier condition holds now (the rule is a
--     threshold on current level, not a memory of reaching it).
--     Live: level_changed events carry level_to. Backfill: a level
--     snapshot dated at run time.
--   * first_character — a non-companion, non-dismissed character row
--     existing now proves a character was created. (Event log is the
--     primary source; the backfill seeds it from the same rows.)
--   * character_for_every_occasion — the classes on the player's
--     current characters prove those classes were created.
--   * new_tables_new_friends — a party_members row proves the user
--     joined that table (joining is the decided proxy). Current rows
--     under-count tables a player left; that fails closed.
--   * published_storyteller / first_review / five_star_story —
--     a shared story row / a rating row proves the publication /
--     rating happened (rating rows are append-only evidence).
-- NOT approved from current state (removed with reconcile):
--   questing (a Done quest + current membership does not prove the
--   user was a member when it completed — quests carry no completion
--   time), welcoming_table (an accepted invite row does not prove
--   the membership was created), both_sides_of_the_screen and
--   table_regular (current role / member count are not the role /
--   count at completion — campaign_members.role IS updated by DM
--   handoff paths), the_story_continues (needs start sequence and
--   rosters at two moments; only live snapshots prove them).
--   * Triggers emit events at the point the thing already happens, so
--     SEVEN existing RPC bodies are rewritten in this chunk:
--     respond_campaign_invite (§5b, fourth hold review, 2026-12-06),
--     replaced verbatim from profile-friends.sql plus the
--     membership_created flag and the upfront sorted advisory locks
--     (re-diff §5b against profile-friends.sql before running — the
--     copy drifts); create_party_campaign +
--     set_party_active_campaign (§5c/§5d, seventh hold review,
--     2026-12-06; two-phase pre-lock by the eighth, 2026-12-06),
--     replaced verbatim from table-model-phase-b.sql
--     plus the story-switch pre-lock (re-diff §5c/§5d against
--     table-model-phase-b.sql before running — the copy drifts);
--     set_campaign_complete (§5e, tenth hold review, 2026-12-07),
--     replaced verbatim from phase4-parties.sql plus the
--     party-first lock before the completed_at UPDATE; and
--     spend_spell_slot + log_cantrip_cast + log_ritual_cast
--     (§5f, tenth hold review, 2026-12-07), replaced verbatim
--     from table-model-phase-b.sql plus the campaign lock
--     between the party lock and the character lock.
--     The capture-and-diff for all seven is a GATE BEFORE this
--     chunk runs on the clone (app-diff Step 0b), not a check
--     under 'Apply chunk 1'. No OTHER RPC body is rewritten.
--
-- Locked decisions (Nathan, 2026-12-06, see
-- achievement-tracker-design.md)
--   Q1 Treasure Hunter: CURRENT gold on hand, tiered every 500 GP
--      (500, 1000, 1500, ... capped at 10,000 GP / 20 tiers). Not lifetime
--      earned, not a single gain. Awards are permanent once earned.
--   Q2 Questing tiers 1, then every 5 to 100.
--   Q3 Table Regular: 3 completed stories at the same table.
--   Q4 The Story Continues: same table + at least 2 of the same players.
--   Q5 rolls.natural column: wave 2 (not this chunk).
--   Q6 First Review: a story rating OR a campaign rating counts.
--   Q7 Back from the Brink: wave 2.
--   Q8 Boss flag: wave 2.
--   Q9 Waves: wave 1 = these 14, wave 2 = 7 combat/rolls badges
--      (+ a_story_worth_playing deferred — see below).
--
-- Wave 1 (14, active): first_character, seasoned_adventurer,
--   published_storyteller, both_sides_of_the_screen, the_story_continues,
--   welcoming_table, first_spell, questing, treasure_hunter, first_review,
--   five_star_story, new_tables_new_friends,
--   table_regular, character_for_every_occasion.
-- DEFERRED (seventh hold review, 2026-12-06): a_story_worth_playing
--   is INACTIVE in wave 1 (active = false). The seventh hold found
--   that no copy row can prove the initiator SELECTED that story at
--   activation — a single copy linked to a campaign is not proof
--   the initiator chose it, especially when the copy arrives AFTER
--   activation and fills the record in. The badge is deferred until
--   the authorized start flow binds the selected source story to
--   the campaign + the initiating account at start time (a
--   start-flow change, not a tracker change). Until then NO author
--   event is emitted anywhere: the copy trigger is removed and the
--   activation trigger emits roster events only. The activation
--   row is still recorded (audit only), and the evaluator's
--   story_worth_playing branch stays in place, inert while the
--   definition is inactive.
-- Wave 2 (7, active = false here): natural_20, natural_1, boss_slayer,
--   flawless_victory, lifesaver, back_from_the_brink, last_one_standing.
--
-- Reviewer assumptions — RESOLVED (2026-12-06, verified against live
-- prod schema/code; see the review notes in the design doc)
--   A1 character_for_every_occasion: 3 distinct classes. LOCKED by the
--      backfill expectation: Nathan has 4 distinct classes, so the
--      backfill awards him this badge.
--   A2 Treasure Hunter tier cap 10,000 GP (20 tiers). Unbounded tiers
--      would mint a new user_achievements row per 500 GP forever.
--   A3/A4 story_continues overlap is SNAPSHOT-based, not read from
--      current membership. The campaign_completed trigger writes the
--      roster + roles + member count into
--      campaign_completion_snapshots AT COMPLETION TIME; the
--      story_started trigger reads the PREDECESSOR's snapshot row,
--      never live campaign_members. Membership changes between a
--      completion and the next start cannot rewrite history. The
--      predecessor is the campaign that was active immediately
--      before the switch (old.active_campaign_id), not "the latest
--      completed campaign at the party" — an unfinished story saved
--      in between must not let an older completion stand in for it.
--      A switch back to a campaign that already started at this
--      table (campaigns.first_started_at is set) is a RESUME and
--      emits no story_started event at all, even with overlap >= 2.
--      The backfill does NOT backfill the_story_continues and does
--      NOT write completion snapshots — surviving data cannot prove
--      start sequence / roster at completion (see the backfill file).
--      quest_done / campaign_completed backfill was REMOVED by the
--      second hold review (2026-12-06): current members, current
--      roles, and current member counts cannot prove who was there
--      at completion time. Live triggers fire at the real moment,
--      so live awards are exact.
--   A5 check_achievements() (the old 7) is NOT touched in this chunk.
--      The app keeps calling it; recheck_achievements() is called
--      alongside it (see achievement-tracker-wave1-app-diff.md).
--      There is no reconcile_achievements() any more (second hold
--      review, 2026-12-06): see the header note above.
--
-- Safety notes
--   * Events are server-written only: no INSERT/UPDATE/DELETE grants on
--     achievement_events to anon/authenticated; only security-definer
--     functions write it. Reads: own rows only.
--   * Trigger functions are SECURITY DEFINER (they must read
--     campaign_members / party_members regardless of the caller's RLS)
--     with search_path = '' and fully qualified public.* names.
--   * LOCK ORDER (second hold review, 2026-12-06, tightened by the
--     third, 2026-12-06, and the fourth, 2026-12-06 — the old
--     "triggers take no locks" claim was wrong and is withdrawn).
--     record_achievement_event() takes a per-user advisory lock
--     (pg_advisory_xact_lock on 'achievement:<user_id>') for every
--     recipient, so a multi-recipient emitter DOES take locks.
--     SIXTH HOLD REVIEW (2026-12-06) -- per-emitter sorting is NOT
--     enough for a transaction that runs TWO emitters. The
--     end-and-switch transaction does exactly that in one RPC
--     (create_party_campaign / set_party_active_campaign with
--     p_old_action = 'end'): it completes the predecessor campaign
--     (campaign_completed trigger locks the predecessor members)
--     and then activates the new campaign (story_started trigger
--     locks the new roster plus {author}). The second emitter's
--     recipients are NOT known when the first emitter locks, so
--     no per-emitter sort can establish the transaction-wide
--     order before the first live emitter acquires its locks --
--     an author / new member sorting before a predecessor member
--     already locked would take locks out of order against a
--     concurrent transaction doing the same switch the other way.
--     Fix (this chunk): a single transaction-scoped EMITTER LOCK.
--     achievement_acquire_emitter_lock() takes one advisory xact
--     lock ('achievement:emitter') and every multi-recipient
--     emitter takes it FIRST, before its first per-user lock
--     (achievement_lock_recipients() takes the emitter lock and
--     then the full recipient list, sorted, before the emitter
--     records anything). Two multi-recipient transactions can
--     therefore never hold per-user locks in opposite orders at
--     the same time: the second waits on the emitter lock while
--     the first finishes. Single-recipient emitters take only
--     their own user's lock and never wait on a second
--     achievement lock, so they cannot form a cycle with a
--     multi-recipient transaction that holds the emitter lock.
--     Row locks still come first (party-first order in the RPCs),
--     before any advisory lock -- the emitter lock does not change
--     the row-lock order. The emitter lock is deliberately NOT
--     taken by single-recipient emitters (gold, level, spell,
--     character_created): serializing every event behind one
--     lock would serialize ordinary play for no deadlock benefit.
--     create_party_campaign / set_party_active_campaign are still
--     NOT rewritten in this chunk; the emitter lock is what makes
--     their end-and-switch transaction safe. Pre-locking the
--     union (predecessor members + new roster + author) inside
--     those RPCs before the end step is the cleaner long-term
--     form -- open judgment call, see the design doc -- but it
--     requires rewriting both RPCs, so it is NOT claimed here.
--     (SUPERSEDED by the seventh hold review, 2026-12-06: both
--     RPCs ARE rewritten in this chunk, §5c/§5d, with the
--     pre-lock; the open judgment call is closed. The eighth hold
--     review, 2026-12-06, then split that pre-lock into two
--     phases — see the canonical protocol below.)
--     Deadlock rule, for the WHOLE TRANSACTION, not per emitter:
--     every advisory lock in a transaction is taken in ASCENDING
--     user_id order. Every multi-recipient emitter loops its
--     recipients in that order (ORDER BY user_id), including the
--     story-rating trigger, which emits for TWO users (rater +
--     author) and orders the pair by user_id — so concurrent
--     reciprocal ratings (A rates B's story while B rates A's)
--     take the same two locks in the same order instead of
--     deadlocking. The story_started trigger emits for the roster
--     ONLY, in ONE ascending pass (seventh hold review,
--     2026-12-06 — the author event is deferred, so the roster is
--     the whole recipient list; the fifth-hold "one pass over
--     roster ∪ {author}" is retired with it). Quest completion nests campaign completion:
--     the quest_done trigger locks the quest's members (sorted),
--     then maybe_auto_complete_campaign sets completed_at and the
--     campaign_completed trigger re-locks the SAME members in the
--     SAME order, in the SAME transaction — advisory xact locks
--     are re-entrant within a transaction, so the nested completion
--     cannot deadlock against the quest that caused it.
--     JOINER-THEN-INVITER (fourth hold review, 2026-12-06): one
--     transaction emits for two users in a FIXED, unsorted order —
--     respond_campaign_invite inserts party_members (the
--     table_joined trigger locks the JOINER) and only afterwards
--     updates the invite (the invite_accepted trigger locks the
--     INVITER). When joiner > inviter that is a descending lock
--     order. Fixed in §5b: the RPC takes BOTH advisory locks up
--     front, in ascending user_id order, after the party + campaign
--     row locks and before any insert — the triggers' recorder
--     calls then re-acquire already-held locks (re-entrant), so
--     the transaction's lock order is sorted throughout. Taking
--     them after the row locks (not before) preserves the
--     party-first row-lock order respond_campaign_invite shares
--     with join_party.
--     CORRECTION (third hold review, 2026-12-06): the claim that
--     achievement work "never locks a party, campaign, character,
--     or quest row" was wrong. The story_started trigger DOES take
--     a row lock on a source table: its first_started_at UPDATE
--     locks the newly active campaign's row. That is NOT the only
--     source-row lock any more (eighth hold review, 2026-12-06):
--     the start RPCs (§5c/§5d) lock the party row, the old
--     campaign row, and the new campaign row, and the quest
--     trigger locks its campaign row — all BEFORE any emitter in
--     the transaction fires, so the trigger's UPDATE runs on an
--     already-locked row. THE CANONICAL PROTOCOL (seventh hold
--     review, 2026-12-06; TWO PHASES by the eighth, 2026-12-06)
--     — one order across the whole RPC + trigger chain, all taken
--     BEFORE the first emitter:
--     Phase R (source rows only, no advisory locks): (1) party
--     row(s) FOR UPDATE (id order when several); (2) OLD campaign
--     row FOR UPDATE; (3) NEW campaign row FOR UPDATE when it
--     exists. Phase E (advisory locks): (4) emitter lock;
--     (5) recipients in ascending user_id order. The phases are
--     separate because create_party_campaign's new row does not
--     exist when the transaction starts: phase R locks the old
--     row, the INSERT creates (and locks) the new row, phase E
--     follows, and only then does the old campaign's
--     completed_at UPDATE fire the completion emitter — so no
--     emitter or recipient lock is ever taken before the new
--     campaign row exists and is locked. In
--     set_party_active_campaign the destination is VERIFIED
--     (belongs to the locked party, not finished) BEFORE phase R
--     locks it, and re-verified under the lock before phase E.
--     Quest chain, for the record: set_quest_status locks party
--     FOR UPDATE, then campaign FOR UPDATE, then the quest row
--     (Phase B), and the quest trigger locks party, then campaign,
--     FOR NO KEY UPDATE via achievement_pre_lock_campaign_chain()
--     (ninth hold review, 2026-12-06) before any achievement lock
--     — and only then do the quest_done / campaign_completed
--     triggers emit. The nested auto-complete UPDATE re-locks the
--     already-locked campaign row. Manual completion is party-first
--     the same way (§5e, tenth hold review, 2026-12-07):
--     set_campaign_complete locks the party row before its
--     completed_at UPDATE, so the completion trigger's chain call
--     is a re-entrant no-op. Spell casts are party-first the same
--     way (§5f, tenth hold review, 2026-12-07): the spell RPCs
--     lock party, then campaign, then character, so the spell
--     trigger's chain call is a re-entrant no-op on those paths.
--     Character stat updates need no parent lock at all (§5g,
--     eleventh hold review, 2026-12-07): the recorder no longer
--     inserts parent FKs, so the stats trigger's event insert
--     cannot wait on a parent row on any writer path — the
--     eleventh-hold correction to the character_stats grouping
--     above, which wrongly treated an UPDATE like an INSERT.
--     FOREIGN-KEY LOCKS ARE ROW LOCKS TOO (ninth hold review,
--     2026-12-06): every INSERT into achievement_events,
--     campaign_completion_snapshots, or
--     achievement_story_activations that references a party or a
--     campaign takes a KEY SHARE lock on that referenced row.
--     KEY SHARE conflicts with SELECT ... FOR UPDATE, and the
--     story-switch RPCs hold the party row FOR UPDATE — so a
--     quest auto-completion whose snapshot/event INSERTs need a
--     KEY SHARE on the same party can deadlock against a switch
--     that holds the party FOR UPDATE while waiting for the
--     campaign row the quest trigger already locked (eighth-hold
--     order moved the deadlock, it did not remove it). The fix
--     is NOT to take FOR UPDATE on the party in the quest chain:
--     FOR UPDATE would also block every other FK insert and
--     could deadlock two chains upgrading KEY SHARE to FOR
--     UPDATE against each other. The fix is FOR NO KEY UPDATE:
--     it CONFLICTS with the switch's FOR UPDATE (so order is
--     established — whoever holds a row lock first, the other
--     waits before taking any advisory lock) but is COMPATIBLE
--     with KEY SHARE (so the FK inserts the chain itself makes
--     never wait on a lock the chain holds, and never block
--     another chain's FK inserts). The canonical order is
--     therefore: party FOR NO KEY UPDATE (triggers) / FOR UPDATE
--     (switch RPCs, Phase B) FIRST, then campaign the same way,
--     then emitter lock, then recipients ascending. Every chain
--     that writes a party/campaign-referencing row takes its
--     NO KEY UPDATE locks BEFORE its first advisory lock, via
--     achievement_pre_lock_campaign_chain() (party, then
--     campaign, derived from the campaign id, verified under
--     the lock). Chains whose FK locks are already taken by the
--     source-row write BEFORE any advisory lock is held need no
--     extra call and must NOT add one: character_created
--     (characters.party_id / .campaign_id FKs take KEY SHARE at
--     the character INSERT, before the trigger runs),
--     table_joined (party_members.party_id FK at its
--     INSERT), campaign_ratings (campaign_ratings.campaign_id
--     FK at its INSERT), and invite_accepted (respond RPC
--     already holds party + campaign FOR UPDATE). Story_started
--     is covered the same way: the outer parties UPDATE holds
--     the party row and the first_started_at UPDATE holds the
--     campaign row, both before lock_recipients. The recorder
--     does NOT take row locks centrally: in multi-recipient
--     emitters it is called AFTER lock_recipients, so a
--     recorder-side row lock would come after the advisory
--     locks and break the order — the triggers pre-lock instead,
--     and the recorder's row locks there are re-entrant no-ops
--     (it locks nothing itself; see the recorder comment).
--     No other trigger locks a source row: the completion
--     trigger locks party + campaign via the chain helper
--     before its snapshot INSERT, and the rest only read.
--   * RECORDER AWARDS (fourth hold review, 2026-12-06):
--     evaluate_achievements() collects each definition's awards
--     in a per-definition accumulator and merges it into the
--     returned list ONLY if that definition's guarded block
--     completes without raising. An award whose insert is rolled
--     back by a definition exception can no longer appear in
--     record_achievement_event()'s {"awards": [...]} return.
--   * GOLD / LEVEL KEYS (fourth hold review, 2026-12-06): the
--     gold and level idempotency keys carry the transaction id
--     (txid_current()) as well as the from/to values, so a
--     repeated identical transition (100 -> 500, spend to 100,
--     100 -> 500 again) is a NEW occurrence with its own event,
--     not a duplicate of the first one. Without it the second
--     100 -> 500 shared the first key and recorded nothing.
--     Quest keys stay (quest, user): a re-completion deliberately
--     credits nobody twice.
--   * DISMISSED CHARACTERS (fourth hold review, 2026-12-06):
--     live gold emitters are eligibility-gated — a dismissed
--     character's gold balance is not an awardable balance. No
--     gold event fires for a dismissed character (at creation, or
--     on a gold increase while dismissed); the awardable event is
--     the eligibility event emitted when the character is
--     un-dismissed while holding 500+ GP. (The backfill already
--     excluded dismissed characters.)
--   * WELCOMING TABLE PROOF (fourth hold review, 2026-12-06):
--     the live invite trigger no longer infers "the acceptance
--     created the membership" from joined_at >= responded_at
--     timestamps. respond_campaign_invite (§5b) captures the
--     party_members INSERT's actual row count (GET DIAGNOSTICS
--     after ON CONFLICT DO NOTHING) into
--     campaign_invites.membership_created, and the trigger reads
--     that flag. A timestamp can be equal by coincidence or by a
--     manual write; the row count is the insert result. Invites
--     accepted before this column existed have NULL (unknown) and
--     fail closed; the backfill requires the flag too.
--   * STORY WORTH PLAYING DEFERRED (seventh hold review,
--     2026-12-06): a_story_worth_playing is INACTIVE in wave 1
--     and NO author event is emitted anywhere. The sixth-hold
--     association (server-recorded activation row + exactly-one
--     copy) still did not prove the initiator SELECTED that
--     story: a single copy linked to a campaign is not proof of
--     selection, especially when the copy arrives AFTER the
--     activation and fills the record in. The badge returns only
--     when the authorized start flow binds the selected source
--     story to the campaign + the initiating account at start
--     time (a start-flow change, not a tracker change). The
--     activation row is still written (audit only).
--     the_story_continues is unaffected: roster events still
--     emit, and an ambiguous pre-launch activation still carries
--     no predecessor.
--   * STARTING LEVEL (fourth hold review, 2026-12-06 — DECISION):
--     a character CREATED at level 5+ DOES qualify for
--     Seasoned Adventurer. The creation trigger emits a
--     level_changed event (key 'level-start:<id>') when
--     level >= 5, so the tier is awarded at creation, not only on
--     a later level change.
--   * Idempotency keys make every emission re-runnable: a trigger firing
--     twice, or the backfill running twice, cannot double-award.
--     user_achievements (user_id, key, tier) PK is the second layer.
-- ============================================================================

set local lock_timeout = '5s';

-- ============================================================================
-- 1. Tables
-- ============================================================================

create table if not exists public.achievement_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  event_type text not null,
  campaign_id uuid references public.campaigns(id) on delete set null,
  party_id uuid references public.parties(id) on delete set null,
  character_id uuid references public.characters(id) on delete set null,
  payload jsonb not null default '{}'::jsonb,
  idempotency_key text,
  origin text not null default 'live'
    check (origin in ('live', 'backfill')),
  created_at timestamptz not null default now()
);

-- Unique idempotency key where present; NULL keys (manual / legacy rows)
-- are allowed more than once, hence a partial unique index, not a
-- table constraint.
create unique index if not exists achievement_events_idempotency_key
  on public.achievement_events (idempotency_key)
  where idempotency_key is not null;

create index if not exists achievement_events_user_type_created
  on public.achievement_events (user_id, event_type, created_at);

create table if not exists public.achievement_definitions (
  key text primary key,
  name text not null,
  image text not null,
  how text not null,
  rule_type text not null check (rule_type in
    ('first_event', 'count_events', 'count_distinct', 'threshold',
     'event_flag', 'state_check')),
  event_type text,
  threshold integer,
  tier_steps integer[],
  tier_step integer,
  tier_cap integer,
  distinct_field text,
  value_field text,
  value_source text not null default 'payload'
    check (value_source in ('payload', 'max_gold_on_hand')),
  payload_filter jsonb,
  flag_field text,
  state_rule text check (state_rule in
    ('both_sides', 'story_continues', 'table_regular',
     'story_worth_playing')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Completion snapshot (second hold review, 2026-12-06): one row per
-- completed campaign, written by the campaign_completed trigger at
-- the moment of completion. Roster + roles + member count as they
-- stood THEN. The story_started trigger reads the predecessor's row
-- here; it never re-reads campaign_members at start time, so members
-- leaving or joining between a completion and the next start cannot
-- rewrite history. No row = the campaign completed before the
-- tracker existed (or the backfill, which deliberately writes none)
-- and the_story_continues fails closed for it. Rows are never
-- updated: a campaign completes once (the trigger returns early if
-- completed_at was already set).
create table if not exists public.campaign_completion_snapshots (
  campaign_id uuid primary key references public.campaigns(id) on delete cascade,
  party_id uuid references public.parties(id) on delete set null,
  completed_at timestamptz not null,
  member_ids jsonb not null default '[]'::jsonb,
  roles jsonb not null default '{}'::jsonb,
  member_count integer not null default 0,
  created_at timestamptz not null default now()
);

-- First-start mark (second hold review, 2026-12-06): set by the
-- story_started trigger when a campaign genuinely starts at its
-- table. A later switch back to the same campaign is a resume, not
-- a start, and emits no story_started event. Pre-launch campaigns
-- get a best-effort mark in §7 below (completed_at, or character
-- evidence, or currently-active); only null-ness is load-bearing.
-- Campaigns §7 leaves unmarked are NOT treated as genuine starts
-- by the trigger: their first post-launch activation is ambiguous
-- (third hold review, 2026-12-06) and is recorded with no
-- predecessor, so the_story_continues cannot fire from it.
alter table public.campaigns
  add column if not exists first_started_at timestamptz;

-- Launch marker (third hold review, 2026-12-06): the moment the
-- tracker went live. The story_started trigger compares a
-- campaign's created_at against this row to tell a pre-launch
-- campaign (which may have started before the tracker existed,
-- with no surviving proof) from a post-launch one (whose first
-- activation the trigger itself witnesses). One row, written once
-- by this migration; never updated. RLS enabled with no policies
-- and no grants: only the migration owner reads/writes it, and
-- the security-definer trigger reads it past RLS.
create table if not exists public.achievement_tracker_launch (
  id integer primary key check (id = 1),
  launched_at timestamptz not null default now()
);
insert into public.achievement_tracker_launch (id, launched_at)
values (1, now())
on conflict (id) do nothing;
alter table public.achievement_tracker_launch enable row level security;
revoke all on public.achievement_tracker_launch from public, anon, authenticated;

-- Membership-created flag (fourth hold review, 2026-12-06): set by
-- respond_campaign_invite (§5b) from the party_members INSERT's
-- actual row count (GET DIAGNOSTICS after ON CONFLICT DO NOTHING).
-- TRUE means this acceptance's transaction actually inserted the
-- joiner's party_members row; FALSE means it inserted nothing (the
-- joiner was already a member, or the campaign has no party);
-- NULL means the invite was answered before this column existed
-- (unknown — fail closed). The invite_accepted trigger reads this
-- flag, never a timestamp comparison. A direct status update that
-- bypasses the RPC leaves NULL and earns nothing.
alter table public.campaign_invites
  add column if not exists membership_created boolean;

-- Sixth hold review (2026-12-06): a stale TRUE must not be able to
-- sit on a pending invite and be carried into a later acceptance.
-- The flag is written only by respond_campaign_invite (section 5b),
-- which sets it unconditionally on every answer, and a new invite
-- row starts NULL (send_campaign_invite never sets it). This CHECK
-- is the database-level backstop: membership_created may be TRUE
-- only on an accepted invite, and it must be NULL while the invite
-- is still pending -- so no writer, privileged or otherwise, can
-- leave a TRUE on a row that has not been accepted yet.
-- (No IF NOT EXISTS for ADD CONSTRAINT in Postgres: the DO block
-- below adds it only when pg_constraint does not already have it,
-- so re-running this chunk is safe.)
do $do$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'campaign_invites_membership_created_state'
       and conrelid = 'public.campaign_invites'::regclass) then
    alter table public.campaign_invites
      add constraint campaign_invites_membership_created_state
      check ((membership_created is not true or status = 'accepted')
         and (status <> 'pending' or membership_created is null));
  end if;
end
$do$;

-- Server-recorded story activation (sixth hold review, 2026-12-06):
-- one row per campaign, written by the story_started trigger at
-- genuine first activation. It is the ONLY association
-- a_story_worth_playing may be awarded from: the source story,
-- the campaign, and the INITIATING account (the session user who
-- caused the activation -- auth.uid() in the trigger -- never
-- campaigns.owner_id, which is the campaign's creator and may not
-- be the account that switched the party to it). source_story_id /
-- author_id are filled only when exactly one copy row proves them
-- (see the trigger); a campaign with no copy, or with more than
-- one copy row, leaves them NULL and earns the author nothing.
-- DEFERRED (seventh hold review, 2026-12-06) and the copy trigger
-- is REMOVED, so NOTHING fills source_story_id / author_id in
-- when the copy arrives AFTER the activation (the app's
-- shared-story flow activates first, then copies): a later copy
-- leaves this row UNCHANGED — source/author stay NULL, no author
-- event is emitted, and the deferred badge earns nothing. The
-- clone plan (app-diff Step 2 probe 10e) asserts exactly that.
-- RLS enabled with no policies and no grants: only the
-- migration owner / security-definer triggers read or write it;
-- the browser can neither write it nor read it.
create table if not exists public.achievement_story_activations (
  campaign_id uuid primary key references public.campaigns(id) on delete cascade,
  party_id uuid references public.parties(id) on delete set null,
  starter_user_id uuid references auth.users(id) on delete set null,
  activated_at timestamptz not null default now(),
  source_story_id uuid references public.stories(id) on delete set null,
  author_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);
alter table public.achievement_story_activations enable row level security;
revoke all on public.achievement_story_activations from public, anon, authenticated;

-- ============================================================================
-- 2. Rule registry — all 22 definitions (wave 2 inactive until wave 2)
-- ============================================================================
-- Re-runnable: ON CONFLICT refreshes name/image/how/rule columns so a
-- re-run picks up wording fixes without duplicating rows.

insert into public.achievement_definitions
  (key, name, image, how, rule_type, event_type, threshold, tier_steps,
   tier_step, tier_cap, distinct_field, value_field, value_source,
   payload_filter, flag_field, state_rule, active)
values
  ('first_character', 'First Character', 'first-character',
   'Create your first character.',
   'first_event', 'character_created',
   null, null, null, null, null, null, 'payload', null, null, null, true),

  ('seasoned_adventurer', 'Seasoned Adventurer', 'seasoned-adventurer',
   'Get a character to level 5. Higher tiers land at levels 10, 15, and 20.',
   'threshold', 'level_changed',
   5, array[5, 10, 15, 20], null, null, null, 'level_to', 'payload',
   null, null, null, true),

  ('published_storyteller', 'Published Storyteller', 'published-storyteller',
   'Publish a story to the Mission Board.',
   'first_event', 'story_published',
   null, null, null, null, null, null, 'payload', null, null, null, true),

  ('both_sides_of_the_screen', 'Both Sides of the Screen', 'both-sides-of-the-screen',
   'Complete one campaign as a player and one as the DM.',
   'state_check', 'campaign_completed',
   null, null, null, null, null, null, 'payload', null, null,
   'both_sides', true),

  ('the_story_continues', 'The Story Continues', 'the-story-continues',
   'Finish a story, then start the next story at the same table with at least 2 of the same players.',
   'state_check', 'story_started',
   null, null, null, null, null, null, 'payload', null, null,
   'story_continues', true),

  ('welcoming_table', 'Welcoming Table', 'welcoming-table',
   'Invite someone who joins your table.',
   'first_event', 'invite_accepted',
   null, null, null, null, null, null, 'payload', null, null, null, true),

  ('first_spell', 'First Spell', 'first-spell',
   'Cast your first spell.',
   'first_event', 'spell_cast',
   null, null, null, null, null, null, 'payload', null, null, null, true),

  ('questing', 'Questing', 'questing',
   'Complete quests.',
   'count_events', 'quest_done',
   null, array[1, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 65, 70,
               75, 80, 85, 90, 95, 100],
   null, null, null, null, 'payload', null, null, null, true),

  ('treasure_hunter', 'Treasure Hunter', 'treasure-hunter',
   'Save up 500 gold on one character. Higher tiers land every 500 gold.',
   'threshold', 'gold_gained',
   500, null, 500, 10000, null, 'gold_to', 'payload',
   null, null, null, true),

  ('first_review', 'First Review', 'first-review',
   'Rate a story or campaign you played.',
   'first_event', 'review_submitted',
   null, null, null, null, null, null, 'payload', null, null, null, true),

  ('five_star_story', 'Five-Star Story', 'five-star-story',
   'Receive a five-star rating on a story you published.',
   'first_event', 'rating_received',
   null, null, null, null, null, null, 'payload',
   '{"rating": 5}'::jsonb, null, null, true),

  -- DEFERRED (seventh hold review, 2026-12-06): inactive in wave 1.
  -- No author event is emitted anywhere, so this row can never be
  -- awarded live; the backfill writes no story_started events.
  ('a_story_worth_playing', 'A Story Worth Playing', 'a-story-worth-playing',
   'Have other people start your published story.',
   'state_check', 'story_started',
   null, null, null, null, null, null, 'payload', null, null,
   'story_worth_playing', false),

  ('new_tables_new_friends', 'New Tables, New Friends', 'new-tables-new-friends',
   'Play at five different tables.',
   'count_distinct', 'table_joined',
   null, array[5], null, null, 'party_id', null, 'payload',
   null, null, null, true),

  ('table_regular', 'Table Regular', 'table-regular',
   'Complete 3 stories at the same table.',
   'state_check', 'campaign_completed',
   null, null, null, null, null, null, 'payload', null, null,
   'table_regular', true),

  ('character_for_every_occasion', 'Character for Every Occasion', 'character-for-every-occasion',
   'Create characters from 3 different classes.',
   'count_distinct', 'character_created',
   null, array[3], null, null, 'class', null, 'payload',
   null, null, null, true),

  -- Wave 2: inactive until chunk 2 (rolls.natural, combatants.is_boss,
  -- record_combat_outcome) lands. Evaluator ignores inactive rows.
  ('natural_20', 'Natural 20', 'natural-20',
   'Roll a natural 20.',
   'first_event', 'roll',
   null, null, null, null, null, null, 'payload',
   '{"natural": 20}'::jsonb, null, null, false),

  ('natural_1', 'It Could Have Gone Better', 'natural-1',
   'Roll a natural 1.',
   'first_event', 'roll',
   null, null, null, null, null, null, 'payload',
   '{"natural": 1}'::jsonb, null, null, false),

  ('boss_slayer', 'Boss Slayer', 'boss-slayer',
   'Defeat a boss.',
   'event_flag', 'combat_ended',
   null, null, null, null, null, null, 'payload',
   null, 'boss_defeated', null, false),

  ('flawless_victory', 'Flawless Victory', 'flawless-victory',
   'Win a combat without anyone dropping to 0 HP.',
   'event_flag', 'combat_ended',
   null, null, null, null, null, null, 'payload',
   null, 'flawless', null, false),

  ('lifesaver', 'Lifesaver', 'lifesaver',
   'Heal or revive a downed party member.',
   'event_flag', 'heal',
   null, null, null, null, null, null, 'payload',
   null, 'target_was_down', null, false),

  ('back_from_the_brink', 'Back from the Brink', 'back-from-the-brink',
   'Survive death saving throws: 3 successes after at least 1 failure.',
   'event_flag', 'death_save',
   null, null, null, null, null, null, 'payload',
   null, 'stabilized', null, false),

  ('last_one_standing', 'Last One Standing', 'last-one-standing',
   'Be the only party member still conscious at the end of a fight.',
   'event_flag', 'combat_ended',
   null, null, null, null, null, null, 'payload',
   null, 'last_one_standing', null, false)
on conflict (key) do update set
  name = excluded.name,
  image = excluded.image,
  how = excluded.how,
  rule_type = excluded.rule_type,
  event_type = excluded.event_type,
  threshold = excluded.threshold,
  tier_steps = excluded.tier_steps,
  tier_step = excluded.tier_step,
  tier_cap = excluded.tier_cap,
  distinct_field = excluded.distinct_field,
  value_field = excluded.value_field,
  value_source = excluded.value_source,
  payload_filter = excluded.payload_filter,
  flag_field = excluded.flag_field,
  state_rule = excluded.state_rule,
  active = excluded.active;

-- ============================================================================
-- 3. Evaluator
-- ============================================================================

-- Safe integer read from a payload: returns NULL (never raises) when
-- the field is missing or is not a plain integer. Migration-time
-- validation cannot protect against a malformed payload arriving
-- later, so every payload cast in the evaluator goes through here
-- (second hold review, 2026-12-06). A bad value reads as NULL and
-- the rule is skipped; it never aborts the gameplay transaction.
create or replace function public.achievement_safe_int(
  p_payload jsonb, p_field text)
returns integer
language sql
immutable
set search_path = ''
as $function$
  select case
    when p_payload is null or p_field is null then null
    when (p_payload ->> p_field) ~ '^-?[0-9]+$'
      then (p_payload ->> p_field)::integer
    else null
  end;
$function$;

-- Award one (key, tier) if not already earned; append to v_new when it
-- is a genuinely new award (ON CONFLICT DO NOTHING ... RETURNING only
-- returns a row on insert).
-- THIRTEENTH HOLD REVIEW (2026-12-07): strict mode. Live gameplay
-- calls with p_strict = false (default) and keeps the fail-soft
-- warning: one bad definition must not abort a gameplay
-- transaction. The BACKFILL calls with p_strict = true: a definition
-- failure there RAISES, the section transaction rolls back whole
-- (no result row, no partial events), and the run can never
-- complete clean — it must be marked failed, fixed, and re-run.
-- That is what makes "zero inserts, zero awards" on a rerun prove
-- evaluation succeeded, not just idempotency: a first-run failure
-- cannot hide behind a duplicate-key skip, because a failed
-- section inserted nothing at all.
create or replace function public.evaluate_achievements(p_event_id uuid, p_strict boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_ev record;
  v_def record;
  v_new jsonb := '[]'::jsonb;
  -- Per-definition accumulator (fourth hold review, 2026-12-06):
  -- awards a definition earned are collected here and merged into
  -- v_new ONLY at the end of that definition's guarded block (see
  -- the merge just before the exception handler). If the block
  -- raises after inserting an award, the subtransaction rolls the
  -- insert back — and the award must not survive in the returned
  -- list. Appending straight to v_new kept rolled-back rows in
  -- the recorder's {"awards": [...]} return.
  v_def_new jsonb := '[]'::jsonb;
  v_count integer;
  v_value integer;
  v_max_tier integer;
  v_tier integer;
  v_rk text;
  v_rt integer;
  v_ok boolean;
begin
  select id, user_id, event_type, campaign_id, party_id, character_id,
         payload, created_at
    into v_ev
    from public.achievement_events where id = p_event_id;
  if not found then
    raise exception 'evaluate_achievements: event % not found.', p_event_id;
  end if;

  for v_def in
    select *
      from public.achievement_definitions
     where active is true
       and event_type = v_ev.event_type
     order by key
  loop
  begin
    v_ok := false;
    v_count := null;
    v_value := null;
    v_def_new := '[]'::jsonb;

    if v_def.rule_type = 'first_event' then
      -- Current event included: count >= 1 means "has happened".
      select count(*)::integer into v_count
        from public.achievement_events e
       where e.user_id = v_ev.user_id
         and e.event_type = v_def.event_type
         and (v_def.payload_filter is null
              or e.payload @> v_def.payload_filter);
      if v_count >= 1 then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    elsif v_def.rule_type = 'count_events' then
      select count(*)::integer into v_count
        from public.achievement_events e
       where e.user_id = v_ev.user_id
         and e.event_type = v_def.event_type
         and (v_def.payload_filter is null
              or e.payload @> v_def.payload_filter);
      if v_def.tier_steps is not null then
        foreach v_tier in array v_def.tier_steps loop
          if v_count >= v_tier then
            insert into public.user_achievements (user_id, key, tier)
            values (v_ev.user_id, v_def.key, v_tier)
            on conflict do nothing
            returning key, tier into v_rk, v_rt;
            if found then
              v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
            end if;
          end if;
        end loop;
      end if;

    elsif v_def.rule_type = 'count_distinct' then
      select count(distinct (e.payload ->> v_def.distinct_field))::integer
        into v_count
        from public.achievement_events e
       where e.user_id = v_ev.user_id
         and e.event_type = v_def.event_type
         and (v_def.payload_filter is null
              or e.payload @> v_def.payload_filter)
         and nullif(e.payload ->> v_def.distinct_field, '') is not null;
      if v_def.tier_steps is not null then
        foreach v_tier in array v_def.tier_steps loop
          if v_count >= v_tier then
            insert into public.user_achievements (user_id, key, tier)
            values (v_ev.user_id, v_def.key, v_tier)
            on conflict do nothing
            returning key, tier into v_rk, v_rt;
            if found then
              v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
            end if;
          end if;
        end loop;
      end if;

    elsif v_def.rule_type = 'threshold' then
      -- Event-only (third hold review, 2026-12-06): the value comes
      -- from THIS event's payload, never from a fresh read of a
      -- source table. For treasure_hunter that is gold_to — the
      -- balance recorded when the gold changed (Q1 LOCKED: current
      -- gold on hand; spending afterwards never revokes). The old
      -- live max(characters.gold) read is gone: it let recheck
      -- award from a current balance with no gold event behind it.
      -- A balance that reached 500 GP without an event earns
      -- nothing, on insert or on recheck.
      if v_def.value_field is not null then
        v_value := public.achievement_safe_int(v_ev.payload, v_def.value_field);
      else
        -- No usable value in this event's payload: skip it. A bad
        -- payload must not fail the gameplay transaction that emitted
        -- the event (safe-int read above returns NULL for a malformed
        -- value; the per-definition exception guard is the backstop).
        -- Malformed definitions are caught at migration time by
        -- validate_achievement_definitions() and at edit time by the
        -- definitions row trigger, not here.
        v_value := null;
      end if;
      if v_value is not null then
        if v_def.tier_steps is not null then
          foreach v_tier in array v_def.tier_steps loop
            if v_value >= v_tier then
              insert into public.user_achievements (user_id, key, tier)
              values (v_ev.user_id, v_def.key, v_tier)
              on conflict do nothing
              returning key, tier into v_rk, v_rt;
              if found then
                v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
              end if;
            end if;
          end loop;
        elsif v_def.tier_step is not null then
          -- Every multiple of tier_step up to tier_cap (treasure: 500s).
          v_max_tier := least(
            (v_value / v_def.tier_step) * v_def.tier_step,
            coalesce(v_def.tier_cap, 2147483647));
          for v_tier in
            select generate_series(v_def.tier_step, v_max_tier, v_def.tier_step)
          loop
            insert into public.user_achievements (user_id, key, tier)
            values (v_ev.user_id, v_def.key, v_tier)
            on conflict do nothing
            returning key, tier into v_rk, v_rt;
            if found then
              v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
            end if;
          end loop;
        end if;
      end if;

    elsif v_def.rule_type = 'event_flag' then
      -- Text comparison, not a ::boolean cast: a malformed payload
      -- value ('yes', '1') reads as false instead of raising.
      if (v_ev.payload ->> v_def.flag_field) = 'true' then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    elsif v_def.rule_type = 'state_check' then
      v_ok := false;
      if v_def.state_rule = 'both_sides' then
        -- One completed campaign as player, a different one as DM/owner.
        -- Roles come from the campaign_completed events' payloads,
        -- snapshotted from campaign_members.role at completion time.
        v_ok := exists (
          select 1 from public.achievement_events e
           where e.user_id = v_ev.user_id
             and e.event_type = 'campaign_completed'
             and e.payload ->> 'role' in ('dm', 'owner'))
          and exists (
          select 1 from public.achievement_events e
           where e.user_id = v_ev.user_id
             and e.event_type = 'campaign_completed'
             and e.payload ->> 'role' = 'player'
             and e.payload ->> 'campaign_id' not in (
               select x.payload ->> 'campaign_id'
                 from public.achievement_events x
                where x.user_id = v_ev.user_id
                  and x.event_type = 'campaign_completed'
                  and x.payload ->> 'role' in ('dm', 'owner')));
      elsif v_def.state_rule = 'table_regular' then
        -- 3 completed campaigns at this table (Q3 LOCKED), with the
        -- promised two-member gate: only completions whose snapshot
        -- member_count was >= 2 count. member_count is snapshotted
        -- into the campaign_completed payload at trigger time.
        select count(distinct (e.payload ->> 'campaign_id'))::integer
          into v_count
          from public.achievement_events e
         where e.user_id = v_ev.user_id
           and e.event_type = 'campaign_completed'
           and e.payload ->> 'party_id' = v_ev.payload ->> 'party_id'
           and coalesce(public.achievement_safe_int(e.payload, 'member_count'), 0) >= 2;
        v_ok := v_count >= 3;
      elsif v_def.state_rule = 'story_continues' then
        -- Q4 LOCKED, snapshot-based: everything comes from this
        -- story_started event's own payload (predecessor roster and
        -- new roster snapshotted at trigger time). No live reads of
        -- campaigns / campaign_members here.
        -- "Players" means people at the table, DM included: a duo of
        -- player + DM must be able to earn it.
        v_ok := (v_ev.payload ->> 'predecessor_campaign_id') is not null
          and coalesce(public.achievement_safe_int(v_ev.payload, 'overlap'), 0) >= 2
          and (v_ev.payload -> 'predecessor_members') ? v_ev.user_id::text
          and (v_ev.payload -> 'new_members') ? v_ev.user_id::text;
      elsif v_def.state_rule = 'story_worth_playing' then
        -- Another player started one of my published stories.
        -- INERT IN WAVE 1 (seventh hold review, 2026-12-06): the
        -- definition is inactive and no author event is emitted
        -- anywhere, so this branch can never award. It is kept
        -- (not deleted) so the rule survives for the day the badge
        -- returns with a start-flow binding. The sixth-hold
        -- design counted canonical author events (key
        -- 'story-copy:<source>:<campaign>'); roster events carry
        -- author_id NULL and can never count here.
        select count(distinct (e.payload ->> 'campaign_id'))::integer
          into v_count
          from public.achievement_events e
         where e.user_id = v_ev.user_id
           and e.event_type = 'story_started'
           and e.payload ->> 'author_id' = v_ev.user_id::text
           and e.payload ->> 'starter_id' is distinct from v_ev.user_id::text;
        v_ok := v_count >= 1;
      else
        raise exception 'unknown state_rule % for %.',
          v_def.state_rule, v_def.key;
      end if;
      if v_ok then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    else
      raise exception 'unknown rule_type % for %.',
        v_def.rule_type, v_def.key;
    end if;
    -- Merge point (fourth hold review, 2026-12-06): this line runs
    -- only if the whole definition block above completed without
    -- raising, so every award in v_def_new has a surviving insert
    -- behind it. An exception anywhere above skips this merge and
    -- the handler below reports the definition as skipped — its
    -- rolled-back awards never reach the recorder's return value.
    v_new := v_new || v_def_new;
  exception when others then
    -- Runtime guard (second hold review, 2026-12-06): one bad
    -- definition or malformed payload must not abort the gameplay
    -- transaction that emitted the event. The failing definition is
    -- skipped with a warning (visible in Postgres logs); the other
    -- definitions for this event still evaluate. The subtransaction
    -- rolls back any partial award the failed definition made, and
    -- its per-definition accumulator (v_def_new) is never merged
    -- into the returned list (fourth hold review, 2026-12-06), so
    -- the recorder cannot report a rolled-back award as earned.
    -- Migration-time validation + the definitions row trigger catch
    -- bad definitions at write time; this is the last line of
    -- defence, not the first.
    -- STRICT MODE (thirteenth hold review, 2026-12-07): the
    -- backfill must NOT fail soft — a warning there would let the
    -- recorder report an inserted event, the section count it,
    -- and the run finish, while on rerun the duplicate key returns
    -- without reevaluating. In strict mode the failure RAISES
    -- instead, so the calling section transaction rolls back
    -- whole and the run cannot complete until it is fixed.
    if coalesce(p_strict, false) then
      raise exception 'evaluate_achievements: definition % failed for event %: %',
        v_def.key, p_event_id, sqlerrm;
    end if;
    raise warning 'evaluate_achievements: skipping definition % for event %: %',
      v_def.key, p_event_id, sqlerrm;
  end;
  end loop;

  return v_new;
end;
$function$;

-- Single entry point for emitters (triggers + backfill). Inserts the
-- event (idempotent on the key), evaluates it in the same transaction,
-- and returns {"inserted": <boolean>, "awards": [{key, tier}, ...]}.
-- ROW LOCKS (ninth hold review, 2026-12-06; §5g, eleventh hold
-- review, 2026-12-07): this function takes NO row locks itself.
-- Multi-recipient emitters call it AFTER
-- achievement_lock_recipients(), so a row lock taken here would
-- come AFTER the advisory locks and break the party -> campaign ->
-- emitter -> recipients order. The triggers pre-lock instead
-- (achievement_pre_lock_campaign_chain() before the first
-- advisory lock; see the header FK rule), so by the time this
-- function runs the referenced rows are already locked by this
-- transaction and its INSERT's KEY SHARE locks are re-entrant
-- no-ops. Single-recipient emitters whose source-row write
-- already took the FK locks (character_created, table_joined,
-- campaign_ratings) need no extra call; spell_cast and
-- story_published pre-lock in their triggers. AND (§5g): the
-- event INSERT carries NO parent FKs at all — campaign_id and
-- party_id are inserted as NULL in the FK columns and merged
-- into the payload instead (payload keys win, nulls omitted).
-- That removes the last parent-row wait any achievement event
-- could take: the stats trigger's event insert can no longer
-- wait on a campaign/party row held by a story switch, on ANY
-- writer path — including direct browser UPDATEs, which take
-- no locks before the character row and cannot be fixed by
-- rewriting RPCs. The INSERT's only remaining FKs are user_id
-- (auth.users, never row-locked by gameplay) and character_id
-- (the character row itself, already locked by the write that
-- fired the trigger, or locked by the RPC on spell paths).
-- "inserted" says whether THIS call recorded the event (false on a
-- duplicate key, or when p_user_id is null); "awards" is what the
-- evaluator newly awarded for it, so a future toast can use it. The
-- backfill counts its inserted events from this return value, not
-- from before/after key probes (third hold review, 2026-12-06).
-- p_origin is 'live' for trigger emissions and 'backfill' for the
-- backfill run. An explicit NULL p_created_at falls back to now()
-- (it must not override the default with NULL).
create or replace function public.record_achievement_event(
  p_user_id uuid,
  p_event_type text,
  p_campaign_id uuid,
  p_party_id uuid,
  p_character_id uuid,
  p_payload jsonb,
  p_idempotency_key text,
  p_created_at timestamptz default now(),
  p_origin text default 'live',
  p_strict boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_event_id uuid;
  v_new jsonb := '[]'::jsonb;
  v_payload jsonb;
begin
  if p_user_id is null then
    return jsonb_build_object('inserted', false, 'awards', '[]'::jsonb);
  end if;
  if p_event_type is null or btrim(p_event_type) = '' then
    raise exception 'record_achievement_event requires an event_type.';
  end if;
  -- Per-user serialization: concurrent events for one user cannot both
  -- miss a tier count (e.g. two quests finishing at once). Transaction
  -- scoped (released at commit/rollback); per-user only, no
  -- source-table locks.
  perform pg_advisory_xact_lock(hashtext('achievement:' || p_user_id::text));
  -- §5g (eleventh hold review, 2026-12-07): the parent ids travel
  -- in the PAYLOAD, not in the FK columns. The payload's own keys
  -- win (an existing payload campaign_id, e.g. campaign_completed,
  -- is never overwritten) and null ids are omitted, so no
  -- campaign_id/party_id key appears unless it names a real row.
  v_payload := coalesce(p_payload, '{}'::jsonb);
  if p_campaign_id is not null and not (v_payload ? 'campaign_id') then
    v_payload := v_payload || jsonb_build_object('campaign_id', p_campaign_id);
  end if;
  if p_party_id is not null and not (v_payload ? 'party_id') then
    v_payload := v_payload || jsonb_build_object('party_id', p_party_id);
  end if;
  insert into public.achievement_events
    (user_id, event_type, campaign_id, party_id, character_id, payload,
     idempotency_key, created_at, origin)
  values
    (p_user_id, p_event_type, null, null, p_character_id,
     v_payload, p_idempotency_key,
     coalesce(p_created_at, now()), coalesce(p_origin, 'live'))
  -- Partial unique index: the arbiter must name its predicate, or
  -- Postgres rejects the ON CONFLICT clause outright.
  on conflict (idempotency_key) where idempotency_key is not null do nothing
  returning id into v_event_id;
  if not found then
    -- Duplicate key: this moment was already recorded. No re-evaluation;
    -- the first recording already awarded anything due. This is safe
    -- for the backfill ONLY because a strict-mode failure aborts the
    -- whole section transaction (thirteenth hold review, 2026-12-07):
    -- a section that failed inserted nothing, so a rerun's duplicate
    -- skip can only ever cover events whose first recording evaluated
    -- successfully.
    return jsonb_build_object('inserted', false, 'awards', '[]'::jsonb);
  end if;
  v_new := public.evaluate_achievements(v_event_id, p_strict);
  return jsonb_build_object('inserted', true, 'awards', v_new);
end;
$function$;

-- Safety net — the ONLY one (second hold review, 2026-12-06):
-- Transaction-wide recipient lock order (sixth hold review,
-- 2026-12-06). record_achievement_event() takes ONE user's advisory
-- lock per call. A multi-recipient emitter therefore takes several
-- locks in sequence, and a transaction that runs two emitters
-- (end-and-switch: completion, then activation) takes locks in
-- two passes whose recipient sets the first pass cannot know.
-- Per-emitter sorting alone cannot order that transaction.
-- The emitter lock closes the gap: it is ONE advisory xact lock
-- ('achievement:emitter'), taken by every multi-recipient emitter
-- BEFORE its first per-user lock and held for the whole
-- transaction. Two multi-recipient transactions serialize on it,
-- so they can never hold per-user locks in opposite orders at the
-- same time; a transaction that already holds it (the second
-- emitter in the same transaction) re-acquires it for free.
-- achievement_lock_recipients() is the only way multi-recipient
-- emitters take locks: it takes the emitter lock, then the FULL
-- recipient list for that emitter, sorted ascending, before the
-- emitter records its first event -- so the full recipient order
-- for that emitter is established before any of its locks are
-- acquired. Single-recipient emitters do NOT take the emitter
-- lock: they hold at most one achievement lock and never wait on
-- a second one, so they cannot deadlock with a multi-recipient
-- transaction (which waits only on the emitter lock or on a
-- per-user lock a single-recipient holder will release without
-- waiting on achievement locks itself). Row locks are still taken
-- before any advisory lock (party-first order in the RPCs).
create or replace function public.achievement_acquire_emitter_lock()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform pg_advisory_xact_lock(hashtext('achievement:emitter'));
end;
$function$;

create or replace function public.achievement_lock_recipients(
  p_user_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid;
begin
  -- Emitter lock first: establishes the transaction-wide order
  -- before the first per-user lock in this transaction is taken.
  perform public.achievement_acquire_emitter_lock();
  -- Then the full recipient list, ascending, deduplicated. The
  -- caller must pass the COMPLETE list for its emission pass --
  -- roster plus off-roster author, rater plus author, joiner plus
  -- inviter -- never a partial list followed by a second pass
  -- that adds a recipient sorting earlier than one already locked.
  for v_uid in
    select distinct uid from unnest(coalesce(p_user_ids, '{}'::uuid[])) as uid
     where uid is not null
     order by uid
  loop
    perform pg_advisory_xact_lock(hashtext('achievement:' || v_uid::text));
  end loop;
end;
$function$;

revoke all on function public.achievement_acquire_emitter_lock()
  from public, anon, authenticated;
revoke all on function public.achievement_lock_recipients(uuid[])
  from public, anon, authenticated;

-- Chain pre-lock (ninth hold review, 2026-12-06; recheck made
-- UNCONDITIONAL by the tenth, 2026-12-07): party, then
-- campaign, FOR NO KEY UPDATE — see the FK rule in the header.
-- The party id is read plain (no lock) from the campaign row,
-- the party row is locked, then the campaign row, then the
-- party id is re-read under the campaign lock and must match
-- the party just locked, or the transaction raises (fail
-- closed). campaigns.party_id is effectively immutable — the
-- Phase B guard rejects direct party_id writes — so a mismatch
-- should not occur in practice; the check exists so a move
-- between the plain read and the lock can never lock the wrong
-- party's row and then emit against it. The re-read runs
-- UNCONDITIONALLY (tenth hold review): the old code only
-- rechecked when the first read saw a party, so a null -> party
-- transition sailed through with no party row locked, and a
-- campaign deleted between the reads was never noticed. A
-- missing campaign row — at the first read or at the re-read —
-- fails closed instead of locking nothing and emitting against
-- a ghost. FOR NO KEY UPDATE (not FOR UPDATE): it conflicts
-- with the switch RPCs' FOR UPDATE (order established) and is
-- compatible with KEY SHARE (the FK inserts this chain makes,
-- and other chains' FK inserts, never wait on it). Call BEFORE
-- the first advisory lock in the transaction — quest_done,
-- campaign_completed, spell_cast, and story_published all call
-- it; see the FK rule for the chains that need no call.
create or replace function public.achievement_pre_lock_campaign_chain(
  p_campaign_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_party uuid;
  v_party_under_lock uuid;
begin
  if p_campaign_id is null then
    return;
  end if;
  select party_id into v_party
    from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'achievement: campaign % not found; refusing to emit against a missing campaign.', p_campaign_id;
  end if;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for no key update;
  end if;
  perform 1 from public.campaigns where id = p_campaign_id for no key update;
  -- TENTH HOLD REVIEW (2026-12-07): recheck UNCONDITIONALLY.
  -- The old code only rechecked when the first read saw a party,
  -- so a campaign that gained a party between the plain read and
  -- the campaign lock (null -> party) sailed through with no
  -- party row locked at all, and a campaign deleted between the
  -- reads was never noticed. The re-read below always runs: a
  -- missing row fails closed, and any party change — including
  -- null -> party — raises instead of emitting against the wrong
  -- (or unlocked) party.
  select party_id into v_party_under_lock
    from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'achievement: campaign % vanished mid-transaction; refusing to emit.', p_campaign_id;
  end if;
  if v_party_under_lock is distinct from v_party then
    raise exception 'achievement: campaign % moved parties mid-transaction; refusing to emit against a stale party.', p_campaign_id;
  end if;
end;
$function$;

revoke all on function public.achievement_pre_lock_campaign_chain(uuid)
  from public, anon, authenticated;

-- re-evaluate the caller's own recent events (e.g. after a missed
-- insert-time evaluation). Event replay ONLY: it never derives an
-- award from a source table, so it cannot invent history a missing
-- event never recorded. A missing event stays missing unless
-- authoritative evidence reconstructs it (that is the backfill's
-- job, with its provable-only rules — not a runtime reconcile).
-- Idempotent: awards use ON CONFLICT DO NOTHING, so re-running
-- never double-awards. p_days is clamped to 1..30 (default 7) so a
-- caller cannot ask for an unbounded scan.
create or replace function public.recheck_achievements(
  p_days integer default 7)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_ev record;
  v_new jsonb := '[]'::jsonb;
  v_one jsonb;
  v_days integer := greatest(least(coalesce(p_days, 7), 30), 1);
begin
  if auth.uid() is null then
    raise exception 'recheck_achievements requires a signed-in user.';
  end if;
  for v_ev in
    select id from public.achievement_events
     where user_id = auth.uid()
       and created_at >= now() - make_interval(days => v_days)
     order by created_at asc
  loop
    v_one := public.evaluate_achievements(v_ev.id);
    v_new := v_new || v_one;
  end loop;
  return v_new;
end;
$function$;

-- Migration-time validation for the rule registry. Raises on any
-- definition row (active or not) that the evaluator cannot run
-- honestly. This runs at migration time (see the post-check DO
-- block), NOT per event — so a malformed definition can never abort
-- a gameplay write; the migration fails instead, before any event
-- is recorded. evaluate_achievements itself only raises for an
-- unknown rule_type / state_rule.
--
-- Two entry points (third hold review, 2026-12-06):
--   * validate_achievement_definition_row(p_def) validates ONE row.
--     The BEFORE trigger on achievement_definitions calls it with
--     NEW — the row being written. (The old trigger called the
--     whole-registry validator, which only ever saw STORED rows:
--     on INSERT the new row was not in the table yet, and on UPDATE
--     the stored row was the OLD one — so a malformed NEW row
--     sailed straight through. Validating NEW is the whole point.)
--   * validate_achievement_definitions() loops the stored registry
--     through the same row check, for migration-time validation.
create or replace function public.validate_achievement_definition_row(
  p_def public.achievement_definitions)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_step integer;
  v_prev integer;
begin
    -- Every rule type fires on an event_type: a definition with no
    -- event_type can never be loaded by the evaluator, so it is
    -- rejected here instead of sitting in the registry looking live.
    if p_def.event_type is null or btrim(p_def.event_type) = '' then
      raise exception 'achievement definition % (%): event_type is required.',
        p_def.key, p_def.rule_type;
    end if;

    if p_def.rule_type = 'count_distinct'
       and (p_def.distinct_field is null
            or btrim(p_def.distinct_field) = '') then
      raise exception 'achievement definition % (count_distinct): distinct_field is required.',
        p_def.key;
    end if;

    if p_def.rule_type = 'event_flag'
       and (p_def.flag_field is null or btrim(p_def.flag_field) = '') then
      raise exception 'achievement definition % (event_flag): flag_field is required.',
        p_def.key;
    end if;

    if p_def.tier_steps is not null then
      -- tier_steps values must be integers >= 1 (integer[] by type).
      foreach v_step in array p_def.tier_steps loop
        if v_step < 1 then
          raise exception 'achievement definition %: tier_steps must be >= 1 (got %).',
            p_def.key, v_step;
        end if;
      end loop;
    end if;

    if p_def.rule_type in ('count_events', 'count_distinct') then
      if p_def.tier_steps is null or cardinality(p_def.tier_steps) = 0 then
        raise exception 'achievement definition % (%): tier_steps must be non-empty.',
          p_def.key, p_def.rule_type;
      end if;
      v_prev := null;
      foreach v_step in array p_def.tier_steps loop
        if v_step <= 0 then
          raise exception 'achievement definition %: tier_steps must be > 0 (got %).',
            p_def.key, v_step;
        end if;
        if v_prev is not null and v_step <= v_prev then
          raise exception 'achievement definition %: tier_steps must be strictly ascending.',
            p_def.key;
        end if;
        v_prev := v_step;
      end loop;
    end if;

    if p_def.rule_type = 'threshold' then
      -- A bare threshold can never award: the evaluator only awards
      -- from tier_steps (a list) or tier_step (a step + cap). A
      -- threshold-only row would sit in the registry looking live
      -- while no event could ever earn it, so it is rejected here
      -- (second hold review, 2026-12-06). `threshold` is
      -- documentation of the first tier, not an award path.
      if p_def.tier_steps is null and p_def.tier_step is null then
        raise exception 'achievement definition % (threshold): needs tier_steps or tier_step; a bare threshold cannot award.',
          p_def.key;
      end if;
      if p_def.tier_step is not null and p_def.tier_step <= 0 then
        raise exception 'achievement definition %: tier_step must be > 0 (got %).',
          p_def.key, p_def.tier_step;
      end if;
      if p_def.tier_cap is not null
         and p_def.tier_step is not null
         and p_def.tier_cap < p_def.tier_step then
        raise exception 'achievement definition %: tier_cap (%) must be >= tier_step (%).',
          p_def.key, p_def.tier_cap, p_def.tier_step;
      end if;
      -- A threshold awards from a payload field (third hold review,
      -- 2026-12-06): value_source 'max_gold_on_hand' is retired —
      -- the evaluator never reads live balances, so no definition
      -- may use it.
      if p_def.value_field is null then
        raise exception 'achievement definition % (threshold): needs value_field (a payload field).',
          p_def.key;
      end if;
      if p_def.value_source = 'max_gold_on_hand' then
        raise exception 'achievement definition % (threshold): value_source ''max_gold_on_hand'' is retired (2026-12-06); the evaluator never reads live balances.',
          p_def.key;
      end if;
    end if;

    if p_def.rule_type = 'state_check'
       and (p_def.state_rule is null or btrim(p_def.state_rule) = '') then
      raise exception 'achievement definition % (state_check): state_rule is required.',
        p_def.key;
    end if;

    if p_def.payload_filter is not null
       and jsonb_typeof(p_def.payload_filter) <> 'object' then
      raise exception 'achievement definition %: payload_filter must be a JSON object.',
        p_def.key;
    end if;
end;
$function$;

create or replace function public.validate_achievement_definitions()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_def public.achievement_definitions;
begin
  for v_def in select * from public.achievement_definitions loop
    perform public.validate_achievement_definition_row(v_def);
  end loop;
end;
$function$;

-- ============================================================================
-- 4. RLS + grants (Phase B style: explicit revokes, exact grants)
-- ============================================================================

alter table public.achievement_events enable row level security;
alter table public.achievement_definitions enable row level security;

drop policy if exists "Own events read" on public.achievement_events;
create policy "Own events read" on public.achievement_events
  for select using (user_id = auth.uid());

drop policy if exists "Definitions read" on public.achievement_definitions;
create policy "Definitions read" on public.achievement_definitions
  for select using (auth.uid() is not null);

-- No INSERT / UPDATE / DELETE policies on either table: only
-- security-definer functions write them.
revoke all on public.achievement_events from public, anon, authenticated;
revoke all on public.achievement_definitions from public, anon, authenticated;
grant select on public.achievement_events to authenticated;
grant select on public.achievement_definitions to authenticated;

revoke all on function public.record_achievement_event(
  uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)
  from public, anon, authenticated;
revoke all on function public.evaluate_achievements(uuid, boolean)
  from public, anon, authenticated;
revoke all on function public.recheck_achievements(integer)
  from public, anon;
grant execute on function public.recheck_achievements(integer)
  to authenticated;

-- reconcile_achievements() is DELETED by the second hold review
-- (2026-12-06): no grant, and any copy left by an earlier draft run
-- is dropped so a stale overload cannot survive beside this chunk.
drop function if exists public.reconcile_achievements();

-- Effective EXECUTE on EVERY overload (second hold review,
-- 2026-12-06): the 10-arg signature above is the only one this chunk
-- creates, but record_achievement_event's defaults also make it
-- callable with fewer arguments, and an earlier draft may have left
-- a shorter overload behind. Revoking one signature is not enough:
-- loop pg_proc and revoke execute on every overload of the two
-- server-only entry points.
do $do$
declare
  v_fn record;
begin
  for v_fn in
    select p.oid
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('record_achievement_event', 'evaluate_achievements')
  loop
    -- REVOKE takes a function name, not an oid variable, so the
    -- revoke is built dynamically from the regprocedure identity
    -- (which carries the argument list, so each overload is exact).
    execute format('revoke all on function %s from public, anon, authenticated',
                   v_fn.oid::regprocedure);
  end loop;
end
$do$;

-- Runtime guard for later edits (second hold review, 2026-12-06;
-- tightened by the third, 2026-12-06): migration-time validation
-- does not protect a definition edited or inserted AFTER the
-- migration runs. A BEFORE trigger validates the NEW row on every
-- insert/update, so a malformed definition can never be saved. (The
-- old trigger re-validated the whole stored registry instead — which
-- never saw NEW at all — so a malformed insert or update sailed
-- through.) The evaluator's per-definition exception guard is the
-- backstop if one ever slips through.
create or replace function public.trg_validate_achievement_definition()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  -- Validate NEW, not the stored rows: on INSERT the new row is not
  -- in the table yet, and on UPDATE the stored row is the OLD one.
  perform public.validate_achievement_definition_row(new);
  return new;
end;
$function$;

drop trigger if exists validate_achievement_definition
  on public.achievement_definitions;
create trigger validate_achievement_definition
  before insert or update on public.achievement_definitions
  for each row execute function public.trg_validate_achievement_definition();

-- ============================================================================
-- 5. Emitters — triggers on the tables where the thing already happens
-- ============================================================================

-- --- Characters -----------------------------------------------------------
-- One INSERT trigger covers both creation paths: vault creation (direct
-- browser INSERT, the only browser INSERT Phase B allows) and seated
-- creation (create_character_at_table RPC). Companions (no owner, or
-- player slot npc_*) never earn player achievements.
create or replace function public.trg_achievement_character_created()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.user_id is null then
    return new;
  end if;
  if left(coalesce(new.player, ''), 4) = 'npc_' then
    return new;
  end if;
  perform public.record_achievement_event(
    new.user_id, 'character_created',
    new.campaign_id, new.party_id, new.id,
    jsonb_build_object(
      'class', new.class, 'gold', coalesce(new.gold, 0),
      'level', coalesce(new.level, 1)),
    'character:' || new.id::text);
  if coalesce(new.gold, 0) >= 500
     and coalesce(new.dismissed, false) = false then
    -- Created already holding 500+ GP: the gold balance counts from now.
    -- Eligibility-gated (fourth hold review, 2026-12-06): a dismissed
    -- character's balance is not an awardable balance. A dismissed
    -- character created holding 600 GP earns nothing until it is
    -- un-dismissed (the eligibility event in the stats trigger).
    perform public.record_achievement_event(
      new.user_id, 'gold_gained',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'amount', new.gold, 'gold_from', 0, 'gold_to', new.gold),
      'character-gold:' || new.id::text);
  end if;
  if coalesce(new.level, 1) >= 5 then
    -- DECISION (fourth hold review, 2026-12-06): creation at level
    -- 5+ DOES qualify for Seasoned Adventurer. A starting level is
    -- a level reached, not a level about to be reached — so creation
    -- emits a level_changed event (level_from null) under its own
    -- key, and the threshold evaluator awards tier 5 (and 10/15/20
    -- for a higher starting level) at creation. Without this the
    -- badge waited for a later level change that might never come.
    perform public.record_achievement_event(
      new.user_id, 'level_changed',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'level_from', null, 'level_to', new.level),
      'level-start:' || new.id::text);
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_character_created
  on public.characters;
create trigger achievements_character_created
  after insert on public.characters
  for each row execute function public.trg_achievement_character_created();

-- Level / gold changes arrive through apply_character_change and
-- undo_character_change (seated RPCs — both party-first, party
-- FOR UPDATE then character, so already serialized against the
-- switch RPCs) and through direct sheet UPDATEs: the character
-- editor save (a seated DM/owner can change level/gold/dismissed
-- there) and vault edits (party/campaign null, so the recorder
-- inserts null parents). One UPDATE trigger sees them all — and
-- the direct browser UPDATEs take NO locks at all before the
-- character row, which is the case the tenth-hold spell fix
-- could not close. §5g (eleventh hold review, 2026-12-07)
-- closes it in the recorder instead: the event INSERT carries
-- no parent FKs (ids in the payload), so this trigger needs no
-- pre-lock on ANY writer path, and no pre-lock helper is added
-- here — inside an AFTER UPDATE trigger it would still be too
-- late, the character row is already held. Gold only fires on
-- an increase; the evaluator reads the
-- balance from the event payload (gold_to), never a live re-read
-- (Q1: current gold on hand; third hold review, 2026-12-06).
-- Keys carry the from/to values AND the transaction id
-- (txid_current()): a direct sheet UPDATE may not bump revision, so
-- the key must not depend on it — and a repeated identical
-- transition (100 -> 500, spend to 100, 100 -> 500 again) is a new
-- occurrence, not a duplicate of the first (fourth hold review,
-- 2026-12-06). Two recordings of the SAME transition in the SAME
-- transaction still share one key, so the idempotency still holds
-- where it should.
-- Eligibility flips are covered too: when a character stops being
-- dismissed, or stops being an npc_* companion, a gold event is
-- emitted so a character already holding 500+ GP gets evaluated
-- the moment it becomes eligible. Gold increases WHILE dismissed
-- emit nothing (fourth hold review, 2026-12-06): a dismissed
-- character's balance is not an awardable balance.
-- SIXTH HOLD REVIEW (2026-12-06) -- ONE gold event per update,
-- and the same final-row eligibility check everywhere. The old
-- trigger had two independent gold branches, so ONE update that
-- both restored eligibility (undismiss) AND increased gold fired
-- BOTH a gain event and an eligibility snapshot for the same
-- balance -- two events for one awardable moment. Worse, the
-- npc-slot exit branch had no final-row check at all: a character
-- leaving an npc_* slot while STILL dismissed got an eligibility
-- event, although the creation and increase branches both gate
-- on the final row not being dismissed. The trigger below is now
-- a single gold decision: compute final-row eligibility once
-- (owner, not npc_*, not dismissed), compute whether this update
-- restored eligibility, and emit AT MOST ONE gold_gained event --
-- the eligibility event when eligibility was restored (carrying
-- gold_from = the old balance and gold_to = the new balance, so
-- an increase in the same update is inside that one event),
-- otherwise the gain event when gold increased while eligible.
create or replace function public.trg_achievement_character_stats()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_eligible boolean;
  v_became_eligible boolean;
  v_gold_increased boolean;
begin
  if new.user_id is null then
    return new;
  end if;
  if left(coalesce(new.player, ''), 4) = 'npc_' then
    return new;
  end if;
  if new.level is distinct from old.level then
    perform public.record_achievement_event(
      new.user_id, 'level_changed',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'level_from', old.level, 'level_to', new.level),
      'level:' || new.id::text
        || ':' || coalesce(old.level, 0)::text
        || ':' || coalesce(new.level, 0)::text
        || ':' || txid_current()::text);
  end if;
  -- SINGLE gold decision (sixth hold review, 2026-12-06). Final-row
  -- eligibility, the same check the creation branch and the gain
  -- branch both use: this row is awardable only if it is owned,
  -- not in an npc_* slot, and not dismissed AFTER this update.
  -- (The early returns above already excluded a NULL owner and a
  -- NEW npc_* slot, so v_eligible here is just the dismissed
  -- check -- but it is written out so the npc-exit branch can no
  -- longer silently skip it.) v_became_eligible covers both ways
  -- eligibility is restored: undismissed, or moved out of an
  -- npc_* slot. At most ONE event follows, in this order:
  --   1. eligibility restored and the final row is eligible:
  --      ONE eligibility event, with gold_from = old balance and
  --      gold_to = new balance. An increase in the SAME update is
  --      inside this event (amount = the increase, or 0) -- it
  --      does NOT also fire the gain branch below.
  --   2. otherwise, gold increased while eligible: ONE gain event.
  --   3. otherwise: no gold event (increase while dismissed, or
  --      eligibility restored while the final row is still
  --      ineligible -- e.g. out of an npc_* slot but still
  --      dismissed -- or no increase at all while already eligible).
  -- The key carries the balance and the transaction id, not
  -- revision (fourth hold review, 2026-12-06): revision may not
  -- move on an undismiss, so a revision key could swallow a
  -- second eligibility event after the balance changed while
  -- dismissed (which itself records nothing).
  v_eligible := coalesce(new.dismissed, false) = false;
  v_became_eligible :=
    (coalesce(old.dismissed, false) is true
        and coalesce(new.dismissed, false) is false)
     or (left(coalesce(old.player, ''), 4) = 'npc_'
        and left(coalesce(new.player, ''), 4) <> 'npc_');
  v_gold_increased := coalesce(new.gold, 0) > coalesce(old.gold, 0);
  if v_became_eligible and v_eligible then
    perform public.record_achievement_event(
      new.user_id, 'gold_gained',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'amount', greatest(coalesce(new.gold, 0) - coalesce(old.gold, 0), 0),
        'gold_from', coalesce(old.gold, 0),
        'gold_to', coalesce(new.gold, 0),
        'snapshot', true),
      'gold-eligibility:' || new.id::text
        || ':' || coalesce(new.gold, 0)::text
        || ':' || txid_current()::text);
  elsif v_gold_increased and v_eligible then
    perform public.record_achievement_event(
      new.user_id, 'gold_gained',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'amount', coalesce(new.gold, 0) - coalesce(old.gold, 0),
        'gold_from', coalesce(old.gold, 0),
        'gold_to', coalesce(new.gold, 0)),
      'gold:' || new.id::text
        || ':' || coalesce(old.gold, 0)::text
        || ':' || coalesce(new.gold, 0)::text
        || ':' || txid_current()::text);
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_character_stats
  on public.characters;
create trigger achievements_character_stats
  after update of level, gold, dismissed, player on public.characters
  for each row execute function public.trg_achievement_character_stats();

-- --- Spells ----------------------------------------------------------------
-- spend_spell_slot / log_cantrip_cast / log_ritual_cast all log a
-- character_changes row (kinds slot / cantrip / ritual). One trigger
-- on that log sees all three. The RPC bodies ARE rewritten (§5f,
-- tenth hold review, 2026-12-07): they lock the campaign row
-- before the character row, so the chain-helper call in the
-- trigger below is a re-entrant no-op on those paths and a
-- backstop for any other character_changes writer.
create or replace function public.trg_achievement_spell_cast()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user uuid;
  v_player text;
begin
  if new.kind not in ('slot', 'cantrip', 'ritual') then
    return new;
  end if;
  select user_id, player into v_user, v_player
    from public.characters where id = new.character_id;
  if v_user is null then
    return new;
  end if;
  if left(coalesce(v_player, ''), 4) = 'npc_' then
    return new;
  end if;
  -- CHAIN PRE-LOCK (ninth hold review, 2026-12-06): the
  -- spell_cast event USED TO reference the campaign (KEY SHARE
  -- on the campaign row at the recorder's INSERT), and the
  -- recorder takes the caster's advisory lock BEFORE that
  -- INSERT — so a cast racing a story switch holding the
  -- campaign FOR UPDATE could hold the user lock the switch's
  -- phase E waits on while waiting on the campaign KEY SHARE.
  -- SUPERSEDED IN PART by §5g (eleventh hold review,
  -- 2026-12-07): the recorder now inserts NULL campaign /
  -- party FKs (ids in the payload), so the event INSERT takes
  -- no campaign KEY SHARE any more. The chain call stays as a
  -- backstop ordering (party, then campaign, FOR NO KEY
  -- UPDATE), before the recorder call takes any advisory lock.
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  perform public.record_achievement_event(
    v_user, 'spell_cast',
    new.campaign_id, null, new.character_id,
    jsonb_build_object(
      'spell', new.meta ->> 'spell',
      'kind', case new.kind when 'slot' then 'slot'
               when 'cantrip' then 'cantrip' else 'ritual' end,
      'level', new.amount),
    'change:' || new.id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_spell_cast
  on public.character_changes;
create trigger achievements_spell_cast
  after insert on public.character_changes
  for each row execute function public.trg_achievement_spell_cast();

-- --- Quests ----------------------------------------------------------------
-- set_quest_status is the only writer (direct writes are guarded), and
-- maybe_auto_complete_campaign fires on the same status change. The
-- trigger awards every current campaign member (see A3/A4: live awards
-- are exact; only backfill history is approximate).
-- LOCK ORDER (second hold review, 2026-12-06): recipients are looped
-- in ASCENDING user_id order, so concurrent quest completions take
-- the same users' advisory locks in the same order. The nested
-- campaign completion below (maybe_auto_complete_campaign sets
-- completed_at in this same transaction) re-locks the same members
-- in the same order — advisory xact locks are re-entrant within a
-- transaction, so the nested completion cannot deadlock against the
-- quest that caused it. Tests assert the events/tiers immediately
-- after commit, BEFORE any recheck runs.
-- Reopen decision: a quest re-completed after reopening credits the
-- members present at re-completion — but the same user + quest can
-- never count twice, because the idempotency key is
-- 'quest-done:<quest>:<user>' and the second recording is a no-op.
create or replace function public.trg_achievement_quest_done()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_member record;
begin
  if new.status is distinct from 'Done' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status is not distinct from 'Done' then
    return new;
  end if;
  -- SOURCE-ROW LOCKS FIRST (eighth hold review, 2026-12-06;
  -- party added by the ninth, 2026-12-06): party, then campaign,
  -- FOR NO KEY UPDATE, BEFORE any achievement lock is taken.
  -- The eighth-hold version locked only the campaign row, and
  -- the nested completion's snapshot/event INSERTs still needed
  -- a KEY SHARE lock on the PARTY row — which conflicts with a
  -- story switch holding the party FOR UPDATE. A switch waiting
  -- on the campaign row while the quest chain waited on the
  -- party KEY SHARE was the deadlock the eighth hold moved
  -- rather than removed. The chain helper locks the party first
  -- (same order as the switch: party, then campaign), so
  -- whichever transaction holds the party row first, the other
  -- waits before taking any advisory lock. The quest row itself
  -- is already locked by set_quest_status's UPDATE; the
  -- auto-complete UPDATE below re-locks the already-locked
  -- campaign row.
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  -- Full recipient order BEFORE the first emitter acquires a lock
  -- (sixth hold review, 2026-12-06): the emitter lock first, then
  -- every member, ascending. The nested campaign completion in this
  -- same transaction re-acquires the emitter lock (re-entrant) and
  -- the same members in the same order.
  perform public.achievement_lock_recipients(
    array(select user_id from public.campaign_members
           where campaign_id = new.campaign_id order by user_id));
  for v_member in
    select user_id from public.campaign_members
     where campaign_id = new.campaign_id
     order by user_id
  loop
    perform public.record_achievement_event(
      v_member.user_id, 'quest_done',
      new.campaign_id, null, null,
      jsonb_build_object('quest_id', new.id, 'title', new.title),
      'quest-done:' || new.id::text || ':' || v_member.user_id::text);
  end loop;
  return new;
end;
$function$;

drop trigger if exists achievements_quest_done on public.quests;
create trigger achievements_quest_done
  after insert or update of status on public.quests
  for each row execute function public.trg_achievement_quest_done();

-- --- Campaign completion ---------------------------------------------------
-- Fires on completed_at being set, whether by auto-complete
-- (maybe_auto_complete_campaign) or manual set_campaign_complete.
-- One event per member; role comes from that member's
-- campaign_members.role at completion time ('owner'/'dm' -> 'dm',
-- 'player' -> 'player') — never from campaigns.owner_id or the
-- current party_members role, both of which can misstate who ran it.
-- member_count is snapshotted here for the table_regular two-member gate.
-- COMPLETION SNAPSHOT (second hold review, 2026-12-06): the same
-- trigger writes one row into campaign_completion_snapshots with the
-- roster + roles + member count as they stand AT COMPLETION. The
-- story_started trigger reads that row for the predecessor; it never
-- re-reads campaign_members at start time, so members leaving or
-- joining between a completion and the next start cannot rewrite
-- history. The snapshot row is never updated (a campaign completes
-- once: the guard below returns early if completed_at was set).
-- LOCK ORDER: recipients looped in ascending user_id order (same
-- rule as every multi-recipient emitter; see the header note).
create or replace function public.trg_achievement_campaign_completed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_member record;
  v_role text;
  v_member_count integer;
  v_member_ids jsonb;
  v_roles jsonb;
begin
  if old.completed_at is not null or new.completed_at is null then
    return new;
  end if;
  -- CHAIN PRE-LOCK (ninth hold review, 2026-12-06): party, then
  -- campaign, FOR NO KEY UPDATE, BEFORE the snapshot INSERT
  -- below — the snapshot references the party (KEY SHARE on the
  -- party row) and the events reference party + campaign, and
  -- this trigger fires on the manual-complete path too, where
  -- no quest trigger has locked anything yet. Without this call
  -- a manual completion racing a story switch could deadlock
  -- exactly the way the eighth-hold quest chain did.
  perform public.achievement_pre_lock_campaign_chain(new.id);
  select count(*)::integer into v_member_count
    from public.campaign_members where campaign_id = new.id;
  select coalesce(jsonb_agg(user_id order by user_id), '[]'::jsonb),
         coalesce(jsonb_object_agg(user_id::text,
                    case when role in ('owner', 'dm') then 'dm' else 'player' end),
                  '{}'::jsonb)
    into v_member_ids, v_roles
    from public.campaign_members where campaign_id = new.id;
  insert into public.campaign_completion_snapshots
    (campaign_id, party_id, completed_at, member_ids, roles, member_count)
  values
    (new.id, new.party_id, new.completed_at,
     coalesce(v_member_ids, '[]'::jsonb),
     coalesce(v_roles, '{}'::jsonb), v_member_count)
  on conflict (campaign_id) do nothing;
  -- Full recipient order BEFORE the first emitter acquires a lock
  -- (sixth hold review, 2026-12-06): emitter lock first, then
  -- every member, ascending. In the end-and-switch transaction
  -- this is the FIRST emitter; the activation emitter that follows
  -- in the same transaction re-acquires the emitter lock instead
  -- of taking per-user locks in a second, unknown order.
  perform public.achievement_lock_recipients(
    array(select user_id from public.campaign_members
           where campaign_id = new.id order by user_id));
  for v_member in
    select user_id, role from public.campaign_members
     where campaign_id = new.id
     order by user_id
  loop
    if v_member.role in ('owner', 'dm') then
      v_role := 'dm';
    else
      v_role := 'player';
    end if;
    perform public.record_achievement_event(
      v_member.user_id, 'campaign_completed',
      new.id, new.party_id, null,
      jsonb_build_object(
        'campaign_id', new.id, 'party_id', new.party_id, 'role', v_role,
        'member_count', v_member_count),
      'campaign-completed:' || new.id::text || ':' || v_member.user_id::text);
  end loop;
  return new;
end;
$function$;

drop trigger if exists achievements_campaign_completed
  on public.campaigns;
create trigger achievements_campaign_completed
  after update of completed_at on public.campaigns
  for each row execute function public.trg_achievement_campaign_completed();

-- --- Stories: publish + copy ----------------------------------------------
create or replace function public.trg_achievement_story_published()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.shared is not true or coalesce(old.shared, false) is true then
    return new;
  end if;
  -- CHAIN PRE-LOCK (ninth hold review, 2026-12-06): same shape
  -- as spell_cast — the story_published event references the
  -- campaign, and the recorder takes the owner's advisory lock
  -- before the INSERT that needs the campaign KEY SHARE. Lock
  -- the chain first, before any advisory lock.
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  perform public.record_achievement_event(
    new.owner_id, 'story_published',
    new.campaign_id, null, null,
    jsonb_build_object('story_id', new.id),
    'story-published:' || new.id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_story_published on public.stories;
create trigger achievements_story_published
  after update of shared on public.stories
  for each row execute function public.trg_achievement_story_published();

-- DEFERRED (seventh hold review, 2026-12-06): the copy trigger
-- is REMOVED. copy_shared_story inserts a stories row with
-- source_story_id set, but a copy row cannot prove the initiator
-- SELECTED that story at activation — a single copy linked to a
-- campaign is not proof of selection, especially when the copy
-- arrives AFTER the activation. The sixth-hold design emitted the
-- author event from whichever of (copy, activation) happened
-- second; the seventh hold found that inference is not
-- authoritative, so a_story_worth_playing is deferred and NO
-- author event is emitted from either path. The activation
-- trigger below still records the association in
-- achievement_story_activations as an audit row, but nothing
-- awards from it. Drop the trigger and function if a previous
-- draft installed them, so a stale copy trigger can never emit
-- an author event for a deferred badge.
drop trigger if exists achievements_story_copied on public.stories;
drop function if exists public.trg_achievement_story_copied();

-- --- Story started at a table ----------------------------------------------
-- Both start paths end by pointing the party at the new active story:
-- create_party_campaign (new campaign) and set_party_active_campaign
-- (switch to a saved one). They do NOT agree on ordering:
-- create_party_campaign inserts campaign_members BEFORE updating
-- parties.active_campaign_id, but set_party_active_campaign updates
-- parties.active_campaign_id BEFORE inserting campaign_members. So a
-- trigger on parties.active_campaign_id CANNOT see the new
-- campaign_members on the switch path -- the roster snapshot here
-- comes from party_members (the current roster), which is correct
-- on both start paths.
--
-- GENUINE START ONLY (second hold review, 2026-12-06). A switch back
-- to a campaign that already started at this table is a RESUME, not
-- a start: campaigns.first_started_at is set on first start, and a
-- resume emits NO story_started event at all -- even when a completed
-- predecessor with >= 2 overlapping players exists. A resume is not
-- "the next story", it is the old story again.
--
-- AMBIGUOUS PRE-LAUNCH ACTIVATION (third hold review, 2026-12-06).
-- A campaign created before the tracker launched (created_at <
-- achievement_tracker_launch.launched_at) with first_started_at
-- still NULL may already have started before launch: section 7 found
-- no evidence for it (its characters have since moved to another
-- active campaign, it is not currently active, it never completed).
-- The write path cannot prove this activation is a genuine first
-- start, so it is recorded but with NO predecessor, so
-- the_story_continues cannot fire from it (fourth hold review,
-- 2026-12-06: an ambiguous start is ineligible). Only a
-- post-launch campaign, whose first activation this trigger
-- witnesses, gets a predecessor. a_story_worth_playing is
-- deferred outright (seventh hold review, 2026-12-06) and earns
-- from no activation at all. If the launch marker is missing,
-- the activation is treated as ambiguous (fail closed).
--
-- SERVER-RECORDED ASSOCIATION (sixth hold review, 2026-12-06;
-- DEFERRED by the seventh, 2026-12-06). a_story_worth_playing is
-- awarded from NOTHING in wave 1: the association below is
-- recorded as an AUDIT row only, and no author event is emitted
-- from it. The association is still written by THIS trigger at
-- genuine first activation: (source story, campaign,
-- initiating account). The initiating account is auth.uid() at
-- activation time -- the session user who caused the activation
-- through create_party_campaign / set_party_active_campaign. It
-- is NEVER campaigns.owner_id: the owner is the campaign's creator
-- and may not be the account that switched the party to it, and
-- campaigns.starter_id is a catalog id, not a user id at all
-- (fourth hold review, 2026-12-06). If auth.uid() is NULL (a
-- diagnostic SQL activation with no session), the starter is NULL
-- and no author event is emitted -- fail closed; the roster events
-- for the_story_continues still emit, because that badge needs
-- only the rosters, not the starter.
-- The source story is resolved deterministically: exactly ONE
-- stories row with source_story_id set may point at this campaign.
-- Zero copies means this is not a board start (no author). MORE
-- THAN ONE copy row means the source is ambiguous -- the trigger
-- emits no author event rather than picking one with an unordered
-- LIMIT 1 (sixth hold review, 2026-12-06). The old LIMIT 1 pick
-- is gone: it silently chose whichever copy row Postgres returned
-- first when a campaign had several.
-- the_story_continues is kept SEPARATE from the (deferred) author
-- award: the roster events carry author_id NULL and the
-- predecessor / new roster snapshot only. There is NO author
-- event in wave 1 (seventh hold review, 2026-12-06): a roster
-- event can never earn a_story_worth_playing, and no other
-- story_started event carries author_id, so the evaluator's
-- story_worth_playing branch — inert while the definition is
-- inactive — can never count one.
--
-- ELIGIBLE PREDECESSOR (second hold review, 2026-12-06). The
-- predecessor is the campaign that was active IMMEDIATELY before
-- this switch (old.active_campaign_id) -- not "the latest completed
-- campaign at the party". An unfinished story saved in between must
-- not let an older completion stand in for it. The predecessor must
-- be completed (completed_at not null) at trigger time; in the 'end'
-- flow the old campaign's completed_at is set to now() in this same
-- transaction (now() is the transaction start), so the check sees it.
-- The predecessor's roster + roles come from its
-- campaign_completion_snapshots row, written at completion time --
-- never from live campaign_members, so members leaving or joining
-- between the completion and this start cannot rewrite history. If
-- no snapshot row exists (the predecessor completed before the
-- tracker launched), the start is still recorded (for the roster
-- record) but the predecessor fields stay empty and
-- the_story_continues cannot fire: fail closed.
-- The payload is a SNAPSHOT taken at trigger time. The evaluator
-- reads only this payload -- it never re-reads campaigns /
-- campaign_members, so later membership changes cannot rewrite
-- history.
-- LOCK ORDER (seventh hold review, 2026-12-06): the roster is
-- locked in ascending user_id order BEFORE the first event is
-- recorded, via achievement_lock_recipients() -- emitter lock
-- first, then every recipient. There is no author event any more
-- (deferred), so the roster IS the whole recipient list. In the
-- end-and-switch transaction the completion emitter already holds
-- the emitter lock, so this re-acquires it (re-entrant); and the
-- source-row locks (party, old campaign, new campaign) were all
-- taken by the start RPC's pre-lock (§5c) before either emitter
-- fired, so the first_started_at UPDATE above runs on an
-- already-locked row.
-- CANONICAL AUTHOR-EVENT KEY — RETIRED (seventh hold review,
-- 2026-12-06). The sixth-hold design gave the author event the
-- canonical key 'story-copy:<source>:<campaign>' in both paths so
-- the two paths deduped to one event. That dedup fixed the
-- double-count, but it did not fix the PROOF: a copy row still
-- does not prove the initiator selected that story. So there is
-- no author event at all in wave 1, and no 'story-copy:' key is
-- emitted anywhere in this chunk (the §6 post-check asserts it).
-- When the badge returns, the start flow must bind source story
-- + campaign + initiator at start time, and the key for that
-- bound association should be defined then — do not resurrect
-- the copy-keyed event without that binding.
create or replace function public.trg_achievement_story_started()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_rec record;
  v_key text;
  -- INITIATING account (sixth hold review, 2026-12-06): auth.uid()
  -- at activation time. campaigns.owner_id is the creator, NOT
  -- the initiator, and campaigns.starter_id is a catalog id --
  -- neither may go in the payload as starter_id: the evaluator
  -- compares payload starter_id against user ids to exclude
  -- self-starts, and a catalog id would never match, so an author
  -- starting their own story would wrongly earn
  -- a_story_worth_playing (fourth hold review, 2026-12-06).
  v_starter_user uuid;
  v_source uuid;
  v_author uuid;
  v_copy_count integer;
  v_pred uuid;
  v_pred_completed timestamptz;
  v_pred_members jsonb;
  v_pred_roles jsonb;
  v_new_members jsonb;
  v_overlap integer;
  v_already_started boolean;
  v_launched_at timestamptz;
  v_created_at timestamptz;
  v_ambiguous boolean;
begin
  if new.active_campaign_id is null then
    return new;
  end if;
  if old.active_campaign_id is not distinct from new.active_campaign_id then
    return new;
  end if;
  -- Resume check FIRST: a campaign that already started at this
  -- table is being switched back to. No event, no award.
  select exists (
    select 1 from public.campaigns
     where id = new.active_campaign_id
       and first_started_at is not null)
    into v_already_started;
  if coalesce(v_already_started, false) then
    return new;
  end if;
  -- Genuine start: mark it, so a later switch back is a resume.
  update public.campaigns
     set first_started_at = now()
   where id = new.active_campaign_id
     and first_started_at is null;
  -- AMBIGUOUS PRE-LAUNCH ACTIVATION (third hold review, 2026-12-06,
  -- extended by the fourth, 2026-12-06, to story_worth_playing):
  -- a campaign created before the tracker launched, with
  -- first_started_at still NULL (section 7 found no evidence for it),
  -- may already have started before launch. The write path cannot
  -- prove this activation is a genuine first start, so the
  -- predecessor lookup below is skipped for it AND the author is
  -- blanked: the start is still recorded (so the members'
  -- story_continues state is visible) but with NO predecessor, so
  -- the_story_continues cannot fire from it.
  -- a_story_worth_playing is deferred outright (seventh hold
  -- review, 2026-12-06) and earns from no activation at all.
  -- Only a post-launch campaign, whose first activation this
  -- trigger witnesses, gets a predecessor. A missing launch
  -- marker fails closed (ambiguous).
  select launched_at into v_launched_at
    from public.achievement_tracker_launch where id = 1;
  select created_at into v_created_at
    from public.campaigns where id = new.active_campaign_id;
  v_ambiguous := v_launched_at is null
    or v_created_at is null
    or v_created_at < v_launched_at;
  -- Initiating account: the session user who caused this activation.
  -- NULL when the activation was made with no session (diagnostic
  -- SQL): the author award fails closed, the roster events do not.
  v_starter_user := auth.uid();
  -- Source resolution -- deterministic, never LIMIT 1 (sixth hold
  -- review, 2026-12-06). Exactly one copy row proves the source;
  -- zero means no board start; more than one means the source is
  -- ambiguous and no author event may fire from this activation.
  -- Skipped entirely for an ambiguous pre-launch activation: the
  -- author is blanked there regardless of what the copy rows say.
  v_source := null;
  v_author := null;
  if not v_ambiguous then
    select count(*)::integer into v_copy_count
      from public.stories
     where campaign_id = new.active_campaign_id
       and source_story_id is not null;
    if v_copy_count = 1 then
      select source_story_id into v_source
        from public.stories
       where campaign_id = new.active_campaign_id
         and source_story_id is not null;
      select owner_id into v_author
        from public.stories where id = v_source;
    elsif v_copy_count > 1 then
      raise warning 'achievements: % copy rows for campaign %; author left unrecorded (ambiguous source; badge deferred).',
        v_copy_count, new.active_campaign_id;
    end if;
  end if;
  -- The audit row records no author for a self-start or an
  -- unprovable starter: the author starting their own story is not
  -- "other people starting your story", and a NULL starter cannot
  -- prove the starter is someone else. No award rides on this row
  -- in wave 1 — the badge is deferred — but the audit row keeps
  -- the association honest for when it returns.
  if v_author is not null
     and (v_starter_user is null or v_author = v_starter_user) then
    v_author := null;
  end if;
  -- The predecessor is the campaign active immediately before this
  -- switch. Anything else is not "the story we just finished".
  -- Skipped entirely for an ambiguous pre-launch activation (above):
  -- v_pred stays null and the_story_continues cannot fire.
  v_pred := null;
  v_pred_members := '[]'::jsonb;
  v_pred_roles := '{}'::jsonb;
  v_overlap := 0;
  if not v_ambiguous then
  v_pred := old.active_campaign_id;
  if v_pred is not null and v_pred <> new.active_campaign_id then
    select completed_at into v_pred_completed
      from public.campaigns where id = v_pred;
    if v_pred_completed is not null then
      select member_ids, roles into v_pred_members, v_pred_roles
        from public.campaign_completion_snapshots
       where campaign_id = v_pred;
      if not found then
        -- Completed before the tracker existed: no snapshot, so no
        -- provable roster. The start below is still recorded, but
        -- the predecessor fields stay empty and
        -- the_story_continues cannot fire.
        v_pred := null;
        v_pred_members := '[]'::jsonb;
        v_pred_roles := '{}'::jsonb;
      end if;
    else
      -- The previous story was saved, not finished: no eligible
      -- predecessor. The start is still recorded; story_continues
      -- cannot fire.
      v_pred := null;
    end if;
  else
    v_pred := null;
  end if;
  end if;
  -- New roster at start time, from party_members (correct on both
  -- start paths -- see the header comment above).
  select coalesce(jsonb_agg(user_id order by user_id), '[]'::jsonb)
    into v_new_members
    from public.party_members
   where party_id = new.id;
  if v_pred is not null then
    -- Overlap counts PEOPLE at the table, DM included: a duo of
    -- player + DM must be able to earn it. Roster intersection is
    -- snapshot (predecessor) against live-at-start (new roster).
    select count(*)::integer into v_overlap
      from jsonb_array_elements_text(v_pred_members) as pm(uid)
     where pm.uid in (
       select user_id::text from public.party_members
        where party_id = new.id);
  end if;
  -- Server-recorded association (sixth hold review, 2026-12-06;
      -- AUDIT ONLY since the seventh, 2026-12-06): one row per
      -- campaign, written here at genuine first activation. No trigger
      -- reads starter_user_id from this row to emit anything any more
      -- (the copy trigger is removed); the row is the audit trail of
      -- what the activation looked like, for the day the deferred
      -- badge returns with a start-flow binding. On conflict (a row
      -- already exists -- cannot happen on a genuine first start, the
      -- resume check returns first) the existing row is left alone,
      -- never overwritten.
      insert into public.achievement_story_activations
        (campaign_id, party_id, starter_user_id, activated_at,
         source_story_id, author_id)
      values
        (new.active_campaign_id, new.id, v_starter_user, now(),
         v_source, v_author)
      on conflict (campaign_id) do nothing;
      -- LOCK ORDER (seventh hold review, 2026-12-06): the roster is
      -- the whole recipient list — there is no author event any more
      -- (deferred). Emitter lock first, then every roster member
      -- ascending, BEFORE the first event is recorded. In the
      -- end-and-switch transaction the completion emitter already
      -- holds the emitter lock, so this re-acquires it (re-entrant).
      perform public.achievement_lock_recipients(
        array(select user_id from public.party_members
               where party_id = new.id order by user_id));
      -- ROSTER ONLY (seventh hold review, 2026-12-06). Every roster
      -- member gets one roster event (author_id NULL — the roster
      -- event is for the_story_continues only). The author — on the
      -- roster or off it — gets NO event: a_story_worth_playing is
      -- deferred, and no copy row proves the initiator selected that
      -- story. An on-roster author therefore gets exactly the same
      -- single roster event as everyone else.
      for v_rec in
        select user_id from public.party_members
         where party_id = new.id
         order by user_id
      loop
        v_key := 'story-start:' || new.id::text
          || ':' || new.active_campaign_id::text
          || ':' || v_rec.user_id::text;
        perform public.record_achievement_event(
          v_rec.user_id, 'story_started',
          new.active_campaign_id, new.id, null,
          jsonb_build_object(
            'campaign_id', new.active_campaign_id,
            'party_id', new.id,
            'predecessor_campaign_id', v_pred,
            'predecessor_members', v_pred_members,
            'predecessor_roles', v_pred_roles,
            'new_members', v_new_members,
            'overlap', v_overlap,
            'starter_id', v_starter_user::text,
            'author_id', null::text,
            'source_story_id', v_source),
          v_key);
      end loop;
      return new;
end;
$function$;

drop trigger if exists achievements_story_started on public.parties;
create trigger achievements_story_started
  after update of active_campaign_id on public.parties
  for each row execute function public.trg_achievement_story_started();

-- --- Table joins -------------------------------------------------------------
create or replace function public.trg_achievement_table_joined()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform public.record_achievement_event(
    new.user_id, 'table_joined',
    null, new.party_id, null,
    jsonb_build_object('party_id', new.party_id),
    'table-joined:' || new.party_id::text || ':' || new.user_id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_table_joined on public.party_members;
create trigger achievements_table_joined
  after insert on public.party_members
  for each row execute function public.trg_achievement_table_joined();

-- --- Invites -----------------------------------------------------------------
-- Earner is the INVITER (from_user_id); the joiner is in the payload.
-- Join-code joins have no inviter and correctly earn nobody this badge.
create or replace function public.trg_achievement_invite_accepted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_party uuid;
begin
  if new.status is distinct from 'accepted' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status is not distinct from 'accepted' then
    return new;
  end if;
  if new.from_user_id = new.to_user_id then
    return new;
  end if;
  select party_id into v_party
    from public.campaigns where id = new.campaign_id;
  -- Membership proof (fourth hold review, 2026-12-06): the
  -- ACTUAL INSERT RESULT, not a timestamp comparison. The old
  -- joined_at >= responded_at check inferred "created by this
  -- acceptance" from two timestamps that happen to be equal
  -- inside one transaction (now() is the transaction start) —
  -- an inference a manually-set joined_at, a clock step, or a
  -- backdated row could all defeat, and one the trigger cannot
  -- distinguish from a real insert. respond_campaign_invite (§5b)
  -- now captures the party_members INSERT's row count with GET
  -- DIAGNOSTICS (ON CONFLICT DO NOTHING inserts 0 rows when the
  -- joiner was already a member) into
  -- campaign_invites.membership_created, and this trigger reads
  -- that flag: TRUE = this acceptance inserted the membership,
  -- FALSE/NULL = it did not (already a member, joined by code
  -- first, no party on the campaign, or an answer that bypassed
  -- the RPC). No flag, no award — fail closed. A party_members
  -- row merely existing proves nothing on its own; the flag is
  -- the proof. The backfill requires the same flag.
  if v_party is null
     or new.membership_created is not true then
    return new;
  end if;
  perform public.record_achievement_event(
    new.from_user_id, 'invite_accepted',
    new.campaign_id, v_party, null,
    jsonb_build_object(
      'joiner_id', new.to_user_id::text,
      'campaign_id', new.campaign_id,
      'party_id', v_party),
    'invite-accepted:' || new.id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_invite_accepted
  on public.campaign_invites;
create trigger achievements_invite_accepted
  after insert or update of status on public.campaign_invites
  for each row execute function public.trg_achievement_invite_accepted();

-- --- §5b. respond_campaign_invite: membership-created flag + sorted locks
-- ============================================================================
-- Fourth hold review (2026-12-06). This section REPLACES
-- public.respond_campaign_invite(uuid, boolean) from
-- migrations/profile-friends.sql. It is a VERBATIM COPY of that
-- function with exactly three additions, marked CHANGE below:
--   (1) v_party_inserted + GET DIAGNOSTICS after the party_members
--       INSERT, and membership_created on the invite UPDATE — the
--       actual INSERT result the invite trigger reads (§5).
--   (2) Upfront advisory locks for {joiner, inviter} in ascending
--       user_id order, taken after the party + campaign row locks
--       and before any insert — the whole-transaction lock order
--       (see the header LOCK ORDER note).
--   (3) Nothing else. Every other line is profile-friends.sql as
--       it stands on 2026-12-06.
-- DRIFT WARNING: this copy will rot if profile-friends.sql's
-- respond_campaign_invite is ever edited without carrying the
-- CHANGE lines with it. Before this chunk runs, RE-DIFF this
-- function against profile-friends.sql and reconcile any drift
-- first; a stale copy silently reverts a later fix. The re-diff
-- is the capture-and-diff GATE (app-diff Step 0b): it runs
-- BEFORE this chunk, on the refreshed clone, not under
-- 'Apply chunk 1'. The §6
-- post-check asserts the live function definition contains
-- 'membership_created', so a chunk run over a drifted copy that
-- dropped the flag fails loudly instead of silently. Future edits
-- to respond_campaign_invite must be made in BOTH places (or,
-- preferably, the function moved back to a single home and this
-- section deleted — see the open judgment call in the design doc).
create or replace function public.respond_campaign_invite(p_invite_id uuid, p_accept boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_campaign uuid;
  v_to uuid;
  v_from uuid;
  v_created timestamptz;
  v_party uuid;
  v_party_first uuid;
  v_owner uuid;
  v_completed timestamptz;
  v_active uuid;
  -- CHANGE (1): rows actually inserted by the party_members INSERT
  -- below (1 = this acceptance created the membership, 0 = the
  -- joiner was already a member and ON CONFLICT DO NOTHING
  -- inserted nothing).
  v_party_inserted integer := 0;
begin
  if auth.uid() is null then
    raise exception 'respond_campaign_invite requires a signed-in user.';
  end if;
  select campaign_id, to_user_id, from_user_id, created_at into v_campaign, v_to, v_from, v_created
  from public.campaign_invites where id = p_invite_id for update;
  if not found then
    raise exception 'Campaign invite not found.';
  end if;
  if v_to <> auth.uid() then
    raise exception 'Only the player it was sent to can answer it.';
  end if;
  if exists (select 1 from public.campaign_invites where id = p_invite_id and status <> 'pending') then
    raise exception 'That campaign invite was already answered.';
  end if;
  if p_accept then
    -- Re-check everything at accept time. The invite may be old,
    -- the DM role may have moved, or the room may have finished
    -- or changed since it was sent. Any failure raises here, so
    -- nothing is inserted.
    if v_created < now() - interval '14 days' then
      raise exception 'That invite has expired. Ask the host to send a fresh one.';
    end if;
    -- Lock order is party first, then campaign, the same order
    -- join_party uses. Locking the campaign first and the party
    -- after would deadlock against it. Read the party id first
    -- (plain read, just to know which party to lock).
    select party_id into v_party
    from public.campaigns where id = v_campaign;
    if not found then
      raise exception 'Campaign not found.';
    end if;
    -- Remember which party was locked, so the re-read below can
    -- tell whether the campaign moved to a different party.
    v_party_first := v_party;
    if v_party is not null then
      select active_campaign_id into v_active
      from public.parties where id = v_party for update;
      if not found then
        raise exception 'Party not found.';
      end if;
    end if;
    -- Now lock the campaign row and re-read the room state from
    -- it. The party id is overwritten with the re-read value for
    -- the inserts below.
    select owner_id, party_id, completed_at into v_owner, v_party, v_completed
    from public.campaigns where id = v_campaign for update;
    if not found then
      raise exception 'Campaign not found.';
    end if;
    -- If the campaign moved to a different party between the two
    -- reads, the active room was read from the old party and is
    -- meaningless. Fail safe and make the caller try again.
    if v_party is distinct from v_party_first then
      raise exception 'The campaign changed. Try again.';
    end if;
    -- The inviter must still have host rights. is_campaign_dm and
    -- is_party_dm check the caller, so the same rule is written
    -- out here for the inviter (v_from): the campaign owner, a
    -- campaign owner/dm role, or the party DM.
    if not (v_owner = v_from
         or exists (select 1 from public.campaign_members
                    where campaign_id = v_campaign and user_id = v_from and role in ('owner', 'dm'))
         or (v_party is not null and exists (select 1 from public.party_members
                    where party_id = v_party and user_id = v_from and role = 'dm'))) then
      raise exception 'The host no longer runs this campaign. Ask them to send a fresh invite.';
    end if;
    if v_completed is not null then
      raise exception 'That campaign is finished.';
    end if;
    -- The room must still be the one the party is playing. The
    -- active room was read from the locked party row above, so it
    -- cannot have moved between the check and the inserts.
    if v_party is not null then
      if v_active is distinct from v_campaign then
        raise exception 'That campaign is no longer the one the party is playing.';
      end if;
    end if;
    -- CHANGE (2) — whole-transaction advisory lock order. The
    -- emitter lock comes FIRST (sixth hold review, 2026-12-06):
    -- this transaction emits for two users, and the emitter lock
    -- is what orders it against every other multi-recipient
    -- transaction before either per-user lock is taken.
    perform public.achievement_acquire_emitter_lock();
    -- CHANGE (2) — whole-transaction advisory lock order. This
    -- transaction is about to emit for TWO users in a fixed,
    -- unsorted order: the party_members INSERT below fires the
    -- table_joined trigger (locks the JOINER), and the invite
    -- UPDATE after it fires the invite_accepted trigger (locks
    -- the INVITER). When joiner > inviter that is a descending
    -- lock order. Take BOTH advisory locks up front, in ascending
    -- user_id order, HERE — after the party + campaign row locks
    -- above (so the party-first row-lock order shared with
    -- join_party is preserved) and before any insert. The
    -- triggers' recorder calls then re-acquire already-held locks
    -- (advisory xact locks are re-entrant), so the transaction's
    -- lock order is sorted throughout. Same key format as
    -- record_achievement_event ('achievement:<user_id>').
    perform pg_advisory_xact_lock(hashtext('achievement:' || least(v_to, v_from)::text));
    perform pg_advisory_xact_lock(hashtext('achievement:' || greatest(v_to, v_from)::text));
    -- They go right into the campaign AND the party (both). The
    -- character they bring still needs DM approval through the
    -- existing pending flow; nothing here touches characters.
    -- The insert counter is reset here, immediately before the
    -- inserts it measures (sixth hold review, 2026-12-06): the
    -- UPDATE below must only ever write THIS acceptance's result,
    -- never a value left over from an earlier path in the call.
    v_party_inserted := 0;
    insert into public.campaign_members (campaign_id, user_id, role)
    values (v_campaign, auth.uid(), 'player')
    on conflict (campaign_id, user_id) do nothing;
    if v_party is not null then
      insert into public.party_members (party_id, user_id, role)
      values (v_party, auth.uid(), 'player')
      on conflict (party_id, user_id) do nothing;
      -- CHANGE (1): the actual insert result. 1 = this acceptance
      -- created the membership; 0 = ON CONFLICT DO NOTHING (the
      -- joiner was already a member — e.g. joined by code first).
      get diagnostics v_party_inserted = row_count;
    end if;
    update public.campaign_invites
    set status = 'accepted', responded_at = now(),
        membership_created = (v_party_inserted > 0)
    where id = p_invite_id;
  else
    update public.campaign_invites
    set status = 'declined', responded_at = now(),
        membership_created = false
    where id = p_invite_id;
  end if;
  return true;
end;
$function$;

-- Grants unchanged from profile-friends.sql: authenticated only.
revoke execute on function public.respond_campaign_invite(uuid, boolean) from public, anon;
grant execute on function public.respond_campaign_invite(uuid, boolean) to authenticated;

-- --- §5c. Story-switch pre-lock (seventh hold review, 2026-12-06;
--       TWO PHASES by the eighth, 2026-12-06) ----
-- THE CANONICAL LOCK PROTOCOL for a story switch. One order, across
-- the whole RPC + trigger chain, taken BEFORE the first emitter in
-- the transaction can fire, in TWO PHASES:
--   Phase R (source rows only, NO advisory locks):
--     (1) party row FOR UPDATE (id order when several parties);
--     (2) OLD campaign row FOR UPDATE (even when already completed --
--         the lock is about ORDER, not about the event);
--     (3) NEW campaign row FOR UPDATE when it already exists.
--   Phase E (advisory locks):
--     (4) the emitter lock (achievement_acquire_emitter_lock);
--     (5) every recipient in ascending user_id order.
--   (3b) CHARACTER MIRROR BEFORE PHASE E (twelfth hold review,
--     2026-12-07): the switch RPCs' ONLY character write is the
--     campaign_id mirror UPDATE (seated characters move to the new
--     story). It runs AFTER phase R and BEFORE phase E, in both
--     RPCs — so a switch never holds a recipient advisory lock
--     while waiting on a character row. The mirror changes ONLY
--     campaign_id / updated_at, so the stats trigger fires but
--     emits nothing (level, gold, dismissed, player all
--     unchanged), and it cannot emit before the emitter lock
--     exists. The remaining cycle the eleventh hold left open
--     was exactly this: a direct stat update holds the character
--     row and waits for the recipient lock, while the switch
--     held the recipient lock (phase E) and waited on the
--     character (its mirror UPDATE, then after phase E). With
--     the mirror before phase E the two serialize on the
--     character row instead: whichever transaction locks the
--     character first wins it, the other waits, and no advisory
--     lock is ever held across a character wait.
-- The phases are separate because create_party_campaign's new row
-- does not exist when the transaction starts: the seventh-hold
-- single helper took the emitter lock + recipient locks with a
-- NULL destination, before the INSERT created (and locked) the new
-- row — emitter locks before the source row existed. Now phase R
-- locks the old row, the INSERT creates and locks the new row,
-- phase E follows, and only then does the old campaign's
-- completed_at UPDATE fire the completion emitter. In
-- set_party_active_campaign the destination is VERIFIED before
-- phase R locks it (check, lock, re-check under lock — see
-- achievement_check_story_switch_destination): locking a
-- destination that belongs to another party would take a row
-- lock outside this party's chain.
-- The two start RPCs (§5c/§5d) call the phase helpers at the
-- points the protocol names, BEFORE any write that can emit:
-- the old campaign's completion emitter fires from the
-- completed_at UPDATE, and the activation emitter fires from the
-- parties UPDATE -- both AFTER the pre-lock. A concurrent
-- end-and-switch in another transaction takes the same rows in the
-- same order, so the two cannot deadlock, and no transaction can
-- reach a single-recipient emitter first: every emitter in the
-- chain re-acquires locks these helpers already hold (advisory
-- xact locks are re-entrant; row locks are held to commit).
-- Quest chain, for the record: set_quest_status UPDATEs the quest
-- row, the quest trigger locks the campaign row FOR UPDATE
-- (eighth hold review, 2026-12-06), and only then do the
-- quest_done / campaign_completed triggers emit (emitter lock,
-- then recipients ascending) — source-row locks first, emitters
-- after, in every chain. The nested auto-complete UPDATE re-locks
-- the already-locked campaign row.
-- The seventh-hold single helper achievement_pre_lock_story_switch
-- (uuid, uuid, uuid) is RETIRED by the eighth hold review: it
-- took phase R and phase E together, which is exactly what put
-- emitter locks before the new row in create. It is dropped below
-- so a stale copy can never be called; the §6 post-check asserts
-- it does not exist and that both RPCs call the two phase helpers.
-- Phase R: source-row locks only. No advisory lock is taken here,
-- so this phase can run before the new campaign row exists.
create or replace function public.achievement_pre_lock_story_switch_rows(
  p_old_campaign uuid, p_new_campaign uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  -- (2) old campaign row, even when already completed.
  if p_old_campaign is not null then
    perform 1 from public.campaigns where id = p_old_campaign for update;
  end if;
  -- (3) new campaign row, when it already exists (set path, or the
  -- row create just inserted — the INSERT already locked it, and
  -- this re-acquires the same lock in the same transaction).
  if p_new_campaign is not null then
    perform 1 from public.campaigns where id = p_new_campaign for update;
  end if;
end;
$function$;

-- Phase E: emitter lock, then the full recipient union: old
-- campaign members (completion recipients) + party members
-- (activation roster), ascending. achievement_lock_recipients
-- takes the emitter lock first, then each recipient. Call only
-- AFTER phase R has locked every source row the emitters touch —
-- in create, after the INSERT; in set, after the destination has
-- been verified and locked.
create or replace function public.achievement_pre_lock_story_switch_emitters(
  p_old_campaign uuid, p_party_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform public.achievement_lock_recipients(
    array(select user_id from (
      select user_id from public.campaign_members
       where campaign_id = p_old_campaign
      union
      select user_id from public.party_members
       where party_id = p_party_id
    ) s order by user_id));
end;
$function$;

-- Destination verification for set_party_active_campaign (eighth
-- hold review, 2026-12-06). Plain read, NO row lock: the caller
-- runs this BEFORE phase R locks the destination, then runs it
-- AGAIN after phase R (the second read sees the locked row, so a
-- move or completion between the plain read and the lock is
-- caught). Raises unless the campaign exists, belongs to the
-- locked party, and is not finished. The RPC keeps no other copy
-- of these checks: this helper is the check, called twice.
create or replace function public.achievement_check_story_switch_destination(
  p_campaign_id uuid, p_party_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_party uuid;
  v_completed timestamptz;
begin
  select party_id, completed_at into v_party, v_completed
    from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is distinct from p_party_id then
    raise exception 'That campaign is not in this party.';
  end if;
  if v_completed is not null then
    raise exception 'That campaign is finished.';
  end if;
end;
$function$;

drop function if exists public.achievement_pre_lock_story_switch(uuid, uuid, uuid);

revoke all on function public.achievement_pre_lock_story_switch_rows(uuid, uuid)
  from public, anon, authenticated;
revoke all on function public.achievement_pre_lock_story_switch_emitters(uuid, uuid)
  from public, anon, authenticated;
revoke all on function public.achievement_check_story_switch_destination(uuid, uuid)
  from public, anon, authenticated;

-- --- §5d. Start RPCs, rewritten (seventh hold review, 2026-12-06;
--       two-phase pre-lock + reorder by the eighth, 2026-12-06) --------
-- create_party_campaign + set_party_active_campaign, replaced
-- VERBATIM from migrations/table-model-phase-b.sql (the deployed
-- bodies, including their comments) plus the CHANGEs below — and
-- ONLY those changes. Re-diff this section against
-- table-model-phase-b.sql before running — the copy drifts, and a
-- drifted line elsewhere in the body is exactly what the §6
-- post-check cannot see (same lesson as §5b / profile-friends.sql).
-- The capture-and-diff is a GATE BEFORE this chunk runs on the
-- clone (app-diff Step 0b), not a check under 'Apply chunk 1'.
-- EXPECTED DIFF (eighth hold review, 2026-12-06) — anything else
-- in the diff is drift, not a CHANGE:
--   create_party_campaign: (a) the phase-R pre-lock call after the
--     party lock + DM check (old campaign row only — the new row
--     does not exist yet); (b) the INSERT of the new campaign
--     MOVED ABOVE the old campaign's completed_at block, so the
--     new row exists and is locked before any emitter fires;
--     (c) the phase-R re-lock of the new row + the phase-E call
--     between the INSERT and the completed_at block; (d) the
--     campaign_id mirror UPDATE moved to between the phase-R
--     re-lock and the phase-E call (twelfth hold review,
--     2026-12-07) — it was after the campaign_members insert.
--   set_party_active_campaign: (a) the destination check
--     (achievement_check_story_switch_destination) BEFORE the
--     phase-R lock; (b) the phase-R call; (c) the destination
--     re-check under the lock; (c2) the campaign_id mirror UPDATE
--     moved to between the re-check and the phase-E call
--     (twelfth hold review, 2026-12-07) — it was after the
--     campaign_members insert; (d) the phase-E call. The
--     destination read + its three checks now live ONLY in the
--     check helper, called twice — the inline read/check block
--     from Phase B is gone, not duplicated.
-- Grants: unchanged from Phase B (see the end of each function).
-- Behaviour is unchanged apart from lock order: same signatures,
-- same defaults, same errors, same writes, same return values.
CREATE OR REPLACE FUNCTION public.create_party_campaign(p_party_id uuid, p_name text, p_old_action text, p_starter_id text DEFAULT NULL::text, p_expected_active_id uuid DEFAULT '00000000-0000-0000-0000-000000000000'::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
  v_new_id uuid;
  v_starter_id text;
begin
  if auth.uid() is null then
    raise exception 'create_party_campaign requires a signed-in user.';
  end if;
  if p_name is null or btrim(p_name) = '' then
    raise exception 'Give the campaign a name.';
  end if;
  -- Lock the party row first, so two double-clicks from the DM
  -- serialize here instead of creating two campaigns.
  select active_campaign_id into v_old_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  -- Recheck DM after the lock: a handover may have run while waiting.
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can switch the party''s active campaign.';
  end if;
  -- Authorization after the lock, fail closed: a NULL result cannot
  -- pass, and the check sees the locked state, not a pre-lock one.
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can start a campaign for the party.';
  end if;
  -- CHANGE (seventh hold review, 2026-12-06; TWO PHASES by the
  -- eighth, 2026-12-06) — canonical lock protocol (§5c), phase R:
  -- lock the OLD campaign row only, BEFORE any write that can
  -- emit. NO advisory lock is taken here: the new campaign row
  -- does not exist yet, so phase E (emitter lock + recipients)
  -- cannot run until after the INSERT below. The old single
  -- helper took phase E here with a NULL destination — emitter
  -- locks before the new row existed.
  perform public.achievement_pre_lock_story_switch_rows(
    v_old_campaign, null);
  -- Stale-start check: reject a request whose view of the active
  -- campaign no longer matches the locked row. The default for
  -- p_expected_active_id is the nil UUID
  -- '00000000-0000-0000-0000-000000000000', which can never be a
  -- real campaign id (ids are gen_random_uuid) and means "not
  -- provided". For p_old_action='end' omission now raises (same
  -- mandatory-confirmation rule as set_party_active_campaign; Phase
  -- B blocks old writers at cutover, so no exception). An explicit
  -- NULL means "expected no active
  -- room", and the check runs for it: a stale request that
  -- expected no room but finds one is rejected, instead of
  -- silently replacing the newer active room. The app passes
  -- p_expected_active_id explicitly at all four start call sites.
  if p_old_action = 'end'
     and p_expected_active_id = '00000000-0000-0000-0000-000000000000'::uuid then
    raise exception 'Ending the current story requires naming the story you confirmed.';
  end if;
  if p_expected_active_id is distinct from '00000000-0000-0000-0000-000000000000'::uuid and v_old_campaign is distinct from p_expected_active_id then
    raise exception 'The party''s campaign changed since you confirmed. Start again.';
  end if;
  -- Starter attribution is server-owned: the id must be in the
  -- catalog. A valid id proves selection, not actual play; play is
  -- what can_rate_starter checks.
  v_starter_id := nullif(btrim(coalesce(p_starter_id, '')), '');
  if v_starter_id is not null and not exists (select 1 from public.starters where id = v_starter_id) then
    raise exception 'Unknown starter.';
  end if;
  -- Sanctioned campaign-state changes (the guard trigger in phase 4
  -- rejects direct completed_at / party_id writes). Set the flag for
  -- the rest of this call and clear it before returning.
  perform set_config('app.campaign_state_change', '1', true);
  -- CHANGE (eighth hold review, 2026-12-06) — MOVED: the INSERT
  -- runs BEFORE the old campaign's completed_at block below. In
  -- Phase B the completion UPDATE came first, so the completion
  -- emitter fired before the new campaign row existed. The INSERT
  -- takes the new row's lock, and the phase-R re-lock + phase-E
  -- calls below complete the canonical order before any emitter
  -- fires. (An exception in the block below rolls the whole
  -- transaction back, so the early INSERT persists nothing on
  -- failure.)
  insert into public.campaigns (name, owner_id, party_id, starter_id)
  values (btrim(p_name), auth.uid(), p_party_id, v_starter_id)
  returning id into v_new_id;
  -- CHANGE (eighth hold review, 2026-12-06) — canonical lock
  -- protocol (§5c), phase R for the new row + phase E: the new row
  -- now exists and is locked (this re-acquires its lock); then the
  -- emitter lock + the full recipient union (old campaign members
  -- + party members, ascending) BEFORE the completed_at UPDATE
  -- below (the first emitter in this transaction) and before the
  -- parties UPDATE at the end (the activation emitter).
  perform public.achievement_pre_lock_story_switch_rows(
    null, v_new_id);
  -- CHANGE (twelfth hold review, 2026-12-07) — MIRROR BEFORE
  -- PHASE E (§5c (3b)): the campaign_id mirror UPDATE moves
  -- here, after phase R and before phase E, so the switch locks
  -- every seated character row BEFORE taking any recipient
  -- advisory lock. It changes only campaign_id / updated_at
  -- (companions sit at the table, approved Q6: no copy), so the
  -- stats trigger emits nothing for it.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = v_new_id, updated_at = now()
  where party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  perform public.achievement_pre_lock_story_switch_emitters(
    v_old_campaign, p_party_id);
  if v_old_campaign is not null then
    select completed_at into v_old_completed
    from public.campaigns where id = v_old_campaign;
    if v_old_completed is null then
      if p_old_action is null or p_old_action not in ('end', 'save') then
        raise exception 'Choose what happens to the current campaign first.';
      end if;
      if p_old_action = 'end' then
        update public.campaigns set completed_at = now() where id = v_old_campaign;
      end if;
    end if;
  end if;
  insert into public.campaign_members (campaign_id, user_id, role)
  select v_new_id, user_id,
    case when role = 'dm' then 'owner' else 'player' end
  from public.party_members where party_id = p_party_id
  on conflict (campaign_id, user_id) do nothing;
  -- Companions sit at the table (approved Q6): no copy. Seated
  -- characters are already there; the campaign_id mirror moved
  -- above, before phase E (twelfth hold review, 2026-12-07).
  update public.parties set active_campaign_id = v_new_id where id = p_party_id;
  perform set_config('app.campaign_state_change', '', true);
  return v_new_id;
end;
$function$;

drop function if exists public.set_party_active_campaign(uuid, uuid, text);
-- (Phase B dropped the old 3-arg signature; IF EXISTS keeps this
-- re-runnable on a schema where it is already gone.)

CREATE OR REPLACE FUNCTION public.set_party_active_campaign(p_party_id uuid, p_campaign_id uuid, p_old_action text, p_expected_active_id uuid DEFAULT '00000000-0000-0000-0000-000000000000'::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'set_party_active_campaign requires a signed-in user.';
  end if;
  -- Party lock first (the one lock order), then every authority and
  -- destination check under the lock: a DM handoff or story change
  -- while waiting must not let a stale switch through. Earlier draft
  -- checked DM only before the lock; that fix had not landed.
  select active_campaign_id into v_old_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can switch the party''s active campaign.';
  end if;
  -- CHANGE (eighth hold review, 2026-12-06) — canonical lock
  -- protocol (§5c), destination CHECK BEFORE any destination
  -- lock: verify the supplied campaign belongs to this locked
  -- party and is not finished, with a plain read (no row lock).
  -- The seventh-hold helper locked the destination first and
  -- checked it after, so a switch to another party's campaign
  -- took a row lock outside this party's chain.
  perform public.achievement_check_story_switch_destination(
    p_campaign_id, p_party_id);
  -- CHANGE (eighth hold review, 2026-12-06) — canonical lock
  -- protocol (§5c), phase R: lock BOTH campaign rows (old + new).
  perform public.achievement_pre_lock_story_switch_rows(
    v_old_campaign, p_campaign_id);
  -- CHANGE (eighth hold review, 2026-12-06) — destination
  -- RE-CHECK under the lock: the row may have moved or finished
  -- between the plain read above and the lock. The second call
  -- reads the locked row, so a stale check cannot let a moved
  -- campaign through.
  perform public.achievement_check_story_switch_destination(
    p_campaign_id, p_party_id);
  -- CHANGE (twelfth hold review, 2026-12-07) — MIRROR BEFORE
  -- PHASE E (§5c (3b)): the campaign_id mirror UPDATE moves
  -- here, after phase R + the destination re-check and before
  -- phase E, so the switch locks every seated character row
  -- BEFORE taking any recipient advisory lock. It changes only
  -- campaign_id / updated_at, so the stats trigger emits
  -- nothing for it. (A later raise in this RPC rolls the whole
  -- transaction back, so a doomed mirror persists nothing.)
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_campaign_id, updated_at = now()
  where party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  -- CHANGE (eighth hold review, 2026-12-06) — canonical lock
  -- protocol (§5c), phase E: emitter lock + the full recipient
  -- union BEFORE the completed_at UPDATE below (the first emitter
  -- in this transaction) and before the parties UPDATE at the end
  -- (the activation emitter). The new campaign row is locked by
  -- phase R above, so the activation trigger's first_started_at
  -- UPDATE runs on an already-locked row.
  perform public.achievement_pre_lock_story_switch_emitters(
    v_old_campaign, p_party_id);
  -- An 'end' confirmation must name the story it expected to end,
  -- same stale-check shape as create_party_campaign, so an old
  -- confirmation cannot end a newer story. The argument is required
  -- for 'end': omitting it (nil UUID default) is an error, not a
  -- skip; explicit NULL means the confirmation expected no active
  -- story. Phase B already blocks old writers, so no exception.
  if p_old_action = 'end'
     and p_expected_active_id = '00000000-0000-0000-0000-000000000000'::uuid then
    raise exception 'Ending the current story requires naming the story you confirmed.';
  end if;
  if p_old_action = 'end'
     and v_old_campaign is distinct from p_expected_active_id then
    raise exception 'The party''s campaign changed since you confirmed. Start again.';
  end if;
  perform set_config('app.campaign_state_change', '1', true);
  if v_old_campaign is not null and v_old_campaign is distinct from p_campaign_id then
    select completed_at into v_old_completed
    from public.campaigns where id = v_old_campaign;
    if v_old_completed is null then
      if p_old_action is null or p_old_action not in ('end', 'save') then
        raise exception 'Choose what happens to the current campaign first.';
      end if;
      if p_old_action = 'end' then
        update public.campaigns set completed_at = now() where id = v_old_campaign;
      end if;
    end if;
  end if;
  update public.parties set active_campaign_id = p_campaign_id where id = p_party_id;
  -- Bring the party into the room it is now in. A member who joined
  -- while the party had no current room is in the party but in no
  -- room; without this they would stay out of the saved room.
  insert into public.campaign_members (campaign_id, user_id, role)
  select p_campaign_id, user_id,
    case when role = 'dm' then 'owner' else 'player' end
  from public.party_members where party_id = p_party_id
  on conflict (campaign_id, user_id) do nothing;
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$;


-- --- §5e. set_campaign_complete: party-first lock (tenth hold review,
--       2026-12-07) ---------------------------------------------------
-- set_campaign_complete, replaced VERBATIM from
-- migrations/phase4-parties.sql (the deployed body, including its
-- comments) plus the CHANGE below — and ONLY that change. The
-- delimiter changed from $$ to $function$ for consistency with
-- the rest of this file (a delimiter is not part of the function
-- body — pg_get_functiondef never shows it — so the Step 0b diff
-- ignores it). Re-diff this section against phase4-parties.sql
-- before running — the copy drifts, and a drifted line elsewhere
-- in the body is exactly what the §6 post-check cannot see (same
-- lesson as §5b / profile-friends.sql). The capture-and-diff is a
-- GATE BEFORE this chunk runs on the clone (app-diff Step 0b).
-- EXPECTED DIFF — anything else is drift: (a) the declare block
-- gains v_party / v_locked_party; (b) the party-first lock block
-- (plain party read, party FOR UPDATE, party re-read under the
-- lock, fail closed on a move) before the completed_at UPDATE;
-- (c) the completed_at UPDATE gains coalesce(completed_at,
-- now()) so a repeat completion preserves the original
-- timestamp (fourteenth hold review, 2026-12-07).
-- Grants: unchanged (CREATE OR REPLACE preserves them; the
-- authenticated grant lives in the ACL manifests, as for §5c/§5d).
-- Behaviour is unchanged apart from lock order and ONE timestamp
-- rule (fourteenth hold review, 2026-12-07): a repeat completion
-- (p_complete true on an already-completed campaign) PRESERVES
-- the original completed_at instead of stamping now() again.
-- The completion trigger already returns early on an already-set
-- value, so no second event or snapshot fires either way — but
-- re-stamping the timestamp while suppressing the event was a
-- lie in the stored data, and the switch-wins probe's "losing
-- manual completion is a no-op" expectation was false against
-- the deployed body. Un-completing (p_complete false) still
-- clears completed_at to null, as before.
-- Other completion paths, for the record (tenth hold review):
-- auto-complete is party-first already — set_quest_status locks
-- party, then campaign, then quest before the UPDATE that fires
-- the quest trigger, and the quest trigger chain-locks before
-- any emitter; maybe_auto_complete_campaign's campaign FOR UPDATE
-- is a re-entrant upgrade on that already-locked row. The switch
-- RPCs' end flow is phase-R locked (§5c/§5d). A direct
-- privileged/SQL-editor UPDATE of completed_at is NOT a
-- supported app path: the operator must lock the party first,
-- manually — the migration cannot order a write it never sees.
create or replace function public.set_campaign_complete(p_campaign_id uuid, p_complete boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_party uuid;
  v_locked_party uuid;
begin
  if auth.uid() is null then
    raise exception 'set_campaign_complete requires a signed-in user.';
  end if;
  if not public.is_campaign_owner(p_campaign_id)
     and not public.is_admin()
     and not exists (
       select 1 from public.campaigns
       where id = p_campaign_id and owner_id = auth.uid()
     ) then
    raise exception 'Only the campaign owner can change this.';
  end if;
  -- CHANGE (tenth hold review, 2026-12-07) — PARTY-FIRST lock
  -- order before the completed_at UPDATE: the deployed body
  -- updated the campaign row with no party lock at all, so the
  -- campaign_completed trigger (which calls
  -- achievement_pre_lock_campaign_chain() AFTER the update)
  -- asked for the party row while already holding the campaign
  -- row — the reverse of the switch RPCs, which take party
  -- first, then campaign. Lock the party FOR UPDATE here, then
  -- re-read the campaign's party under the lock (a move between
  -- the plain read and the lock fails closed); the UPDATE below
  -- then runs on an already party-locked campaign, and the
  -- trigger's chain-helper call is a re-entrant no-op. A
  -- campaign with no party (v_party null) has no party row to
  -- lock and updates as before. The post-UPDATE 'Campaign not
  -- found' check from the deployed body is kept.
  select party_id into v_party from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for update;
    select party_id into v_locked_party from public.campaigns where id = p_campaign_id;
    if v_locked_party is distinct from v_party then
      raise exception 'That campaign just moved. Try again.';
    end if;
  end if;
  perform set_config('app.campaign_state_change', '1', true);
  update public.campaigns
  set completed_at = case when p_complete then coalesce(completed_at, now()) else null end
  where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$;

-- --- §5f. Spell RPCs: campaign lock before the character lock
--       (tenth hold review, 2026-12-07) ------------------------------
-- spend_spell_slot + log_cantrip_cast + log_ritual_cast, replaced
-- VERBATIM from migrations/table-model-phase-b.sql (the deployed
-- bodies, including their comments) plus the CHANGE below in each
-- — and ONLY that change. Re-diff this section against
-- table-model-phase-b.sql before running — the copy drifts, and a
-- drifted line elsewhere in a body is exactly what the §6
-- post-check cannot see (same lesson as §5b / profile-friends.sql).
-- The capture-and-diff is a GATE BEFORE this chunk runs on the
-- clone (app-diff Step 0b).
-- EXPECTED DIFF (all three) — anything else is drift: (a) the
-- campaign FOR UPDATE block (guarded on v_campaign not null)
-- between the party lock and the character lock. The deployed
-- bodies already lock party FOR UPDATE before the character
-- FOR UPDATE (verified in table-model-phase-b.sql, 2026-12-07:
-- the unlocked seat read, the parties FOR UPDATE, then the
-- characters FOR UPDATE, in all three) — the missing lock was
-- the CAMPAIGN row, which the trigger used to take after the
-- character was already held. Grants: unchanged (CREATE OR
-- REPLACE preserves them; the authenticated grants live in the
-- ACL manifests, as for §5c/§5d). Behaviour is unchanged apart
-- from lock order: same signatures, same defaults, same errors,
-- same writes, same return values.
CREATE OR REPLACE FUNCTION public.spend_spell_slot(p_character_id uuid, p_level integer, p_total integer, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_used integer;
  v_new_used integer;
  v_new_slots jsonb;
  v_stored_used integer;
  v_new_rev integer;
  v_change_id uuid;
  v_ord text;
  v_server_total integer;
begin
  if p_level is null or p_total is null then
    raise exception 'slot level and total are required';
  end if;
  if p_level < 1 or p_level > 9 then
    raise exception 'invalid slot level';
  end if;
  if p_total < 0 then
    raise exception 'invalid slot total';
  end if;
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  -- CHANGE (tenth hold review, 2026-12-07) — lock the campaign
  -- row BEFORE the character row: the spell trigger (§5 above)
  -- calls achievement_pre_lock_campaign_chain() while processing
  -- the character_changes INSERT, but by then this RPC already
  -- holds the character row. A story switch holding party +
  -- campaign FOR UPDATE and waiting on that character while
  -- this RPC's trigger waits on the campaign is a deadlock the
  -- trigger-local lock cannot fix — the lock has to be taken
  -- here, before the character lock, in the same party-first
  -- order the switch takes: party FOR UPDATE (above), then
  -- campaign FOR UPDATE, then character FOR UPDATE. FOR UPDATE
  -- (not FOR NO KEY UPDATE) matches set_quest_status and the
  -- switch RPCs; the trigger's chain-helper call is a
  -- re-entrant no-op on these paths and a backstop for any
  -- other character_changes writer. Skipped when the table has
  -- no active campaign (v_campaign null): the log insert then
  -- carries campaign_id null and the trigger returns before
  -- locking anything.
  if v_campaign is not null then
    perform 1 from public.campaigns where id = v_campaign for update;
  end if;
  select id, party_id, user_id, slots_used, class, level
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  -- The client-supplied total is not trusted: derive the total from
  -- the character's class and level on the server and require the
  -- client to agree, so an inflated total cannot bypass the
  -- "no slots left" check.
  v_server_total := public.spell_slot_total(v_char.class, v_char.level, p_level);
  if v_server_total is null then
    raise exception 'this character has no slots at this level';
  end if;
  if p_total is distinct from v_server_total then
    raise exception 'slot total does not match the character';
  end if;

  v_used := coalesce((v_char.slots_used->>p_level::text)::integer, 0);
  if v_used < 0 then
    raise exception 'corrupt slot count';
  end if;
  if v_used >= v_server_total then
    raise exception 'no slots left at this level';
  end if;
  v_new_used := v_used + 1;

  perform set_config('app.slot_change', '1', true);
  update public.characters set
    slots_used = jsonb_set(
      coalesce(slots_used, '{}'::jsonb),
      array[p_level::text],
      to_jsonb(v_new_used),
      true
    ),
    updated_at = now()
    where id = p_character_id
    returning slots_used, revision into v_new_slots, v_new_rev;
  -- A BEFORE UPDATE trigger can suppress an update without raising;
  -- make sure the row actually changed before logging it.
  if not found then
    raise exception 'character update did not apply';
  end if;
  -- Return and log the stored count, not the calculated one: the
  -- stored count must be exactly the prior count plus one.
  v_stored_used := coalesce((v_new_slots->>p_level::text)::integer, 0);
  if v_stored_used <> v_new_used then
    raise exception 'slot count mismatch';
  end if;
  perform set_config('app.slot_change', '', true);

  v_ord := case p_level when 1 then 'st' when 2 then 'nd' when 3 then 'rd' else 'th' end;
  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'slot',
      'Cast ' || p_spell || ' (' || p_level::text || v_ord || '-level slot)',
      p_level, 'cast',
      jsonb_build_object('level', p_level, 'spell', p_spell, 'from', v_used, 'to', v_stored_used, 'revision', v_new_rev)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev, 'used', v_stored_used);
end;
$function$;

CREATE OR REPLACE FUNCTION public.log_cantrip_cast(p_character_id uuid, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_change_id uuid;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  -- CHANGE (tenth hold review, 2026-12-07) — lock the campaign
  -- row BEFORE the character row: the spell trigger (§5 above)
  -- calls achievement_pre_lock_campaign_chain() while processing
  -- the character_changes INSERT, but by then this RPC already
  -- holds the character row. A story switch holding party +
  -- campaign FOR UPDATE and waiting on that character while
  -- this RPC's trigger waits on the campaign is a deadlock the
  -- trigger-local lock cannot fix — the lock has to be taken
  -- here, before the character lock, in the same party-first
  -- order the switch takes: party FOR UPDATE (above), then
  -- campaign FOR UPDATE, then character FOR UPDATE. FOR UPDATE
  -- (not FOR NO KEY UPDATE) matches set_quest_status and the
  -- switch RPCs; the trigger's chain-helper call is a
  -- re-entrant no-op on these paths and a backstop for any
  -- other character_changes writer. Skipped when the table has
  -- no active campaign (v_campaign null): the log insert then
  -- carries campaign_id null and the trigger returns before
  -- locking anything.
  if v_campaign is not null then
    perform 1 from public.campaigns where id = v_campaign for update;
  end if;
  select id, party_id, user_id, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'cantrip',
      'Cast ' || p_spell || ' (cantrip)',
      0, 'cast',
      jsonb_build_object('spell', p_spell, 'revision', v_char.revision)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_char.revision);
end;
$function$;

CREATE OR REPLACE FUNCTION public.log_ritual_cast(p_character_id uuid, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_change_id uuid;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  -- CHANGE (tenth hold review, 2026-12-07) — lock the campaign
  -- row BEFORE the character row: the spell trigger (§5 above)
  -- calls achievement_pre_lock_campaign_chain() while processing
  -- the character_changes INSERT, but by then this RPC already
  -- holds the character row. A story switch holding party +
  -- campaign FOR UPDATE and waiting on that character while
  -- this RPC's trigger waits on the campaign is a deadlock the
  -- trigger-local lock cannot fix — the lock has to be taken
  -- here, before the character lock, in the same party-first
  -- order the switch takes: party FOR UPDATE (above), then
  -- campaign FOR UPDATE, then character FOR UPDATE. FOR UPDATE
  -- (not FOR NO KEY UPDATE) matches set_quest_status and the
  -- switch RPCs; the trigger's chain-helper call is a
  -- re-entrant no-op on these paths and a backstop for any
  -- other character_changes writer. Skipped when the table has
  -- no active campaign (v_campaign null): the log insert then
  -- carries campaign_id null and the trigger returns before
  -- locking anything.
  if v_campaign is not null then
    perform 1 from public.campaigns where id = v_campaign for update;
  end if;
  select id, party_id, user_id, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'ritual',
      'Cast ' || p_spell || ' as a ritual',
      0, 'cast',
      jsonb_build_object('spell', p_spell, 'revision', v_char.revision)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_char.revision);
end;
$function$;

-- --- Ratings / reviews -------------------------------------------------------
-- campaign_ratings: review only (five_star_story is about stories).
-- story_ratings: review for the rater + rating_received for the author,
-- emitted ONLY for a first QUALIFYING five-star (rating = 5). A rating
-- later lowered 5 -> 4 does NOT retract the award: awards are
-- permanent. Played / non-author enforcement lives at the write path
-- (the rate_story RPC + can_rate_story); the trigger inherits it and
-- does not re-check it here.
create or replace function public.trg_achievement_campaign_rating()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform public.record_achievement_event(
    new.user_id, 'review_submitted',
    new.campaign_id, null, null,
    jsonb_build_object('campaign_id', new.campaign_id, 'rating', new.rating),
    'review-campaign:' || new.campaign_id::text || ':' || new.user_id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_campaign_rating
  on public.campaign_ratings;
create trigger achievements_campaign_rating
  after insert on public.campaign_ratings
  for each row execute function public.trg_achievement_campaign_rating();

create or replace function public.trg_achievement_story_rating()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_author uuid;
  v_author_event boolean := false;
begin
  -- rating_received only for a five-star. The insert consumed no
  -- five-star key when the rating was not 5, so a later 4 -> 5
  -- upgrade is caught by the UPDATE trigger below with the same key.
  if new.rating = 5 then
    select owner_id into v_author
      from public.stories where id = new.story_id;
    v_author_event := v_author is not null and v_author <> new.user_id;
  end if;
  -- LOCK ORDER (third hold review, 2026-12-06; emitter lock by the
  -- sixth, 2026-12-06): this trigger emits for TWO users in one
  -- transaction (rater + author), so the pair is locked in full,
  -- in ascending user_id order, BEFORE the first event is
  -- recorded -- the emitter lock first, then both recipients.
  -- A concurrent reciprocal rating -- the author rating the
  -- rater's story at the same time -- takes the same two advisory
  -- locks in the same order instead of deadlocking. The events
  -- themselves are unchanged; only their order is sorted.
  perform public.achievement_lock_recipients(array[v_author, new.user_id]);
  if v_author_event and v_author < new.user_id then
    perform public.record_achievement_event(
      v_author, 'rating_received',
      null, null, null,
      jsonb_build_object('story_id', new.story_id, 'rating', new.rating,
                         'rater_id', new.user_id::text),
      'rating-story-5:' || new.story_id::text || ':' || new.user_id::text);
  end if;
  perform public.record_achievement_event(
    new.user_id, 'review_submitted',
    null, null, null,
    jsonb_build_object('story_id', new.story_id, 'rating', new.rating),
    'review-story:' || new.story_id::text || ':' || new.user_id::text);
  if v_author_event and v_author > new.user_id then
    perform public.record_achievement_event(
      v_author, 'rating_received',
      null, null, null,
      jsonb_build_object('story_id', new.story_id, 'rating', new.rating,
                         'rater_id', new.user_id::text),
      'rating-story-5:' || new.story_id::text || ':' || new.user_id::text);
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_story_rating
  on public.story_ratings;
create trigger achievements_story_rating
  after insert on public.story_ratings
  for each row execute function public.trg_achievement_story_rating();

-- A 4 -> 5 upgrade earns five_star_story (same idempotency key as the
-- insert path, so it can only ever fire once per story + rater).
-- review_submitted stays insert-only: any rating counts for
-- first_review, and it was already recorded at insert time.
create or replace function public.trg_achievement_story_rating_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_author uuid;
begin
  if new.rating = 5 and old.rating is distinct from 5 then
    select owner_id into v_author
      from public.stories where id = new.story_id;
    if v_author is not null and v_author <> new.user_id then
      perform public.record_achievement_event(
        v_author, 'rating_received',
        null, null, null,
        jsonb_build_object('story_id', new.story_id, 'rating', new.rating,
                           'rater_id', new.user_id::text),
        'rating-story-5:' || new.story_id::text || ':' || new.user_id::text);
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_story_rating_update
  on public.story_ratings;
create trigger achievements_story_rating_update
  after update of rating on public.story_ratings
  for each row execute function public.trg_achievement_story_rating_update();

-- ============================================================================
-- 6. Post-checks (fail the migration if the registry is wrong)
-- ============================================================================

do $do$
declare
  v_total integer;
  v_active integer;
  -- Declared explicitly (third hold review, 2026-12-06): the
  -- privilege loop below uses v_fn, and the §4 revoke loop already
  -- declares it the same way. (PL/pgSQL auto-declares FOR-loop
  -- variables, so this is defensive, not load-bearing — but the
  -- undeclared name read as a compile risk, and matching §4 costs
  -- nothing.)
  v_fn record;
begin
  -- Registry validation runs at migration time, not per event: a
  -- malformed definition fails this migration before any event is
  -- recorded, so it can never abort a gameplay write.
  perform public.validate_achievement_definitions();
  select count(*), count(*) filter (where active)
    into v_total, v_active
    from public.achievement_definitions;
  if v_total <> 22 then
    raise exception 'achievement_definitions has % rows, expected 22.', v_total;
  end if;
  if v_active <> 14 then
    raise exception 'achievement_definitions has % active rows, expected 14 (wave 1).', v_active;
  end if;
  if not exists (
    select 1 from public.achievement_definitions
     where key = 'treasure_hunter'
       and rule_type = 'threshold'
       and value_source = 'payload'
       and value_field = 'gold_to'
       and threshold = 500 and tier_step = 500 and tier_cap = 10000) then
    raise exception 'treasure_hunter rule is not the locked 500 GP tiered rule.';
  end if;
  -- value_source 'max_gold_on_hand' is retired (third hold review,
  -- 2026-12-06): the evaluator must never read live balances, so no
  -- definition may use it. Recheck is strictly event-only.
  if exists (
    select 1 from public.achievement_definitions
     where value_source = 'max_gold_on_hand') then
    raise exception 'value_source ''max_gold_on_hand'' is retired; use a payload value_field.';
  end if;
  if not exists (
    select 1 from public.achievement_tracker_launch where id = 1) then
    raise exception 'achievement_tracker_launch row is missing.';
  end if;
  -- a_story_worth_playing is DEFERRED (seventh hold review,
  -- 2026-12-06): inactive, and no author event can be emitted
  -- for it — the copy trigger is gone and the activation trigger
  -- emits roster events only.
  if exists (
    select 1 from public.achievement_definitions
     where key = 'a_story_worth_playing' and active is true) then
    raise exception 'a_story_worth_playing must be inactive (deferred, seventh hold review).';
  end if;
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'trg_achievement_story_copied') then
    raise exception 'trg_achievement_story_copied must not exist (removed, seventh hold review).';
  end if;
  -- The author-event check must verify BEHAVIOUR, not a comment
  -- literal (fourteenth hold review, 2026-12-07): the old check
  -- searched the trigger body for 'story-copy:' — a literal that
  -- also appears in OTHER functions' comments (the evaluator's
  -- story_worth_playing branch), so any future comment mentioning
  -- it inside THIS trigger would false-fail the migration.
  -- Reconciliation (fourteenth hold review): the raw trigger body
  -- contains ZERO occurrences of that literal (verified
  -- 2026-12-07), so the old check did not self-reject on the
  -- current body — but it was one comment away from doing so.
  -- What matters is what the trigger DOES: it emits exactly ONE
  -- event per roster member, keyed 'story-start:...', with
  -- author_id NULL in the payload — no author event at all.
  if (length(pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure))
      - length(replace(pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure), 'record_achievement_event', '')))
     / length('record_achievement_event') <> 1
     or position('''story-start:'' ||' in pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure)) = 0
     or position('''author_id'', null::text' in pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure)) = 0 then
    raise exception 'trg_achievement_story_started must emit roster events only: exactly one record_achievement_event call, keyed story-start:, with author_id NULL (deferred, seventh hold review; behaviour check, fourteenth hold review).';
  end if;
  -- Start RPCs carry the two-phase pre-lock (seventh hold review,
  -- 2026-12-06; TWO PHASES by the eighth, 2026-12-06): phase R
  -- (source rows) and phase E (emitter lock + recipients) are both
  -- called in each RPC, before the first emitter. The retired
  -- single helper must not exist any more — it took phase E before
  -- the new row in create.
  if position('achievement_pre_lock_story_switch_rows' in pg_get_functiondef('public.create_party_campaign(uuid, text, text, text, uuid)'::regprocedure)) = 0
     or position('achievement_pre_lock_story_switch_emitters' in pg_get_functiondef('public.create_party_campaign(uuid, text, text, text, uuid)'::regprocedure)) = 0
     or position('achievement_pre_lock_story_switch_rows' in pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure)) = 0
     or position('achievement_pre_lock_story_switch_emitters' in pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure)) = 0 then
    raise exception 'start RPCs must call both pre-lock phases (achievement_pre_lock_story_switch_rows + _emitters, eighth hold review).';
  end if;
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'achievement_pre_lock_story_switch') then
    raise exception 'achievement_pre_lock_story_switch (single helper) must not exist (retired, eighth hold review); use the two phase helpers.';
  end if;
  -- Destination check before destination lock (eighth hold review,
  -- 2026-12-06): set_party_active_campaign must call the
  -- destination check BEFORE the phase-R row lock, and call it
  -- twice (before the lock and under the lock).
  if position('achievement_check_story_switch_destination' in pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure)) = 0
     or position('achievement_check_story_switch_destination' in pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure))
       > position('achievement_pre_lock_story_switch_rows' in pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure)) then
    raise exception 'set_party_active_campaign must verify the destination before locking it (eighth hold review).';
  end if;
  if (length(pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure))
      - length(replace(pg_get_functiondef('public.set_party_active_campaign(uuid, uuid, text, uuid)'::regprocedure),
                       'achievement_check_story_switch_destination', '')))
     / length('achievement_check_story_switch_destination') <> 2 then
    raise exception 'set_party_active_campaign must call the destination check twice: before the lock and under the lock (eighth hold review).';
  end if;
  -- Quest chain order (eighth hold review, 2026-12-06; party +
  -- NO KEY UPDATE by the ninth, 2026-12-06): the quest trigger
  -- must call the chain helper (party, then campaign, FOR NO KEY
  -- UPDATE) before taking any achievement lock — the helper call
  -- must come before the first achievement_lock_recipients call
  -- in its body. A bare 'for update' on the campaign row alone
  -- is NOT enough any more: the nested completion's snapshot
  -- needs a KEY SHARE on the party row, which conflicts with a
  -- switch holding the party FOR UPDATE.
  if position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_quest_done()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_quest_done()'::regprocedure))
       > position('achievement_lock_recipients' in pg_get_functiondef('public.trg_achievement_quest_done()'::regprocedure)) then
    raise exception 'trg_achievement_quest_done must pre-lock the party+campaign chain before taking achievement locks (ninth hold review).';
  end if;
  -- Completion trigger (ninth hold review, 2026-12-06; BOTH
  -- anchors by the fifteenth, 2026-12-07): the chain helper
  -- must come before the snapshot INSERT (which needs the party
  -- KEY SHARE) AND before the first lock_recipients call (the
  -- first recipient advisory lock). The fourteenth-hold text
  -- claimed both orderings but its predicate only checked the
  -- snapshot anchor. Every anchor must exist: a missing
  -- lock_recipients call (position 0) would otherwise make
  -- "chain pos > 0" false and pass a trigger that takes no
  -- ordered lock at all.
  if position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure))
       > position('campaign_completion_snapshots' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure))
     or position('achievement_lock_recipients' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure))
       > position('achievement_lock_recipients' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure)) then
    raise exception 'trg_achievement_campaign_completed must pre-lock the party+campaign chain before its snapshot insert AND before its first recipient lock (ninth hold review; both anchors by the fifteenth, 2026-12-07).';
  end if;
  -- Single-recipient chains (ninth hold review, 2026-12-06):
  -- spell_cast and story_published must call the chain helper
  -- before their first record_achievement_event call (the
  -- recorder takes the per-user advisory lock before the INSERT
  -- that needs the campaign KEY SHARE).
  if position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_spell_cast()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_spell_cast()'::regprocedure))
       > position('record_achievement_event' in pg_get_functiondef('public.trg_achievement_spell_cast()'::regprocedure)) then
    raise exception 'trg_achievement_spell_cast must pre-lock the chain before recording (ninth hold review).';
  end if;
  if position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_story_published()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_story_published()'::regprocedure))
       > position('record_achievement_event' in pg_get_functiondef('public.trg_achievement_story_published()'::regprocedure)) then
    raise exception 'trg_achievement_story_published must pre-lock the chain before recording (ninth hold review).';
  end if;
  -- TENTH HOLD REVIEW (2026-12-07): manual completion and the
  -- spell RPCs take their parent locks BEFORE the write that can
  -- emit — the trigger-local chain call cannot fix an order the
  -- caller already broke.
  -- (a) set_campaign_complete (§5e) must lock the party row
  -- FOR UPDATE before the completed_at UPDATE.
  if position('from public.parties where id = v_party for update' in pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure)) = 0
     or position('from public.parties where id = v_party for update' in pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure))
       > position('update public.campaigns' in pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure)) then
    raise exception 'set_campaign_complete must lock the party row FOR UPDATE before the completed_at UPDATE (tenth hold review).';
  end if;
  -- (b) set_quest_status (deployed, not rewritten) must lock
  -- party before campaign: the auto-complete path's party-first
  -- claim rests on it, and the quest trigger's chain call runs
  -- after this RPC's UPDATE.
  if position('from public.parties where id = v_party for update' in pg_get_functiondef('public.set_quest_status(uuid, text)'::regprocedure)) = 0
     or position('from public.parties where id = v_party for update' in pg_get_functiondef('public.set_quest_status(uuid, text)'::regprocedure))
       > position('from public.campaigns where id = v_campaign for update' in pg_get_functiondef('public.set_quest_status(uuid, text)'::regprocedure)) then
    raise exception 'set_quest_status must lock the party row before the campaign row (tenth hold review).';
  end if;
  -- (c) Each spell RPC (§5f) must lock the campaign row before
  -- the character row, and the party row before the campaign row.
  -- The anchor after the character lock is the seat recheck
  -- ('if v_char.party_id is distinct from v_party then'), which
  -- sits immediately after the character FOR UPDATE in all three.
  for v_fn in
    select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('spend_spell_slot', 'log_cantrip_cast', 'log_ritual_cast')
  loop
    if position('perform 1 from public.campaigns where id = v_campaign for update' in pg_get_functiondef(v_fn.oid)) = 0
       or position('perform 1 from public.campaigns where id = v_campaign for update' in pg_get_functiondef(v_fn.oid))
         > position('if v_char.party_id is distinct from v_party then' in pg_get_functiondef(v_fn.oid))
       or position('from public.parties where id = v_party for update' in pg_get_functiondef(v_fn.oid)) = 0
       or position('from public.parties where id = v_party for update' in pg_get_functiondef(v_fn.oid))
         > position('perform 1 from public.campaigns where id = v_campaign for update' in pg_get_functiondef(v_fn.oid)) then
      raise exception 'spell RPC % must lock party, then campaign, before the character row (tenth hold review; party-lock existence by the fifteenth, 2026-12-07 — position() returns 0 for a missing lock, and 0 is not greater than the campaign-lock position, so a missing party lock used to pass).', v_fn.oid::regprocedure;
    end if;
  end loop;
  -- (d) The chain helper must recheck the campaign's party
  -- UNCONDITIONALLY after locking the campaign row — including
  -- when the first read saw no party (null -> party is a move
  -- the old guarded recheck missed) — and must fail closed on
  -- a missing campaign row instead of locking nothing and
  -- emitting against a ghost.
  if pg_get_functiondef('public.achievement_pre_lock_campaign_chain(uuid)'::regprocedure)
       not like '%campaign % not found%' then
    raise exception 'achievement_pre_lock_campaign_chain must fail closed on a missing campaign row (tenth hold review).';
  end if;
  if pg_get_functiondef('public.achievement_pre_lock_campaign_chain(uuid)'::regprocedure)
       ~ 'if v_party is not null then\s+select party_id into v_party_under_lock' then
    raise exception 'achievement_pre_lock_campaign_chain must recheck the party unconditionally, even when the first read saw null (tenth hold review).';
  end if;
  -- The chain helper itself must use FOR NO KEY UPDATE, not FOR
  -- UPDATE (ninth hold review, 2026-12-06): FOR UPDATE would
  -- block other chains' FK inserts and could deadlock two chains
  -- upgrading KEY SHARE to FOR UPDATE against each other.
  if position('for no key update' in pg_get_functiondef('public.achievement_pre_lock_campaign_chain(uuid)'::regprocedure)) = 0 then
    raise exception 'achievement_pre_lock_campaign_chain must lock FOR NO KEY UPDATE (ninth hold review).';
  end if;
  if has_function_privilege('authenticated',
       'public.achievement_pre_lock_campaign_chain(uuid)', 'execute') then
    raise exception 'achievement_pre_lock_campaign_chain must be revoked from authenticated.';
  end if;
  -- (e) Recorder payload-carry (§5g, eleventh hold review,
  -- 2026-12-07): the event INSERT must carry NO parent FK
  -- columns — campaign_id / party_id are NULL in the values
  -- list — and the payload merge that carries the ids must be
  -- present. A recorder that still inserts the FKs reopens
  -- the stat-update deadlock on direct browser UPDATEs.
  if position('(p_user_id, p_event_type, p_campaign_id, p_party_id, p_character_id,' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) > 0 then
    raise exception 'record_achievement_event must not insert campaign_id/party_id as FK values (eleventh hold review, §5g).';
  end if;
  if position('(p_user_id, p_event_type, null, null, p_character_id,' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0
     or position('jsonb_build_object(''campaign_id'', p_campaign_id)' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0
     or position('jsonb_build_object(''party_id'', p_party_id)' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0 then
    raise exception 'record_achievement_event must insert parent ids as NULL columns and merge them into the payload (eleventh hold review, §5g).';
  end if;
  -- (f) TWELFTH HOLD REVIEW (2026-12-07): the switch RPCs
  -- must take their ONLY character lock BEFORE phase E. Each
  -- body must contain exactly one 'update public.characters'
  -- (the campaign_id mirror) and it must come before the
  -- phase-E call — this is the Step 0b proof the reviewer
  -- asked for (whether either switch locks or updates a shared
  -- character AFTER phase E), not the event insert's FKs.
  -- A second characters UPDATE, or one after phase E, means
  -- the switch can hold a recipient advisory lock while
  -- waiting on a character row — the stat-update cycle.
  for v_fn in
    select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('create_party_campaign', 'set_party_active_campaign')
  loop
    if (length(pg_get_functiondef(v_fn.oid))
        - length(replace(pg_get_functiondef(v_fn.oid), 'update public.characters', '')))
       / length('update public.characters') <> 1
       or position('update public.characters' in pg_get_functiondef(v_fn.oid))
         > position('achievement_pre_lock_story_switch_emitters' in pg_get_functiondef(v_fn.oid)) then
      raise exception 'switch RPC % must update characters exactly once, and before phase E (twelfth hold review).', v_fn.oid::regprocedure;
    end if;
  end loop;
  -- (g) THIRTEENTH HOLD REVIEW (2026-12-07): strict evaluation
  -- mode exists on the evaluator and the recorder, and the
  -- recorder passes it through. Without it the backfill could
  -- finish clean while an eligible event went unevaluated.
  if position('p_strict boolean' in pg_get_functiondef('public.evaluate_achievements(uuid, boolean)'::regprocedure)) = 0
     or position('p_strict boolean' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0
     or position('evaluate_achievements(v_event_id, p_strict)' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0 then
    raise exception 'strict evaluation mode (p_strict) must exist on evaluate_achievements and record_achievement_event, and the recorder must pass it through (thirteenth hold review).';
  end if;
  -- (h) FOURTEENTH HOLD REVIEW (2026-12-07): a repeat
  -- completion must preserve the original completed_at, not
  -- re-stamp now() — the switch-wins probe asserts the stored
  -- timestamp and the snapshot are unchanged by the loser.
  if position('coalesce(completed_at, now())' in pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure)) = 0 then
    raise exception 'set_campaign_complete must preserve completed_at on repeat completion (fourteenth hold review).';
  end if;
  -- Phase helpers exist and are server-only.
  if has_function_privilege('authenticated',
       'public.achievement_pre_lock_story_switch_rows(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated',
       'public.achievement_pre_lock_story_switch_emitters(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated',
       'public.achievement_check_story_switch_destination(uuid, uuid)', 'execute') then
    raise exception 'story-switch pre-lock helpers must be revoked from authenticated.';
  end if;
  -- Privilege asserts: the server-only entry points must not be
  -- callable by authenticated users, on ANY overload; the only
  -- self-heal entry point (recheck) must be. reconcile_achievements
  -- no longer exists (second hold review, 2026-12-06).
  for v_fn in
    select p.oid
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('record_achievement_event', 'evaluate_achievements')
  loop
    if has_function_privilege('authenticated', v_fn.oid, 'execute') then
      raise exception 'server-only function % must be revoked from authenticated (all overloads).',
        v_fn.oid::regprocedure;
    end if;
  end loop;
  if not has_function_privilege('authenticated',
       'public.recheck_achievements(integer)', 'execute') then
    raise exception 'recheck_achievements must be granted to authenticated.';
  end if;
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'reconcile_achievements') then
    raise exception 'reconcile_achievements must not exist (removed 2026-12-06).';
  end if;
  if not exists (
    select 1 from information_schema.tables
     where table_schema = 'public'
       and table_name = 'campaign_completion_snapshots') then
    raise exception 'campaign_completion_snapshots table is missing.';
  end if;
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'campaigns'
       and column_name = 'first_started_at') then
    raise exception 'campaigns.first_started_at column is missing.';
  end if;
  if not exists (
    select 1 from information_schema.triggers
     where trigger_schema = 'public'
       and event_object_table = 'achievement_definitions'
       and trigger_name = 'validate_achievement_definition') then
    raise exception 'achievement_definitions validation trigger is missing.';
  end if;
  -- Fourth hold review (2026-12-06): the invite proof is the
  -- membership_created flag, set by respond_campaign_invite from
  -- the party_members INSERT's row count. Assert the column exists
  -- AND the live function body actually sets it — a drifted copy
  -- of the RPC (§5b) that dropped the flag must fail the migration
  -- loudly, not silently stop awarding Welcoming Table.
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'campaign_invites'
       and column_name = 'membership_created') then
    raise exception 'campaign_invites.membership_created column is missing.';
  end if;
  -- Sixth hold review (2026-12-06): a column-NAME check is not a
  -- diff. The old assert passed whenever the string
  -- 'membership_created' appeared anywhere in the body -- including
  -- a comment, or a read that never wrote the flag. These asserts
  -- check the actual WRITES, in the exact forms §5b must have:
  --   * the accept UPDATE sets membership_created from THIS
  --     acceptance's insert result: (v_party_inserted > 0);
  --   * the decline UPDATE sets it false;
  --   * the counter comes from GET DIAGNOSTICS after the
  --     party_members INSERT (the actual row count, not a
  --     timestamp and not a value carried in from elsewhere);
  --   * the emitter lock is taken before the sorted pair locks.
  -- A drifted copy that drops any of these fails the migration
  -- loudly. The full body diff against profile-friends.sql is a
  -- separate, manual clone-plan step (app-diff §2) -- these asserts
  -- are the in-migration backstop, not a substitute for it.
  if pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure)
     not like '%membership_created = (v_party_inserted > 0)%' then
    raise exception 'respond_campaign_invite does not set membership_created from the insert result; re-diff §5b against profile-friends.sql.';
  end if;
  if pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure)
     not like '%membership_created = false%' then
    raise exception 'respond_campaign_invite decline path does not clear membership_created; re-diff §5b against profile-friends.sql.';
  end if;
  if pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure)
     not like '%get diagnostics v_party_inserted = row_count%' then
    raise exception 'respond_campaign_invite does not capture the party_members insert row count; re-diff §5b against profile-friends.sql.';
  end if;
  if pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure)
     not like '%achievement_acquire_emitter_lock()%' then
    raise exception 'respond_campaign_invite does not take the emitter lock before the recipient locks.';
  end if;
  -- Write boundary for the flag (sixth hold review, 2026-12-06):
  -- exactly TWO functions may mention membership_created at all --
  -- respond_campaign_invite (the only writer) and the invite
  -- trigger (the only reader). If any other function -- a copy,
  -- a helper, a later edit -- writes or reads it, the migration
  -- fails here instead of silently widening the write boundary.
  -- send_campaign_invite in particular must never set it: a new
  -- invite row must start NULL, so a TRUE can never be carried
  -- into a later acceptance from the send path.
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prokind in ('f', 'p')   -- pg_get_functiondef raises 42809 on aggregates; scan functions/procedures only
      and pg_get_functiondef(p.oid) like '%membership_created%'
      and p.proname not in ('respond_campaign_invite',
                            'trg_achievement_invite_accepted')) then
    raise exception 'membership_created is mentioned by a function other than respond_campaign_invite / trg_achievement_invite_accepted; the flag write boundary has widened.';
  end if;
  if pg_get_functiondef('public.send_campaign_invite(uuid, uuid)'::regprocedure)
     like '%membership_created%' then
    raise exception 'send_campaign_invite must never set membership_created; a new invite must start NULL.';
  end if;
  -- Effective browser privilege (sixth hold review, 2026-12-06):
  -- a table GRANT is not the effective privilege under RLS. The
  -- clone dump carries broad grants on campaign_invites, so this
  -- assert does NOT check grants -- it checks POLICIES. There must
  -- be no INSERT / UPDATE / DELETE policy on campaign_invites at
  -- all (only the SELECT "Own invites read" policy): with RLS
  -- enabled and no write policy, a browser UPDATE that sets
  -- membership_created = true -- or a direct status = 'accepted'
  -- write -- is denied by RLS whatever the grant says. The
  -- behavioural probe (a signed-in session actually attempting
  -- the write and being denied) is in the clone plan, app-diff
  -- Step 2 probe 9; this assert is the migration-time half.
  if exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'campaign_invites'
       and cmd in ('INSERT', 'UPDATE', 'DELETE')) then
    raise exception 'campaign_invites has a write policy; the browser must not be able to write membership_created (or status) directly.';
  end if;
  -- Ninth hold review (2026-12-06): the predicate above only
  -- rejects explicit INSERT / UPDATE / DELETE policies — a
  -- single FOR ALL policy would pass it while permitting every
  -- write. Reject FOR ALL outright, and require RLS to be
  -- enabled on the table at all (with RLS off, no policy
  -- predicate means anything, and the browser could write the
  -- flag directly whatever the policies say).
  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'campaign_invites'
      and c.relrowsecurity) then
    raise exception 'campaign_invites must have RLS enabled; the flag write boundary depends on it.';
  end if;
  if exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'campaign_invites'
       and cmd = 'ALL') then
    raise exception 'campaign_invites has a FOR ALL policy; the browser must not be able to write membership_created (or status) directly.';
  end if;
  -- Server-recorded activation table (sixth hold review, 2026-12-06).
  if not exists (
    select 1 from information_schema.tables
     where table_schema = 'public'
       and table_name = 'achievement_story_activations') then
    raise exception 'achievement_story_activations table is missing.';
  end if;
  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'achievement_story_activations'
      and c.relrowsecurity) then
    raise exception 'achievement_story_activations must have RLS enabled.';
  end if;
  -- No unordered copy pick in the activation trigger (sixth hold
  -- review, 2026-12-06): a SELECT ... LIMIT 1 anywhere in
  -- trg_achievement_story_started is a fail -- the source must
  -- come from the exactly-one-copy count check. (The trigger's
  -- comments mention LIMIT 1 as the removed pattern, so the
  -- check is a regex over SELECT ... LIMIT 1, not a plain
  -- substring search.)
  if pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure)
     ~* 'select[^;]*limit\s+1' then
    raise exception 'trg_achievement_story_started must not pick a copy with LIMIT 1; use the exactly-one-copy check.';
  end if;
  if pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure)
     not like '%achievement_story_activations%' then
    raise exception 'trg_achievement_story_started does not write the server-recorded activation row.';
  end if;
  -- Emitter-lock helpers exist and are server-only.
  if has_function_privilege('authenticated',
       'public.achievement_lock_recipients(uuid[])', 'execute') then
    raise exception 'achievement_lock_recipients must be revoked from authenticated.';
  end if;
  if has_function_privilege('authenticated',
       'public.achievement_acquire_emitter_lock()', 'execute') then
    raise exception 'achievement_acquire_emitter_lock must be revoked from authenticated.';
  end if;
end
$do$;

-- ============================================================================
-- 7. Pre-launch campaign start marks (first_started_at backfill)
-- ============================================================================
-- campaigns.first_started_at starts NULL for every pre-existing
-- campaign. The story_started trigger treats a NULL mark as "never
-- started", so the first post-launch activation of a saved pre-launch
-- campaign would be misread as a genuine start. Mark the campaigns
-- that provably already started, from evidence that only exists if
-- the campaign was activated:
--   * completed_at is not null — a finished campaign was started.
--   * characters currently point at the campaign —
--     create_party_campaign and set_party_active_campaign both move
--     every party character's campaign_id to the newly active
--     campaign, so a character pointing at it proves it was active
--     (timestamp: the earliest such character's updated_at).
--   * the campaign is a party's active_campaign_id right now — it is
--     active, so it started (timestamp: the campaign's created_at;
--     only null-ness is load-bearing).
-- Anything else stays NULL: its first post-launch activation is
-- AMBIGUOUS (third hold review, 2026-12-06) — the story_started
-- trigger records the start but with no predecessor and no
-- author_id, so neither the_story_continues nor
-- a_story_worth_playing can fire from it (fourth hold review,
-- 2026-12-06). Only a campaign created after launch, whose first
-- activation the trigger itself witnesses, gets a predecessor or
-- an author. NOTE: a §7 mark is pre-launch evidence only — it
-- does NOT qualify a story copy for a_story_worth_playing in the
-- backfill either (the backfill requires the copy's campaign to
-- have been created after launch; see
-- achievement-backfill-wave1.sql §7). Verified on prod 2026-12-06
-- (read-only):
-- the couples table's be05183e (active now, 2 characters point at
-- it) and the new-test campaign a3b87b1a (active now, 1 character)
-- both get marked, as does Rick's d322193f (active now). The
-- completed couples campaign gets its completed_at.
do $do$
declare
  v_marked integer := 0;
begin
  update public.campaigns c
     set first_started_at = coalesce(
           c.completed_at,
           (select min(ch.updated_at) from public.characters ch
             where ch.campaign_id = c.id),
           c.created_at)
   where c.first_started_at is null
     and (c.completed_at is not null
          or exists (select 1 from public.characters ch
                      where ch.campaign_id = c.id)
          or exists (select 1 from public.parties p
                      where p.active_campaign_id = c.id));
  get diagnostics v_marked = row_count;
  raise notice 'first_started_at backfill: % pre-launch campaigns marked as already started', v_marked;
end
$do$;

-- Verification queries (run by hand after the migration, clone first):
--   select key, rule_type, event_type, active
--     from public.achievement_definitions order by key;
--   select count(*) from public.achievement_events;  -- 0 before backfill
--   -- RLS: as anon, select from achievement_events must be DENIED
--   -- (42501), not silently 0 rows — anon holds no grant at all.
--   -- As a signed-in user, select shows only that user's own rows;
--   -- another user's rows read as 0 rows (policy filter), never as
--   -- an error. Direct INSERT into achievement_events /
--   -- user_achievements as authenticated must be denied (42501).
--   -- Grants: select grantee, privilege_type from information_schema...
--   -- Effective EXECUTE: loop pg_proc for record_achievement_event
--   -- and evaluate_achievements and confirm no overload is
--   -- executable by authenticated (the 9-arg signature is not the
--   -- only callable shape — defaults make shorter calls work too).
--   -- See achievement-tracker-wave1-app-diff.md § Clone test plan.
