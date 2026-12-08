s.', v_section;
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
-- ONE SNAPSHOT (ninth hold review, 2026-12-06): Part 2 runs as
-- ONE REPEATABLE READ transaction (see below).
-- ACCEPTANCE (fourteenth hold review, 2026-12-07; THREE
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
-- audit must be 'passed' AND the latest audit row for the
-- seal.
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
    raise exception 'backfill report: sealed per-section digest f