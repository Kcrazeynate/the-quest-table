gin events are reported here: live events recorded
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
-- ONE SNAPSHOT (ninth hold review, 2026-12-06): Part 2 runs as-- ACCEPTANCE (fourteenth hold review, 2026-12-07): this DO
-- block verifies the SEAL, not a successful named run. After
-- the rerun, call the acceptance function with BOTH run ids:
--   select public.verify_backfill_acceptance('<first_run_id>', '<rerun_id>');
-- It raises unless both runs are complete, eight sections
-- each, per-section inserted+skipped equals the sealed count,
-- and the rerun inserted zero everywhere. A rerun that
-- inserted anything was a recovery run — report it as one,
-- with the failed run it recovered from, not as the
-- idempotency rerun.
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
  -- LIVE-AUDIT GATE (fourteenth hold review, 2026-12-07): the
  -- seal proves the frozen set, not that pre-existing live
  -- events were evaluated successfully. A passing Part 1c audit
  -- for THIS seal hash must exist, or the report is suppressed.
  if not exists (
    select 1 from public.achievement_live_audit_log a
     where a.freeze_hash = v_seal.candidates_hash
       and a.status = 'passed') then
    raise exception 'backfill report: no passing live-events strict audit (Part 1c, audit_live_events_strict) for this seal — run the audit first; the report is suppressed.';
  end if;
end
$do$;

select f.frozen_at as seal_frozen_at, f.candidates_hash as seal_hash,
       f.candidate_count as seal_count,
       public.achievement_backfill_candidates_hash() as hash_now,
       (f.candidates_hash = public.achievement_backfill_candidates_hash())
         as seal_matches_table
  from public.achievement_backfill_freeze f where f.id = 1;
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
