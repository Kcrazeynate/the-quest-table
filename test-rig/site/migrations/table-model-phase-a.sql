-- The Quest Table: table model, Phase A (staging snapshot only)
-- Design: ~/workspace/dnd-hub/table-model-design.md section 6, Phase A.
-- Status: APPROVED design (Nathan, 2026-12-05). Revised after review
-- 2026-12-05: party-based RLS policies, the block_party_move guard,
-- and the unique (party_id, player) index are DEFERRED to Phase B,
-- when the live writers maintain characters.party_id. Permissive
-- policies OR together, so adding party policies now would widen
-- write access before party attribution stays current; the backfill
-- alone only proves the columns matched at migration time.
-- This file is for Nathan + Copilot review. Nathan runs it in the
-- Supabase SQL editor only after review, outside an active session
-- when campaign assignments are not being changed. RUN by Nathan
-- 2026-12-05 ~13:37 PT; verification matched: Milo + Sylvara at
-- table a84ec9c9, Bram pending at 3602345e, Borg/Cassian/Faelar vault.
--
-- What this does, and only this:
--   1. Adds characters.party_id (nullable, FK parties ON DELETE SET NULL).
--   2. Backfills party_id from the party of the campaign each character
--      is in today. Vault characters (campaign_id null) stay null.
-- party_id is inert after this phase: no policy, trigger, or index
-- reads it, and the live app keeps reading campaign_id. Legacy writes
-- that change only campaign_id will leave party_id stale, so Phase B
-- must reconcile party_id again before enabling party access or
-- relying on party uniqueness.
--
-- Do NOT run migrations/party-move-carries-characters.sql. It is
-- superseded by the table model (design section 0).
--
-- Dependency order inside this file:
--   prechecks -> column -> backfill -> post-checks. One transaction:
--   if any precheck or post-check raises, nothing lands.

begin;

-- Fail promptly rather than waiting behind a long-running query to
-- acquire the schema-change lock.
set local lock_timeout = '5s';

-- ------------------------------------------------------------------
-- Prechecks (fail closed before anything changes)
-- ------------------------------------------------------------------
do $$
declare
  v_null_party integer;
  v_orphan integer;
  v_dupes integer;
  v_not_member text;
begin
  -- A non-null campaign_id with no matching campaign is an orphan,
  -- not a vault row. Fail explicitly instead of letting the
  -- post-check's LEFT JOIN treat it as vault.
  select count(*) into v_orphan
    from public.characters ch
    left join public.campaigns c on c.id = ch.campaign_id
   where ch.campaign_id is not null
     and c.id is null;
  if v_orphan > 0 then
    raise exception 'Phase A precheck: % character(s) reference a missing campaign. Stop and list them for Nathan; do not run Phase A.', v_orphan;
  end if;

  -- A character in a campaign with no party (standalone story) has no
  -- table to sit at. Design: assert zero; do not invent a table and
  -- do not silently vault the character. Live check 2026-12-05: 0.
  select count(*) into v_null_party
    from public.characters ch
    join public.campaigns c on c.id = ch.campaign_id
   where c.party_id is null;
  if v_null_party > 0 then
    raise exception 'Phase A precheck: % character(s) are in a campaign with party_id null. Stop and list them for Nathan; do not run Phase A.', v_null_party;
  end if;

  -- Duplicate (party_id, player) pairs after backfill. The unique
  -- index itself is deferred to Phase B; this is an early warning so
  -- slot collisions surface now, not at cutover. Null players are
  -- excluded, matching how a default unique index treats them.
  select count(*) into v_dupes
    from (
      select c.party_id, ch.player
        from public.characters ch
        join public.campaigns c on c.id = ch.campaign_id
       where c.party_id is not null
         and ch.player is not null
       group by c.party_id, ch.player
      having count(*) > 1
    ) d;
  if v_dupes > 0 then
    raise warning 'Phase A precheck: % duplicate (party_id, player) pair(s) after backfill. Phase A can still land (no index yet), but resolve the player slots before Phase B.', v_dupes;
  end if;

  -- Known live gap, warning only: a character whose owner is not a
  -- party member of the table it will sit at. Live check 2026-12-05:
  -- Milo Thornwhistle. Nathan owns Milo and is owner of the completed
  -- couples campaign, but party_members for the "Nathan & Angela"
  -- table lists only Angela (dm). This is a Phase B cutover blocker:
  -- before campaign policies are removed, repair the membership or
  -- Nathan rules on it, and verify Milo's visibility with Nathan's
  -- actual session under the final policies.
  select string_agg(ch.name, ', ') into v_not_member
    from public.characters ch
    join public.campaigns c on c.id = ch.campaign_id
   where c.party_id is not null
     and ch.user_id is not null
     and not exists (
       select 1 from public.party_members pm
        where pm.party_id = c.party_id
          and pm.user_id = ch.user_id
     );
  if v_not_member is not null then
    raise warning 'Phase A precheck: character owner is not a party member of its table: %. Phase A is still safe (party_id is inert), but this blocks Phase B cutover.', v_not_member;
  end if;
end $$;

-- ------------------------------------------------------------------
-- 1. Column only. No unique index, no policies, no move guard in
--    this phase (deferred to Phase B with synchronized writers).
--    No IF NOT EXISTS: this is a run-once migration, and if party_id
--    already exists it should stop rather than skip verifying the
--    foreign key and its ON DELETE SET NULL action.
--    Omitting block_party_move removes one known party-delete
--    conflict, but does not prove deletion is safe: the FK still
--    updates character rows and existing character triggers can run.
--    Phase B must test deletion through the signed-in app path
--    before combining SET NULL with the guard.
-- ------------------------------------------------------------------
alter table public.characters
  add column party_id uuid
    references public.parties(id) on delete set null;

-- ------------------------------------------------------------------
-- 2. Backfill: a character's table is its campaign's party.
--    Vault characters (campaign_id null) keep party_id null.
--    Note: characters_bump_revision fires on these updates, so the
--    backfilled rows get revision + 1. The revision-based undo code
--    is live, so an outstanding undo for a backfilled character can
--    go stale after this runs; that is acceptable for a one-time
--    migration, but do not run it mid-session expecting undo to hold.
--    This is a snapshot. Phase B reconciles again before relying
--    on party_id.
-- ------------------------------------------------------------------
update public.characters ch
   set party_id = c.party_id
  from public.campaigns c
 where ch.campaign_id = c.id
   and ch.party_id is distinct from c.party_id;

-- ------------------------------------------------------------------
-- Post-checks (still inside the transaction; a raise rolls back)
-- ------------------------------------------------------------------
do $$
declare
  v_bad integer;
  v_orphan integer;
begin
  select count(*) into v_orphan
    from public.characters ch
    left join public.campaigns c on c.id = ch.campaign_id
   where ch.campaign_id is not null
     and c.id is null;
  if v_orphan > 0 then
    raise exception 'Phase A post-check: % character(s) reference a missing campaign. Rolling back.', v_orphan;
  end if;

  -- Every character in a campaign now sits at that campaign's party,
  -- and every vault character is still vault. The no-party case is
  -- repeated here: if a campaign lost its party after the precheck,
  -- both party_id values would be null and the distinct-from
  -- comparison alone would pass.
  select count(*) into v_bad
    from public.characters ch
    left join public.campaigns c on c.id = ch.campaign_id
   where (ch.campaign_id is not null and c.party_id is null)
      or ch.party_id is distinct from c.party_id;
  if v_bad > 0 then
    raise exception 'Phase A post-check: % character(s) do not match their campaign party after backfill. Rolling back.', v_bad;
  end if;
end $$;

commit;

-- ------------------------------------------------------------------
-- Verification queries (read-only; run after the commit and compare
-- with the design section 6 table). Expected live result as of
-- 2026-12-05: Milo + Sylvara -> Nathan & Angela table a84ec9c9;
-- Bram Ironwood (pending) -> new test table 3602345e;
-- Borg, Cassian, Faelar -> party_id null (vault). 6 characters total.
-- ------------------------------------------------------------------
select ch.name, ch.player, ch.status, ch.campaign_id, ch.party_id
  from public.characters ch
 order by ch.name;
