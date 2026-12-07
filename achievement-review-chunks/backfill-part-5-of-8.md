 fs.section) as count_now,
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
-- write phase (every section), not a per-section option and
-- not a property of the runner. Before opening a run, pause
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
-- completes with zero inserts / zero awards in every section
-- therefore proves every eligible event evaluated successfully,
-- not just that the keys were already recorded: a failed first
-- evaluation cannot hide behind a duplicate-key skip, because
-- the failed section inserted nothing to skip. Live gameplay
-- keeps fail-soft behaviour (a warning, other definitions still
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
-- the explicit run_id).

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
      select run_id, status, free