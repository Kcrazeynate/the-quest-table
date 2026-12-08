public.achievement_live_audit_log from public, anon, authenticated;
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
      raise exception 'acceptance: no sealed count for section % — the freeze predates per-section seal