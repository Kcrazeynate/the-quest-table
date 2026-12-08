- before Part 2 acceptance — the run's completion claim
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
revoke all on 