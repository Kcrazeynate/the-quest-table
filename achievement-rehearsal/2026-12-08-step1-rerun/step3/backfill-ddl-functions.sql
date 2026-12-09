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

