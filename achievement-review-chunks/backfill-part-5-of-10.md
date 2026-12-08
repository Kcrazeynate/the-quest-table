========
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
-- numbers are persisted in achievement_backfill