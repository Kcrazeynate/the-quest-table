-- ============================================================================
-- Achievement Tracker — Wave 1 backfill (run AFTER chunk 1, clone first)
-- ============================================================================
-- Status: DRAFT for Nathan + reviewer review. DO NOT RUN ON PRODUCTION.
-- Run chunk 1 first (it creates record_achievement_event, which this
-- file calls). This file is intentionally separate from the migration:
-- it is run once, by hand, after the dry-run counts below are reviewed.
--
-- Fourth hold review (2026-12-06 ~11:54 PT) — what changed in this file:
--   * INVITES: the proof is campaign_invites.membership_created
--     (set by respond_campaign_invite from the party_members
--     INSERT's actual row count — chunk-1 §5b), not a timestamp
--     comparison. The freeze requires membership_created IS TRUE.
--     Historical invites answered before that column existed have
--     NULL and are omitted as unprovable — a timestamp can be
--     equal by coincidence; the row count is the insert result.
--   * STORY COPIES: a copy's campaign must have been created AFTER
--     launch (created_at >= achievement_tracker_launch.launched_at)
--     as well as activated (first_started_at set) and started by
--     a campaign member. A §7 mark on a pre-launch campaign is
--     pre-launch evidence only — it does not prove this copy's
--     story started at a table after launch — so pre-launch
--     copies are omitted as unsupported historical candidates.
--   * RUNNER ORDER + SEAL: run_backfill_section(p_run_id,
--     p_section) processes a section's rows in RECIPIENT lock
--     order (ORDER BY user_id, then source_created_at) instead
--     of source timestamp order, so its advisory-lock order
--     matches live emitters, and it REFUSES to run unless the
--     freeze seal row exists AND matches the pinned snapshot the
--     run was opened against (seal hash + count + freeze time
--     vs the run's recorded values, plus a recomputed digest) —
--     staged rows are never consumed from an unsealed or
--     mismatched set, and never under the wrong run id.
--   * RERUN PASS CRITERIA (see Part 1): a rerun passes when THAT
--     run inserts 0 events and awards 0 new awards. Skipped
--     (already recorded) may be nonzero — that is the expected
--     idempotency signal, not a failure.
--
-- Seventh hold review (2026-12-06 ~16:50 PT) — what changed in this file:
--   * EXPLICIT RUN IDS. begin_backfill_run(p_run_id) and
--     run_backfill_section(p_run_id, p_section) now TAKE the run
--     id from the operator instead of inventing / guessing one:
--     run_backfill_section used to pick the newest 'running' run
--     (ORDER BY started_at DESC LIMIT 1), so a section could be
--     attributed to the wrong run. begin_backfill_run() used to
--     generate its own id, so two opens could not be told apart
--     by the operator. The operator generates one id (e.g.
--     gen_random_uuid()), passes it to every call, and finish
--     takes the same id. begin refuses an id that already exists
--     and refuses while another run is 'running' — enforced by a
--     partial unique index as well as the check, so the
--     enforcement survives a race between two begins.
--   * ONE RESULT PER DISTINCT SECTION. finish_backfill_run()
--     used to count nine result ROWS, so nine rows for one
--     section and none for another passed as complete. It now
--     requires the eight DISTINCT expected sections to be present
--     (set check, not a count), and a unique index on
--     (run_id, section) makes a duplicate section result raise
--     instead of silently adding a row.
--   * PINNED SEALED SNAPSHOT. A run records freeze_hash,
--     candidate_count AND freeze_frozen_at at begin. Every
--     section re-verifies the CURRENT seal row against the run's
--     pinned values AND recomputes the digest over the candidate
--     table — the runner consumes the same sealed snapshot the
--     run was opened against, not whatever the seal says today.
--     Part 2 now actually runs the seal verification the prose
--     used to promise (recomputed digest vs seal vs run).
--   * STABLE DIGEST. The candidate digest formats
--     source_created_at explicitly in UTC
--     (to_char(..., 'YYYY-MM-DD"T"HH24:MI:SS.US')) instead of
--     source_created_at::text, whose rendering depends on the
--     operator session's TimeZone / datestyle — the same frozen
--     set must hash the same in any session. payload::text is
--     jsonb output (canonical, keys sorted), so it is stable.
--   * a_story_worth_playing stays deferred (chunk-1 seventh
--     hold): still no story_started section, still no author
--     award from backfill.
--
-- Eighth hold review (2026-12-06 ~17:58 PT) — what changed in this file:
--   * PINNED SNAPSHOT PER SECTION. run_backfill_section() used to
--     verify the seal in separate statements (run row, seal row,
--     recomputed whole-set digest) and only then open the
--     candidate query — the verification did not cover what the
--     section actually consumed. Now the section holds the run
--     row FOR UPDATE for its whole duration (serializing with
--     finish/mark-failed, so a section can no longer pass the
--     'running' check while another operator marks the run
--     failed), pins the candidate table with a SHARE lock,
--     materializes its section's rows ONCE into a temp snapshot,
--     and recomputes the digest FROM THE CONSUMED ROWS against a
--     per-section digest sealed at freeze time
--     (achievement_backfill_freeze_sections). A tampered set
--     raises instead of running.
--   * PART 2 FAILS ON A BAD SEAL. Part 2 used to report its
--     verification SELECTs and then report anyway — a missing or
--     mismatched seal produced a report that looked clean. Part 2
--     now opens with a verification DO block that RAISES on a
--     missing seal row, a whole-set or per-section digest
--     mismatch, or a run whose pinned values no longer match the
--     seal. Run Part 2 as one script with ON_ERROR_STOP: a failed
--     verification suppresses the report below it.
--   * NEGATIVE TESTS USE REPRESENTABLE STATES (app-diff Step 3).
--     A "9 rows but 8 distinct sections" finish state cannot be
--     built under the unique index on (run_id, section), so the
--     finish test now hand-builds eight DISTINCT section names
--     with one unexpected and one expected missing. A second
--     running run and a duplicate section result are tested at
--     their indexes (a direct INSERT must raise a unique
--     violation). A successful rerun must itself finish
--     'complete' under a NEW run id with 0 inserted / 0 new
--     awards in every expected section (nonzero skips fine).
--
-- Ninth hold review (2026-12-06 ~18:17 PT) — what changed in this file:
--   * PART 2 RUNS UNDER ONE SNAPSHOT. Part 2 verified the seal in
--     a DO block and then reported in separate statements, so the
--     data could change between a successful verification and the
--     report queries. Part 2 is now ONE REPEATABLE READ
--     transaction (BEGIN ... SET TRANSACTION ISOLATION LEVEL
--     REPEATABLE READ ... COMMIT around the verification DO block
--     AND every report SELECT): verification and reporting read
--     the same snapshot, and a concurrent change after the
--     verification cannot reach the printed report.
--   * PART 2 REQUIRES THE EXACT EIGHT SEAL SECTIONS. Counting eight
--     per-section seal rows and checking each row's digest does
--     not catch an empty expected section replaced by an empty
--     unexpected one (both hash the empty set the same way). The
--     verification DO block now requires the SET of sealed
--     sections to be exactly the eight expected names — the same
--     check the freeze-reuse path already had.
--   * finish_backfill_run() REJECTS AN UNKNOWN OR NON-RUNNING
--     ID. The mark-failed path used to UPDATE ... WHERE status =
--     'running' and print a success NOTICE after updating zero
--     rows — a finish call against a typo'd or already-finished
--     run id looked like a pass. It now raises on an unknown
--     run_id and on a run whose status is not 'running', before
--     either branch runs.
--   * a_story_worth_playing wording corrected (ninth hold): the
--     badge is DEFERRED outright (seventh hold) — it earns from
--     NO activation, live or backfilled. The present-tense
--     "earns from live activations only" in this file's sixth-
--     hold notes was superseded text and is corrected wherever
--     it appeared as live design.
--
-- Sixth hold review (2026-12-06 ~12:24 PT) — what changed in this file:
--   * STORY COPIES OMITTED ENTIRELY. The story_started section is
--     DELETED (freeze §7, the Part 1 call, and the Part 0 copy
--     skip counts that belonged to it). A backfill copy row cannot
--     prove the server-recorded association chunk 1 now requires
--     for a_story_worth_playing: a copy row says a story was
--     copied to a campaign, not who INITIATED the start at a
--     table, and the old section inferred the starter from the
--     campaign owner and the source from a copy row alone. The
--     live award now needs the achievement_story_activations row
--     (source story + campaign + initiating account, recorded at
--     activation time), which no historical row can reconstruct.
--     a_story_worth_playing earns NOTHING in wave 1: the badge is
--     DEFERRED outright (seventh hold review, 2026-12-06) — no
--     author event is emitted from any activation, live or
--     backfilled, until the start flow binds the selected source
--     story + campaign + initiating account at start time.
--     the_story_continues was already not backfilled; it stays
--     live-only, roster-based, and separate.
--   * SEAL BINDS THE CANDIDATE CONTENTS. The freeze seal row now
--     stores candidates_hash (a deterministic hash of the whole
--     frozen candidate set, in a fixed order) and candidate_count.
--     Part 1 refuses to run -- and Part 2 refuses to report --
--     when the candidate table no longer hashes to the sealed
--     value: a seal that only says 'a freeze happened at T' cannot
--     prove the set it sealed is the set being consumed.
--   * ONE RUN ID + COMPLETION STATUS. Part 1 is now one RUN, not
--     ten independent calls: begin_backfill_run('<run_id>')
--     opens a run
--     (one run_id, status 'running', sealed hash recorded), every
--     section row is written under that run_id, and
--     finish_backfill_run() marks it 'complete' (or 'failed').
--     Part 2 reports each section UNDER ITS RUN ID; the rerun
--     pass criterion (0 inserted, 0 new awards) is judged per
--     run_id, never by comparing totals across runs.
--     (Seventh hold review, 2026-12-06: the run id is now
--     SUPPLIED by the operator, not generated by begin; one
--     active run is enforced by a partial unique index; finish
--     requires the eight DISTINCT expected sections; the run is
--     pinned to the sealed snapshot — see the seventh-hold note
--     at the top of this file.)
--   * SEPARATE SECTION TRANSACTIONS + WRITER PAUSE/DRAIN. Each
--     section runs in its OWN transaction (its own SELECT --
--     never wrap Part 1 in BEGIN ... COMMIT), and each section
--     takes the emitter lock first. SUPERSEDED (twelfth hold
--     review, 2026-12-07): the old claim that the emitter lock
--     "cannot deadlock against live multi-recipient play" is
--     WRONG — the emitter lock orders advisory locks only; it
--     does NOT prevent deadlocks with live transactions that
--     already hold source rows. That is still not a
--     licence to run alongside live writers: before Part 1 the
--     operator MUST pause writers / drain in-flight transactions
--     (see the Part 1 header -- the pg_stat_activity check) and
--     only proceed with zero in-flight achievement writers. If
--     pause/drain cannot be established, do NOT run the backfill
--     concurrently with live play; run it in a maintenance
--     window instead. Safe coexistence is an operator-established
--     precondition, not something the runner can prove from
--     inside a section.
--   * REPORT READS THE SEAL, NOT THE CANDIDATES. Part 0 / Part 2
--     read the freeze timestamp (and hash, and count) from the
--     SEAL row, so an empty freeze still reports when it froze.
--     The old 'min(frozen_at) from candidates' returned no row
--     at all when the freeze found zero candidates.
--   * LIVE SKIP DIAGNOSTICS ARE SEPARATE FROM FROZEN COUNTS.
--     The Part 0 skip queries read LIVE source tables at report
--     time; they are labelled as such and must never be compared
--     against the frozen eligible counts (the data may have moved
--     since the freeze). They explain why rows did not become
--     candidates at the time they are read -- nothing more.
--   * NO SUBTRACTION FROM CUMULATIVE TOTALS. Part 2 no longer
--     reports cumulative user_achievements totals with a note
--     inviting the reader to subtract section totals to get live
--     awards. That arithmetic was never valid: cumulative totals
--     mix backfill awards, live awards, recheck awards, and the
--     legacy check_achievements awards. EVENT TOTALS AND AWARD
--     TOTALS ARE DIFFERENT THINGS (tenth hold review,
--     2026-12-07): achievement_events with origin = 'live'
--     counts live EVENTS, not live awards — one event can award
--     zero or several tiers, and a recheck award has no new
--     event at all, so no event count is an award count. Live
--     AWARDS are counted only where awards are recorded:
--     backfill awards from achievement_backfill_runs (per run,
--     per section); a live-award total is NOT derivable from
--     the event query and must never be presented as one.
--
-- Third hold review (2026-12-06 ~11:39 PT) — what changed in this file:
--   * STAGING IS OPERATOR-ONLY. achievement_backfill_candidates,
--     achievement_backfill_runs, and achievement_backfill_freeze
--     have RLS enabled with NO policies and all grants revoked
--     from public/anon/authenticated: only the operator running
--     this file (the table owner) can read or write them.
--   * THE FREEZE SEALS EVEN WHEN EMPTY. The seal lives in
--     achievement_backfill_freeze (one row), not in "candidates is
--     non-empty": a freeze over empty source data still seals, so
--     a later re-run cannot silently rebuild a different set.
--   * ONE CONSISTENT SOURCE SNAPSHOT. PART 0a runs inside one
--     REPEATABLE READ transaction (BEGIN ... COMMIT around the DO
--     block), so every section's INSERT ... SELECT reads the same
--     snapshot. Without it, a row created mid-freeze could appear
--     in some sections and not others.
--   * COUNTS COME FROM THE RECORDER. run_backfill_section counts
--     inserted events from record_achievement_event's own return
--     ({"inserted": bool, "awards": [...]}), not from before/after
--     idempotency-key probes. The recorder is the only witness to
--     whether THIS call inserted.
--   * INVITES: joined_at >= responded_at, not created_at — the
--     same acceptance-created proof the live trigger requires
--     (responded_at null = no proof = omitted).
--   * STORY COPIES: a copy + a current member does NOT prove a
--     qualifying start. The copy's campaign must have
--     first_started_at set (chunk-1 §7/trigger: it was activated)
--     AND the starter must be a campaign member of it. A campaign
--     nobody activated, or a starter who never sat at it, earns
--     nothing. Verified on prod 2026-12-06: the only non-null copy
--     is Rick starting his OWN story (starter = author), so
--     a_story_worth_playing earns NOBODY from backfill on prod.
--
-- Second hold review (2026-12-06) — what changed in this file:
--   * ONE FIXED CANDIDATE SET. Part 0a (FREEZE) builds the candidate
--     rows once into achievement_backfill_candidates and never
--     rebuilds them. Preview (Part 0), the write (Part 1), and any
--     rerun all read the SAME frozen rows, so a preview count, a
--     write, and a rerun cannot disagree about what was eligible.
--     If the table is non-empty, the freeze refuses and reports the
--     existing freeze time.
--   * ONLY PROVABLE HISTORY. Removed outright: quest_done backfill
--     (quests carry no completion time, so current membership cannot
--     prove who was a member when a quest completed) and
--     campaign_completed backfill (current campaign_members.role is
--     NOT the role at completion — DM handoff paths update it — and
--     the current member count is NOT the count at completion).
--     both_sides_of_the_screen and table_regular therefore earn
--     from live events only; questing earns from launch day unless
--     a live quest_done event records it.
--   * STRONGER PROOF for the two partial sections. invite_accepted
--     counts ONLY when the joiner has a party_members row in the
--     invite's party — the same membership proof the live trigger
--     requires (an accepted row alone does not prove the membership
--     was created). story_started copies count ONLY when the copy's
--     campaign_id is not null AND the campaign has at least one
--     campaign_members row (someone actually sat at it). SUPERSEDED by the sixth hold review (2026-12-06): the
--     story_started section is omitted entirely — no copy row,
--     however strong, can prove the initiating account the live
--     award requires.
--   * ACTUALS, NOT PRE-CHECKS. Part 1 reports per section the events
--     actually inserted by THAT run and the new awards actually
--     returned by record_achievement_event, and persists them in
--     achievement_backfill_runs. Part 2 reports from that table.
--     "Skipped (already recorded)" is idempotency information only,
--     never the headline number. Inserted-ness comes from the
--     recorder's own return value ({"inserted": bool, ...}), not
--     from before/after key probes (third hold review, 2026-12-06).
--     Part 2 reports per run_id from achievement_backfill_runs
--     (sixth hold review, 2026-12-06); it no longer reports
--     cumulative user_achievements totals, and live awards are
--     never derived by subtracting section totals from them.
--   * PLAYER EXPECTATIONS ARE SNAPSHOT CHECKS ONLY. Part 2 lists
--     what the Dec 6 prod snapshot implies IF the frozen candidate
--     set matches it — as checks to verify against the frozen set,
--     not as predictions. If the clone's data differs, the numbers
--     differ, and that is expected.
--
-- How to use
--   0. Run PART 0a (FREEZE) as one script, BEGIN through COMMIT —
--      the REPEATABLE READ wrapper is part of it, not optional.
--      It populates the candidate set once and seals the freeze
--      (even when it finds zero candidates). Read the NOTICE:
--      per-section candidate counts. Nothing is written to
--      achievement_events yet.
--   1. Run PART 0 (dry-run counts) and read the numbers. Nothing is
--      written by Part 0. It reports frozen eligible candidates AND
--      skips by reason for each section, so a surprising zero is
--      visible before anything is written.
--   2. If the counts look right, run PART 1 — AFTER the writer
--      pause/drain step in the Part 1 header (zero in-flight
--      achievement writers, confirmed by the pg_stat_activity
--      check there). Part 1 opens ONE run with
--      begin_backfill_run(), runs each section as its own
--      transaction, and closes the run with finish_backfill_run().
--      It inserts events with
--      created_at = the original row's time (character_created uses
--      updated_at — characters has no created_at), EXCEPT gold and
--      level, which are snapshots taken at freeze time
--      (created_at = freeze time, payload snapshot:true). earned_at
--      on user_achievements is the award time (when the tracker
--      learned of it), NOT the historical event time — never read it
--      as history. Each block reports inserted events vs new awards
--      vs skipped (already recorded); re-running Part 1 must report
--      0 inserted and 0 new awards FOR THAT RUN in every section
--      (fourth hold review, 2026-12-06) — skipped (already
--      recorded) MAY be nonzero on a rerun; that is the expected
--      idempotency signal, not a failure. Judge the rerun by the
--      run row it writes to achievement_backfill_runs, not by
--      skipped being zero.
--   3. Run PART 2 (report) and compare against Part 0 and the
--      snapshot checks. Run it as one script with ON_ERROR_STOP:
--      Part 2 opens with a verification DO block that RAISES on a
--      missing or mismatched seal (eighth hold review,
--      2026-12-06) and suppresses the report — a report printed
--      under a failed verification is void.
--
-- Safety
--   * Every event uses the SAME canonical idempotency key the live
--     triggers use (no legacy prefix — a live event and a backfill
--     event for the same real occurrence share one key, so neither
--     can double-award). Every call passes origin 'backfill'.
--     Re-running Part 1 inserts nothing new (ON CONFLICT DO NOTHING)
--     and awards nothing twice (user_achievements PK).
--   * Backfill rule from the design: never award on a guess. A section
--     below lists exactly what is NOT backfilled and why.
--   * Order matters: character events come first so first_character /
--     class counts exist before anything else reads them.
--   * characters has NO created_at column — only updated_at. Character
--     backfill events use updated_at as created_at. That is approximate
--     (an edit moves updated_at), and it only affects ordering, never
--     whether the badge is earned.
--   * Gold and level are SNAPSHOTS, not historical gains: a gold
--     snapshot is emitted only when the character currently holds
--     500+ GP, a level snapshot only when the character is currently
--     level 5+, both with created_at = freeze time and payload
--     snapshot:true, gold_from / level_from null. They say
--     "this is true now", not "this happened then".
--
-- NOT backfilled (no trustworthy history — earns from launch day)
--   * lifesaver, back_from_the_brink, boss_slayer, flawless_victory,
--     last_one_standing, natural_20, natural_1 — wave 2 anyway.
--   * the_story_continues — surviving data cannot prove start
--     sequence / roster: it needs the predecessor campaign, the
--     roster at the old completion, and the roster at the new start,
--     and none of that is recoverable after the fact. Earns from
--     launch day, when the live trigger snapshots it. The backfill
--     also writes NO campaign_completion_snapshots rows.
--   * questing — REMOVED (second hold review). quests has no
--     completion time, so there is no way to prove a current member
--     was a member when a Done quest completed. Old quests credit
--     nobody. Earns from launch day via live quest_done events.
--   * both_sides_of_the_screen, table_regular — REMOVED (second hold
--     review). Both need completion-time facts (role, member count)
--     and the surviving tables only hold CURRENT role / count.
--     campaign_members.role is updated by DM handoff paths, so a
--     current 'dm'/'player' is not proof of the role at completion.
--     Earn from live events only.
--   * first_spell is NOT BACKFILLED AT ALL (twelfth hold review,
--     2026-12-07): the spell_cast section is omitted entirely —
--     see section 2 in Part 0a. A logged cast proves a cast
--     happened, not who owned the character or whether it was a
--     companion at the time, and character_changes carries no
--     cast-time actor. first_spell earns from launch day, when
--     the live trigger reads the owner at cast time. (It used
--     to be PARTIAL — every logged cast counted, even one later
--     undone — that assumed the current owner was the cast-time
--     owner, which the surviving tables cannot prove.)
--   * a_story_worth_playing is NOT BACKFILLED AT ALL (sixth hold
--     review, 2026-12-06).
--     The live award requires the server-recorded association in
--     chunk-1 achievement_story_activations (source story +
--     campaign + INITIATING account, recorded at activation time).
--     A copy row cannot prove who initiated the start, and the
--     old section inferred the starter from the campaign owner.
--     No historical row can reconstruct the initiating account,
--     so every story copy is omitted, however strong its other
--     evidence looks. DEFERRED (seventh hold review,
--     2026-12-06): the badge earns from NO activation in wave 1,
--     live or backfilled — there is no live author award for
--     this text to describe any more.
--   * welcoming_table is PARTIAL: only invites that went through
--     campaign_invites with status 'accepted' AND whose acceptance
--     provably created the membership — campaign_invites.
--     membership_created IS TRUE, the flag respond_campaign_invite
--     sets from the party_members INSERT's actual row count
--     (chunk-1 §5b; fourth hold review, 2026-12-06). A timestamp
--     comparison is not proof. Invites answered before the flag
--     existed (membership_created NULL) are omitted as unprovable.
--     Join-code joins have no inviter and cannot be recovered.
--     An invite with responded_at null has no proof and is omitted.
-- ============================================================================

-- ============================================================================
-- STAGING TABLES — the frozen candidate set + the run record
-- ============================================================================
-- achievement_backfill_candidates is the ONE fixed candidate set for
-- preview, write, and rerun. It is populated once by PART 0a and
-- never rebuilt: if the freeze seal row exists (or candidates exist
-- without a seal), the freeze refuses. achievement_backfill_freeze
-- is the seal: one row proving the freeze ran, even when it found
-- zero candidates. Keep the set after the run as the audit trail
-- of what was eligible.
-- achievement_backfill_runs records what each Part 1 run ACTUALLY
-- inserted and awarded, per section. Part 2 reports from it — never
-- from a pre-insert existence check and never from cumulative
-- user_achievements totals (those include live awards since launch).

create table if not exists public.achievement_backfill_candidates (
  section text not null,
  idempotency_key text primary key,
  user_id uuid not null,
  event_type text not null,
  campaign_id uuid,
  party_id uuid,
  character_id uuid,
  payload jsonb not null default '{}'::jsonb,
  source_created_at timestamptz not null,
  frozen_at timestamptz not null default now()
);

create table if not exists public.achievement_backfill_runs (
  id uuid primary key default gen_random_uuid(),
  run_id uuid not null,
  section text not null,
  run_at timestamptz not null default now(),
  inserted_events integer not null default 0,
  new_awards integer not null default 0,
  skipped integer not null default 0
);

-- Sixth hold review (2026-12-06): one run, one id. A Part 1 run
-- is opened by begin_backfill_run() (status 'running'), every
-- section row carries that run's run_id, and
-- finish_backfill_run() closes it ('complete' or 'failed').
-- Part 2 reports per run_id; a rerun is a NEW run_id whose
-- sections must each show 0 inserted and 0 new awards. The
-- freeze hash recorded here is the sealed hash the run was
-- opened against, so a later reader can tell which frozen set
-- a run consumed without trusting the candidate table as it
-- stands today.
create table if not exists public.achievement_backfill_run_log (
  run_id uuid primary key default gen_random_uuid(),
  started_at timestamptz not null default now(),
  completed_at timestamptz,
  status text not null default 'running'
    check (status in ('running', 'complete', 'failed')),
  freeze_hash text,
  candidate_count integer not null default 0,
  -- Seventh hold review (2026-12-06): the run pins the seal's
  -- frozen_at as well as its hash + count. A section re-verifies
  -- the CURRENT seal row against all three pinned values, so a
  -- re-sealed (different) freeze cannot be consumed under an old
  -- run's id, and a run cannot be judged against a seal it was
  -- never opened against.
  freeze_frozen_at timestamptz
);

-- Seventh hold review (2026-12-06): one result row per DISTINCT
-- section per run, and at most one 'running' run. The unique
-- indexes are the enforcement; the functions' checks are the belt
-- (a check-then-insert can race; a unique index cannot).
create unique index if not exists achievement_backfill_runs_run_section_key
  on public.achievement_backfill_runs (run_id, section);
create unique index if not exists achievement_backfill_run_log_one_running
  on public.achievement_backfill_run_log ((1)) where status = 'running';




-- Freeze seal (third hold review, 2026-12-06): one row proving the
-- candidate set was frozen, even when the freeze found ZERO
-- candidates. The old guard ("candidates is non-empty") did not
-- seal an empty freeze: a re-run over empty source data would
-- rebuild a different set instead of refusing. The freeze refuses
-- whenever this row exists, whatever the candidate count is.
create table if not exists public.achievement_backfill_freeze (
  id integer primary key check (id = 1),
  frozen_at timestamptz not null default now(),
  candidates_hash text,
  candidate_count integer not null default 0
);

-- Sixth hold review (2026-12-06): the seal binds the candidate
-- contents. achievement_backfill_candidates_hash() is a
-- deterministic hash of the whole frozen set -- one line per
-- candidate, in a fixed order (section, key, user, event,
-- campaign, party, character, payload, source time), md5'd.
-- The freeze stores the hash and the count in the seal row;
-- Part 1 and Part 2 recompute it and refuse to proceed when it
-- no longer matches. A seal without a hash (written by the older
-- draft) binds nothing: begin_backfill_run() treats a NULL hash
-- as unsealed and refuses, so the operator must re-freeze.
-- Seventh hold review (2026-12-06): the timestamp is formatted
-- EXPLICITLY in UTC (to_char(..., 'YYYY-MM-DD"T"HH24:MI:SS.US'))
-- instead of source_created_at::text, whose rendering depends on
-- the operator session's TimeZone / datestyle — the same frozen
-- set must hash the same in any session. payload::text is jsonb
-- output, which is canonical (keys sorted), so it is stable
-- across sessions. The one remaining format note: timestamptz
-- values carry microsecond precision, and to_char 'US' prints
-- them; two rows that differ only below a microsecond cannot
-- exist in timestamptz, so the encoding is injective here.
create or replace function public.achievement_backfill_candidates_hash()
returns text
language sql
stable
set search_path = ''
as $function$
  select md5(coalesce(string_agg(x, chr(10) order by x), ''))
    from (select section || '|' || idempotency_key || '|' || user_id::text
               || '|' || event_type
               || '|' || coalesce(campaign_id::text, '')
               || '|' || coalesce(party_id::text, '')
               || '|' || coalesce(character_id::text, '')
               || '|' || payload::text
               || '|' || to_char(source_created_at at time zone 'UTC',
                                 'YYYY-MM-DD"T"HH24:MI:SS.US') as x
            from public.achievement_backfill_candidates) s;
$function$;

revoke all on function public.achievement_backfill_candidates_hash()
  from public, anon, authenticated;

-- Per-section digest (eighth hold review, 2026-12-06): the same
-- line format as the whole-set hash, restricted to one section.
-- The freeze seals one digest per section in
-- achievement_backfill_freeze_sections, and run_backfill_section
-- recomputes the digest FROM THE ROWS IT CONSUMES (its temp
-- snapshot) and compares it to the sealed per-section digest. A
-- whole-set hash alone cannot prove the section consumed the
-- sealed rows: the set could have been rebuilt with the same
-- total hash only if every row matched, but a section-level
-- check is what ties THIS section's consumption to the seal.
-- The line format is canonical: section | key | user | event |
-- campaign | party | character | payload (jsonb, keys sorted) |
-- source_created_at in explicit UTC
-- ('YYYY-MM-DD"T"HH24:MI:SS.US'). The runner's inline recompute
-- over its temp snapshot uses this same format; keep them in sync.
create or replace function public.achievement_backfill_section_hash(
  p_section text)
returns text
language sql
stable
set search_path = ''
as $function$
  select md5(coalesce(string_agg(x, chr(10) order by x), ''))
    from (select section || '|' || idempotency_key || '|' || user_id::text
               || '|' || event_type
               || '|' || coalesce(campaign_id::text, '')
               || '|' || coalesce(party_id::text, '')
               || '|' || coalesce(character_id::text, '')
               || '|' || payload::text
               || '|' || to_char(source_created_at at time zone 'UTC',
                                 'YYYY-MM-DD"T"HH24:MI:SS.US') as x
            from public.achievement_backfill_candidates
           where section = p_section) s;
$function$;

revoke all on function public.achievement_backfill_section_hash(text)
  from public, anon, authenticated;

-- Per-section seal rows (eighth hold review, 2026-12-06): one row
-- per expected section, written by the freeze alongside the
-- whole-set seal. A section with zero candidates still seals
-- (hash of the empty set, count 0), so an empty section is a
-- sealed fact, not an absent one. Operator-only like the other
-- staging tables.
create table if not exists public.achievement_backfill_freeze_sections (
  section text primary key,
  candidates_hash text not null,
  candidate_count integer not null default 0
);
alter table public.achievement_backfill_freeze_sections enable row level security;
revoke all on public.achievement_backfill_freeze_sections from public, anon, authenticated;

-- Staging is OPERATOR-ONLY (third hold review, 2026-12-06): RLS
-- enabled with NO policies, and all grants revoked from
-- public/anon/authenticated. Only the operator running this file
-- (the table owner) can read or write the frozen set, the run
-- record, or the seal. A browser caller must never see — let alone
-- rewrite — what the backfill will award.
alter table public.achievement_backfill_candidates enable row level security;
alter table public.achievement_backfill_runs enable row level security;
alter table public.achievement_backfill_freeze enable row level security;
alter table public.achievement_backfill_run_log enable row level security;
revoke all on public.achievement_backfill_candidates from public, anon, authenticated;
revoke all on public.achievement_backfill_runs from public, anon, authenticated;
revoke all on public.achievement_backfill_freeze from public, anon, authenticated;
revoke all on public.achievement_backfill_run_log from public, anon, authenticated;

-- ============================================================================
-- PART 0a — FREEZE (run once; builds the fixed candidate set)
-- ============================================================================
-- Run the WHOLE block below, BEGIN through COMMIT, as one script:
-- the freeze reads the source tables in many statements, and only
-- the REPEATABLE READ transaction gives every section the SAME
-- snapshot. Running just the DO block (without the wrapper) loses
-- that guarantee: a row created mid-freeze could appear in some
-- sections and not others. One transaction: either the whole set
-- freezes or nothing does, so a failed freeze can simply be
-- re-run. Re-running after a successful freeze reports the existing
-- freeze and changes nothing — the seal row in
-- achievement_backfill_freeze proves the freeze happened even when
-- it found zero candidates (third hold review, 2026-12-06).

begin;
set transaction isolation level repeatable read;

do $do$
declare
  v_frozen_at timestamptz := now();
  v_n integer;
begin
  if exists (select 1 from public.achievement_backfill_freeze) then
    select frozen_at into v_frozen_at
      from public.achievement_backfill_freeze where id = 1;
    select count(*) into v_n
      from public.achievement_backfill_candidates;
    -- Sixth hold review (2026-12-06): a re-run reuses the seal
    -- only if the candidate table still hashes to the sealed
    -- value. A mismatch means the set was tampered with or
    -- rebuilt after the freeze -- refuse, do not silently
    -- consume a different set under an old seal. A seal with a
    -- NULL hash (older draft) binds nothing and is refused too.
    if (select candidates_hash from public.achievement_backfill_freeze where id = 1) is null
       or (select candidates_hash from public.achievement_backfill_freeze where id = 1)
          <> public.achievement_backfill_candidates_hash()
       or (select candidate_count from public.achievement_backfill_freeze where id = 1) <> v_n then
      raise exception 'backfill freeze: sealed hash/count does not match the candidate table (seal %, % rows now). The frozen set changed after the freeze; inspect before proceeding.',
        (select candidates_hash from public.achievement_backfill_freeze where id = 1), v_n;
    end if;
    -- Eighth hold review (2026-12-06): the per-section seal rows
    -- must also still match, and all eight expected sections must
    -- have one. A whole-set hash match with a swapped section
    -- digest — or a seal from before per-section digests existed
    -- (no freeze_sections rows) — must not be consumed silently.
    if (select count(*) from public.achievement_backfill_freeze_sections) <> 8
       or exists (
         select 1
           from public.achievement_backfill_freeze_sections fs
          where fs.candidates_hash <> public.achievement_backfill_section_hash(fs.section)
             or fs.candidate_count <> (select count(*) from public.achievement_backfill_candidates c where c.section = fs.section))
       or exists (
         select 1
           from (values ('character_created'), ('level_snapshot'), ('gold_snapshot'),
                        ('story_published'), ('table_joined'),
                        ('invite_accepted'), ('review_submitted'), ('rating_received')) as e(section)
          where not exists (
            select 1 from public.achievement_backfill_freeze_sections fs
             where fs.section = e.section)) then
      raise exception 'backfill freeze: a sealed per-section digest is missing or no longer matches the candidate table. The frozen set changed after the freeze (or the seal predates per-section digests); inspect before proceeding.';
    end if;
    raise notice 'backfill freeze: candidate set already frozen at % (% rows, hash verified against the seal). Reusing it; preview/write/rerun all read this set.', v_frozen_at, v_n;
    return;
  end if;
  if exists (select 1 from public.achievement_backfill_candidates) then
    -- Candidates without a seal: a freeze from the older draft,
    -- which sealed on "candidates is non-empty" and could not seal
    -- an empty set. Do not build over it — inspect it first.
    raise notice 'backfill freeze: candidates exist but there is no freeze seal row. Refusing to rebuild over an unsealed set; inspect achievement_backfill_candidates first.';
    return;
  end if;

  -- 1. character_created (+ level / gold SNAPSHOT candidates for the
  --    same rows). character_created uses updated_at as created_at
  --    (characters has no created_at; ordering-only approximation).
  --    Gold / level are snapshots at freeze time (payload
  --    snapshot:true, from-value null): "this is true now".
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'character_created',
         'character:' || c.id::text,
         c.user_id, 'character_created',
         c.campaign_id, c.party_id, c.id,
         jsonb_build_object(
           'class', c.class, 'gold', coalesce(c.gold, 0),
           'level', coalesce(c.level, 1)),
         c.updated_at, v_frozen_at
    from public.characters c
   where c.user_id is not null
     and left(coalesce(c.player, ''), 4) <> 'npc_'
     and coalesce(c.dismissed, false) = false
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'level_snapshot',
         'level-snapshot:' || c.id::text,
         c.user_id, 'level_changed',
         c.campaign_id, c.party_id, c.id,
         jsonb_build_object(
           'snapshot', true, 'level_from', null, 'level_to', c.level),
         v_frozen_at, v_frozen_at
    from public.characters c
   where c.user_id is not null
     and left(coalesce(c.player, ''), 4) <> 'npc_'
     and coalesce(c.dismissed, false) = false
     and coalesce(c.level, 1) >= 5
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'gold_snapshot',
         'gold-snapshot:' || c.id::text,
         c.user_id, 'gold_gained',
         c.campaign_id, c.party_id, c.id,
         jsonb_build_object(
           'snapshot', true, 'gold_from', null, 'gold_to', c.gold),
         v_frozen_at, v_frozen_at
    from public.characters c
   where c.user_id is not null
     and left(coalesce(c.player, ''), 4) <> 'npc_'
     and coalesce(c.dismissed, false) = false
     and coalesce(c.gold, 0) >= 500
  on conflict (idempotency_key) do nothing;

  -- 2. spell_cast — OMITTED ENTIRELY (twelfth hold review,
  --    2026-12-07): first_spell earns from launch only. The
  --    cast log proves a cast happened, but character_changes
  --    has NO actor column — no user_id, no player slot at cast
  --    time — and the backfill assigned the row to the
  --    character's CURRENT user_id / current player slot. No
  --    supported lifecycle path changes characters.user_id
  --    after creation (the only user_id UPDATEs in the
  --    migrations are the one-off Phase 1 data fix that set
  --    legacy player-name rows to their owner), and no
  --    supported path converts a player character into an
  --    npc_* companion or back — but neither fact is provable
  --    from the surviving tables, and a privileged direct
  --    UPDATE could change either. The live trigger reads the
  --    owner AT CAST TIME (same transaction as the cast), which
  --    the backfill cannot replicate. Same precedent as
  --    questing / both_sides_of_the_screen / table_regular /
  --    the_story_continues: when history cannot prove the
  --    recipient, the section is omitted, not approximated —
  --    a permanent award must not mint on an assumption. Prod
  --    has 0 logged casts (Dec 6, 2026 snapshot), so omitting
  --    the section changes nobody's awards on prod; it removes
  --    the risk on any other database. The seal now expects
  --    EIGHT sections, not nine.

  -- 2. story_published.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'story_published',
         'story-published:' || s.id::text,
         s.owner_id, 'story_published',
         s.campaign_id, null, null,
         jsonb_build_object('story_id', s.id),
         coalesce(s.shared_at, s.updated_at), v_frozen_at
    from public.stories s
   where s.shared is true
  on conflict (idempotency_key) do nothing;

  -- 3. table_joined from party memberships. A party_members row
  --    proves the user joined that table (joining is the decided
  --    proxy for new_tables_new_friends). Tables a player left are
  --    missing and fail closed.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'table_joined',
         'table-joined:' || pm.party_id::text || ':' || pm.user_id::text,
         pm.user_id, 'table_joined',
         null, pm.party_id, null,
         jsonb_build_object('party_id', pm.party_id),
         pm.joined_at, v_frozen_at
    from public.party_members pm
  on conflict (idempotency_key) do nothing;

  -- 4. invite_accepted (partial — invite-table accepts only, AND
  --    only where the acceptance provably created the membership:
  --    campaign_invites.membership_created IS TRUE — the flag
  --    respond_campaign_invite sets from the party_members INSERT's
  --    actual row count (chunk-1 §5b; fourth hold review,
  --    2026-12-06). A timestamp comparison (joined_at >=
  --    responded_at) is NOT proof: two timestamps can be equal by
  --    coincidence or by a manual write, and the trigger cannot
  --    tell that from a real insert. Historical invites answered
  --    before the flag existed have membership_created NULL and
  --    are omitted — unprovable, never awarded on a guess. A
  --    member from before the invite, or a member who joined by
  --    code and then accepted, has membership_created FALSE and
  --    earns nothing.
  --    PARTY ATTRIBUTION OMITTED (fourteenth hold review,
  --    2026-12-07): the candidate used to take party_id from the
  --    campaign's association AT FREEZE TIME. That is not
  --    acceptance-time evidence: campaign_invites carries no
  --    party column, party_members.joined_at is a timestamp not
  --    linked to an invite, and campaigns.party_id CAN change —
  --    the Phase A backfill set it once (phase4-parties.sql),
  --    and no constraint forbids a privileged change, so no
  --    demonstration that it "cannot change" exists. The live
  --    trigger reads the party in the SAME transaction as the
  --    acceptance, so live events keep their party; the backfill
  --    cannot replicate that, so its party_id is NULL and the
  --    payload carries no party_id key. welcoming_table is a
  --    first_event on invite_accepted and never reads party_id,
  --    so no award changes. If a future migration records the
  --    party on the invite row, restore the attribution then.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'invite_accepted',
         'invite-accepted:' || i.id::text,
         i.from_user_id, 'invite_accepted',
         i.campaign_id, null, null,
         jsonb_build_object(
           'joiner_id', i.to_user_id::text,
           'campaign_id', i.campaign_id),
         i.responded_at, v_frozen_at
    from public.campaign_invites i
   where i.status = 'accepted'
     and i.from_user_id <> i.to_user_id
     and i.responded_at is not null
     and i.membership_created is true
  on conflict (idempotency_key) do nothing;

  -- 5. Reviews (both tables) + 5-star rating_received for story
  --    authors. rating_received is a candidate ONLY for a five-star
  --    rating, with the canonical live key
  --    'rating-story-5:<story>:<rater>'.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'review_submitted',
         'review-campaign:' || r.campaign_id::text || ':' || r.user_id::text,
         r.user_id, 'review_submitted',
         r.campaign_id, null, null,
         jsonb_build_object('campaign_id', r.campaign_id, 'rating', r.rating),
         r.created_at, v_frozen_at
    from public.campaign_ratings r
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'review_submitted',
         'review-story:' || r.story_id::text || ':' || r.user_id::text,
         r.user_id, 'review_submitted',
         null, null, null,
         jsonb_build_object('story_id', r.story_id, 'rating', r.rating),
         r.created_at, v_frozen_at
    from public.story_ratings r
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'rating_received',
         'rating-story-5:' || r.story_id::text || ':' || r.user_id::text,
         s.owner_id, 'rating_received',
         null, null, null,
         jsonb_build_object('story_id', r.story_id, 'rating', r.rating,
                            'rater_id', r.user_id::text),
         r.created_at, v_frozen_at
    from public.story_ratings r
    join public.stories s on s.id = r.story_id
   where r.rating = 5
     and s.owner_id is not null
     and s.owner_id <> r.user_id
  on conflict (idempotency_key) do nothing;

  -- 6. story_started -- OMITTED ENTIRELY (sixth hold review,
  --    2026-12-06). There is NO story_started candidate section.
  --    The live award for a_story_worth_playing now requires the
  --    server-recorded association in chunk-1
  --    achievement_story_activations (source story + campaign +
  --    INITIATING account, recorded at activation time). A copy
  --    row cannot prove who initiated the start: it says a story
  --    was copied to a campaign, and the old section inferred the
  --    starter from the campaign owner -- the exact inference the
  --    sixth hold review forbids. No historical row can
  --    reconstruct the initiating account, so no story copy is a
  --    backfill candidate for the author award, however strong
  --    its other evidence looks. DEFERRED (seventh hold review,
  --    2026-12-06): a_story_worth_playing earns from NO
  --    activation in wave 1 — the badge is inactive and no author
  --    event is emitted anywhere, live or backfilled.
  --    the_story_continues was already not backfilled (it needs
  --    start sequence and rosters at two moments); it stays
  --    live-only, roster-based, and separate from the author
  --    award.

  raise notice 'backfill freeze complete at %. Candidate set is fixed from here on; preview, write, and rerun all read these rows.', v_frozen_at;
  -- Per-section counts are read by PART 0 below; the freeze itself
  -- reports only the total so the NOTICE stays short.
  select count(*) into v_n from public.achievement_backfill_candidates;
  raise notice 'backfill freeze: % total candidates frozen.', v_n;
  -- Seal the freeze even when v_n is 0 (third hold review,
  -- 2026-12-06): an empty candidate set is still a frozen set, and
  -- a later re-run must refuse instead of rebuilding over changed
  -- source data. Sixth hold review (2026-12-06): the seal BINDS
  -- the candidate contents -- it stores the hash of the frozen
  -- set and its count, computed AFTER every section insert above,
  -- so Part 1 / Part 2 can prove the set they consume is the set
  -- that was frozen. A seal that only records a time cannot do
  -- that: candidates could be added, removed, or rebuilt under
  -- it and no check would notice.
  insert into public.achievement_backfill_freeze
    (id, frozen_at, candidates_hash, candidate_count)
  values (1, v_frozen_at,
          public.achievement_backfill_candidates_hash(), v_n);
  raise notice 'backfill freeze: seal hash % (% candidates).',
    public.achievement_backfill_candidates_hash(), v_n;
  -- Eighth hold review (2026-12-06): seal one digest per section
  -- alongside the whole-set seal — including empty sections
  -- (hash of the empty set, count 0), so an empty section is a
  -- sealed fact, not an absent one. run_backfill_section
  -- recomputes its digest from the rows it consumes and compares
  -- it to this row.
  insert into public.achievement_backfill_freeze_sections
    (section, candidates_hash, candidate_count)
  select e.section,
         public.achievement_backfill_section_hash(e.section),
         (select count(*) from public.achievement_backfill_candidates c where c.section = e.section)
    from (values ('character_created'), ('level_snapshot'), ('gold_snapshot'),
                 ('story_published'), ('table_joined'),
                 ('invite_accepted'), ('review_submitted'), ('rating_received')) as e(section);
  raise notice 'backfill freeze: per-section digests sealed (8 sections).';
end
$do$;

commit;

-- ============================================================================
-- PART 0 — DRY RUN COUNTS (read-only; run this after the freeze)
-- ============================================================================
-- Eligible counts come ONLY from the frozen candidate set — never
-- from a fresh read of the source tables, so the preview cannot
-- disagree with the write. Skip counts are live explanatory reads:
-- they say why a row did NOT become a candidate.

-- Freeze identity — read from the SEAL, not the candidates
-- (sixth hold review, 2026-12-06): the old query read
-- min(frozen_at) from the candidate table, which returns NO ROW
-- at all when the freeze found zero candidates. The seal row
-- exists even for an empty freeze, and it also carries the hash
-- the set was sealed with and the count it was sealed at.
-- candidates_now / hash_now must equal sealed_candidates /
-- candidates_hash: if they do not, the frozen set changed after
-- the freeze and Part 1 must not run until it is inspected.
select f.frozen_at, f.candidates_hash as sealed_hash,
       f.candidate_count as sealed_candidates,
       (select count(*) from public.achievement_backfill_candidates) as candidates_now,
       public.achievement_backfill_candidates_hash() as hash_now
  from public.achievement_backfill_freeze f where f.id = 1;

-- Per-section seal check (eighth hold review, 2026-12-06): every
-- section's sealed digest + count must match the live candidate
-- rows for that section. hash_matches / count_matches must be
-- true in every row, and there must be 8 rows — a false here
-- stops Part 1 before it runs.
select fs.section, fs.candidates_hash as sealed_hash,
       fs.candidate_count as sealed_count,
       public.achievement_backfill_section_hash(fs.section) as hash_now,
       (select count(*) from public.achievement_backfill_candidates c where c.section = fs.section) as count_now,
       (fs.candidates_hash = public.achievement_backfill_section_hash(fs.section)) as hash_matches,
       (fs.candidate_count = (select count(*) from public.achievement_backfill_candidates c where c.section = fs.section)) as count_matches
  from public.achievement_backfill_freeze_sections fs order by fs.section;

-- Eligible candidates per section (frozen set).
select section, count(*) as candidates
  from public.achievement_backfill_candidates
 group by section order by section;

-- LIVE DIAGNOSTICS — NOT frozen counts (sixth hold review,
-- 2026-12-06). Everything below this line reads LIVE source
-- tables at the moment it is run. It is NOT the frozen set, it
-- does not come from the freeze, and it must NEVER be compared
-- against the frozen eligible counts above: the data may have
-- moved since the freeze, and a live count that disagrees with a
-- frozen count proves nothing except that time passed. These
-- queries explain, at read time, why a row did NOT become a
-- candidate (or, for the copy queries, why no story copy is a
-- candidate at all — the story_started section is omitted).
-- Skips by reason (what did NOT become a candidate, and why).
select 'skip_dismissed_characters' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and coalesce(dismissed, false) = true;

select 'skip_companion_characters' as source, count(*) as rows
  from public.characters
 where user_id is null
    or left(coalesce(player, ''), 4) = 'npc_';

select 'skip_self_invites' as source, count(*) as rows
  from public.campaign_invites
 where status = 'accepted'
   and from_user_id = to_user_id;

select 'skip_self_starts' as source, count(*) as rows
  from public.stories s
 where s.source_story_id is not null
   and s.owner_id = (select owner_id from public.stories
                      where id = s.source_story_id);

-- Accepted invites whose acceptance did NOT create the membership
-- (membership_created is false — the joiner was already a member,
-- or joined by code first — or NULL: answered before the flag
-- existed, or answered by a path that bypassed the RPC): no
-- candidate (fourth hold review, 2026-12-06: the proof is the
-- INSERT result flag, not a timestamp comparison).
select 'skip_invites_no_membership' as source, count(*) as rows
  from public.campaign_invites i
  join public.campaigns c on c.id = i.campaign_id
 where i.status = 'accepted'
   and i.from_user_id <> i.to_user_id
   and (i.responded_at is null
        or i.membership_created is not true);

-- Story copies (LIVE diagnostics only — the story_started section
-- is omitted entirely, sixth hold review, 2026-12-06, so these
-- counts explain an omission, not a per-copy eligibility rule:
-- no copy row can prove the initiating account, so no copy is a
-- candidate for any reason). A copy with no campaign behind it,
-- a campaign that was never activated, a pre-launch campaign,
-- or a starter who never sat at it would each ALSO have failed
-- the old section's gates — shown here so the omission is
-- visible, not silent.
select 'skip_copies_no_campaign' as source, count(*) as rows
  from public.stories s
 where s.source_story_id is not null
   and s.campaign_id is null;

select 'skip_copies_never_started' as source, count(*) as rows
  from public.stories s
  join public.campaigns c on c.id = s.campaign_id
 where s.source_story_id is not null
   and s.campaign_id is not null
   and c.first_started_at is null;

-- Story copies whose campaign was created BEFORE launch: the
-- activation is ambiguous even when §7 marked the campaign
-- started (fourth hold review, 2026-12-06) — a pre-launch mark
-- is pre-launch evidence, not proof this copy's story started at
-- a table after launch. Omitted as unsupported historical
-- candidates.
select 'skip_copies_prelaunch_ambiguous' as source, count(*) as rows
  from public.stories s
  join public.campaigns c on c.id = s.campaign_id
 where s.source_story_id is not null
   and s.campaign_id is not null
   and c.created_at < (select launched_at
                         from public.achievement_tracker_launch
                        where id = 1);

select 'skip_copies_starter_not_member' as source, count(*) as rows
  from public.stories s
 where s.source_story_id is not null
   and s.campaign_id is not null
   and not exists (
     select 1 from public.campaign_members cm
      where cm.campaign_id = s.campaign_id
        and cm.user_id = s.owner_id);

-- NOT backfilled at all (second hold review, 2026-12-06): Done
-- quests and completed campaigns credit nobody from history. These
-- counts are shown so the omission is visible, not silent.
select 'not_backfilled_quests_done' as source, count(*) as rows
  from public.quests q
 where q.status = 'Done';

select 'not_backfilled_campaigns_completed' as source, count(*) as rows
  from public.campaigns c
 where c.completed_at is not null;

select 'gold_below_500_no_snapshot' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and left(coalesce(player, ''), 4) <> 'npc_'
   and coalesce(dismissed, false) = false
   and coalesce(gold, 0) < 500;

select 'level_below_5_no_snapshot' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and left(coalesce(player, ''), 4) <> 'npc_'
   and coalesce(dismissed, false) = false
   and coalesce(level, 1) < 5;

-- Candidates whose key is already recorded (live event or an earlier
-- backfill run). These will report as "skipped (already recorded)"
-- in Part 1 — idempotency information, not a failure.
select section, count(*) as already_recorded
  from public.achievement_backfill_candidates bc
 where exists (
   select 1 from public.achievement_events e
    where e.idempotency_key = bc.idempotency_key)
 group by section order by section;

-- ============================================================================
-- PART 1 — THE RUN (writes events + awards from the FROZEN set)
-- ============================================================================
-- WRITER PAUSE / DRAIN — READ THIS BEFORE ANYTHING BELOW
-- (sixth hold review, 2026-12-06; REQUIREMENT for the entire
-- Part 1 write phase, eleventh hold review, 2026-12-07).
-- Writer pause/drain is a REQUIREMENT for the whole Part 1
-- write phase (every section) AND for the Part 1c live-event
-- strict audit that follows it (fifteenth hold review,
-- 2026-12-07): the audit also writes awards, so it is an
-- award-writing path too, and it must run under the same
-- pause/drain — not after writers have resumed. Keep the
-- pause in force through the audit; only then run Part 2.
-- Not a per-section option and not a property of the runner.
-- Before opening a run, pause
-- live writers (or
-- run in a maintenance window) and drain in-flight transactions:
-- run the check below and proceed ONLY when it returns zero
-- rows -- no active session is writing achievements, quests,
-- campaigns, characters, invites, or ratings right now.
--   select pid, state, now() - xact_start as xact_age, query
--     from pg_stat_activity
--    where state <> 'idle' and xact_start is not null
--      and pid <> pg_backend_pid()
--      and query not like '%pg_stat_activity%';
-- If pause/drain cannot be established, DO NOT run the backfill
-- concurrently with live play. The per-section emitter lock
-- (below) orders advisory locks ONLY — it does NOT prevent
-- conflicts with live transactions that already hold source
-- rows, and it does NOT make a backfill safe against writers
-- who are changing the very rows the freeze was built from.
-- No section runs while any live writer is active. A rerun
-- after a failed run still needs the same drain, for the
-- entire write phase again.
-- PAUSE ATTESTATION (sixteenth hold review, 2026-12-07) — the
-- pause is a HARD GATE in the report, not a note: record it,
-- or acceptance refuses. (0) The attestation table is created
-- by the Part 1c DDL block — if that block has not been applied
-- yet when you pause, create the table now (idempotent; the
-- Part 1c block re-asserts the same definition and the RLS):
--   create table if not exists public.achievement_writer_pause_attestation (
--     id uuid primary key default gen_random_uuid(),
--     started_at timestamptz not null, ended_at timestamptz,
--     scope text not null default 'wave1-backfill', note text,
--     recorded_at timestamptz not null default now());
--   alter table public.achievement_writer_pause_attestation enable row level security;
--   revoke all on public.achievement_writer_pause_attestation from public, anon, authenticated;
-- (1) When writers are paused, BEFORE
-- opening the first run, insert the attestation row:
--   insert into public.achievement_writer_pause_attestation
--     (started_at, ended_at, scope, note)
--   values (now(), null, 'wave1-backfill', 'writers paused before Part 1');
-- (2) After the Part 1c audit passes, set its end:
--   update public.achievement_writer_pause_attestation
--      set ended_at = now() where ended_at is null and scope = 'wave1-backfill';
-- (3) Part 2 / verify_backfill_acceptance() requires that row
-- to cover [first run started_at, audit audited_at]. A second
-- pause (rerun, or a re-audit) gets its OWN attestation row;
-- the acceptance needs one row covering the whole span, so if
-- the pause lapsed and was re-established, record the interval
-- that actually covers it — do not back-date a row.
--
-- Run the section calls in order below. EACH SECTION IS ITS OWN
-- TRANSACTION -- run the statements below one at a time, as
-- separate SELECTs in autocommit; NEVER wrap Part 1 in
-- BEGIN ... COMMIT (sixth hold review, 2026-12-06). One global
-- recipient order across all sections in a single transaction
-- was the alternative, and it was rejected: it would hold the
-- emitter lock and every recipient lock for the whole backfill
-- while live play waited. Separate section transactions keep
-- each section's lock footprint small, and the run_id (below)
-- is what ties the sections together into one auditable run.
-- Each call reads ONLY the frozen candidate rows for its
-- section — never the source tables — so preview, write, and
-- rerun all agree on what was eligible.
-- STRICT EVALUATION (thirteenth hold review, 2026-12-07):
-- run_backfill_section calls the recorder with p_strict = true.
-- If any definition fails evaluating an event, the call RAISES
-- and the whole section transaction rolls back — the section
-- writes NO result row, so finish_backfill_run() can never mark
-- the run 'complete'. The operator must mark the run failed,
-- fix the cause, and re-run as a NEW run_id. A run that
-- completes proves NEWLY INSERTED events were evaluated
-- successfully in strict mode (fourteenth hold review,
-- narrowed, 2026-12-07): a failed first evaluation cannot hide
-- behind a duplicate-key skip, because the failed section
-- inserted nothing to skip. It does NOT prove that for
-- PRE-EXISTING keys, which the duplicate-key path returns
-- without reevaluating — those are covered by the separate
-- Part 1c strict audit, which must pass (latest audit for the
-- seal) before Part 2 acceptance. Live gameplay keeps
-- fail-soft behaviour (a warning, other definitions still
-- evaluate); only the backfill is strict.
-- Each call reports ACTUALS for that run: events this run inserted
-- (from the recorder's own {"inserted": ...} return — third hold
-- review, 2026-12-06, not from before/after key probes) and new
-- awards actually returned by record_achievement_event. Both
-- numbers are persisted in achievement_backfill_runs. "Skipped
-- (already recorded)" is idempotency information only, never the
-- headline.
-- Re-running Part 1 must report 0 inserted and 0 new awards FOR
-- THAT RUN in every section (fourth hold review, 2026-12-06;
-- per run_id by the sixth, 2026-12-06): judge it by the rows
-- that rerun's run_id writes to achievement_backfill_runs —
-- inserted_events = 0 AND new_awards = 0 in EVERY section of
-- THAT run. Skipped (already recorded) MAY be nonzero on a
-- rerun; that is the expected idempotency signal, not a failure.
-- Do NOT judge a rerun by summing across run_ids, and do NOT
-- compare a rerun's totals against the first run's totals to
-- derive anything: each run is judged by its own rows only.
-- If any call fails, mark the run failed (see
-- finish_backfill_run below), fix it, and re-run as a NEW run:
-- finished sections insert nothing the second time. A call
-- before the freeze seal exists raises instead of running
-- (run_backfill_section requires the seal AND an open run under
-- the explicit run_id). A run that recovers work a failed run
-- already committed is a RECOVERY run, not an idempotency
-- rerun: judge it by first + recovery inserted sums equalling
-- the sealed counts, not by the rerun's zeros. And inserted
-- counts alone need not equal the sealed counts: a section
-- whose candidates already had recorded keys legitimately
-- inserts fewer than the sealed count, with the rest skipped
-- (fifteenth hold review, 2026-12-07).

-- Backfill-only tooling. Security definer (it writes events), but
-- NOT granted to any role: only the database owner running this file
-- can execute it. A browser caller must never be able to run the
-- backfill.
    -- SEVENTH HOLD REVIEW (2026-12-06): this function takes the run id
    -- EXPLICITLY (p_run_id) instead of picking the newest 'running'
    -- run. The old LIMIT 1 pick could attribute a section to the wrong
    -- run whenever two runs existed. It also pins the sealed snapshot:
    -- the section re-verifies the CURRENT seal row against the run's
    -- recorded freeze_hash + candidate_count + freeze_frozen_at AND
    -- recomputes the digest — it consumes the same frozen set the run
    -- was opened against, not whatever the seal says today.
    -- EIGHTH HOLD REVIEW (2026-12-06): the seventh-hold checks ran
    -- as separate statements before the candidate query opened, so
    -- the verification did not cover what the section consumed, and
    -- the 'running' check could pass while another operator marked
    -- the run failed. Now the section (a) holds the run row
    -- FOR UPDATE for its whole duration — finish/mark-failed blocks
    -- on that lock, and the section blocks on a run another
    -- operator already holds, so the status the section checked is
    -- the status it runs under; (b) pins the candidate table with
    -- a SHARE lock, so no writer can change the set mid-section;
    -- (c) materializes its section's rows ONCE into a temp
    -- snapshot — the single locked read, pinned at section start —
    -- and loops over THAT, never the live table; (d) recomputes
    -- the digest FROM THE CONSUMED (temp) ROWS and compares it to
    -- the per-section digest sealed at freeze time
    -- (achievement_backfill_freeze_sections). Any mismatch raises
    -- instead of consuming a different set under an old seal.
    create or replace function public.run_backfill_section(p_run_id uuid, p_section text)
    returns void
    language plpgsql
    security definer
    set search_path = ''
    as $function$
    declare
      v_c record;
      v_result jsonb;
      v_inserted integer := 0;
      v_new_awards integer := 0;
      v_skipped integer := 0;
      v_run record;
      v_seal record;
      v_section_seal record;
      v_consumed_hash text;
      v_consumed_count integer;
    begin
      -- EXPLICIT RUN, PINNED SNAPSHOT (seventh hold review,
      -- 2026-12-06; serialized by the eighth, 2026-12-06): the run
      -- must exist and be 'running' — no newest-run guess. The run
      -- row is locked FOR UPDATE and HELD for the whole section:
      -- finish_backfill_run / a mark-failed takes the same lock,
      -- so a section can no longer pass the 'running' check while
      -- another operator marks the run failed — either the section
      -- holds the lock first (finish waits, then sees this
      -- section's committed result row) or finish holds it first
      -- (marks failed, commits, and this section then raises on
      -- the status it reads under the lock).
      if p_run_id is null then
        raise exception 'backfill %: run_backfill_section requires an explicit run_id — pass the id begin_backfill_run() was opened with.', p_section;
      end if;
      select run_id, status, freeze_hash, candidate_count, freeze_frozen_at
        into v_run
        from public.achievement_backfill_run_log
       where run_id = p_run_id
         for update;
      if not found then
        raise exception 'backfill %: no run % — call begin_backfill_run() with this run_id first.', p_section, p_run_id;
      end if;
      if v_run.status <> 'running' then
        raise exception 'backfill %: run % is % (not running) — sections only run under an open run.', p_section, p_run_id, v_run.status;
      end if;
      -- PIN THE CANDIDATE TABLE (eighth hold review, 2026-12-06):
      -- SHARE mode blocks concurrent INSERT / UPDATE / DELETE on
      -- the frozen set for this section's duration while still
      -- allowing reads. The seal verification below and the
      -- snapshot read after it therefore see one stable set, not
      -- a set that changed between two statements.
      lock table public.achievement_backfill_candidates in share mode;
      select frozen_at, candidates_hash, candidate_count
        into v_seal
        from public.achievement_backfill_freeze where id = 1;
      if not found then
        raise exception 'backfill %: no freeze seal row — run PART 0a (FREEZE) before PART 1.', p_section;
      end if;
      if v_seal.candidates_hash is null
         or v_seal.candidates_hash <> public.achievement_backfill_candidates_hash() then
        raise exception 'backfill %: sealed hash does not match the candidate table — the frozen set changed after the freeze.', p_section;
      end if;
      if v_seal.candidates_hash <> v_run.freeze_hash
         or v_seal.candidate_count <> v_run.candidate_count
         or v_seal.frozen_at is distinct from v_run.freeze_frozen_at then
        raise exception 'backfill %: the seal no longer matches the snapshot run % was opened against (hash/count/freeze time) — the frozen set was re-sealed after this run opened.', p_section, p_run_id;
      end if;
      -- PER-SECTION SEAL (eighth hold review, 2026-12-06): the
      -- sealed digest + count for THIS section. A section whose
      -- seal row is missing (a freeze from before per-section
      -- digests) refuses rather than running unsealed.
      select candidates_hash, candidate_count
        into v_section_seal
        from public.achievement_backfill_freeze_sections
       where section = p_section;
      if not found then
        raise exception 'backfill %: no sealed per-section digest — the freeze predates per-section seals; re-freeze before running.', p_section;
      end if;
      -- SINGLE LOCKED READ (eighth hold review, 2026-12-06): the
      -- section's rows are materialized ONCE into a temp snapshot
      -- (dropped at commit), in recipient lock order. Everything
      -- below — the digest recompute and the consumption loop —
      -- reads this snapshot, never the live candidate table, so
      -- the verification and the consumption cannot disagree
      -- about what was consumed.
      drop table if exists pg_temp.backfill_section_snapshot;
      create temp table pg_temp.backfill_section_snapshot on commit drop as
      select section, idempotency_key, user_id, event_type,
             campaign_id, party_id, character_id, payload,
             source_created_at
        from public.achievement_backfill_candidates
       where section = p_section
       order by user_id, source_created_at, idempotency_key;
      -- DIGEST FROM THE CONSUMED ROWS (eighth hold review,
      -- 2026-12-06): recompute the section digest over the temp
      -- snapshot — the rows this section is about to consume —
      -- in the canonical line format (see
      -- achievement_backfill_section_hash) and compare it, and
      -- the row count, to the sealed per-section values. A
      -- mismatch raises instead of consuming a different set.
      select md5(coalesce(string_agg(x, chr(10) order by x), ''))
        into v_consumed_hash
        from (select section || '|' || idempotency_key || '|' || user_id::text
                   || '|' || event_type
                   || '|' || coalesce(campaign_id::text, '')
                   || '|' || coalesce(party_id::text, '')
                   || '|' || coalesce(character_id::text, '')
                   || '|' || payload::text
                   || '|' || to_char(source_created_at at time zone 'UTC',
                                     'YYYY-MM-DD"T"HH24:MI:SS.US') as x
                from pg_temp.backfill_section_snapshot) s;
      select count(*)::integer into v_consumed_count
        from pg_temp.backfill_section_snapshot;
      if v_consumed_hash <> v_section_seal.candidates_hash
         or v_consumed_count <> v_section_seal.candidate_count then
        raise exception 'backfill %: consumed snapshot does not match the sealed per-section digest (hash % / % rows consumed, sealed % / % rows) — the frozen set changed after the freeze.', p_section, v_consumed_hash, v_consumed_count, v_section_seal.candidates_hash, v_section_seal.candidate_count;
      end if;
      -- EMITTER LOCK FIRST (sixth hold review, 2026-12-06): this
      -- section takes the emitter lock before its first per-user
      -- lock, so sections serialize against each other on
      -- advisory locks. This is NOT a substitute for the
      -- pause/drain requirement (eleventh hold review,
      -- 2026-12-07): a live transaction that already holds
      -- source rows can still conflict with a section, which
      -- is why Part 1 runs only after the drain check returns
      -- zero rows, for the entire write phase.
      perform public.achievement_acquire_emitter_lock();
      -- RECIPIENT LOCK ORDER (fourth hold review, 2026-12-06): rows are
      -- processed in ascending user_id order (then source time within
      -- a user), NOT in source timestamp order. record_achievement_event
      -- takes a per-user advisory lock, and live emitters take those
      -- locks in ascending user_id order for the whole transaction —
      -- the backfill runner must take them in the same order, so
      -- sections take per-user locks in the same order live
      -- emitters do. This orders advisory locks only; it does
      -- NOT make running alongside live writers safe (eleventh
      -- hold review, 2026-12-07) — Part 1 requires the
      -- pause/drain. source_created_at is only the tiebreak within one user,
      -- where order cannot deadlock (one lock, re-entrant). The
      -- snapshot was materialized in this order, but the loop
      -- re-asserts it with its own ORDER BY: a bare SELECT from
      -- the temp table does not guarantee insertion order, and
      -- the recipient lock order is load-bearing here.
      for v_c in
        select * from pg_temp.backfill_section_snapshot
         order by user_id, source_created_at, idempotency_key
      loop
        -- Inserted-ness comes from the recorder's own return value
        -- (third hold review, 2026-12-06), NOT from before/after
        -- idempotency-key probes: a before/after probe counts a key,
        -- not this call, and a concurrent insert between the two
        -- probes would be misattributed to this run. The recorder
        -- returns {"inserted": bool, "awards": [...]}; a duplicate key
        -- reports inserted=false with no awards.
        -- STRICT MODE (thirteenth hold review, 2026-12-07): the
        -- backfill passes p_strict = true, so a definition
        -- evaluation failure RAISES instead of becoming a
        -- warning. The section transaction rolls back whole —
        -- no result row, no partial events — and the run can
        -- never complete clean until the failure is fixed and
        -- the section re-run as a new run. Live gameplay keeps
        -- fail-soft (p_strict = false, the default). A
        -- duplicate-key skip on rerun is safe only because a
        -- failed section inserted nothing: skipped rows are
        -- events whose first recording evaluated successfully.
        -- COMPLETION CLAIM, NARROWED (fourteenth hold review,
        -- 2026-12-07): a complete run proves NEWLY INSERTED
        -- events were evaluated successfully in strict mode. It
        -- does NOT prove that for PRE-EXISTING keys: a live event
        -- could already exist after a fail-soft evaluation warned
        -- and skipped a definition, and the backfill's duplicate-
        -- key path returns it without reevaluating. Those events
        -- are covered by the SEPARATE live-events strict audit
        -- (Part 1c, audit_live_events_strict), which must PASS
        -- before Part 2 acceptance — the run's completion claim
        -- is "newly inserted events evaluated successfully;
        -- pre-existing keys were not re-evaluated by this run".
        v_result := public.record_achievement_event(
          v_c.user_id, v_c.event_type,
          v_c.campaign_id, v_c.party_id, v_c.character_id,
          v_c.payload, v_c.idempotency_key,
          v_c.source_created_at, 'backfill', true);
        if coalesce((v_result ->> 'inserted')::boolean, false) then
          v_inserted := v_inserted + 1;
        else
          v_skipped := v_skipped + 1;
        end if;
        v_new_awards := v_new_awards
          + coalesce(jsonb_array_length(v_result -> 'awards'), 0);
      end loop;
      -- One result row per (run_id, section): the unique index on
      -- achievement_backfill_runs (run_id, section) makes a second
      -- call for the same section in the same run RAISE instead of
      -- silently adding a row a count-based finish could mistake
      -- for a different section (seventh hold review, 2026-12-06).
      insert into public.achievement_backfill_runs
        (run_id, section, inserted_events, new_awards, skipped)
      values (p_run_id, p_section, v_inserted, v_new_awards, v_skipped);
      raise notice 'backfill % (run %): % events inserted, % new awards, % skipped (already recorded)',
        p_section, p_run_id, v_inserted, v_new_awards, v_skipped;
    end;
    $function$;

    drop function if exists public.run_backfill_section(text);
    revoke all on function public.run_backfill_section(uuid, text)
      from public, anon, authenticated;

-- Run lifecycle (sixth hold review, 2026-12-06; explicit run id
-- by the seventh, 2026-12-06). begin opens ONE run and returns its
-- run_id; finish closes it. A run is the unit Part 2 reports and
-- the rerun criterion is judged by. begin refuses when the seal is
-- missing, when the sealed hash is NULL (older draft) or no longer
-- matches the candidate table, or when another run is still
-- 'running' (two runs must never consume the same frozen set
-- concurrently). finish marks the run 'complete' only when every
-- DISTINCT expected section has a row under that run_id -- a run
-- that stopped halfway is 'failed', never silently 'complete',
-- and a rerun is a NEW run_id.
    create or replace function public.begin_backfill_run(p_run_id uuid)
    returns uuid
    language plpgsql
    security definer
    set search_path = ''
    as $function$
    declare
      v_hash text;
      v_n integer;
      v_frozen_at timestamptz;
    begin
      if p_run_id is null then
        raise exception 'backfill: begin_backfill_run requires an explicit run_id — generate one (e.g. gen_random_uuid()) and pass it to every call in the run.';
      end if;
      if exists (select 1 from public.achievement_backfill_run_log where run_id = p_run_id) then
        raise exception 'backfill: run_id % already exists — generate a fresh id for a new run.', p_run_id;
      end if;
      if not exists (select 1 from public.achievement_backfill_freeze where id = 1) then
        raise exception 'backfill: no freeze seal row — run PART 0a (FREEZE) before PART 1.';
      end if;
      -- FREEZE-ROW LOCK (sixteenth hold review, 2026-12-07):
      -- FOR UPDATE holds the seal row for this call, so a
      -- concurrent re-seal cannot slip between the hash check
      -- below and the run_log insert in THIS call. It does NOT
      -- protect across calls (each call is its own transaction,
      -- so the lock is released when begin returns) — the
      -- cross-call protection is still the pinned-values check
      -- in run_backfill_section, which refuses a run whose
      -- pinned seal no longer matches. Low risk, honestly scoped.
      select candidates_hash, candidate_count, frozen_at into v_hash, v_n, v_frozen_at
        from public.achievement_backfill_freeze where id = 1 for update;
      if v_hash is null or v_hash <> public.achievement_backfill_candidates_hash() then
        raise exception 'backfill: sealed hash does not match the candidate table — the frozen set changed after the freeze.';
      end if;
      if exists (select 1 from public.achievement_backfill_run_log where status = 'running') then
        raise exception 'backfill: another run is still running — finish or fail it before opening a new one.';
      end if;
      insert into public.achievement_backfill_run_log
        (run_id, status, freeze_hash, candidate_count, freeze_frozen_at)
      values (p_run_id, 'running', v_hash, v_n, v_frozen_at);
      raise notice 'backfill run % opened (sealed hash %, % candidates, frozen %).', p_run_id, v_hash, v_n, v_frozen_at;
      return p_run_id;
    end;
    $function$;

    drop function if exists public.begin_backfill_run();
    revoke all on function public.begin_backfill_run(uuid)
      from public, anon, authenticated;

    create or replace function public.finish_backfill_run(p_run_id uuid, p_failed boolean default false)
    returns void
    language plpgsql
    security definer
    set search_path = ''
    as $function$
    declare
      v_sections integer;
      v_missing text;
      v_status text;
    begin
      if p_run_id is null then
        raise exception 'finish_backfill_run requires a run_id (the value begin_backfill_run() was opened with).';
      end if;
      -- SERIALIZE WITH SECTIONS (eighth hold review, 2026-12-06):
      -- hold the run row FOR UPDATE for the whole finish. A
      -- section in flight holds the same lock, so finish blocks
      -- until that section commits (and then sees its result row)
      -- instead of marking the run complete/failed underneath it;
      -- and a section that starts after finish holds the lock
      -- sees the finished status and raises.
      -- REJECT UNKNOWN / NON-RUNNING IDS (ninth hold review,
      -- 2026-12-06): the old code locked nothing for a missing
      -- run row and let the distinct-section check raise for a
      -- complete path — but the mark-failed path UPDATEd
      -- ... WHERE status = 'running' and then printed a success
      -- NOTICE after updating ZERO rows, so a finish call
      -- against a typo'd or already-finished run id looked like
      -- a pass. A finish must name a run that exists AND is
      -- still 'running', or it raises here, before either
      -- branch runs.
      select status into v_status
        from public.achievement_backfill_run_log
       where run_id = p_run_id for update;
      if v_status is null then
        raise exception 'backfill: unknown run_id % — no such run was ever opened; call begin_backfill_run() with a fresh id first.', p_run_id;
      end if;
      if v_status <> 'running' then
        raise exception 'backfill: run % is % (not running) — finish can only close an open run.', p_run_id, v_status;
      end if;
      -- DISTINCT sections (seventh hold review, 2026-12-06): the old
      -- check counted ROWS, so eight rows for one section and none for
      -- another passed as complete. Count distinct sections, then
      -- prove the SET is exactly the eight expected ones — a duplicate
      -- section result cannot hide an omitted section any more (the
      -- unique index on (run_id, section) already prevents the
      -- duplicate row from existing; this is the belt).
      select count(distinct section)::integer into v_sections
        from public.achievement_backfill_runs where run_id = p_run_id;
      if p_failed then
        update public.achievement_backfill_run_log
           set status = 'failed', completed_at = now()
         where run_id = p_run_id and status = 'running';
        raise notice 'backfill run % marked failed (% distinct section rows). Re-run as a NEW run.', p_run_id, v_sections;
        return;
      end if;
      select string_agg(e.section, ', ' order by e.section) into v_missing
        from (values ('character_created'), ('level_snapshot'), ('gold_snapshot'),
                     ('story_published'), ('table_joined'),
                     ('invite_accepted'), ('review_submitted'), ('rating_received')) as e(section)
       where not exists (
         select 1 from public.achievement_backfill_runs r
          where r.run_id = p_run_id and r.section = e.section);
      if v_sections <> 8 or v_missing is not null then
        raise exception 'backfill run % has % distinct sections, expected 8; missing: % — it stopped halfway; mark it failed with finish_backfill_run(%, true) instead of completing it.', p_run_id, v_sections, coalesce(v_missing, '(none — duplicate rows?)'), p_run_id;
      end if;
      update public.achievement_backfill_run_log
         set status = 'complete', completed_at = now()
       where run_id = p_run_id and status = 'running';
      raise notice 'backfill run % complete (8 distinct sections).', p_run_id;
    end;
    $function$;

revoke all on function public.finish_backfill_run(uuid, boolean)
  from public, anon, authenticated;

-- ===========================================================================
-- PART 1c — LIVE-EVENT STRICT AUDIT (fourteenth hold review, 2026-12-07)
-- ===========================================================================
-- A complete backfill run proves newly inserted events were
-- evaluated successfully. It cannot prove that about events
-- that ALREADY existed: the duplicate-key path returns them
-- without reevaluating, so a live event recorded under
-- fail-soft evaluation — a definition warned and was skipped —
-- would sail through a zero-insert / zero-award rerun
-- undetected. This audit is the separate, separately reported
-- path for those events: it re-evaluates EVERY live-origin
-- event in strict mode and REPAIRS it (evaluate_achievements
-- inserts only awards the first evaluation missed — already-
-- earned awards hit ON CONFLICT DO NOTHING and are not
-- re-reported). A failure is counted per event and logged as
-- a COMMITTED 'failed' audit row (fifteenth hold review,
-- 2026-12-07: the fourteenth-hold version inserted the row
-- and then RAISED, which rolled the row and every repair back
-- — a failed audit now reports through the row, it does not
-- raise). Part 2 refuses the seal until the LATEST audit row
-- for the seal hash is 'passed'. SIXTEENTH HOLD REVIEW
-- (2026-12-07): the audit row also stores the live-event
-- scope it covered (live_event_count and the (created_at, id)
-- maximum of the live events it saw), acceptance requires
-- audited_at > first run completed_at AND the live set to be
-- unchanged since the audit, and a writer-pause attestation
-- row must cover [first run started_at, audit audited_at] —
-- without it the pause is unrecorded and acceptance refuses.
-- Run it as its own
-- transaction after Part 1 and before Part 2, UNDER THE SAME
-- writer pause/drain as Part 1 (the audit writes awards):
--   select public.audit_live_events_strict();
-- On prod at launch there may be zero live events — then it
-- passes trivially with evaluated = 0, which is the correct
-- result, not a gap. Live events recorded AFTER the audit are
-- evaluated live at record time (fail-soft, by design); the
-- audit is a point-in-time check of LIVE-ORIGIN events only —
-- not proof about future events, and not proof about skipped
-- keys of other origins (backfill-origin keys are covered by
-- the run's own strict evaluation). The audit walks events in
-- recipient order (user_id, created_at, id), the same lock
-- order live emitters use.
create table if not exists public.achievement_live_audit_log (
  id uuid primary key default gen_random_uuid(),
  freeze_hash text not null,
  audited_at timestamptz not null default now(),
  evaluated integer not null default 0,
  repaired_awards integer not null default 0,
  failures integer not null default 0,
  first_failure text,
  status text not null check (status in ('passed', 'failed')),
  -- SCOPE (sixteenth hold review, 2026-12-07): what the audit
  -- actually covered, so acceptance can prove no live write
  -- landed after it. live_event_count is the number of
  -- live-origin events that existed when the audit ran;
  -- live_event_max_at / live_event_max_id are the
  -- (created_at, id) maximum of those events — the newest live
  -- event the audit saw. If a live event is recorded after the
  -- audit, the count or the max moves, and acceptance refuses.
  live_event_count integer not null default 0,
  live_event_max_at timestamptz,
  live_event_max_id uuid
);
alter table if exists public.achievement_live_audit_log
  add column if not exists live_event_count integer not null default 0;
alter table if exists public.achievement_live_audit_log
  add column if not exists live_event_max_at timestamptz;
alter table if exists public.achievement_live_audit_log
  add column if not exists live_event_max_id uuid;
-- OPERATOR-ONLY (fifteenth hold review, 2026-12-07): the same
-- controls as the other staging tables — RLS enabled, NO
-- policies, all grants revoked from public/anon/authenticated.
-- A 'passed' row authorizes Part 2 to report, and
-- first_failure can expose internal diagnostics, so a browser
-- caller must never read or write this log. Only the operator
-- running this file (the table owner) can.
alter table public.achievement_live_audit_log enable row level security;
revoke all on public.achievement_live_audit_log from public, anon, authenticated;
do $do$
begin
  if not exists (select 1 from pg_class
                  where relname = 'achievement_live_audit_log'
                    and relrowsecurity) then
    raise exception 'achievement_live_audit_log must have RLS enabled (fifteenth hold review).';
  end if;
  if has_table_privilege('anon', 'public.achievement_live_audit_log', 'select')
     or has_table_privilege('anon', 'public.achievement_live_audit_log', 'insert')
     or has_table_privilege('authenticated', 'public.achievement_live_audit_log', 'select')
     or has_table_privilege('authenticated', 'public.achievement_live_audit_log', 'insert') then
    raise exception 'achievement_live_audit_log must be operator-only: anon/authenticated hold a privilege on it (fifteenth hold review).';
  end if;
end
$do$;

-- WRITER-PAUSE ATTESTATION (sixteenth hold review, 2026-12-07):
-- the pause/drain is an operator gate and leaves no record — a
-- lapse would pass every check. This table is the record: the
-- operator inserts one row when writers are paused (started_at =
-- now(), ended_at NULL, scope 'wave1-backfill') and sets ended_at
-- = now() only after the Part 1c audit has passed and writers are
-- about to resume. verify_backfill_acceptance() requires an
-- attestation whose interval covers [first run started_at, audit
-- audited_at]; without it the acceptance raises and Part 2 is
-- refused. Operator-only, same controls as the other staging
-- tables. Part 2's report prints the attestation row.
create table if not exists public.achievement_writer_pause_attestation (
  id uuid primary key default gen_random_uuid(),
  started_at timestamptz not null,
  ended_at timestamptz,
  scope text not null default 'wave1-backfill',
  note text,
  recorded_at timestamptz not null default now()
);
alter table public.achievement_writer_pause_attestation enable row level security;
revoke all on public.achievement_writer_pause_attestation from public, anon, authenticated;
do $do$
begin
  if not exists (select 1 from pg_class
                  where relname = 'achievement_writer_pause_attestation'
                    and relrowsecurity) then
    raise exception 'achievement_writer_pause_attestation must have RLS enabled (sixteenth hold review).';
  end if;
  if has_table_privilege('anon', 'public.achievement_writer_pause_attestation', 'select')
     or has_table_privilege('anon', 'public.achievement_writer_pause_attestation', 'insert')
     or has_table_privilege('authenticated', 'public.achievement_writer_pause_attestation', 'select')
     or has_table_privilege('authenticated', 'public.achievement_writer_pause_attestation', 'insert') then
    raise exception 'achievement_writer_pause_attestation must be operator-only: anon/authenticated hold a privilege on it (sixteenth hold review).';
  end if;
end
$do$;

create or replace function public.audit_live_events_strict()
returns table(evaluated integer, repaired_awards integer, failures integer)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_ev record;
  v_awards jsonb;
  v_evaluated integer := 0;
  v_repaired integer := 0;
  v_failures integer := 0;
  v_first_failure text := null;
  v_hash text;
  -- SCOPE (sixteenth hold review, 2026-12-07): snapshot of the
  -- live-event set this audit covers, taken before the loop.
  v_live_count integer := 0;
  v_live_max_at timestamptz := null;
  v_live_max_id uuid := null;
begin
  select candidates_hash into v_hash
    from public.achievement_backfill_freeze where id = 1;
  if v_hash is null then
    raise exception 'live audit: no freeze seal row — run PART 0a (FREEZE) first.';
  end if;
  -- SCOPE SNAPSHOT (sixteenth hold review, 2026-12-07): count
  -- every live-origin event and take the (created_at, id)
  -- maximum — the newest live event this audit covers. These
  -- values are stored on the audit row; acceptance requires
  -- the live set to be unchanged (same count, same max) when
  -- Part 2 runs, so a live write after the audit is caught.
  select count(*) into v_live_count
    from public.achievement_events where origin = 'live';
  select created_at, id into v_live_max_at, v_live_max_id
    from public.achievement_events where origin = 'live'
   order by created_at desc, id desc limit 1;
  -- RECIPIENT ORDER (fifteenth hold review, 2026-12-07): walk
  -- live events in user_id, created_at, id order — the same
  -- recipient lock order live emitters and run_backfill_section
  -- use — not created_at, id. The audit calls the evaluator,
  -- which takes per-recipient advisory locks; walking in
  -- recipient order is what makes that path order-safe.
  for v_ev in
    select id from public.achievement_events
     where origin = 'live' order by user_id, created_at, id
  loop
    begin
      v_awards := public.evaluate_achievements(v_ev.id, true);
      v_evaluated := v_evaluated + 1;
      v_repaired := v_repaired + coalesce(jsonb_array_length(v_awards), 0);
    exception when others then
      -- One bad event must not abort the audit of the rest:
      -- count it, remember the first failure, keep going.
      -- The per-event subtransaction rolls back that event's
      -- partial awards, so a failed event repairs nothing
      -- silently — but repairs for events that PASSED before
      -- the failure are kept (see below).
      v_failures := v_failures + 1;
      if v_first_failure is null then
        v_first_failure := sqlerrm;
      end if;
    end;
  end loop;
  -- COMMITTED RESULT, NOT A RAISE (fifteenth hold review,
  -- 2026-12-07): the fourteenth-hold version inserted a
  -- 'failed' row and then RAISED — the raise rolled back the
  -- log row AND every award repair the call had made, so a
  -- probe expecting both a raised error and a persisted
  -- 'failed' row could never pass, and a passing repair was
  -- lost with the failure. Failures are now reported through
  -- the COMMITTED audit row (status 'failed', with the
  -- first_failure text) and the returned failures count; the
  -- function does NOT raise on a failed event. Part 2 refuses
  -- the seal unless the LATEST audit row for the seal hash is
  -- 'passed' — an older pass does not survive a later failed
  -- repeat audit. Fix the cause, re-run the audit, and the
  -- new (latest) row is what the gate reads.
  insert into public.achievement_live_audit_log
    (freeze_hash, evaluated, repaired_awards, failures, first_failure, status,
     live_event_count, live_event_max_at, live_event_max_id)
  values (v_hash, v_evaluated, v_repaired, v_failures, v_first_failure,
          case when v_failures = 0 then 'passed' else 'failed' end,
          v_live_count, v_live_max_at, v_live_max_id);
  return query select v_evaluated, v_repaired, v_failures;
end;
$function$;

revoke all on function public.audit_live_events_strict()
  from public, anon, authenticated;

-- ACCEPTANCE (fourteenth hold review, 2026-12-07): Part 2's DO
-- block verifies the SEAL, not a successful named run — it can
-- print valid seal checks and result rows for an incomplete or
-- failed run, and a failed run can leave earlier sections
-- committed, so a later run legitimately skips work the failed
-- run already wrote. This function is the explicit acceptance
-- check for the two named runs, called by the operator after
-- the rerun (see Part 2 header):
--   select public.verify_backfill_acceptance('<first_run_id>', '<rerun_id>', '<audit_id>');
-- It RAISES unless: both runs exist with status 'complete'
-- and are pinned to the CURRENT seal; the rerun started after
-- the first run completed; each run has EXACTLY the eight
-- expected sections (no extras — independently re-established
-- here, not inherited from finish_); per section,
-- inserted + skipped equals the sealed candidate count for
-- that section; and the RERUN inserted ZERO and awarded ZERO
-- in every section (fifteenth hold review, 2026-12-07: the
-- fourteenth-hold verifier never read new_awards, so zero
-- inserts + nonzero awards passed — that is the negative
-- case now). A rerun that inserted or awarded anything was a
-- RECOVERY run, not an idempotency rerun — do not report it
-- as one; name the failed run it recovered from in the report
-- instead, and judge the recovery by first + recovery
-- inserted sums equalling the sealed counts, not by the
-- rerun's zeros. The named audit id must be a 'passed' row
-- for this seal AND the latest audit row for it — a failed
-- repeat audit after an older pass does not satisfy the gate.
create or replace function public.verify_backfill_acceptance(p_first_run uuid, p_rerun uuid, p_audit_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_expected text[] := array['character_created', 'level_snapshot', 'gold_snapshot',
                             'story_published', 'table_joined',
                             'invite_accepted', 'review_submitted', 'rating_received'];
  v_section text;
  v_run uuid;
  v_sealed integer;
  v_first_ins integer;
  v_first_awd integer;
  v_first_skip integer;
  v_rerun_ins integer;
  v_rerun_awd integer;
  v_rerun_skip integer;
  v_status text;
  v_hash text;
  v_count integer;
  v_frozen_at timestamptz;
  v_run_hash text;
  v_run_count integer;
  v_run_frozen timestamptz;
  v_first_started timestamptz;
  v_first_completed timestamptz;
  v_rerun_started timestamptz;
  v_audit_hash text;
  v_audit_status text;
  v_audit_at timestamptz;
  v_audit_evaluated integer;
  v_audit_repaired integer;
  v_audit_failures integer;
  v_n_sections integer;
  -- SCOPE / ATTESTATION (sixteenth hold review, 2026-12-07)
  v_audit_count integer;
  v_audit_max_at timestamptz;
  v_audit_max_id uuid;
  v_live_count_now integer;
  v_live_max_at_now timestamptz;
  v_live_max_id_now uuid;
  v_first_started2 timestamptz;
begin
  if p_first_run is null or p_rerun is null or p_audit_id is null then
    raise exception 'acceptance: first run id, rerun id, and audit id are all required.';
  end if;
  if p_first_run = p_rerun then
    raise exception 'acceptance: first run and rerun must be different run ids.';
  end if;
  -- BOTH RUNS PINNED TO THE CURRENT SEAL (fifteenth hold review,
  -- 2026-12-07): the fourteenth-hold verifier never checked
  -- which seal the runs consumed. A run opened against an older
  -- seal must not pass against the current one.
  select candidates_hash, candidate_count, frozen_at
    into v_hash, v_count, v_frozen_at
    from public.achievement_backfill_freeze where id = 1;
  if v_hash is null then
    raise exception 'acceptance: no freeze seal row.';
  end if;
  for v_run in
    select r.run_id from (values (p_first_run), (p_rerun)) as r(run_id)
  loop
    select status, freeze_hash, candidate_count, freeze_frozen_at,
           started_at, completed_at
      into v_status, v_run_hash, v_run_count, v_run_frozen,
           v_first_started, v_first_completed
      from public.achievement_backfill_run_log
     where run_id = v_run;
    if v_status is null then
      raise exception 'acceptance: run % was never opened.', v_run;
    end if;
    if v_status <> 'complete' then
      raise exception 'acceptance: run % is % (not complete).', v_run, v_status;
    end if;
    if v_run_hash is distinct from v_hash
       or v_run_count <> v_count
       or v_run_frozen is distinct from v_frozen_at then
      raise exception 'acceptance: run % was pinned to a different seal than the current one.', v_run;
    end if;
    -- EXACT SECTION SET (fifteenth hold review): finish_ covers
    -- the set at finish time, but this standalone verifier must
    -- independently establish it — eight rows, exactly the
    -- expected names, no extras.
    select count(distinct section) into v_n_sections
      from public.achievement_backfill_runs where run_id = v_run;
    if v_n_sections <> 8 then
      raise exception 'acceptance: run % has % distinct sections, expected 8.', v_run, v_n_sections;
    end if;
    if exists (select 1 from public.achievement_backfill_runs r
                where r.run_id = v_run
                  and r.section <> all (v_expected)) then
      raise exception 'acceptance: run % has a section outside the eight expected names.', v_run;
    end if;
  end loop;
  -- RERUN FOLLOWS THE FIRST RUN (fifteenth hold review): the
  -- named rerun must be a LATER, DISTINCT, completed run
  -- against the same seal — started after the first run
  -- completed — not the same run, and not a run from before it.
  select completed_at into v_first_completed
    from public.achievement_backfill_run_log where run_id = p_first_run;
  select started_at into v_rerun_started
    from public.achievement_backfill_run_log where run_id = p_rerun;
  if v_rerun_started is null or v_first_completed is null
     or v_rerun_started <= v_first_completed then
    raise exception 'acceptance: rerun % did not start after first run % completed (rerun must follow the first run).', p_rerun, p_first_run;
  end if;
  foreach v_section in array v_expected loop
    select candidate_count into v_sealed
      from public.achievement_backfill_freeze_sections
     where section = v_section;
    if v_sealed is null then
      raise exception 'acceptance: no sealed count for section % — the freeze predates per-section seals.', v_section;
    end if;
    select coalesce(sum(inserted_events), -1), coalesce(sum(new_awards), -1), coalesce(sum(skipped), -1)
      into v_first_ins, v_first_awd, v_first_skip
      from public.achievement_backfill_runs
     where run_id = p_first_run and section = v_section;
    select coalesce(sum(inserted_events), -1), coalesce(sum(new_awards), -1), coalesce(sum(skipped), -1)
      into v_rerun_ins, v_rerun_awd, v_rerun_skip
      from public.achievement_backfill_runs
     where run_id = p_rerun and section = v_section;
    if v_first_ins + v_first_skip <> v_sealed then
      raise exception 'acceptance: first run section % inserted % + skipped % = %, expected sealed count % (a section result is missing or a run was reported against the wrong seal).', v_section, v_first_ins, v_first_skip, v_first_ins + v_first_skip, v_sealed;
    end if;
    -- ZERO INSERTS *AND* ZERO AWARDS (fifteenth hold review):
    -- the fourteenth-hold verifier never read new_awards, so a
    -- rerun with zero inserts but a nonzero award count passed.
    -- That is the negative case: zero inserts + nonzero awards
    -- is NOT an idempotency rerun.
    if v_rerun_ins <> 0 or v_rerun_awd <> 0 or v_rerun_skip <> v_sealed then
      raise exception 'acceptance: rerun section % inserted % + new awards % + skipped % (expected inserted 0 + awards 0 + skipped % = sealed count). This rerun did work — it was a RECOVERY run, not an idempotency rerun; report it as such with the failed run it recovered from.', v_section, v_rerun_ins, v_rerun_awd, v_rerun_skip, v_sealed;
    end if;
  end loop;
  -- AUDIT: the named audit must be 'passed' AND the LATEST
  -- audit row for this seal (fifteenth hold review). A failed
  -- repeat audit after an older pass must not be masked by it.
  select freeze_hash, status, audited_at, evaluated, repaired_awards, failures,
         live_event_count, live_event_max_at, live_event_max_id
    into v_audit_hash, v_audit_status, v_audit_at,
         v_audit_evaluated, v_audit_repaired, v_audit_failures,
         v_audit_count, v_audit_max_at, v_audit_max_id
    from public.achievement_live_audit_log where id = p_audit_id;
  if v_audit_hash is null then
    raise exception 'acceptance: audit % does not exist.', p_audit_id;
  end if;
  if v_audit_hash <> v_hash then
    raise exception 'acceptance: audit % is for a different seal hash than the current one.', p_audit_id;
  end if;
  if v_audit_status <> 'passed' then
    raise exception 'acceptance: audit % is % (not passed) — the latest audit for this seal must pass.', p_audit_id, v_audit_status;
  end if;
  if exists (select 1 from public.achievement_live_audit_log a
              where a.freeze_hash = v_hash
                and (a.audited_at, a.id) > (v_audit_at, p_audit_id)) then
    raise exception 'acceptance: audit % is not the latest audit for this seal — a later audit row exists; the latest one must pass.', p_audit_id;
  end if;
  -- AUDIT MUST POSTDATE THE FIRST RUN (sixteenth hold review,
  -- 2026-12-07): an audit that ran BEFORE the first run
  -- completed cannot have covered the first run's events. The
  -- audit is a point-in-time check bound only to the seal hash
  -- until this check ties it to the run timeline.
  select started_at, completed_at into v_first_started2, v_first_completed
    from public.achievement_backfill_run_log where run_id = p_first_run;
  if v_audit_at is null or v_first_completed is null
     or v_audit_at <= v_first_completed then
    raise exception 'acceptance: audit % ran at % — it must postdate the first run % completing at % (the audit must cover the first run, not precede it).', p_audit_id, v_audit_at, p_first_run, v_first_completed;
  end if;
  -- LIVE SCOPE UNCHANGED SINCE THE AUDIT (sixteenth hold
  -- review, 2026-12-07): the audit's stored live-event count
  -- and (created_at, id) maximum must still equal the live
  -- events that exist NOW (in Part 2's snapshot, since this
  -- function is called inside it). A live write after the
  -- audit — a new event, or any event at all — moves the count
  -- or the max, and acceptance refuses. The pause is an
  -- operator gate; this comparison is the check that the gate
  -- actually held.
  select count(*) into v_live_count_now
    from public.achievement_events where origin = 'live';
  select created_at, id into v_live_max_at_now, v_live_max_id_now
    from public.achievement_events where origin = 'live'
   order by created_at desc, id desc limit 1;
  if v_live_count_now <> v_audit_count
     or v_live_max_at_now is distinct from v_audit_max_at
     or v_live_max_id_now is distinct from v_audit_max_id then
    raise exception 'acceptance: live events changed after audit % (audit covered % live events, newest % / %; now % live events, newest % / %) — a live write landed after the audit; re-run the audit under the pause before reporting.', p_audit_id, v_audit_count, v_audit_max_at, v_audit_max_id, v_live_count_now, v_live_max_at_now, v_live_max_id_now;
  end if;
  -- PAUSE ATTESTATION (sixteenth hold review, 2026-12-07):
  -- the pause/drain leaves no record on its own, so a lapse
  -- would pass every check above. Require one attestation row
  -- whose interval covers [first run started_at, audit
  -- audited_at]. The pause is a HARD GATE in the report, not
  -- a note: no attestation, no acceptance, no Part 2 report.
  if not exists (select 1 from public.achievement_writer_pause_attestation a
                  where a.scope = 'wave1-backfill'
                    and a.started_at <= v_first_started2
                    and a.ended_at is not null
                    and a.ended_at >= v_audit_at) then
    raise exception 'acceptance: no writer-pause attestation covers [first run started %, audit %] — the pause is a hard gate; record the attestation (started_at at pause, ended_at after the audit) and re-run Part 2.', v_first_started2, v_audit_at;
  end if;
  raise notice 'acceptance: first run % and rerun % are both complete against seal %, 8 sections each, per-section inserted+skipped = sealed counts, rerun inserted 0 and awarded 0 everywhere; audit % passed (evaluated %, repaired %, failures %).', p_first_run, p_rerun, v_hash, p_audit_id, v_audit_evaluated, v_audit_repaired, v_audit_failures;
end;
$function$;

revoke all on function public.verify_backfill_acceptance(uuid, uuid, uuid)
  from public, anon, authenticated;

-- ONE run (sixth hold review, 2026-12-06). Open it, run each
-- section as its OWN transaction (its own SELECT, autocommit --
-- never wrap these in BEGIN ... COMMIT), then close it. The
-- run_id begin_backfill_run() returns is the id finish takes:
-- copy it from the NOTICE / result of the begin call into the
-- finish call. If any section fails, close the run as failed
-- -- select public.finish_backfill_run('<run_id>', true); --
-- fix the cause, and re-run as a NEW run (new run_id). There
-- is NO story_started call: that section is omitted (sixth
-- hold review, 2026-12-06) -- 8 sections, not 9.
-- The operator supplies the run id (seventh hold review,
-- 2026-12-06): generate ONE id, use it for EVERY call in this
-- run, and pass it to finish. Copy it from the begin call's
-- result / NOTICE into the '<run_id>' placeholders below:
--   select public.begin_backfill_run(gen_random_uuid());
--   select public.run_backfill_section('<run_id>', 'character_created');
--   ...
--   select public.finish_backfill_run('<run_id>');
-- begin refuses a run_id that already exists and refuses while
-- another run is 'running' (enforced by a partial unique index
-- as well as the check); run_backfill_section refuses a run_id
-- that is not open, and refuses when the seal no longer matches
-- the snapshot the run was opened against.
select public.begin_backfill_run(gen_random_uuid());
-- Character events first so first_character / class counts exist
-- before anything else reads them.
select public.run_backfill_section('<run_id>', 'character_created');
select public.run_backfill_section('<run_id>', 'level_snapshot');
select public.run_backfill_section('<run_id>', 'gold_snapshot');
select public.run_backfill_section('<run_id>', 'story_published');
select public.run_backfill_section('<run_id>', 'table_joined');
select public.run_backfill_section('<run_id>', 'invite_accepted');
select public.run_backfill_section('<run_id>', 'review_submitted');
select public.run_backfill_section('<run_id>', 'rating_received');
-- Close the run with the SAME run_id:
--   select public.finish_backfill_run('<run_id>');

-- ============================================================================
-- PART 2 — REPORT (read-only; compare against Part 0 + snapshot checks)
-- ============================================================================
-- Only backfill-origin events are reported here: live events recorded
-- after launch must not be mistaken for backfilled history. Note that
-- earned_at on user_achievements is the AWARD time (when the tracker
-- learned of it), not the historical event time — never read it as
-- history.

-- SEAL VERIFICATION (seventh hold review, 2026-12-06; FAILING by
-- the eighth, 2026-12-06; ONE SNAPSHOT + EXACT NAMES by the
-- ninth, 2026-12-06): Part 2 must re-prove the seal before it
-- reports anything. The seventh-hold version only SELECTed the
-- comparisons — a missing or mismatched seal still produced a
-- report that looked clean underneath them. Now the DO block below
-- RAISES on a missing seal row, a whole-set or per-section digest
-- mismatch, a missing per-section seal row, a sealed section set
-- that is not exactly the eight expected names, or any run whose
-- pinned values (hash, count, freeze time) no longer match the
-- seal. Run Part 2 as ONE SCRIPT with ON_ERROR_STOP
-- (psql -v ON_ERROR_STOP=1): a failed verification aborts the
-- script and SUPPRESSES the report queries below it. A report
-- printed under a failed verification is void — stop and inspect
-- the staging tables before telling Nathan the backfill is done.
-- And run it as the ONE REPEATABLE READ transaction below (BEGIN
-- through the COMMIT at the end of the file): the eighth-hold DO
-- block verified in one statement and reported in later ones, so
-- the data could change after a successful check and before the
-- report printed. Verification and reporting must read one
-- snapshot.
-- The SELECTs after the DO block are the visible evidence of the
-- same comparisons, for the report.
-- ONE SNAPSHOT (ninth hold review, 2026-12-06): Part 2 runs as
-- ONE REPEATABLE READ transaction (see below).
-- ACCEPTANCE (fourteenth hold review, 2026-12-07; THREE
-- ARGUMENTS by the fifteenth, 2026-12-07): this DO block
-- verifies the SEAL, not a successful named run — but it
-- CALLS the acceptance function in the same REPEATABLE READ
-- snapshot (see the perform inside the DO block), so the
-- acceptance and the report cannot disagree. The call takes
-- BOTH run ids AND the audit id:
--   select public.verify_backfill_acceptance('<first_run_id>', '<rerun_id>', '<audit_id>');
-- It raises unless both runs are complete and pinned to the
-- current seal, the rerun started after the first run
-- completed, each run has exactly the eight expected
-- sections, per-section inserted+skipped equals the sealed
-- count, and the rerun inserted zero AND awarded zero
-- everywhere. A rerun that inserted or awarded anything was
-- a recovery run — report it as one, with the failed run it
-- recovered from, not as the idempotency rerun. The named
-- audit must be 'passed' AND the latest audit row for the
-- seal.
-- ONE SNAPSHOT (ninth hold review, 2026-12-06): Part 2 runs as
-- ONE REPEATABLE READ transaction — the BEGIN / SET TRANSACTION
-- below, through the COMMIT at the end of this file. The
-- verification DO block and EVERY report SELECT below it read
-- the same snapshot: a concurrent change after a successful
-- verification cannot reach the printed report. Do NOT run Part
-- 2 statement-by-statement in autocommit (each statement would
-- take a fresh snapshot) and do NOT split it across sessions.
begin;
set transaction isolation level repeatable read;
do $do$
declare
  v_seal record;
  v_bad_section text;
  v_bad_run uuid;
  v_audit record;
begin
  select frozen_at, candidates_hash, candidate_count
    into v_seal
    from public.achievement_backfill_freeze where id = 1;
  if not found then
    raise exception 'backfill report: no freeze seal row — Part 2 cannot verify anything; the report is suppressed.';
  end if;
  if v_seal.candidates_hash is null
     or v_seal.candidates_hash <> public.achievement_backfill_candidates_hash()
     or v_seal.candidate_count <> (select count(*) from public.achievement_backfill_candidates) then
    raise exception 'backfill report: sealed hash/count does not match the candidate table — the frozen set changed after the freeze; the report is suppressed.';
  end if;
  select fs.section into v_bad_section
    from public.achievement_backfill_freeze_sections fs
   where fs.candidates_hash <> public.achievement_backfill_section_hash(fs.section)
      or fs.candidate_count <> (select count(*) from public.achievement_backfill_candidates c where c.section = fs.section)
   limit 1;
  if v_bad_section is not null then
    raise exception 'backfill report: sealed per-section digest for % no longer matches the candidate table — the report is suppressed.', v_bad_section;
  end if;
  if (select count(*) from public.achievement_backfill_freeze_sections) <> 8 then
    raise exception 'backfill report: per-section seal rows are incomplete (expected 8) — the freeze predates per-section seals; the report is suppressed.';
  end if;
  -- EXACT EIGHT NAMES (twelfth hold review, 2026-12-07; was NINE
  --   until the spell_cast section was omitted): counting
  -- eight rows and checking each row's digest does NOT catch an
  -- empty expected section replaced by an empty unexpected one
  -- (both hash the empty set the same way — the digest check
  -- passes either way). Require the SET of sealed sections to
  -- be exactly the eight expected names, the same check the
  -- freeze-reuse path already makes.
  if exists (
    select 1
      from (values ('character_created'), ('level_snapshot'), ('gold_snapshot'),
                   ('story_published'), ('table_joined'),
                   ('invite_accepted'), ('review_submitted'), ('rating_received')) as e(section)
     where not exists (
       select 1 from public.achievement_backfill_freeze_sections fs
        where fs.section = e.section))
     or exists (
    select 1 from public.achievement_backfill_freeze_sections fs
     where fs.section not in ('character_created', 'level_snapshot', 'gold_snapshot',
                              'story_published', 'table_joined',
                              'invite_accepted', 'review_submitted', 'rating_received')) then
    raise exception 'backfill report: sealed per-section names are not exactly the eight expected sections — an expected section is missing or an unexpected one replaced it; the report is suppressed.';
  end if;
  select run_id into v_bad_run
    from public.achievement_backfill_run_log r
   where r.freeze_hash is distinct from v_seal.candidates_hash
      or r.candidate_count <> v_seal.candidate_count
      or r.freeze_frozen_at is distinct from v_seal.frozen_at
   limit 1;
  if v_bad_run is not null then
    raise exception 'backfill report: run % was pinned to a different sealed snapshot than the current seal — the report is suppressed.', v_bad_run;
  end if;
  -- LIVE-AUDIT GATE (fourteenth hold review, 2026-12-07;
  -- LATEST-ROW RULE by the fifteenth, 2026-12-07): the seal
  -- proves the frozen set, not that pre-existing live events
  -- were evaluated successfully. The LATEST audit row for THIS
  -- seal hash must be 'passed' — ANY earlier passed row does
  -- not count: a failed repeat audit after an older pass
  -- invalidates the gate until a new audit passes. The
  -- report below prints that audit's identity, scope,
  -- evaluated count, and repair count.
  select a.id, a.audited_at, a.evaluated, a.repaired_awards, a.failures, a.status,
         a.live_event_count, a.live_event_max_at, a.live_event_max_id
    into v_audit
    from public.achievement_live_audit_log a
   where a.freeze_hash = v_seal.candidates_hash
   order by a.audited_at desc, a.id desc limit 1;
  if v_audit is null then
    raise exception 'backfill report: no live-events strict audit (Part 1c, audit_live_events_strict) for this seal — run the audit first; the report is suppressed.';
  end if;
  if v_audit.status <> 'passed' then
    raise exception 'backfill report: the latest live-events strict audit for this seal is % (audit %, % failures, first: run the audit again after fixing the cause) — an older pass does not satisfy the gate.', v_audit.status, v_audit.id, v_audit.failures;
  end if;
  -- LIVE SCOPE STILL EQUAL (sixteenth hold review, 2026-12-07):
  -- the audit's stored live-event count and (created_at, id)
  -- maximum must still match the live events in THIS snapshot.
  -- verify_backfill_acceptance() below checks the same thing
  -- against the NAMED audit id; this check ties it to the
  -- LATEST audit row the gate just read, so the two cannot
  -- disagree. A live write after the audit refuses the report.
  if (select count(*) from public.achievement_events where origin = 'live') <> v_audit.live_event_count then
    raise exception 'backfill report: live events changed after audit % (audit covered % live events; the live set now differs) — re-run the audit under the pause before reporting.', v_audit.id, v_audit.live_event_count;
  end if;
  -- NAMED-RUN ACCEPTANCE IN THE SAME SNAPSHOT (fifteenth hold
  -- review, 2026-12-07): the seal check above verifies the
  -- seal, not a successful named run. verify_ checks the two
  -- named runs AND the named audit in this same REPEATABLE
  -- READ snapshot, so the acceptance and the report below
  -- cannot disagree. Fill in the three ids from the rehearsal
  -- before running Part 2.
  if '<first_run_id>' like '<%' or '<rerun_id>' like '<%'
     or '<audit_id>' like '<%' then
    raise exception 'backfill report: fill in the first-run, rerun, and audit ids in the verify_backfill_acceptance call below before running Part 2 (the placeholders are still in place).';
  end if;
  perform public.verify_backfill_acceptance('<first_run_id>', '<rerun_id>', '<audit_id>');
end
$do$;

select f.frozen_at as seal_frozen_at, f.candidates_hash as seal_hash,
       f.candidate_count as seal_count,
       public.achievement_backfill_candidates_hash() as hash_now,
       (f.candidates_hash = public.achievement_backfill_candidates_hash())
         as seal_matches_table
  from public.achievement_backfill_freeze f where f.id = 1;
-- Latest live-events strict audit for this seal (fifteenth hold
-- review, 2026-12-07): the DO block above already required this
-- row to be 'passed'; this SELECT prints its identity, scope,
-- evaluated count, and repair count into the report.
select id as audit_id, freeze_hash, audited_at, evaluated,
       repaired_awards, failures, first_failure, status,
       live_event_count as audited_live_events,
       live_event_max_at as audited_newest_live_event_at,
       live_event_max_id as audited_newest_live_event_id,
       (select count(*) from public.achievement_events where origin = 'live') as live_events_now,
       (select max(created_at) from public.achievement_events where origin = 'live') as newest_live_event_at_now
  from public.achievement_live_audit_log
 where freeze_hash = (select candidates_hash from public.achievement_backfill_freeze where id = 1)
 order by audited_at desc, id desc limit 1;
-- Writer-pause attestation (sixteenth hold review, 2026-12-07):
-- the hard gate. The row below must cover [first run started_at,
-- audit audited_at]; acceptance already raised without it.
select id as attestation_id, started_at, ended_at, scope, note, recorded_at
  from public.achievement_writer_pause_attestation
 where scope = 'wave1-backfill'
 order by started_at desc limit 1;
select run_id, started_at, status, freeze_hash, candidate_count,
       freeze_frozen_at,
       (freeze_hash = (select candidates_hash from public.achievement_backfill_freeze where id = 1))
         as hash_matches_seal,
       (candidate_count = (select candidate_count from public.achievement_backfill_freeze where id = 1))
         as count_matches_seal,
       (freeze_frozen_at = (select frozen_at from public.achievement_backfill_freeze where id = 1))
         as frozen_at_matches_seal
  from public.achievement_backfill_run_log order by started_at desc;

-- Run log: every run, its status, and the frozen set it consumed.
-- A 'failed' run is not a completed backfill, however many of its
-- sections show inserts; only a 'complete' run counts.
select run_id, started_at, completed_at, status, freeze_hash,
       candidate_count
  from public.achievement_backfill_run_log
 order by started_at desc;

-- What each run ACTUALLY inserted and awarded, per section, UNDER
-- ITS OWN RUN ID (sixth hold review, 2026-12-06). This is the
-- authoritative backfill record — not a pre-insert existence
-- check and not a cumulative total. Judge a rerun by its own
-- run_id's rows only: inserted_events = 0 AND new_awards = 0 in
-- every section of THAT run. Never sum across run_ids, and never
-- compare one run's totals against another's to derive anything.
-- One row per (run_id, section) is enforced by the unique index
-- (seventh hold review, 2026-12-06), so each sum below is a
-- single-row value — the sums exist only so the shape of this
-- report did not change.
select run_id, section,
       sum(inserted_events) as events_inserted,
       sum(new_awards) as new_awards,
       sum(skipped) as skipped,
       max(run_at) as last_run_at
  from public.achievement_backfill_runs
 group by run_id, section order by run_id, section;

-- Backfill-origin events by type (the event log's own record).
select event_type, count(*) as events, count(distinct user_id) as users
  from public.achievement_events
 where origin = 'backfill'
 group by event_type order by event_type;

-- Live vs backfill EVENTS, counted where they are actually
-- recorded (sixth hold review, 2026-12-06; events-vs-awards
-- distinction by the tenth, 2026-12-07). There is NO
-- cumulative user_achievements query in this report any more:
-- cumulative badge totals mix backfill awards, live awards,
-- recheck awards, and legacy check_achievements awards, so
-- subtracting section totals from them cannot produce the live
-- awards -- that arithmetic was never valid, and the query that
-- invited it is deleted, not relabelled. The query below counts
-- EVENTS by origin — it does NOT count awards: one live event
-- can award zero or several tiers, and a recheck award has no
-- new event, so a live-award total is not derivable from it
-- and must never be presented as one. A badge total on a
-- profile is a display total, not an audit input.
select origin, event_type, count(*) as events,
       count(distinct user_id) as users
  from public.achievement_events
 group by origin, event_type order by origin, event_type;

-- ============================================================================
-- SNAPSHOT CHECKS — verify against the FROZEN candidate set, not predictions
-- ============================================================================
-- The numbers below are the Dec 6, 2026 prod snapshot (read-only
-- verification that day). They are CHECKS: if the frozen candidate
-- set was built from the same data, the backfill must produce
-- exactly this. If the clone's data differs from the snapshot, the
-- numbers differ — and that is expected. A mismatch against the
-- frozen set itself (not against this snapshot) is what stops the
-- run: read the events before telling Nathan the backfill is done.
--
-- Snapshot (prod, 2026-12-06):
--   Nathan: 4 characters, 4 distinct classes, max level 5,
--     max gold 414 GP. 1 party membership. 1 shared story.
--   Rick: 1 character, 1 class, max level 1, max gold 15 GP.
--     2 party memberships. 1 shared story.
--   Angela: 1 character, 1 class, max level 2, max gold 19 GP.
--     1 party membership.
--   Logged spell casts (character_changes slot/cantrip/ritual): 0.
--   Campaign invites: 0 rows at all (so no accepted invites).
--   Campaign ratings: 0. Story ratings: 0 (so no five-star ratings
--     anywhere). Done quests: 5 (all in the completed couples
--     campaign). Completed campaigns: 1.
--   Story copies: 2 — one with campaign_id NULL (SKIPPED, no
--     campaign behind it), one pointing at Rick's d322193f whose
--     single campaign member is Rick himself (SKIPPED: it is Rick
--     starting his OWN story cff7db3a — starter = source author, a
--     self-start; verified 2026-12-06, third hold review — and
--     d322193f was created 2026-12-03, BEFORE launch, so it is
--     also excluded as an ambiguous pre-launch activation by the
--     fourth hold review's created_at >= launched_at gate). So
--     a_story_worth_playing earns NOBODY from backfill on prod.
--
-- Expected from the frozen set IF it matches the snapshot:
--   Nathan: first_character, seasoned_adventurer tier 5,
--     character_for_every_occasion (4 classes),
--     published_storyteller.
--   Rick: first_character, published_storyteller.
--   Angela: first_character.
--   NOBODY: treasure_hunter (richest balance is 414 GP — nobody
--     reaches 500), first_spell (0 logged casts), questing /
--     both_sides_of_the_screen / table_regular / the_story_continues
--     (not backfilled — see header), welcoming_table (0 invite rows
--     at all), five_star_story (0 five-star ratings),
--     new_tables_new_friends (most tables per user is 2),
--     a_story_worth_playing (the story_started section is omitted
--     entirely under the sixth hold review — no copy can prove
--     the initiating account — so it earns NOBODY from backfill
--     for a stronger reason than the old copy gates; the two
--     copies would have failed those gates too, one with no
--     campaign, one a self-start on a pre-launch campaign).
--   If the report shows anything else, stop and read the events
--   before telling Nathan the backfill is done.

-- END OF PART 2 (ninth hold review, 2026-12-06): the COMMIT that
-- closes the single REPEATABLE READ transaction opened at the
-- start of Part 2. Verification and every report SELECT above
-- read one snapshot. Do not delete this COMMIT or run Part 2
-- statement-by-statement in autocommit.
commit;
