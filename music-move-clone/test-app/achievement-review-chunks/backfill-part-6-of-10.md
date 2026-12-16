_runs. "Skipped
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
-- the explicit run_id). A run that recovers work a failed run
-- already committed is a RECOVERY run, not an idempotency
-- rerun: judge it by first + recovery inserted sums equalling
-- the sealed counts, not by the rerun's zeros. And inserted
-- counts alone need not equal the sealed counts: a section
-- whose candidates already had recorded keys legitimately
-- inserts fewer than the sealed count, with the rest skipped
-- (fifteenth hold review, 2026-12-07).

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
        -