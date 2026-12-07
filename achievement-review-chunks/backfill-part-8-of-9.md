ew, 2026-12-07: the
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
  select freeze_hash, status, audited_at, evaluated, repaired_awards, failures
    into v_audit_hash, v_audit_status, v_audit_at,
         v_audit_evaluated, v_audit_repaired, v_audit_failures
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
-- ONE SNAPSHOT (ninth hold review, 2026-12-06): Part 2 runs as-- ACCEPTANCE (fourteenth hold review, 2026-12-07; THREE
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
-- audit m