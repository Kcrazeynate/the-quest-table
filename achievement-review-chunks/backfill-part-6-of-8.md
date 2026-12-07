ze_hash, candidate_count, freeze_frozen_at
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
      -- sees the finished sta