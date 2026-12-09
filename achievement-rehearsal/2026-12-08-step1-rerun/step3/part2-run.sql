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
  if 'd01d3b0a-c55e-40a1-a266-72223bfd2062' like '<%' or '76239e20-40f9-4bd5-9820-adee21516c51' like '<%'
     or 'f5c56ea3-b90b-4883-87ae-630bad29c01d' like '<%' then
    raise exception 'backfill report: fill in the first-run, rerun, and audit ids in the verify_backfill_acceptance call below before running Part 2 (the placeholders are still in place).';
  end if;
  perform public.verify_backfill_acceptance('d01d3b0a-c55e-40a1-a266-72223bfd2062', '76239e20-40f9-4bd5-9820-adee21516c51', 'f5c56ea3-b90b-4883-87ae-630bad29c01d');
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
