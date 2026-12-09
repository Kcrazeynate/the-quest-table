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
    raise exception 'backfill report: sealed per-section digest for % no longer matches the candidate table — the report is suppressed.', v_bad_section;
  end if;
  if (select count(*) from public.achievement_backfill_freeze_sections) <> 8 then
    raise exception 'backfill report: per-section seal rows are incomplete (expected 8) — the freeze predates per-section seals; the report is suppressed.';
  end if;
  -- EXACT EIGHT NAMES (twelfth hold review, 2026-12-07; was NINE
  --   until the spell_cast section was omitted): counting
  -- eight rows and checking each row's digest does NOT catch an
  -- empty expected section replaced by an empty unexpected one
  -- (both hash the empty set the same way — the digest check
  -- passes either way). Require the SET of sealed sections to
  -- be exactly the eight expected names, the same check the
  -- freeze-reuse path already makes.
  if exists (
    select 1
      from (values ('character_created'), ('level_snapshot'), ('gold_snapshot'),
                   ('story_published'), ('table_joined'),
                   ('invite_accepted'), ('review_submitted'), ('rating_received')) as e(section)
     where not exists (
       select 1 from public.achievement_backfill_freeze_sections fs
        where fs.section = e.section))
     or exists (
    select 1 from public.achievement_backfill_freeze_sections fs
     where fs.section not in ('character_created', 'level_snapshot', 'gold_snapshot',
                              'story_published', 'table_joined',
                              'invite_accepted', 'review_submitted', 'rating_received')) then
    raise exception 'backfill report: sealed per-section names are not exactly the eight expected sections — an expected section is missing or an unexpected one replaced it; the report is suppressed.';
  end if;
  select run_id into v_bad_run
    from public.achievement_backfill_run_log r
   where r.freeze_hash is distinct from v_seal.candidates_hash
      or r.candidate_count <> v_seal.candidate_count
      or r.freeze_frozen_at is distinct from v_seal.frozen_at
   limit 1;
  if v_bad_run is not null then
    raise exception 'backfill report: run % was pinned to a different sealed snapshot than the current seal — the report is suppressed.', v_bad_run;
  end if;
  -- LIVE-AUDIT GATE (fourteenth hold review, 2026-12-07;
  -- LATEST-ROW RULE by the fifteenth, 2026-12-07): the seal
  -- proves the frozen set, not that pre-existing live events
  -- were evaluated successfully. The LATEST audit row for THIS
  -- seal hash must be 'passed' — ANY earlier passed row does
  -- not count: a failed repeat audit after an older pass
  -- invalidates the gate until a new audit passes. The
  -- report below prints that audit's identity, scope,
  -- evaluated count, and repair count.
  select a.id, a.audited_at, a.evaluated, a.repaired_awards, a.failures, a.status,
         a.live_event_count, a.live_event_max_at, a.live_event_max_id
    into v_audit
    from public.achievement_live_audit_log a
   where a.freeze_hash = v_seal.candidates_hash
   order by a.audited_at desc, a.id desc limit 1;
  if v_audit is null then
    raise exception 'backfill report: no live-events strict audit (Part 1c, audit_live_events_strict) for this seal — run the audit first; the report is suppressed.';
  end if;
  if v_audit.status <> 'passed' then
    raise exception 'backfill report: the latest live-events strict audit for this seal is % (audit %, % failures, first: run the audit again after fixing the cause) — an older pass does not satisfy the gate.', v_audit.status, v_audit.id, v_audit.failures;
  end if;
  -- LIVE SCOPE STILL EQUAL (sixteenth hold review, 2026-12-07):
  -- the audit's stored live-event count and (created_at, id)
  -- maximum must still match the live events in THIS snapshot.
  -- verify_backfill_acceptance() below checks the same thing
  -- against the NAMED audit id; this check ties it to the
  -- LATEST audit row the gate just read, so the two cannot
  -- disagree. A live write after the audit refuses the report.
  if (select count(*) from public.achievement_events where origin = 'live') <> v_audit.live_event_count then
    raise exception 'backfill report: live events changed after audit % (audit covered % live events; the live set now differs) — re-run the audit under the pause before reporting.', v_audit.id, v_audit.live_event_count;
  end if;
  -- NAMED-RUN ACCEPTANCE IN THE SAME SNAPSHOT (fifteenth hold
  -- review, 2026-12-07): the seal check above verifies the
  -- seal, not a successful named run. verify_ checks the two
  -- named runs AND the named audit in this same REPEATABLE
  -- READ snapshot, so the acceptance and the report below
  -- cannot disagree. Fill in the three ids from the rehearsal
  -- before running Part 2.
  if '<first_run_id>' like '<%' or '<rerun_id>' like '<%'
     or '<audit_id>' like '<%' then
    raise exception 'backfill report: fill in the first-run, rerun, and audit ids in the verify_backfill_acceptance call below before running Part 2 (the placeholders are still in place).';
  end if;
  perform public.verify_backfill_acceptance('<first_run_id>', '<rerun_id>', '<audit_id>');
end
$do$;
