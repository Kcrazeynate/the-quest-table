complete' or 'failed').
-- Part 2 reports per run_id; a rerun is a NEW run_id whose
-- sections must each show 0 inserted and 0 new awards. The
-- freeze hash recorded here is the sealed hash the run was
-- opened against, so a later reader can tell which frozen set
-- a run consumed without trusting the candidate table as it
-- stands today.
create table if not exists public.achievement_backfill_run_log (
  run_id uuid primary key default gen_random_uuid(),
  started_at timestamptz not null default now(),
  completed_at timestamptz,
  status text not null default 'running'
    check (status in ('running', 'complete', 'failed')),
  freeze_hash text,
  candidate_count integer not null default 0,
  -- Seventh hold review (2026-12-06): the run pins the seal's
  -- frozen_at as well as its hash + count. A section re-verifies
  -- the CURRENT seal row against all three pinned values, so a
  -- re-sealed (different) freeze cannot be consumed under an old
  -- run's id, and a run cannot be judged against a seal it was
  -- never opened against.
  freeze_frozen_at timestamptz
);

-- Seventh hold review (2026-12-06): one result row per DISTINCT
-- section per run, and at most one 'running' run. The unique
-- indexes are the enforcement; the functions' checks are the belt
-- (a check-then-insert can race; a unique index cannot).
create unique index if not exists achievement_backfill_runs_run_section_key
  on public.achievement_backfill_runs (run_id, section);
create unique index if not exists achievement_backfill_run_log_one_running
  on public.achievement_backfill_run_log ((1)) where status = 'running';




-- Freeze seal (third hold review, 2026-12-06): one row proving the
-- candidate set was frozen, even when the freeze found ZERO
-- candidates. The old guard ("candidates is non-empty") did not
-- seal an empty freeze: a re-run over empty source data would
-- rebuild a different set instead of refusing. The freeze refuses
-- whenever this row exists, whatever the candidate count is.
create table if not exists public.achievement_backfill_freeze (
  id integer primary key check (id = 1),
  frozen_at timestamptz not null default now(),
  candidates_hash text,
  candidate_count integer not null default 0
);

-- Sixth hold review (2026-12-06): the seal binds the candidate
-- contents. achievement_backfill_candidates_hash() is a
-- deterministic hash of the whole frozen set -- one line per
-- candidate, in a fixed order (section, key, user, event,
-- campaign, party, character, payload, source time), md5'd.
-- The freeze stores the hash and the count in the seal row;
-- Part 1 and Part 2 recompute it and refuse to proceed when it
-- no longer matches. A seal without a hash (written by the older
-- draft) binds nothing: begin_backfill_run() treats a NULL hash
-- as unsealed and refuses, so the operator must re-freeze.
-- Seventh hold review (2026-12-06): the timestamp is formatted
-- EXPLICITLY in UTC (to_char(..., 'YYYY-MM-DD"T"HH24:MI:SS.US'))
-- instead of source_created_at::text, whose rendering depends on
-- the operator session's TimeZone / datestyle — the same frozen
-- set must hash the same in any session. payload::text is jsonb
-- output, which is canonical (keys sorted), so it is stable
-- across sessions. The one remaining format note: timestamptz
-- values carry microsecond precision, and to_char 'US' prints
-- them; two rows that differ only below a microsecond cannot
-- exist in timestamptz, so the encoding is injective here.
create or replace function public.achievement_backfill_candidates_hash()
returns text
language sql
stable
set search_path = ''
as $function$
  select md5(coalesce(string_agg(x, chr(10) order by x), ''))
    from (select section || '|' || idempotency_key || '|' || user_id::text
               || '|' || event_type
               || '|' || coalesce(campaign_id::text, '')
               || '|' || coalesce(party_id::text, '')
               || '|' || coalesce(character_id::text, '')
               || '|' || payload::text
               || '|' || to_char(source_created_at at time zone 'UTC',
                                 'YYYY-MM-DD"T"HH24:MI:SS.US') as x
            from public.achievement_backfill_candidates) s;
$function$;

revoke all on function public.achievement_backfill_candidates_hash()
  from public, anon, authenticated;

-- Per-section digest (eighth hold review, 2026-12-06): the same
-- line format as the whole-set hash, restricted to one section.
-- The freeze seals one digest per section in
-- achievement_backfill_freeze_sections, and run_backfill_section
-- recomputes the digest FROM THE ROWS IT CONSUMES (its temp
-- snapshot) and compares it to the sealed per-section digest. A
-- whole-set hash alone cannot prove the section consumed the
-- sealed rows: the set could have been rebuilt with the same
-- total hash only if every row matched, but a section-level
-- check is what ties THIS section's consumption to the seal.
-- The line format is canonical: section | key | user | event |
-- campaign | party | character | payload (jsonb, keys sorted) |
-- source_created_at in explicit UTC
-- ('YYYY-MM-DD"T"HH24:MI:SS.US'). The runner's inline recompute
-- over its temp snapshot uses this same format; keep them in sync.
create or replace function public.achievement_backfill_section_hash(
  p_section text)
returns text
language sql
stable
set search_path = ''
as $function$
  select md5(coalesce(string_agg(x, chr(10) order by x), ''))
    from (select section || '|' || idempotency_key || '|' || user_id::text
               || '|' || event_type
               || '|' || coalesce(campaign_id::text, '')
               || '|' || coalesce(party_id::text, '')
               || '|' || coalesce(character_id::text, '')
               || '|' || payload::text
               || '|' || to_char(source_created_at at time zone 'UTC',
                                 'YYYY-MM-DD"T"HH24:MI:SS.US') as x
            from public.achievement_backfill_candidates
           where section = p_section) s;
$function$;

revoke all on function public.achievement_backfill_section_hash(text)
  from public, anon, authenticated;

-- Per-section seal rows (eighth hold review, 2026-12-06): one row
-- per expected section, written by the freeze alongside the
-- whole-set seal. A section with zero candidates still seals
-- (hash of the empty set, count 0), so an empty section is a
-- sealed fact, not an absent one. Operator-only like the other
-- staging tables.
create table if not exists public.achievement_backfill_freeze_sections (
  section text primary key,
  candidates_hash text not null,
  candidate_count integer not null default 0
);
alter table public.achievement_backfill_freeze_sections enable row level security;
revoke all on public.achievement_backfill_freeze_sections from public, anon, authenticated;

-- Staging is OPERATOR-ONLY (third hold review, 2026-12-06): RLS
-- enabled with NO policies, and all grants revoked from
-- public/anon/authenticated. Only the operator running this file
-- (the table owner) can read or write the frozen set, the run
-- record, or the seal. A browser caller must never see — let alone
-- rewrite — what the backfill will award.
alter table public.achievement_backfill_candidates enable row level security;
alter table public.achievement_backfill_runs enable row level security;
alter table public.achievement_backfill_freeze enable row level security;
alter table public.achievement_backfill_run_log enable row level security;
revoke all on public.achievement_backfill_candidates from public, anon, authenticated;
revoke all on public.achievement_backfill_runs from public, anon, authenticated;
revoke all on public.achievement_backfill_freeze from public, anon, authenticated;
revoke all on public.achievement_backfill_run_log from public, anon, authenticated;

-- ============================================================================
-- PART 0a — FREEZE (run once; builds the fixed candidate set)
-- ============================================================================
-- Run the WHOLE block below, BEGIN through COMMIT, as one script:
-- the freeze reads the source tables in many statements, and only
-- the REPEATABLE READ transaction gives every section the SAME
-- snapshot. Running just the DO block (without the wrapper) loses
-- that guarantee: a row created mid-freeze could appear in some
-- sections and not others. One transaction: either the whole set
-- freezes or nothing does, so a failed freeze can simply be
-- re-run. Re-running after a successful freeze reports the existing
-- freeze and changes nothing — the seal row in
-- achievement_backfill_freeze proves the freeze happened even when
-- it found zero candidates (third hold review, 2026-12-06).

begin;
set transaction isolation level repeatable read;

do $do$
declare
  v_frozen_at timestamptz := now();
  v_n integer;
begin
  if exists (select 1 from public.achievement_backfill_freeze) then
    select frozen_at into v_frozen_at
      from public.achievement_backfill_freeze where id = 1;
    select count(*) into v_n
      from public.achievement_backfill_candidates;
    -- Sixth hold review (2026-12-06): a re-run reuses the seal
    -- only if the candidate table still hashes to the sealed
    -- value. A mismatch means the set was tampered with or
    -- rebuilt after the freeze -- refuse, do not silently
    -- consume a different set under an old seal. A seal with a
    -- NULL hash (older draft) binds nothing and is refused too.
    if (select candidates_hash from public.achievement_backfill_freeze where id = 1) is null
       or (select candidates_hash from public.achievement_backfill_freeze where id = 1)
          <> public.achievement_backfill_candidates_hash()
       or (select candidate_count from public.achievement_backfill_freeze where id = 1) <> v_n then
      raise exception 'backfill freeze: sealed hash/count does not match the candidate table (seal %, % rows now). The frozen set changed after the freeze; inspect before proceeding.',
        (select candidates_hash from public.achievement_backfill_freeze where id = 1), v_n;
    end if;
    -- Eighth hold review (2026-12-06): the per-section seal rows
    -- must also still match, and all eight expected sections must
    -- have one. A whole-set hash match with a swapped section
    -- digest — or a seal from before per-section digests existed
    -- (no freeze_sections rows) — must not be consumed silently.
    if (select count(*) from public.achievement_backfill_freeze_sections) <> 8
       or exists (
         select 1
           from public.achievement_backfill_freeze_sections fs
          where fs.candidates_hash <> public.achievement_backfill_section_hash(fs.section)
             or fs.candidate_count <> (select count(*) from public.achievement_backfill_candidates c where c.section = fs.section))
       or exists (
         select 1
           from (values ('character_created'), ('level_snapshot'), ('gold_snapshot'),
                        ('story_published'), ('table_joined'),
                        ('invite_accepted'), ('review_submitted'), ('rating_received')) as e(section)
          where not exists (
            select 1 from public.achievement_backfill_freeze_sections fs
             where fs.section = e.section)) then
      raise exception 'backfill freeze: a sealed per-section digest is missing or no longer matches the candidate table. The frozen set changed after the freeze (or the seal predates per-section digests); inspect before proceeding.';
    end if;
    raise notice 'backfill freeze: candidate set already frozen at % (% rows, hash verified against the seal). Reusing it; preview/write/rerun all read this set.', v_frozen_at, v_n;
    return;
  end if;
  if exists (select 1 from public.achievement_backfill_candidates) then
    -- Candidates without a seal: a freeze from the older draft,
    -- which sealed on "candidates is non-empty" and could not seal
    -- an empty set. Do not build over it — inspect it first.
    raise notice 'backfill freeze: candidates exist but there is no freeze seal row. Refusing to rebuild over an unsealed set; inspect achievement_backfill_candidates first.';
    return;
  end if;

  -- 1. character_created (+ level / gold SNAPSHOT candidates for the
  --    same rows). character_created uses updated_at as created_at
  --    (characters has no created_at; ordering-only approximation).
  --    Gold / level are snapshots at freeze time (payload
  --    snapshot:true, from-value null): "this is true now".
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'character_created',
         'character:' || c.id::text,
         c.user_id, 'character_created',
         c.campaign_id, c.party_id, c.id,
         jsonb_build_object(
           'class', c.class, 'gold', coalesce(c.gold, 0),
           'level', coalesce(c.level, 1)),
         c.updated_at, v_frozen_at
    from public.characters c
   where c.user_id is not null
     and left(coalesce(c.player, ''), 4) <> 'npc_'
     and coalesce(c.dismissed, false) = false
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'level_snapshot',
         'level-snapshot:' || c.id::text,
         c.user_id, 'level_changed',
         c.campaign_id, c.party_id, c.id,
         jsonb_build_object(
           'snapshot', true, 'level_from', null, 'level_to', c.level),
         v_frozen_at, v_froze