tus and raises.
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
-- re-reported). A failure is counted per event, logged, and
-- the audit RAISES, so Part 2 refuses the seal until the cause
-- is fixed and the audit passes. Run it as its own transaction
-- after Part 1 and before Part 2:
--   select public.audit_live_events_strict();
-- On prod at launch there may be zero live events — then it
-- passes trivially with evaluated = 0, which is the correct
-- result, not a gap. Live events recorded AFTER the audit are
-- evaluated live at record time (fail-soft, by design); the
-- audit is a point-in-time repair check for pre-existing
-- events, not a standing guarantee about future ones.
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
  for v_ev in
    select id from public.achievement_events
     where origin = 'live' order by created_at, id
  loop
    begin
      v_awards := public.evaluate_achievements(v_ev.id, true);
      v_evaluated := v_evaluated + 1;
      v_repaired := v_repaired + coalesce(jsonb_array_length(v_awards), 0);
    exception when others then
      -- One bad event must not abort the audit of the rest:
      -- count it, remember the first failure, keep going, and
      -- fail at the end with the total. The per-event
      -- subtransaction rolls back that event's partial awards,
      -- so a failed event repairs nothing silently.
      v_failures := v_failures + 1;
      if v_first_failure is null then
        v_first_failure := sqlerrm;
      end if;
    end;
  end loop;
  insert into public.achievement_live_audit_log
    (freeze_hash, evaluated, repaired_awards, failures, first_failure, status)
  values (v_hash, v_evaluated, v_repaired, v_failures, v_first_failure,
          case when v_failures = 0 then 'passed' else 'failed' end);
  if v_failures > 0 then
    raise exception 'live audit: % of % live events failed strict re-evaluation (first: %). Fix the cause and re-run the audit; Part 2 will not accept this seal.', v_failures, v_evaluated + v_failures, v_first_failure;
  end if;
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
--   select public.verify_backfill_acceptance('<first_run_id>', '<rerun_id>');
-- It RAISES unless: both runs exist with status 'complete';
-- each has all eight expected sections; per section,
-- inserted + skipped equals the sealed candidate count for
-- that section; and the RERUN inserted ZERO in every section
-- (a rerun that inserted anything was a RECOVERY run, not an
-- idempotency rerun — do not report it as one; name the failed
-- run it recovered from in the report instead, and judge the
-- recovery by first + recovery inserted sums equalling the
-- sealed counts, not by the rerun's zeros).
create or replace function public.verify_backfill_acceptance(p_first_run uuid, p_rerun uuid)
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
  v_first_skip integer;
  v_rerun_ins integer;
  v_rerun_skip integer;
  v_status text;
begin
  if p_first_run is null or p_rerun is null then
    raise exception 'acceptance: both run ids are required (first run and rerun).';
  end if;
  if p_first_run = p_rerun then
    raise exception 'acceptance: first run and rerun must be different run ids.';
  end if;
  for v_run in
    select r.run_id from (values (p_first_run), (p_rerun)) as r(run_id)
  loop
    select status into v_status from public.achievement_backfill_run_log
     where run_id = v_run;
    if v_status is null then
      raise exception 'acceptance: run % was never opened.', v_run;
    end if;
    if v_status <> 'complete' then
      raise exception 'acceptance: run % is % (not complete).', v_run, v_status;
    end if;
  end loop;
  foreach v_section in array v_expected loop
    select candidate_count into v_sealed
      from public.achievement_backfill_freeze_sections
     where section = v_section;
    if v_sealed is null then
      raise exception 'acceptance: no sealed count for section % — the freeze predates per-section seals.', v_section;
    end if;
    select coalesce(sum(inserted_events), -1), coalesce(sum(skipped), -1)
      into v_first_ins, v_first_skip
      from public.achievement_backfill_runs
     where run_id = p_first_run and section = v_section;
    select coalesce(sum(inserted_events), -1), coalesce(sum(skipped), -1)
      into v_rerun_ins, v_rerun_skip
      from public.achievement_backfill_runs
     where run_id = p_rerun and section = v_section;
    if v_first_ins + v_first_skip <> v_sealed then
      raise exception 'acceptance: first run section % inserted % + skipped % = %, expected sealed count % (a section result is missing or a run was reported against the wrong seal).', v_section, v_first_ins, v_first_skip, v_first_ins + v_first_skip, v_sealed;
    end if;
    if v_rerun_ins <> 0 or v_rerun_skip <> v_sealed then
      raise exception 'acceptance: rerun section % inserted % + skipped % (expected inserted 0 + skipped % = sealed count). This rerun did work — it was a RECOVERY run, not an idempotency rerun; report it as such with the failed run it recovered from.', v_section, v_rerun_ins, v_rerun_skip, v_sealed;
    end if;
  end loop;
  raise notice 'acceptance: first run % and rerun % are both complete, 8 sections each, per-section inserted+skipped = sealed counts, rerun inserted 0 everywhere.', p_first_run, p_rerun;
end;
$function$;

revoke all on function public.verify_backfill_acceptance(uuid, uuid)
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
-- Only backfill-ori