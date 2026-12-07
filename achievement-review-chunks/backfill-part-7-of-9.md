 from public.achievement_backfill_run_log where run_id = p_run_id) then
        raise exception 'backfill: run_id % already exists — generate a fresh id for a new run.', p_run_id;
      end if;
      if not exists (select 1 from public.achievement_backfill_freeze where id = 1) then
        raise exception 'backfill: no freeze seal row — run PART 0a (FREEZE) before PART 1.';
      end if;
      select candidates_hash, candidate_count, frozen_at into v_hash, v_n, v_frozen_at
        from public.achievement_backfill_freeze where id = 1;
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
-- for the seal hash is 'passed'. Run it as its own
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
  status text not null check (status in ('passed', 'failed'))
);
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
begin
  select candidates_hash into v_hash
    from public.achievement_backfill_freeze where id = 1;
  if v_hash is null then
    raise exception 'live audit: no freeze seal row — run PART 0a (FREEZE) first.';
  end if;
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
    (freeze_hash, evaluated, repaired_awards, failures, first_failure, status)
  values (v_hash, v_evaluated, v_repaired, v_failures, v_first_failure,
          case when v_failures = 0 then 'passed' else 'failed' end);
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
-- in every section (fifteenth hold revi