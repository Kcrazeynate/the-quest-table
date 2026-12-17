-- The Quest Table: table model, Phase B (cutover, coordinated with app deploy)
-- Design: ~/workspace/dnd-hub/table-model-design.md section 6, Phase B
-- (approved 2026-12-05, all 10 recommendations). Phase A snapshot was
-- RUN 2026-12-05 and verified. This file is a DRAFT for Nathan +
-- Copilot review. Do NOT run until review passes and the Phase B app
-- build is ready to deploy immediately after. Run outside an active
-- session. Do NOT run migrations/party-move-carries-characters.sql.
--
-- What this does, in one transaction:
--   1. Prechecks (party_id exists, no orphans, no no-party campaign
--      characters, no duplicate table slots after reconcile).
--   2. Reconciles characters.party_id from campaign_id FIRST (Phase A
--      was a snapshot; legacy vaulting set only campaign_id null, so
--      campaign_id null forces party_id null), then mirrors
--      campaign_id to the table's active story for seated characters.
--   3. General membership repair on the reconciled rows, approved
--      characters only: a seated approved character's owner is a
--      member of its table (role player), and table members are
--      members of the table's active story. No named-person fix.
--      campaign_id stays through Phase B as a legacy mirror/safety net
--      and is dropped in Phase C. Mirror deviation APPROVED (Nathan,
--      2026-12-05): campaign_id maintained as active-story mirror
--      through Phase B. Companions on table delete vault as ownerless
--      rows (Nathan, 2026-12-05; draft behavior kept). Writers below maintain BOTH columns
--      (party_id is the source of truth; campaign_id = active story
--      or null in the vault) so the (campaign_id, player) constraint
--      stays coherent. The mirror is NOT an app-only rollback plan:
--      policies/RPC bodies are replaced and move_character's second
--      argument becomes a party UUID, so rollback means rehearsed
--      database + app rollback, with old clients kept from writing.
--   4. Unique index (party_id, player); party RLS policies replace the
--      campaign policies (same names, re-keyed; vault branch requires
--      BOTH party_id and campaign_id null).
--   5. block_party_move guard (block_campaign_move stays while the
--      mirror exists); stat-change and force-pending triggers re-keyed
--      to the table DM.
--   6. RPC rewrites: bring/move between tables, kick by table DM,
--      leave_campaign (saved story = membership only; current story =
--      leave the table; sole-owner story delete does not vault),
--      leave_party/remove_party_member vault all table characters,
--      create_party_campaign without companion copy, set active story
--      mirror sync, character-change/spell RPCs authorized by table
--      and logged to the active story, scorecard public rule,
--      leave_table_character (new, no-hard-lock).
--   7. character_changes.campaign_id drops NOT NULL (a change at a
--      table with no active story logs a null story, per design).
--      Historical audience preserved: story-linked rows stay
--      campaign-scoped; party_id is set only on new between-story
--      rows (campaign_id null) and only those are party-scoped.
-- Seated character RPCs require current table membership for the
-- ordinary owner branch (leave_table_character is the deliberate
-- owner-only exception); logging/undo lock party before character.
-- Grants end PAUSED in this same transaction: every rewritten/new
-- RPC is revoked from public/anon/authenticated and NOT granted
-- back here, so committing this file cannot reopen writes. The
-- review note's Phase B reopen manifest (separate from the legacy
-- rollback manifest) grants execute after the client-contract gate
-- is enabled and proved through PostgREST while still paused.
-- Ordinary users stay paused during production smoke: the gate
-- state (cutover_gate_state, below) defaults to 'closed'; 'smoke'
-- admits only server-approved test identities in
-- cutover_smoke_identities (empty list admits nobody); the commit
-- switching state to 'open' is the ordinary-writes-enabled
-- rollback boundary. Emptying the allowlist never reopens.
-- vault_character_combat stays
-- postgres-only. Old clients are blocked after reopening by
-- check_client_version(), a PostgREST pre-request gate (enabled in
-- the reopen step, not here) requiring the new app's
-- x-quest-client-contract header on every non-GET request, which
-- covers direct DML and RPCs alike.

begin;
set local lock_timeout = '5s';

-- ------------------------------------------------------------------
-- Prechecks
-- ------------------------------------------------------------------
do $$
declare
  v_bad integer;
  v_rows text;
begin
  -- Fail-closed pause dependency (checked, not assumed): the
  -- runbook Pause must already have revoked every effective browser
  -- write/execute privilege. If any remains, abort BEFORE any
  -- reconciliation write; do not proceed on an operator's word.
  -- has_*_privilege includes PUBLIC and inherited access. SELECT
  -- (reads) may remain, and so may EXECUTE for authenticated only
  -- on the three audited read-only RLS helpers every SELECT policy
  -- depends on (is_admin(), is_campaign_member(uuid),
  -- is_party_member(uuid); live audit 2026-12-05: all other SELECT
  -- policies use only these plus auth.uid()). They are STABLE
  -- SECURITY DEFINER boolean membership checks with no writes;
  -- without them policy-protected GET reads error despite SELECT
  -- grants. Anon holds none of them live and must hold none paused.
  -- Privileged writers (service_role, Edge
  -- Functions, cron) are paused separately in the runbook; grant
  -- revocation cannot stop them and this check does not claim to.
  select count(*), string_agg(x, ', ') into v_bad, v_rows from (
    select r.rolname || ' ' || priv || ' on table ' || c.relname as x
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
      cross join (select 'anon' as rolname union all select 'authenticated') r
      cross join unnest(array['INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER','REFERENCES']) priv
     where c.relkind in ('r','p','v','m','f')
       and has_table_privilege(r.rolname, c.oid, priv)
    union all
    select r.rolname || ' ' || priv || ' on column ' || c.relname || '.' || a.attname
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
      join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
      cross join (select 'anon' as rolname union all select 'authenticated') r
      cross join unnest(array['INSERT','UPDATE','REFERENCES']) priv
     where c.relkind in ('r','p','v','m','f')
       and has_column_privilege(r.rolname, c.oid, a.attname, priv)
    union all
    select r.rolname || ' EXECUTE on function ' || pr.oid::regprocedure::text
      from pg_proc pr
      join pg_namespace n on n.oid = pr.pronamespace and n.nspname = 'public'
      cross join (select 'anon' as rolname union all select 'authenticated') r
     where has_function_privilege(r.rolname, pr.oid, 'EXECUTE')
       -- Signature-exact exceptions by routine OID, never proname:
       -- an executable overload sharing a helper name is a leak.
       and not (r.rolname = 'authenticated'
                and pr.oid = any (array[
                      to_regprocedure('public.is_admin()'),
                      to_regprocedure('public.is_campaign_member(uuid)'),
                      to_regprocedure('public.is_party_member(uuid)')]))
  ) leaks;
  if v_bad > 0 then
    raise exception 'Phase B precheck: write pause is not in force; % effective browser write/execute privilege(s) remain (first listed): %. Run the runbook Pause, drain, and re-check; aborting before reconciliation.', v_bad, left(v_rows, 500);
  end if;
  if not (has_function_privilege('authenticated', 'public.is_admin()', 'EXECUTE')
      and has_function_privilege('authenticated', 'public.is_campaign_member(uuid)', 'EXECUTE')
      and has_function_privilege('authenticated', 'public.is_party_member(uuid)', 'EXECUTE')) then
    raise exception 'Phase B precheck: paused-read helpers (is_admin/is_campaign_member/is_party_member) must retain authenticated EXECUTE or policy-protected GET reads break during the pause.';
  end if;
  if not exists (select 1 from information_schema.columns
                 where table_schema='public' and table_name='characters'
                   and column_name='party_id') then
    raise exception 'Phase B precheck: characters.party_id missing. Run Phase A first.';
  end if;
  -- Run-once guard, before the first reconciliation write. Phase B
  -- semantics make campaign_id null mean "seated between stories",
  -- so reconciliation must never run twice. Any Phase B artifact
  -- means it already applied (or partially applied outside this
  -- transaction); stop instead of relying on a later DDL error.
  if exists (select 1 from information_schema.columns
              where table_schema='public' and table_name='character_changes'
                and column_name='party_id')
     or exists (select 1 from pg_indexes
                 where schemaname='public'
                   and indexname in ('characters_party_player_key',
                                     'characters_party_owner_key'))
     or exists (select 1 from information_schema.tables
                 where table_schema='public'
                   and table_name in ('cutover_smoke_identities','cutover_gate_state'))
     or exists (select 1 from pg_proc pr
                  join pg_namespace n on n.oid = pr.pronamespace
                 where n.nspname='public'
                   and pr.proname in ('create_character_at_table',
                                      'leave_table_character',
                                      'check_client_version', 'guard_cutover_gate_state',
                                      'create_quest', 'set_quest_status',
                                      'reassign_quest')) then
    raise exception 'Phase B precheck: Phase B artifacts already exist. This migration is run-once and must not be re-run.';
  end if;
  select count(*), string_agg(ch.name || ' [' || ch.id || ']', ', ')
    into v_bad, v_rows
    from public.characters ch
    left join public.campaigns c on c.id = ch.campaign_id
   where ch.campaign_id is not null and c.id is null;
  if v_bad > 0 then
    raise exception 'Phase B precheck: % character(s) reference a missing campaign: %', v_bad, v_rows;
  end if;
  select count(*), string_agg(ch.name || ' [' || ch.id || '] in campaign ' || c.name || ' [' || c.id || ']', ', ')
    into v_bad, v_rows
    from public.characters ch
    join public.campaigns c on c.id = ch.campaign_id
   where c.party_id is null;
  if v_bad > 0 then
    raise exception 'Phase B precheck: % character(s) are in a campaign with no party: %', v_bad, v_rows;
  end if;
  -- Prospective-state diagnostics, before mirroring can hit a raw
  -- unique-constraint error: active story must belong to its table,
  -- and prospective (party, player), (party, owner), and final
  -- (campaign mirror, player) collisions name the affected rows.
  select count(*), string_agg(p.id || ' -> story ' || c.name || ' [' || c.id || '] owned by party ' || coalesce(c.party_id::text,'null'), ', ')
    into v_bad, v_rows
    from public.parties p
    join public.campaigns c on c.id = p.active_campaign_id
   where c.party_id is distinct from p.id;
  if v_bad > 0 then
    raise exception 'Phase B preflight: % table(s) point at another table''s story: %', v_bad, v_rows;
  end if;
  with prospective as (
    select ch.id, ch.name, ch.player, ch.user_id, ch.dismissed,
           c.party_id as new_party_id, p.active_campaign_id as new_campaign_id
      from public.characters ch
      join public.campaigns c on c.id = ch.campaign_id
      join public.parties p on p.id = c.party_id
  ), dupes as (
    select new_party_id, player,
           string_agg(name || ' [' || id || ']', ', ') as rows
      from prospective where player is not null
     group by new_party_id, player having count(*) > 1
  )
  select count(*), string_agg('table ' || new_party_id || ' slot ' || player || ': ' || rows, '; ')
    into v_bad, v_rows from dupes;
  if v_bad > 0 then
    raise exception 'Phase B preflight: % duplicate prospective (party_id, player) slot(s): %', v_bad, v_rows;
  end if;
  with prospective as (
    select ch.id, ch.name, ch.user_id, ch.dismissed, c.party_id as new_party_id
      from public.characters ch
      join public.campaigns c on c.id = ch.campaign_id
  ), dupes as (
    select new_party_id, user_id,
           string_agg(name || ' [' || id || ']', ', ') as rows
      from prospective
     where user_id is not null and coalesce(dismissed,false)=false
     group by new_party_id, user_id having count(*) > 1
  )
  select count(*), string_agg('table ' || new_party_id || ' owner ' || user_id || ': ' || rows, '; ')
    into v_bad, v_rows from dupes;
  if v_bad > 0 then
    raise exception 'Phase B preflight: % owner(s) would have two seated characters at one table: %', v_bad, v_rows;
  end if;
  with final_rows as (
    select ch.id, ch.name, ch.player,
           case when ch.campaign_id is null then null
                else p.active_campaign_id end as final_campaign_id
      from public.characters ch
      left join public.campaigns c on c.id = ch.campaign_id
      left join public.parties p on p.id = c.party_id
  ), dupes as (
    select final_campaign_id, player,
           string_agg(name || ' [' || id || ']', ', ') as rows
      from final_rows
     where final_campaign_id is not null and player is not null
     group by final_campaign_id, player having count(*) > 1
  )
  select count(*), string_agg('story ' || final_campaign_id || ' slot ' || player || ': ' || rows, '; ')
    into v_bad, v_rows from dupes;
  if v_bad > 0 then
    raise exception 'Phase B preflight: % duplicate prospective (campaign mirror, player) slot(s): %', v_bad, v_rows;
  end if;
end $$;

-- ------------------------------------------------------------------
-- Reconcile party_id, then mirror campaign_id to the active story.
-- Order matters (independent review blocker 1): legacy leave/kick
-- writers vaulted by setting only campaign_id null, leaving a stale
-- Phase A party_id. campaign_id null therefore forces party_id null
-- unconditionally, before the duplicate check and membership repair,
-- so a legacy-vaulted character is never resurrected or re-seated.
-- Trusted server-side updates (auth.uid() null in SQL editor bypass
-- the move/stat triggers by design). Revision bumps on touched rows;
-- outstanding revision-based undo can go stale. Run off-session.
-- ------------------------------------------------------------------
update public.characters
   set party_id = null
 where campaign_id is null
   and party_id is not null;

update public.characters ch
   set party_id = c.party_id
  from public.campaigns c
 where ch.campaign_id = c.id
   and ch.party_id is distinct from c.party_id;

update public.characters ch
   set campaign_id = p.active_campaign_id
  from public.parties p
 where ch.party_id = p.id
   and ch.campaign_id is distinct from p.active_campaign_id;

-- Duplicate table slots on reconciled rows (null players excluded,
-- matching unique-index semantics).
do $$
declare
  v_bad integer;
begin
  select count(*) into v_bad from (
    select party_id, player
      from public.characters
     where party_id is not null
       and player is not null
     group by 1, 2 having count(*) > 1
  ) d;
  if v_bad > 0 then
    raise exception 'Phase B precheck: % duplicate (party_id, player) pair(s). Resolve slots first.', v_bad;
  end if;
end $$;

-- ------------------------------------------------------------------
-- General membership repair (invariant, not a named-person fix):
-- a seated APPROVED character's owner belongs to its table; table
-- members belong to the table's active story. Pending/rejected/
-- dismissed owners are not repaired into membership (blocker 5).
-- Role is player; an existing DM row is never touched. Decided
-- (Nathan, 2026-12-05): Angela stays DM of the Nathan & Angela
-- table; repair adds Nathan as player, no DM reassignment. This repairs
-- the live Milo case (approved, owner seated at the table with no
-- party_members row) by rule.
-- ------------------------------------------------------------------
insert into public.party_members (party_id, user_id, role)
select distinct ch.party_id, ch.user_id, 'player'
  from public.characters ch
 where ch.party_id is not null
   and ch.user_id is not null
   and ch.status = 'approved'
   and coalesce(ch.dismissed, false) = false
on conflict (party_id, user_id) do nothing;

insert into public.campaign_members (campaign_id, user_id, role)
select p.active_campaign_id, pm.user_id,
       case when pm.role = 'dm' then 'owner' else 'player' end
  from public.parties p
  join public.party_members pm on pm.party_id = p.id
 where p.active_campaign_id is not null
on conflict (campaign_id, user_id) do nothing;

-- Seated owners the approved-only repair intentionally skips
-- (pending/rejected/dismissed) are listed as a warning, and the
-- post-check uses this same filter, so they cannot roll back the
-- migration by surprise. They gain no membership from repair.
do $$
declare
  v_skipped text;
begin
  select string_agg(ch.name || ' (' || ch.status || ')', ', ')
    into v_skipped
    from public.characters ch
   where ch.party_id is not null
     and ch.user_id is not null
     and not (ch.status = 'approved' and coalesce(ch.dismissed, false) = false)
     and not exists (select 1 from public.party_members pm
                      where pm.party_id = ch.party_id
                        and pm.user_id = ch.user_id);
  if v_skipped is not null then
    raise warning 'Phase B repair: seated character owner(s) not repaired into table membership (not approved/non-dismissed): %', v_skipped;
  end if;
end $$;

-- character_changes logs the story in progress; a table between
-- stories has none. It gains party_id ONLY as the audience for new
-- between-story rows (campaign_id null), so those are readable by
-- table members, not write-only. Historical rows keep their
-- original audience: every existing row is story-linked (campaign_id
-- was NOT NULL live), party_id is deliberately NOT backfilled from
-- the character's current seat or the story's party, and story-
-- linked rows stay campaign-scoped. A character's old snapshots do
-- not become readable at its new table. Writers below set party_id
-- only when campaign_id is null.
alter table public.character_changes
  alter column campaign_id drop not null;

alter table public.character_changes
  add column party_id uuid references public.parties(id) on delete set null;

drop policy "Members read" on public.character_changes;
create policy "Members read" on public.character_changes for select
  using ((campaign_id is not null and public.is_campaign_member(campaign_id))
         or (campaign_id is null and public.is_party_member(party_id))
         or public.is_admin());

-- Direct campaign DELETE is revoked (blocker 2): the campaign_id
-- mirror FK cascades, so a signed-in owner deleting a story through
-- PostgREST would delete every seated character mirrored to it.
-- Story deletion goes through leave_campaign (SECURITY DEFINER,
-- runs as table owner, unaffected by this revoke). The app never
-- deletes campaigns directly (verified in review).
drop policy "Owner delete" on public.campaigns;
revoke delete on public.campaigns from authenticated, anon;

create unique index characters_party_player_key
  on public.characters (party_id, player);

-- One seated character per owner per table, as a database invariant
-- (direct-insert blocker fix). Companions (user_id null) and
-- dismissed rows do not count; pending rows do count, so two
-- pending seats cannot race past the RPC checks. Live check
-- 2026-12-05: no duplicates among seated non-dismissed owners.
create unique index characters_party_owner_key
  on public.characters (party_id, user_id)
  where party_id is not null and user_id is not null
    and coalesce(dismissed, false) = false;

-- ------------------------------------------------------------------
-- RLS: party policies replace campaign policies (same names).
-- Vault = party_id null AND campaign_id null, owner only.
-- ------------------------------------------------------------------
drop policy "Members read" on public.characters;
create policy "Members read" on public.characters for select
  using ((party_id is null and campaign_id is null and user_id = auth.uid())
         or public.is_party_member(party_id) or public.is_admin());

-- Browser inserts are vault-only (direct-insert blocker fix). The
-- app creates seated characters directly today (saveChar upsert and
-- companion recruit insert), so seating creation moves to
-- create_character_at_table below: it takes the party lock (the one
-- lock order), derives campaign_id from the locked party row so a
-- seated row can never carry campaign_id null while its table has
-- an active story, and enforces one character per owner under that
-- lock. A direct seated insert would bypass all three.
drop policy "Own insert" on public.characters;
create policy "Own insert" on public.characters for insert
  with check (party_id is null and campaign_id is null
              and user_id = auth.uid());

drop policy "Own update" on public.characters;
create policy "Own update" on public.characters for update
  using ((party_id is null and campaign_id is null and user_id = auth.uid())
         or (public.is_party_member(party_id) and user_id = auth.uid())
         or public.is_party_dm(party_id) or public.is_admin())
  with check ((party_id is null and campaign_id is null and user_id = auth.uid())
         or (public.is_party_member(party_id) and user_id = auth.uid())
         or public.is_party_dm(party_id) or public.is_admin());

-- Seated hard-delete closed: DELETE is vault-only. Scope is
-- explicit: the owner may delete their own vault row, and an admin
-- may delete ANY vault row (not only ownerless ones). A seated
-- character leaves via
-- leave_table_character/kick_character, which preserve the sheet
-- and run combat cleanup; no browser caller (owner, table DM, or
-- admin) can hard-delete a seated row through PostgREST.
drop policy "DM delete" on public.characters;
create policy "Vault delete" on public.characters for delete
  using (party_id is null and campaign_id is null
         and (user_id = auth.uid() or public.is_admin()));

-- ------------------------------------------------------------------
-- block_party_move: mirror of block_campaign_move, same flag.
-- NOTE party deletion: ON DELETE SET NULL on party_id fires this
-- trigger for a signed-in caller without the flag and can roll back
-- the delete. leave_party/remove paths below vault characters first
-- under the flag; any other signed-in party-delete path must be
-- tested (see review note test plan) before this runs live.
-- ------------------------------------------------------------------
create or replace function public.block_party_move()
returns trigger language plpgsql set search_path to ''
as $function$
begin
  if auth.uid() is null then
    return NEW;
  end if;
  if NEW.party_id is distinct from OLD.party_id then
    if TG_TABLE_SCHEMA = 'public' and TG_TABLE_NAME = 'characters'
       and current_setting('app.character_move', true) = '1' then
      return NEW;
    end if;
    raise exception 'party_id cannot be changed directly; use the table move/leave functions.';
  end if;
  return NEW;
end;
$function$;

drop trigger if exists block_party_move on public.characters;
create trigger block_party_move
  before update on public.characters
  for each row execute function public.block_party_move();


CREATE OR REPLACE FUNCTION public.block_character_stat_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  allowed text[] := array[
    'notes','image_url','personality_traits','ideals','bonds','flaws',
    'alignment','background','name','race','class','skills','attacks',
    'spells','spellbook','features','inventory','updated_at','revision'
  ];
begin
  -- Server-side connections (service_role, postgres/SQL editor) have no
  -- auth.uid(). They are trusted: the service key bypasses RLS by design,
  -- and the SQL editor is Nathan himself. Anon cannot reach the table
  -- after the revokes, so there is no hole here. Without this bypass,
  -- any hook updating hp/xp/gold (battle tracker) would throw.
  if auth.uid() is null then
    return NEW;
  end if;
  if public.is_party_dm(OLD.party_id) or public.is_admin() then
    return NEW;
  end if;
  -- Sanctioned character move: move_character() sets the
  -- app.character_move flag for this transaction. Only campaign_id,
  -- join_mode, status, and updated_at may change.
  if current_setting('app.character_move', true) = '1'
     and (NEW.party_id is distinct from OLD.party_id
          or NEW.campaign_id is distinct from OLD.campaign_id) then
    if (to_jsonb(NEW) - array['party_id','campaign_id','player','join_mode','status','updated_at','revision'])
       is distinct from
       (to_jsonb(OLD) - array['party_id','campaign_id','player','join_mode','status','updated_at','revision']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
  -- Sanctioned slot change: only the spend RPC (and the undo of a
  -- slot entry) sets app.slot_change, and only slots_used may differ.
  -- This is a separate flag from app.character_change so the general
  -- RPCs cannot change slots_used even though they set a flag.
  if current_setting('app.slot_change', true) = '1' then
    if (to_jsonb(NEW) - array['slots_used','revision','updated_at'])
       is distinct from
       (to_jsonb(OLD) - array['slots_used','revision','updated_at']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
  -- Sanctioned character change: the step-3/step-4 RPCs set the
  -- app.character_change flag for this transaction. Only the columns
  -- those RPCs may change may differ. slots_used is deliberately not
  -- here: only the slot flag above permits it, so the spend RPC is
  -- the only way an owner can change it. 'spells' is in the player
  -- allow-list (the edit form saves it directly), and it joins this
  -- flag list so the step-4 equip RPC and the undo of a spell entry
  -- can change it under the flag. 'spellbook' joins the player
  -- allow-list for the same reason the edit form saves it directly.
  if current_setting('app.character_change', true) = '1' then
    if (to_jsonb(NEW) - array['hp','temp_hp','xp','gold','level','inventory','spells','revision','updated_at'])
       is distinct from
       (to_jsonb(OLD) - array['hp','temp_hp','xp','gold','level','inventory','spells','revision','updated_at']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
  -- Allow-list: strip the player-editable columns from both rows. If
  -- anything else differs, the player is changing a locked column.
  -- 'revision' is listed only so the bump trigger's change does not
  -- trip this comparison; the bump trigger overwrites any value a
  -- player passes, so it cannot be forged.
  if (to_jsonb(NEW) - allowed) is distinct from (to_jsonb(OLD) - allowed) then
    raise exception 'Only the DM can change stats, XP, gold, or approval status.';
  end if;
  return NEW;
end;
$function$;

CREATE OR REPLACE FUNCTION public.force_character_pending()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    return NEW;
  end if;
  if NEW.party_id is null then
    return NEW;
  end if;
  if public.is_party_dm(NEW.party_id) or public.is_admin() then
    return NEW;
  end if;
  NEW.status := 'pending';
  return NEW;
end;
$function$;


-- Seated character creation (direct-insert blocker fix). The app
-- creates directly at a table today: saveChar upserts with
-- campaign_id = current campaign for a new seated character, and
-- recruitNpc inserts a companion row directly. Browser INSERT is
-- vault-only above, so both paths call this RPC instead. It locks
-- the party row first (the one lock order), derives the campaign_id
-- mirror from that locked row (active story, or null only when the
-- table has none), and checks one-character-per-owner under the
-- lock; characters_party_owner_key is the database backstop.
-- p_row carries sheet fields only; id, party_id, campaign_id,
-- user_id, status, join_mode, dismissed, revision, slots_used are
-- set here and cannot be smuggled in. Companion rows (player
-- 'npc_*', user_id null) are DM-only, matching recruitNpc.
CREATE OR REPLACE FUNCTION public.create_character_at_table(p_party_id uuid, p_row jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_active uuid;
  v_player text := nullif(btrim(coalesce(p_row->>'player', '')), '');
  v_is_companion boolean := v_player like 'npc\_%';
  v_is_dm boolean;
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  if v_player is null then
    raise exception 'A player slot is required.';
  end if;
  select active_campaign_id into v_active
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'That table does not exist.';
  end if;
  v_is_dm := public.is_party_dm(p_party_id) or public.is_admin();
  if v_is_companion then
    if not v_is_dm then
      raise exception 'Only the table DM can recruit a companion.';
    end if;
  else
    if not public.is_party_member(p_party_id) and not v_is_dm then
      raise exception 'You are not a member of that table.';
    end if;
    if exists (select 1 from public.characters
               where party_id = p_party_id and user_id = auth.uid()
                 and coalesce(dismissed, false) = false) then
      raise exception 'You already have a character at that table.';
    end if;
  end if;
  insert into public.characters (
    party_id, campaign_id, user_id, player, name, image_url, race,
    class, background, level, hp, max_hp, temp_hp, ac, str, dex,
    con, int, wis, cha, skills, gold, hit_dice_used,
    death_save_successes, death_save_failures, inventory, notes,
    attacks, spells, spellbook, features, personality_traits,
    ideals, bonds, flaws, xp, alignment, join_mode, status,
    dismissed, updated_at)
  values (
    p_party_id, v_active,
    case when v_is_companion then null else auth.uid() end,
    v_player,
    p_row->>'name', p_row->>'image_url', p_row->>'race',
    p_row->>'class', p_row->>'background',
    (p_row->>'level')::integer, (p_row->>'hp')::integer,
    (p_row->>'max_hp')::integer, (p_row->>'temp_hp')::integer,
    (p_row->>'ac')::integer, (p_row->>'str')::integer,
    (p_row->>'dex')::integer, (p_row->>'con')::integer,
    (p_row->>'int')::integer, (p_row->>'wis')::integer,
    (p_row->>'cha')::integer, p_row->>'skills',
    (p_row->>'gold')::integer, (p_row->>'hit_dice_used')::integer,
    (p_row->>'death_save_successes')::integer,
    (p_row->>'death_save_failures')::integer,
    p_row->>'inventory', p_row->>'notes', p_row->>'attacks',
    p_row->>'spells', p_row->>'spellbook', p_row->>'features',
    p_row->>'personality_traits', p_row->>'ideals', p_row->>'bonds',
    p_row->>'flaws', (p_row->>'xp')::integer, p_row->>'alignment',
    case when v_is_companion then nullif(p_row->>'join_mode', '')
         when v_is_dm then null else 'pending' end,
    case when v_is_companion or v_is_dm then 'approved'
         else 'pending' end,
    false, now())
  returning id into v_id;
  return v_id;
end;
$function$;

drop function public.bring_vault_character(uuid, uuid);

CREATE OR REPLACE FUNCTION public.bring_vault_character(p_character_id uuid, p_target_party_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
  v_old_party uuid;
  v_active uuid;
  v_slot text;
  v_base text;
  v_n integer := 1;
  v_is_dm boolean;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  -- One lock order everywhere: party row(s) first (ID order when
  -- several), then the character row. Story start/switch lock the
  -- party then update its characters; bring/move must not invert
  -- that or a move can deadlock against a story switch.
  select active_campaign_id into v_active
  from public.parties where id = p_target_party_id for update;
  if not found then
    raise exception 'That table does not exist.';
  end if;
  select user_id, party_id into v_owner, v_old_party
  from public.characters where id = p_character_id
  for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_owner is distinct from auth.uid() then
    raise exception 'You can only bring in your own character.';
  end if;
  if v_old_party is not null then
    raise exception 'That character is already at a table. Use the character move instead.';
  end if;
  if not public.is_party_member(p_target_party_id) then
    raise exception 'You are not a member of that table.';
  end if;
  -- Under the target-party lock: the unique (party_id, player) index
  -- does not enforce one character per user_id, so this check must
  -- serialize against a concurrent bring for the same owner.
  if exists (select 1 from public.characters
             where user_id = auth.uid() and party_id = p_target_party_id
               and coalesce(dismissed, false) = false
               and id <> p_character_id) then
    raise exception 'You already have a character at that table.';
  end if;
  select lower(regexp_replace(coalesce(display_name, ''), '[^a-z0-9]+', '-', 'g'))
  into v_base from public.profiles where user_id = auth.uid();
  v_base := btrim(v_base, '-');
  if v_base is null or v_base = '' then
    v_base := 'player';
  end if;
  v_slot := v_base;
  loop
    exit when not exists (
      select 1 from public.characters
      where party_id = p_target_party_id and player = v_slot
    );
    v_n := v_n + 1;
    v_slot := v_base || '-' || v_n;
  end loop;
  v_is_dm := public.is_party_dm(p_target_party_id);
  perform set_config('app.character_move', '1', true);
  update public.characters
  set party_id = p_target_party_id,
      campaign_id = v_active,
      player = v_slot,
      join_mode = case when v_is_dm then null else 'pending' end,
      status = case when v_is_dm then 'approved' else 'pending' end,
      updated_at = now()
  where id = p_character_id;
  if not found then
    raise exception 'Character not found.';
  end if;
  perform set_config('app.character_move', '', true);
end;
$function$;

drop function public.move_character(uuid, uuid);

CREATE OR REPLACE FUNCTION public.move_character(p_character_id uuid, p_target_party_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
  v_old_party uuid;
  v_locked_party uuid;
  v_old_active uuid;
  v_target_active uuid;
  v_is_dm boolean;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  -- One lock order everywhere: party row(s) first in ID order, then
  -- the character row (story start/switch lock party, then update
  -- characters). Read the current seat unlocked only to learn which
  -- parties to lock, then recheck seat and ownership under the
  -- character lock; if the seat changed meanwhile, fail and retry
  -- rather than locking a third party out of order.
  select party_id into v_old_party
  from public.characters where id = p_character_id;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_old_party is null then
    raise exception 'That character is in the vault. Bring it in instead of moving it.';
  end if;
  if v_old_party = p_target_party_id then
    raise exception 'Your character is already at that table.';
  end if;
  perform 1 from public.parties
   where id in (v_old_party, p_target_party_id)
   order by id for update;
  select user_id, party_id into v_owner, v_locked_party
  from public.characters where id = p_character_id
  for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_owner is distinct from auth.uid() then
    raise exception 'You can only move your own character.';
  end if;
  if v_locked_party is distinct from v_old_party then
    raise exception 'That character just moved. Try again.';
  end if;
  -- Source-table membership required: leave_table_character is the
  -- sole owner-without-membership escape hatch. A pending owner
  -- with no source roster row leaves to the vault first, then
  -- brings in; move is not a second exception.
  if public.is_party_member(v_old_party) is not true then
    raise exception 'You are not a member of that character''s current table. Leave the table first.';
  end if;
  select active_campaign_id into v_target_active
  from public.parties where id = p_target_party_id;
  if not found then
    raise exception 'That table does not exist.';
  end if;
  if not public.is_party_member(p_target_party_id) then
    raise exception 'You are not a member of that table.';
  end if;
  if exists (select 1 from public.characters
             where user_id = auth.uid() and party_id = p_target_party_id
               and coalesce(dismissed, false) = false
               and id <> p_character_id) then
    raise exception 'You already have a character at that table.';
  end if;
  select active_campaign_id into v_old_active
  from public.parties where id = v_old_party;
  if v_target_active is not null and exists (
    select 1 from public.quests where campaign_id = v_target_active and status = 'Active') then
    raise exception 'That table is in the middle of a mission. You can move once they are between missions.';
  end if;
  if v_old_active is not null and exists (
    select 1 from public.quests where campaign_id = v_old_active and status = 'Active') then
    raise exception 'Your current table is in the middle of a mission. You can move once they are between missions.';
  end if;
  -- Decided (Nathan, 2026-12-05): the table DM's own character is
  -- exempt from pending on move, consistent with bring-in.
  v_is_dm := public.is_party_dm(p_target_party_id);
  perform set_config('app.character_move', '1', true);
  update public.characters
  set party_id = p_target_party_id,
      campaign_id = v_target_active,
      join_mode = case when v_is_dm then null else 'pending' end,
      status = case when v_is_dm then 'approved' else 'pending' end,
      updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  -- Moving a character does not change party membership.
end;
$function$;


-- Character leaves the table (design 4a): own character, no DM
-- approval, no mid-mission guard, membership untouched.
create or replace function public.leave_table_character(p_character_id uuid)
returns boolean
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_owner uuid;
  v_party uuid;
  v_locked_party uuid;
  v_active uuid;
begin
  if auth.uid() is null then
    raise exception 'leave_table_character requires a signed-in user.';
  end if;
  -- Party-first lock order (see bring/move): unlocked seat read to
  -- learn the party, party lock, then character lock + recheck.
  select party_id into v_party
  from public.characters where id = p_character_id;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_party is null then
    raise exception 'That character is already in the vault.';
  end if;
  select active_campaign_id into v_active
  from public.parties where id = v_party for update;
  select user_id, party_id into v_owner, v_locked_party
  from public.characters where id = p_character_id for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_owner is distinct from auth.uid() then
    raise exception 'You can only take your own character off the table.';
  end if;
  if v_locked_party is distinct from v_party then
    raise exception 'That character just moved. Try again.';
  end if;
  if v_active is not null then
    perform public.vault_character_combat(p_character_id, v_active);
  end if;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set party_id = null, campaign_id = null,
      status = 'approved', join_mode = null, updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  return true;
end;
$function$;


CREATE OR REPLACE FUNCTION public.kick_character(p_character_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign uuid;
  v_party uuid;
  v_char_name text;
  v_char_player text;
  v_char_owner uuid;
  v_char_norm text;
  v_char_first text;
  v_cur_cb uuid;
  v_cur_init integer;
  v_cur_created timestamp with time zone;
  v_cb_hp integer;
  v_next_cb uuid;
  v_cb_ids uuid[];
  v_cb record;
  v_locked_party uuid;
begin
  if auth.uid() is null then
    raise exception 'kick_character requires a signed-in user.';
  end if;
  -- Party-first lock order (see bring/move): unlocked seat read,
  -- party lock, then character lock + recheck seat and authority.
  select party_id into v_party
  from public.characters where id = p_character_id;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_party is null then
    raise exception 'That character is already in the vault.';
  end if;
  select active_campaign_id into v_campaign
  from public.parties where id = v_party for update;
  select party_id, name, player, user_id into v_locked_party, v_char_name, v_char_player, v_char_owner
  from public.characters where id = p_character_id for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_locked_party is distinct from v_party then
    raise exception 'That character just moved. Try again.';
  end if;
  if not (public.is_party_dm(v_party) or public.is_admin()) then
    raise exception 'Only the table DM can kick a character out.';
  end if;
  if v_char_owner is null then
    raise exception 'Companions are dismissed, not kicked. Kicking would orphan the companion in an ownerless vault.';
  end if;
  -- Normalize the character's name the way the app does
  -- (normCombatName: lowercase, trim, strip a trailing number),
  -- plus its first word, for matching legacy combatants by name.
  v_char_norm := lower(trim(regexp_replace(coalesce(v_char_name, ''), '\s+\d+$', '')));
  v_char_first := split_part(lower(trim(coalesce(v_char_name, ''))), ' ', 1);
  -- Combat cleanup. Collect every combatant row for this character
  -- in this campaign, locking each as it is read, so a concurrent
  -- combat update cannot make the write-back or the turn
  -- recalculation use stale values. A character can have more than
  -- one combatant row (the app adds by name without preventing
  -- duplicates), so every matching row is handled, not just the
  -- first. That includes legacy rows: combatants.character_id is
  -- nullable, and the app matches older combatants by name when it
  -- is null (party side only, one match or nothing). A legacy row
  -- matches by the app's substring rule: the character's name
  -- contains the combatant's normalized name, or the combatant's
  -- name contains the character's first word, or it is "sylvie"
  -- and this character belongs to Angela; and only when no other
  -- character in the campaign matches the same name by the same
  -- rule, so the function never guesses between two characters
  -- sharing a name.
  -- The name guard (v_char_norm <> '') applies to the legacy branch
  -- only: linked rows match on character_id regardless of the name.
  v_cb_ids := '{}';
  for v_cb in
    select c.id from public.combatants c
    where c.campaign_id = v_campaign
      and (
        c.character_id = p_character_id
        or (
          c.character_id is null
          and c.side = 'party'
          and v_char_norm <> ''
          and lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) <> ''
          and (
            position(lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) in lower(trim(v_char_name))) > 0
            or position(v_char_first in lower(trim(regexp_replace(c.name, '\s+\d+$', '')))) > 0
            or (lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) = 'sylvie' and v_char_player = 'angela')
          )
          and not exists (
            select 1 from public.characters o
            where o.party_id = v_party
              and o.id <> p_character_id
              and trim(coalesce(o.name, '')) <> ''
              and (
                position(lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) in lower(trim(o.name))) > 0
                or position(split_part(lower(trim(o.name)), ' ', 1) in lower(trim(regexp_replace(c.name, '\s+\d+$', '')))) > 0
                or (lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) = 'sylvie' and o.player = 'angela')
              )
          )
        )
      )
    for update
  loop
    v_cb_ids := v_cb_ids || v_cb.id;
  end loop;
  select current_combatant_id into v_cur_cb from public.battle_state
  where campaign_id = v_campaign for update;
  -- HP to write back: the first combatant in the app's turn order
  -- (initiative desc, created_at asc, id asc), so the write-back
  -- picks the same combatant the app considers current.
  -- The tracker is the source of truth for HP while a combatant
  -- exists, so skipping the write-back would lose the damage
  -- taken in combat when the character goes to the vault. Only HP
  -- is written back: combatants carry no temp HP, and the app's
  -- own write-back patches HP only.
  select hp into v_cb_hp from public.combatants
  where id = any(v_cb_ids)
    and hp is not null
  order by initiative desc, created_at asc, id asc limit 1;
  -- Initiative of the combatant holding the current turn, if one
  -- of this character's combatants holds it, plus when it was
  -- added (the tie-break).
  select initiative, created_at into v_cur_init, v_cur_created from public.combatants
  where id = any(v_cb_ids)
    and id = v_cur_cb;
  -- Remove every combatant row for this character in the
  -- campaign. The character row itself is never deleted, so the
  -- history logs (character_changes and dm_events) stay valid.
  delete from public.combatants
  where id = any(v_cb_ids);
  -- If one of them held the current turn, pass it to the next
  -- fighter in initiative order (wrapping to the first), or clear
  -- it when none remain. Otherwise battle_state points at a
  -- deleted combatant, no one is highlighted as current, and Next
  -- Turn skips the first remaining fighter. The turn order is the
  -- shared rule with the app: initiative desc, then created_at
  -- asc (added earlier goes first on a tie), then id asc. The
  -- app's combatant queries use the same order, so a tied fighter
  -- is never skipped and the "next" pick matches what the app
  -- displays. Change one, change both.
  if v_cur_init is not null then
    select id into v_next_cb from public.combatants
    where campaign_id = v_campaign
      and (initiative < v_cur_init
           or (initiative = v_cur_init and created_at > v_cur_created)
           or (initiative = v_cur_init and created_at = v_cur_created and id > v_cur_cb))
    order by initiative desc, created_at asc, id asc limit 1 for update;
    if v_next_cb is null then
      select id into v_next_cb from public.combatants
      where campaign_id = v_campaign
      order by initiative desc, created_at asc, id asc limit 1 for update;
    end if;
    update public.battle_state
    set current_combatant_id = v_next_cb, updated_at = now()
    where campaign_id = v_campaign;
  end if;
  -- Write the combat HP back first, under the character_change
  -- flag (which permits hp). This is a separate update from the
  -- campaign move, because the move flag's allowlist excludes hp:
  -- for a caller recognized as owner only by campaigns.owner_id
  -- (not a campaign_members owner/dm), a combined update would be
  -- rejected by the stat-change trigger. The revision bumps on
  -- each update via the characters_bump_revision trigger, so a
  -- stale app write fails clean and reloads instead of
  -- overwriting the write-back.
  if v_cb_hp is not null then
    perform set_config('app.character_change', '1', true);
    update public.characters set hp = v_cb_hp, updated_at = now()
    where id = p_character_id;
    perform set_config('app.character_change', '', true);
  end if;
  -- The character goes back to its owner's vault, not deleted.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set party_id = null, campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.leave_campaign(p_campaign_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_party uuid;
  v_party_active uuid;
  v_party_locked uuid;
  v_party_role text;
  v_party_count integer;
  v_role text;
  v_member_count integer;
  v_other_owner uuid;
  v_new_owner uuid;
  v_new_party_dm uuid;
  v_room_deleted boolean := false;
  v_char_id uuid;
begin
  if auth.uid() is null then
    raise exception 'leave_campaign requires a signed-in user.';
  end if;
  -- Lock order is party, then campaign: the same order
  -- create_party_campaign and transfer_party_dm use, so a leave
  -- racing a start or a handover cannot deadlock (both sides
  -- take the party lock first, then the campaign lock). Read the
  -- party id without a lock, lock that party row, then lock the
  -- campaign row and re-read the party id from the locked row.
  -- A campaign's party never changes after creation, so the
  -- re-read matches the party locked above; if it ever did not,
  -- the call fails cleanly instead of touching a party it has
  -- not locked. A join landing in the same instant still
  -- serializes: it takes the same party lock first, so it waits
  -- here and then finds the campaign gone when the sole owner
  -- deletes it.
  select party_id into v_party
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    select active_campaign_id into v_party_active
    from public.parties where id = v_party for update;
  end if;
  select party_id into v_party_locked
  from public.campaigns where id = p_campaign_id for update;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party_locked is distinct from v_party then
    raise exception 'The campaign changed. Try leaving again.';
  end if;
  select role into v_role
  from public.campaign_members
  where campaign_id = p_campaign_id and user_id = auth.uid();
  if not found then
    raise exception 'You are not a member of this campaign.';
  end if;
  -- Q7 (rooms rule, 2026-12-04): leaving the group's current room
  -- also leaves the group. When the party DM leaves the current
  -- room and others remain, the DM role passes to the
  -- earliest-joined other member (Nathan, 2026-12-04: no manual
  -- transfer first, it should auto give the campaign to the other
  -- player). The earliest-joined rule matches the owner handoff
  -- below. A DM who is the sole party member passes here with no
  -- one to hand to; the roster cleanup below takes the empty party
  -- with them. Leaving a saved room (in the party but not its
  -- current room) never touches the roster.
  if v_party is not null then
    -- The party row is already locked above, so v_party_active
    -- (read from the locked row) cannot have changed between
    -- that read and the roster cleanup below.
    if v_party_active = p_campaign_id then
      select role into v_party_role
      from public.party_members
      where party_id = v_party and user_id = auth.uid();
      if v_party_role = 'dm' then
        select count(*) into v_party_count
        from public.party_members where party_id = v_party;
        if v_party_count > 1 then
          select user_id into v_new_party_dm
          from public.party_members
          where party_id = v_party and user_id <> auth.uid()
          order by joined_at asc nulls last, user_id asc
          limit 1;
          if v_new_party_dm is not null then
            -- Demote the leaver FIRST: party_members_one_dm_idx
            -- allows only one DM per party, so promoting the new DM
            -- while the leaver is still 'dm' violates it (the error
            -- Nathan hit live, 2026-12-04). The leaver's row is
            -- deleted in the roster cleanup below; the demotion is
            -- only the transient step that lets the promotion land.
            update public.party_members
            set role = 'player'
            where party_id = v_party and user_id = auth.uid();
            update public.party_members
            set role = 'dm'
            where party_id = v_party and user_id = v_new_party_dm;
            -- Owner sync for this room, the same as
            -- transfer_party_dm: the new party DM is the DM of the
            -- room too, so the room's owner moves with the role.
            -- Without this the new party DM would stay only a
            -- campaign player while campaigns.owner_id still
            -- pointed at the departing DM. (No demotion update for
            -- the leaver: their campaign membership is deleted
            -- below, not kept.)
            update public.campaigns set owner_id = v_new_party_dm
            where id = p_campaign_id and owner_id = auth.uid();
            update public.campaign_members set role = 'owner'
            where user_id = v_new_party_dm and campaign_id = p_campaign_id;
          end if;
        end if;
      end if;
    end if;
  end if;
  -- A character is never stuck in a campaign. When the owner
  -- leaves, the campaign drops to another player if there is one
  -- (the earliest-joined member becomes the owner); if the owner
  -- is the only member, leaving takes their character out to the
  -- vault and deletes the campaign.
  if v_role = 'owner' then
    select count(*) into v_member_count
    from public.campaign_members
    where campaign_id = p_campaign_id;
    if v_member_count <= 1 then
      -- Sole member and owner: delete the story. Characters live
      -- at the table and are NOT vaulted or deleted (approved Q2).
      -- Combat HP write-back still matters. The campaign_id mirror
      -- must null first: its FK cascades, so deleting the story
      -- with the mirror set would delete seated characters.
      for v_char_id in
        select id from public.characters where campaign_id = p_campaign_id
        order by id for update
      loop
        perform public.vault_character_combat(v_char_id, p_campaign_id);
      end loop;
      perform set_config('app.character_move', '1', true);
      if v_party is not null and v_party_active = p_campaign_id then
        -- Leaving the current story leaves the table (blocker 4):
        -- vault the leaver's own table characters. Other seated
        -- characters stay at the table (Q2); only the mirror nulls.
        update public.characters
        set party_id = null, campaign_id = null,
            status = 'approved', join_mode = null, updated_at = now()
        where user_id = auth.uid() and party_id = v_party;
      end if;
      update public.characters
      set campaign_id = null, updated_at = now()
      where campaign_id = p_campaign_id;
      perform set_config('app.character_move', '', true);
      perform set_config('app.campaign_state_change', '1', true);
      delete from public.campaigns where id = p_campaign_id;
      perform set_config('app.campaign_state_change', '', true);
      v_room_deleted := true;
    else
      -- Other members remain. If the party DM transfer above already
      -- picked a new DM, the room's owner is that same person: the
      -- guard moved both campaigns.owner_id and the campaign_members
      -- owner role to them, so nothing more is needed here, and a
      -- separate promotion could pick a different person (the
      -- earliest-joined campaign member need not be the
      -- earliest-joined party member). If the guard did not run,
      -- the caller is the owner but not the party DM, and ownership
      -- drops to the earliest-joined other member as before.
      if v_new_party_dm is null then
        select user_id into v_other_owner
        from public.campaign_members
        where campaign_id = p_campaign_id and role = 'owner' and user_id <> auth.uid()
        limit 1;
        if v_other_owner is null then
          select user_id into v_new_owner
          from public.campaign_members
          where campaign_id = p_campaign_id and user_id <> auth.uid()
          order by joined_at asc nulls last, user_id asc
          limit 1;
          if v_new_owner is not null then
            update public.campaign_members
            set role = 'owner'
            where campaign_id = p_campaign_id and user_id = v_new_owner;
            update public.campaigns
            set owner_id = v_new_owner
            where id = p_campaign_id;
          end if;
        end if;
      end if;
    end if;
  end if;
  if not v_room_deleted then
    if v_party is not null and v_party_active = p_campaign_id then
      -- Leaving the table's current story is leaving the table:
      -- vault all of the leaver's characters at that table.
      for v_char_id in
        select id from public.characters
        where user_id = auth.uid() and party_id = v_party
        order by id for update
      loop
        perform public.vault_character_combat(v_char_id, p_campaign_id);
      end loop;
      perform set_config('app.character_move', '1', true);
      update public.characters
      set party_id = null, campaign_id = null,
          status = 'approved', join_mode = null, updated_at = now()
      where user_id = auth.uid() and party_id = v_party;
      perform set_config('app.character_move', '', true);
    end if;
    -- Saved/finished story: membership only. The character stays
    -- seated at the table; party membership is untouched (the Q7
    -- roster cleanup below runs only for the current story).
    delete from public.campaign_members
    where campaign_id = p_campaign_id and user_id = auth.uid();
    update public.campaign_players set left_at = now()
    where campaign_id = p_campaign_id and user_id = auth.uid();
  end if;
  -- Q7 roster cleanup, shared by both paths above: leaving the
  -- group's current room also leaves the group. Kick votes
  -- involving the leaver go too (same as leave_party: they are
  -- stale once the leaver is out). If the leaver was the party DM
  -- and the party is now empty, the party goes too, and the room
  -- goes standalone through the foreign key (on delete set null).
  if v_party is not null and v_party_active = p_campaign_id then
    delete from public.party_kick_votes
    where party_id = v_party
      and (target_user_id = auth.uid() or voter_user_id = auth.uid());
    delete from public.party_members
    where party_id = v_party and user_id = auth.uid();
    -- The party goes only when it is now empty. A DM who handed
    -- the role to another member above leaves others behind, so
    -- the party survives under the new DM; a sole DM leaves
    -- nobody, so the party goes with them.
    select count(*) into v_party_count
    from public.party_members where party_id = v_party;
    if v_party_count = 0 then
      perform set_config('app.character_move', '1', true);
      update public.characters
      set party_id = null, campaign_id = null,
          status = 'approved', join_mode = null, updated_at = now()
      where party_id = v_party;
      perform set_config('app.character_move', '', true);
      perform set_config('app.campaign_state_change', '1', true);
      delete from public.parties where id = v_party;
      perform set_config('app.campaign_state_change', '', true);
    end if;
  end if;
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.leave_party(p_party_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_role text;
  v_member_count integer;
  v_party uuid;
  v_current uuid;
  v_char_id uuid;
  v_new_dm uuid;
begin
  if auth.uid() is null then
    raise exception 'leave_party requires a signed-in user.';
  end if;
  -- Lock the party row first, so a join landing in this instant
  -- serializes here instead of slipping in between the member
  -- count and the party delete (which would cascade-delete the
  -- new member). Same pattern as create_party_campaign.
  select id, active_campaign_id into v_party, v_current
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  select role into v_role
  from public.party_members
  where party_id = p_party_id and user_id = auth.uid();
  if not found then
    raise exception 'You are not a member of this party.';
  end if;
  select count(*) into v_member_count
  from public.party_members where party_id = p_party_id;
  if v_role = 'dm' and v_member_count > 1 then
    -- The DM is leaving, so the role passes to the earliest-joined
    -- other member (Nathan, 2026-12-04): no manual transfer first.
    -- The earliest-joined rule matches the owner handoff in
    -- leave_campaign.
    select user_id into v_new_dm
    from public.party_members
    where party_id = p_party_id and user_id <> auth.uid()
    order by joined_at asc nulls last, user_id asc
    limit 1;
    if v_new_dm is not null then
      -- Demote the leaver FIRST: party_members_one_dm_idx allows
      -- only one DM per party, so promoting the new DM while the
      -- leaver is still 'dm' violates it (that is the error Nathan
      -- hit live, 2026-12-04). The leaver's row is deleted below;
      -- the demotion is only the transient step that lets the
      -- promotion land. transfer_party_dm demotes first for the
      -- same reason.
      update public.party_members
      set role = 'player'
      where party_id = p_party_id and user_id = auth.uid();
      update public.party_members
      set role = 'dm'
      where party_id = p_party_id and user_id = v_new_dm;
      -- Owner sync, current room only, the same as
      -- transfer_party_dm: the new party DM is the DM of the room
      -- too, so the room's owner moves with the role. The
      -- departing DM's campaign membership is deleted below, so
      -- their owner row goes with it; but campaigns.owner_id must
      -- move, or it points at a non-member. (No demotion update
      -- for the leaver: their row is deleted, not kept.)
      update public.campaigns set owner_id = v_new_dm
      where id = v_current and owner_id = auth.uid();
      update public.campaign_members set role = 'owner'
      where user_id = v_new_dm and campaign_id = v_current;
    end if;
  end if;
  if v_role = 'dm' and v_member_count = 1 then
    for v_char_id in
      select id from public.characters where party_id = p_party_id
      order by id for update
    loop
      if v_current is not null then
        perform public.vault_character_combat(v_char_id, v_current);
      end if;
    end loop;
    perform set_config('app.character_move', '1', true);
    update public.characters
    set party_id = null, campaign_id = null,
        status = 'approved', join_mode = null, updated_at = now()
    where party_id = p_party_id;
    perform set_config('app.character_move', '', true);
    delete from public.party_members
    where party_id = p_party_id and user_id = auth.uid();
    -- Deleting the party nulls campaigns.party_id through the
    -- on delete set null foreign key. The state-change flag lets
    -- the campaigns trigger allow that null, same as
    -- set_campaign_complete does for its own update.
    perform set_config('app.campaign_state_change', '1', true);
    delete from public.parties where id = p_party_id;
    perform set_config('app.campaign_state_change', '', true);
    return true;
  end if;
  -- Characters in the party's CURRENT room go to the vault, and
  -- only that room: the leaver's membership in it ends too. Rooms
  -- the party finished before keep their record, and a saved room
  -- the party set aside is its own room (leave it separately with
  -- Leave campaign if you want out of it). The sanctioned-move
  -- flag lets the character triggers allow the campaign_id
  -- change, same as move_character. A vault character keeps the
  -- default 'approved' status with no join mode (there is no
  -- campaign and no DM to approve it); player keeps its old slot,
  -- a fresh one is assigned when the character is brought back in.
  -- v_current is null when the party has no current room; then
  -- campaign_id = null matches nothing, which is correct.
  -- Combat cleanup first, for each of the leaver's characters in
  -- the current room: HP write-back and combatant removal, the
  -- same as kick_character, so no stale combatant remains in a
  -- room that stays and no tracker HP is lost.
  for v_char_id in
    select id from public.characters
    where user_id = auth.uid() and party_id = p_party_id
    order by id for update
  loop
    if v_current is not null then
      perform public.vault_character_combat(v_char_id, v_current);
    end if;
  end loop;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set party_id = null,
      campaign_id = null,
      status = 'approved',
      join_mode = null,
      updated_at = now()
  where user_id = auth.uid()
    and party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  delete from public.campaign_members
  where user_id = auth.uid()
    and campaign_id = v_current;
  update public.campaign_players set left_at = now()
  where user_id = auth.uid()
    and campaign_id = v_current;
  -- Kick votes involving this player go too: votes against them,
  -- and votes they cast. Both are stale once they are out.
  delete from public.party_kick_votes
  where party_id = p_party_id
    and (target_user_id = auth.uid() or voter_user_id = auth.uid());
  delete from public.party_members
  where party_id = p_party_id and user_id = auth.uid();
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.remove_party_member(p_party_id uuid, p_user_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_role text;
  v_current uuid;
  v_char_id uuid;
  v_target_joined timestamptz;
  v_target_joined_now timestamptz;
begin
  if auth.uid() is null then
    raise exception 'remove_party_member requires a signed-in user.';
  end if;
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can remove a member.';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'Use leave to step out yourself, or transfer the DM role first.';
  end if;
  select role, joined_at into v_role, v_target_joined
  from public.party_members
  where party_id = p_party_id and user_id = p_user_id;
  if not found then
    raise exception 'That player is not in this party.';
  end if;
  -- Lock the party row, so a concurrent switch or start cannot
  -- change which room is current between this read and the vault
  -- below.
  select active_campaign_id into v_current
  from public.parties where id = p_party_id for update;
  -- Recheck the caller's DM role against the locked party state:
  -- a handover (transfer_party_dm) may have run while this call
  -- waited for the lock, and the pre-lock check above cannot see
  -- it. Fail closed, the same pattern create_party_campaign
  -- uses.
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can remove a member.';
  end if;
  -- Recheck the target's membership against the locked party
  -- state, too: the target may have left while this call waited
  -- for the lock. A plain "still a member" check would miss a
  -- leave-and-rejoin (the new row is a member again), so compare
  -- the joined_at stamp as well: a rejoined member has a new
  -- stamp, and the stale remove fails cleanly instead of vaulting
  -- characters from the new membership.
  select joined_at into v_target_joined_now
  from public.party_members
  where party_id = p_party_id and user_id = p_user_id;
  if not found then
    raise exception 'That player is not in this party.';
  end if;
  if v_target_joined_now is distinct from v_target_joined then
    raise exception 'That player left and rejoined. Remove them again if you still want them out.';
  end if;
  -- Combat cleanup first, for each of the target's characters in
  -- the current room: HP write-back and combatant removal, the
  -- same as kick_character, so no stale combatant remains in a
  -- room that stays and no tracker HP is lost.
  for v_char_id in
    select id from public.characters
    where user_id = p_user_id and party_id = p_party_id
    order by id for update
  loop
    if v_current is not null then
      perform public.vault_character_combat(v_char_id, v_current);
    end if;
  end loop;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set party_id = null, campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
  where user_id = p_user_id
    and party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  delete from public.campaign_members
  where user_id = p_user_id
    and campaign_id = v_current;
  update public.campaign_players set left_at = now()
  where user_id = p_user_id
    and campaign_id = v_current;
  delete from public.party_kick_votes
  where party_id = p_party_id
    and (target_user_id = p_user_id or voter_user_id = p_user_id);
  delete from public.party_members
  where party_id = p_party_id and user_id = p_user_id;
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_party_campaign(p_party_id uuid, p_name text, p_old_action text, p_starter_id text DEFAULT NULL::text, p_expected_active_id uuid DEFAULT '00000000-0000-0000-0000-000000000000'::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
  v_new_id uuid;
  v_starter_id text;
begin
  if auth.uid() is null then
    raise exception 'create_party_campaign requires a signed-in user.';
  end if;
  if p_name is null or btrim(p_name) = '' then
    raise exception 'Give the campaign a name.';
  end if;
  -- Lock the party row first, so two double-clicks from the DM
  -- serialize here instead of creating two campaigns.
  select active_campaign_id into v_old_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  -- Recheck DM after the lock: a handover may have run while waiting.
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can switch the party''s active campaign.';
  end if;
  -- Authorization after the lock, fail closed: a NULL result cannot
  -- pass, and the check sees the locked state, not a pre-lock one.
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can start a campaign for the party.';
  end if;
  -- Stale-start check: reject a request whose view of the active
  -- campaign no longer matches the locked row. The default for
  -- p_expected_active_id is the nil UUID
  -- '00000000-0000-0000-0000-000000000000', which can never be a
  -- real campaign id (ids are gen_random_uuid) and means "not
  -- provided". For p_old_action='end' omission now raises (same
  -- mandatory-confirmation rule as set_party_active_campaign; Phase
  -- B blocks old writers at cutover, so no exception). An explicit
  -- NULL means "expected no active
  -- room", and the check runs for it: a stale request that
  -- expected no room but finds one is rejected, instead of
  -- silently replacing the newer active room. The app passes
  -- p_expected_active_id explicitly at all four start call sites.
  if p_old_action = 'end'
     and p_expected_active_id = '00000000-0000-0000-0000-000000000000'::uuid then
    raise exception 'Ending the current story requires naming the story you confirmed.';
  end if;
  if p_expected_active_id is distinct from '00000000-0000-0000-0000-000000000000'::uuid and v_old_campaign is distinct from p_expected_active_id then
    raise exception 'The party''s campaign changed since you confirmed. Start again.';
  end if;
  -- Starter attribution is server-owned: the id must be in the
  -- catalog. A valid id proves selection, not actual play; play is
  -- what can_rate_starter checks.
  v_starter_id := nullif(btrim(coalesce(p_starter_id, '')), '');
  if v_starter_id is not null and not exists (select 1 from public.starters where id = v_starter_id) then
    raise exception 'Unknown starter.';
  end if;
  -- Sanctioned campaign-state changes (the guard trigger in phase 4
  -- rejects direct completed_at / party_id writes). Set the flag for
  -- the rest of this call and clear it before returning.
  perform set_config('app.campaign_state_change', '1', true);
  if v_old_campaign is not null then
    select completed_at into v_old_completed
    from public.campaigns where id = v_old_campaign;
    if v_old_completed is null then
      if p_old_action is null or p_old_action not in ('end', 'save') then
        raise exception 'Choose what happens to the current campaign first.';
      end if;
      if p_old_action = 'end' then
        update public.campaigns set completed_at = now() where id = v_old_campaign;
      end if;
    end if;
  end if;
  insert into public.campaigns (name, owner_id, party_id, starter_id)
  values (btrim(p_name), auth.uid(), p_party_id, v_starter_id)
  returning id into v_new_id;
  insert into public.campaign_members (campaign_id, user_id, role)
  select v_new_id, user_id,
    case when role = 'dm' then 'owner' else 'player' end
  from public.party_members where party_id = p_party_id
  on conflict (campaign_id, user_id) do nothing;
  -- Companions sit at the table (approved Q6): no copy. Seated
  -- characters are already there; only the campaign_id mirror moves
  -- to the new story.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = v_new_id, updated_at = now()
  where party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  update public.parties set active_campaign_id = v_new_id where id = p_party_id;
  perform set_config('app.campaign_state_change', '', true);
  return v_new_id;
end;
$function$;

drop function public.set_party_active_campaign(uuid, uuid, text);

CREATE OR REPLACE FUNCTION public.set_party_active_campaign(p_party_id uuid, p_campaign_id uuid, p_old_action text, p_expected_active_id uuid DEFAULT '00000000-0000-0000-0000-000000000000'::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
  v_new_party uuid;
  v_new_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'set_party_active_campaign requires a signed-in user.';
  end if;
  -- Party lock first (the one lock order), then every authority and
  -- destination check under the lock: a DM handoff or story change
  -- while waiting must not let a stale switch through. Earlier draft
  -- checked DM only before the lock; that fix had not landed.
  select active_campaign_id into v_old_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can switch the party''s active campaign.';
  end if;
  select party_id, completed_at into v_new_party, v_new_completed
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_new_party is distinct from p_party_id then
    raise exception 'That campaign is not in this party.';
  end if;
  if v_new_completed is not null then
    raise exception 'That campaign is finished.';
  end if;
  -- An 'end' confirmation must name the story it expected to end,
  -- same stale-check shape as create_party_campaign, so an old
  -- confirmation cannot end a newer story. The argument is required
  -- for 'end': omitting it (nil UUID default) is an error, not a
  -- skip; explicit NULL means the confirmation expected no active
  -- story. Phase B already blocks old writers, so no exception.
  if p_old_action = 'end'
     and p_expected_active_id = '00000000-0000-0000-0000-000000000000'::uuid then
    raise exception 'Ending the current story requires naming the story you confirmed.';
  end if;
  if p_old_action = 'end'
     and v_old_campaign is distinct from p_expected_active_id then
    raise exception 'The party''s campaign changed since you confirmed. Start again.';
  end if;
  perform set_config('app.campaign_state_change', '1', true);
  if v_old_campaign is not null and v_old_campaign is distinct from p_campaign_id then
    select completed_at into v_old_completed
    from public.campaigns where id = v_old_campaign;
    if v_old_completed is null then
      if p_old_action is null or p_old_action not in ('end', 'save') then
        raise exception 'Choose what happens to the current campaign first.';
      end if;
      if p_old_action = 'end' then
        update public.campaigns set completed_at = now() where id = v_old_campaign;
      end if;
    end if;
  end if;
  update public.parties set active_campaign_id = p_campaign_id where id = p_party_id;
  -- Bring the party into the room it is now in. A member who joined
  -- while the party had no current room is in the party but in no
  -- room; without this they would stay out of the saved room.
  insert into public.campaign_members (campaign_id, user_id, role)
  select p_campaign_id, user_id,
    case when role = 'dm' then 'owner' else 'player' end
  from public.party_members where party_id = p_party_id
  on conflict (campaign_id, user_id) do nothing;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_campaign_id, updated_at = now()
  where party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.apply_character_change(p_character_id uuid, p_patch jsonb, p_expected_revision integer, p_kind text, p_detail text, p_amount integer DEFAULT NULL::integer, p_source text DEFAULT 'app'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_allowed text[];
  v_required text[];
  v_key text;
  v_req text;
  v_meta jsonb := '{}'::jsonb;
  v_new_hp integer;
  v_new_temp_hp integer;
  v_new_xp integer;
  v_new_gold integer;
  v_new_level integer;
  v_new_inventory text;
  v_new_rev integer;
  v_change_id uuid;
begin
  if p_patch is null or jsonb_typeof(p_patch) <> 'object' then
    raise exception 'patch must be an object';
  end if;
  if p_expected_revision is null then
    raise exception 'expected revision is required';
  end if;
  if p_detail is null or btrim(p_detail) = '' then
    raise exception 'detail is required';
  end if;
  if p_kind = 'hp' then
    v_allowed := array['hp', 'temp_hp']; v_required := array['hp'];
  elsif p_kind = 'temp_hp' then
    v_allowed := array['temp_hp']; v_required := array['temp_hp'];
  elsif p_kind = 'xp' then
    v_allowed := array['xp']; v_required := array['xp'];
  elsif p_kind = 'gold' then
    v_allowed := array['gold']; v_required := array['gold'];
  elsif p_kind = 'level' then
    v_allowed := array['level']; v_required := array['level'];
  elsif p_kind = 'item' then
    v_allowed := array['inventory']; v_required := array['inventory'];
  else
    raise exception 'unknown kind: %', p_kind;
  end if;
  for v_key in select * from jsonb_object_keys(p_patch) loop
    if not (v_key = any(v_allowed)) then
      raise exception 'patch key % not allowed for kind %', v_key, p_kind;
    end if;
    if v_key = 'inventory' then
      if jsonb_typeof(p_patch->v_key) <> 'string' then
        raise exception 'patch inventory must be a string';
      end if;
    elsif jsonb_typeof(p_patch->v_key) <> 'number'
      or (p_patch->>v_key)::numeric % 1 <> 0 then
      raise exception 'patch % must be a whole number', v_key;
    end if;
  end loop;
  foreach v_req in array v_required loop
    if not (p_patch ? v_req) then
      raise exception 'patch is missing %', v_req;
    end if;
  end loop;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  select id, party_id, user_id, hp, temp_hp, xp, gold, level, inventory, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  -- Fail closed: a NULL anywhere is not TRUE, so the request is denied.
  -- The caller must still be a campaign member, and stats are DM-only
  -- (the phase-1 rule); inventory is owner-editable.
  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  if p_kind = 'item' then
    v_ok := auth.uid() is not null
      and (public.is_admin() or (v_member and (v_dm or v_owner)));
  else
    v_ok := auth.uid() is not null
      and (public.is_admin() or (v_member and v_dm));
  end if;
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  -- Stale write: the character must still be at the revision the app
  -- read. Two clients preparing an absolute patch from the same old
  -- text cannot overwrite each other; the second reloads and retries.
  if v_char.revision is distinct from p_expected_revision then
    raise exception 'stale: this character has changed since you loaded it; reload and try again';
  end if;

  perform set_config('app.character_change', '1', true);
  update public.characters set
    hp = coalesce((p_patch->>'hp')::integer, hp),
    temp_hp = coalesce((p_patch->>'temp_hp')::integer, temp_hp),
    xp = coalesce((p_patch->>'xp')::integer, xp),
    gold = coalesce((p_patch->>'gold')::integer, gold),
    level = coalesce((p_patch->>'level')::integer, level),
    inventory = coalesce(p_patch->>'inventory', inventory),
    updated_at = now()
    where id = p_character_id
    returning hp, temp_hp, xp, gold, level, inventory, revision
    into v_new_hp, v_new_temp_hp, v_new_xp, v_new_gold, v_new_level, v_new_inventory, v_new_rev;
  -- A BEFORE UPDATE trigger can suppress an update without raising;
  -- make sure the row actually changed before logging it.
  if not found then
    raise exception 'character update did not apply';
  end if;
  perform set_config('app.character_change', '', true);

  -- Undo data from the locked row (from) and the update result (to).
  if p_patch ? 'hp' then
    v_meta := v_meta || jsonb_build_object('hp_from', v_char.hp, 'hp_to', v_new_hp);
  end if;
  if p_patch ? 'temp_hp' then
    v_meta := v_meta || jsonb_build_object('temp_hp_from', v_char.temp_hp, 'temp_hp_to', v_new_temp_hp);
  end if;
  if p_patch ? 'xp' then
    v_meta := v_meta || jsonb_build_object('xp_from', v_char.xp, 'xp_to', v_new_xp);
  end if;
  if p_patch ? 'gold' then
    v_meta := v_meta || jsonb_build_object('gold_from', v_char.gold, 'gold_to', v_new_gold);
  end if;
  if p_patch ? 'level' then
    v_meta := v_meta || jsonb_build_object('level_from', v_char.level, 'level_to', v_new_level);
  end if;
  if p_patch ? 'inventory' then
    v_meta := v_meta || jsonb_build_object('inventory_from', v_char.inventory, 'inventory_to', v_new_inventory);
  end if;
  v_meta := v_meta || jsonb_build_object('revision', v_new_rev);

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, p_kind, p_detail, p_amount, p_source, v_meta)
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev);
end;
$function$;

CREATE OR REPLACE FUNCTION public.equip_spell(p_character_id uuid, p_spell text, p_equip boolean, p_new_spells text, p_expected_revision integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_old_names text[];
  v_new_names text[];
  v_book_names text[];
  v_book_level integer;
  v_new_level integer;
  v_name text;
  v_new_spells text;
  v_new_rev integer;
  v_change_id uuid;
  v_detail text;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;
  if p_equip is null then
    raise exception 'equip flag is required';
  end if;
  if p_new_spells is null then
    raise exception 'new spells text is required';
  end if;
  if p_expected_revision is null then
    raise exception 'expected revision is required';
  end if;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  select id, party_id, user_id, spells, spellbook, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  -- Owner-or-DM, like item Use, and the seated owner branch requires
  -- current table membership (v_member), matching character RLS.
  -- Fail closed: a NULL anywhere is
  -- not TRUE, so the request is denied.
  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  -- Stale write: the character must still be at the revision the app
  -- read. Two clients preparing a new list from the same old text
  -- cannot overwrite each other; the second reloads and retries.
  if v_char.revision is distinct from p_expected_revision then
    raise exception 'stale: this character has changed since you loaded it; reload and try again';
  end if;

  -- Validate the operation against the locked row.
  v_old_names := public.spell_names(v_char.spells);
  v_new_names := public.spell_names(p_new_spells);
  v_book_names := public.spell_names(v_char.spellbook);
  -- Complete grouping check: every spell except the one being
  -- equipped or unequipped must stay in the same level group it
  -- was in (an unrecognised group counts as NULL and must stay
  -- NULL). A set comparison alone would miss moving a spell
  -- between levels to dodge the prepared count.
  foreach v_name in array v_old_names loop
    if v_name <> p_spell then
      if public.spell_level(v_char.spells, v_name) is distinct from public.spell_level(p_new_spells, v_name) then
        raise exception 'spells must stay in their original level groups';
      end if;
    end if;
  end loop;
  if p_equip then
    if p_spell = any(v_old_names) then
      raise exception 'spell is already equipped';
    end if;
    if not (p_spell = any(v_book_names)) then
      raise exception 'spell is not in the spellbook';
    end if;
    if cardinality(v_new_names) <> cardinality(v_old_names) + 1 then
      raise exception 'new spells list must add exactly one spell';
    end if;
    if not (v_new_names @> v_old_names) then
      raise exception 'new spells list must keep every equipped spell';
    end if;
    if not (p_spell = any(v_new_names)) then
      raise exception 'new spells list does not contain the spell';
    end if;
    v_book_level := public.spell_level(v_char.spellbook, p_spell);
    v_new_level := public.spell_level(p_new_spells, p_spell);
    -- The book level must be a recognised level: if the spellbook
    -- group cannot be recognised, the level check would be skipped
    -- and the spell could be filed anywhere, so reject it.
    if v_book_level is null then
      raise exception 'spell is not in a recognised level group in the spellbook';
    end if;
    if v_new_level is distinct from v_book_level then
      raise exception 'spell must be equipped at its spellbook level';
    end if;
  else
    if not (p_spell = any(v_old_names)) then
      raise exception 'spell is not equipped';
    end if;
    if cardinality(v_new_names) <> cardinality(v_old_names) - 1 then
      raise exception 'new spells list must remove exactly one spell';
    end if;
    if not (v_old_names @> v_new_names) then
      raise exception 'new spells list must keep every other equipped spell';
    end if;
    if p_spell = any(v_new_names) then
      raise exception 'new spells list still contains the spell';
    end if;
  end if;

  perform set_config('app.character_change', '1', true);
  update public.characters set
    spells = p_new_spells,
    updated_at = now()
    where id = p_character_id
    returning spells, revision into v_new_spells, v_new_rev;
  -- A BEFORE UPDATE trigger can suppress an update without raising;
  -- make sure the row actually changed before logging it. The bump
  -- trigger is BEFORE UPDATE, so RETURNING already carries the
  -- bumped revision; the logged revision is never stale.
  if not found then
    raise exception 'character update did not apply';
  end if;
  perform set_config('app.character_change', '', true);

  v_detail := case when p_equip then 'Equipped ' || p_spell else 'Unequipped ' || p_spell end;
  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'spell', v_detail, null, 'app',
      jsonb_build_object('spell', p_spell, 'spells_from', v_char.spells, 'spells_to', v_new_spells, 'revision', v_new_rev)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev);
end;
$function$;

CREATE OR REPLACE FUNCTION public.spend_spell_slot(p_character_id uuid, p_level integer, p_total integer, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_used integer;
  v_new_used integer;
  v_new_slots jsonb;
  v_stored_used integer;
  v_new_rev integer;
  v_change_id uuid;
  v_ord text;
  v_server_total integer;
begin
  if p_level is null or p_total is null then
    raise exception 'slot level and total are required';
  end if;
  if p_level < 1 or p_level > 9 then
    raise exception 'invalid slot level';
  end if;
  if p_total < 0 then
    raise exception 'invalid slot total';
  end if;
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  select id, party_id, user_id, slots_used, class, level
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  -- The client-supplied total is not trusted: derive the total from
  -- the character's class and level on the server and require the
  -- client to agree, so an inflated total cannot bypass the
  -- "no slots left" check.
  v_server_total := public.spell_slot_total(v_char.class, v_char.level, p_level);
  if v_server_total is null then
    raise exception 'this character has no slots at this level';
  end if;
  if p_total is distinct from v_server_total then
    raise exception 'slot total does not match the character';
  end if;

  v_used := coalesce((v_char.slots_used->>p_level::text)::integer, 0);
  if v_used < 0 then
    raise exception 'corrupt slot count';
  end if;
  if v_used >= v_server_total then
    raise exception 'no slots left at this level';
  end if;
  v_new_used := v_used + 1;

  perform set_config('app.slot_change', '1', true);
  update public.characters set
    slots_used = jsonb_set(
      coalesce(slots_used, '{}'::jsonb),
      array[p_level::text],
      to_jsonb(v_new_used),
      true
    ),
    updated_at = now()
    where id = p_character_id
    returning slots_used, revision into v_new_slots, v_new_rev;
  -- A BEFORE UPDATE trigger can suppress an update without raising;
  -- make sure the row actually changed before logging it.
  if not found then
    raise exception 'character update did not apply';
  end if;
  -- Return and log the stored count, not the calculated one: the
  -- stored count must be exactly the prior count plus one.
  v_stored_used := coalesce((v_new_slots->>p_level::text)::integer, 0);
  if v_stored_used <> v_new_used then
    raise exception 'slot count mismatch';
  end if;
  perform set_config('app.slot_change', '', true);

  v_ord := case p_level when 1 then 'st' when 2 then 'nd' when 3 then 'rd' else 'th' end;
  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'slot',
      'Cast ' || p_spell || ' (' || p_level::text || v_ord || '-level slot)',
      p_level, 'cast',
      jsonb_build_object('level', p_level, 'spell', p_spell, 'from', v_used, 'to', v_stored_used, 'revision', v_new_rev)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev, 'used', v_stored_used);
end;
$function$;

CREATE OR REPLACE FUNCTION public.log_cantrip_cast(p_character_id uuid, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_change_id uuid;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  select id, party_id, user_id, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'cantrip',
      'Cast ' || p_spell || ' (cantrip)',
      0, 'cast',
      jsonb_build_object('spell', p_spell, 'revision', v_char.revision)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_char.revision);
end;
$function$;

CREATE OR REPLACE FUNCTION public.log_ritual_cast(p_character_id uuid, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_change_id uuid;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  select id, party_id, user_id, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'ritual',
      'Cast ' || p_spell || ' as a ritual',
      0, 'cast',
      jsonb_build_object('spell', p_spell, 'revision', v_char.revision)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_char.revision);
end;
$function$;

CREATE OR REPLACE FUNCTION public.undo_character_change(p_change_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_character_id uuid;
  v_party uuid;
  v_ch record;
  v_char record;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_level text;
  v_used integer;
  v_new_rev integer;
  v_flag text;
begin
  -- Party-first lock order: learn character/seat unlocked, lock the
  -- party, then the character (seat recheck), then the log row.
  select character_id into v_character_id
    from public.character_changes where id = p_change_id;
  if not found then
    raise exception 'change not found';
  end if;
  select party_id into v_party
    from public.characters where id = v_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  -- Reject a vaulted character immediately, before any lock: undo
  -- is a seated-only path, and a null seat must never fall through
  -- to a character-first lock.
  if v_party is null then
    raise exception 'character is in the vault; this entry can no longer be undone';
  end if;
  perform 1 from public.parties where id = v_party for update;
  if not found then
    raise exception 'character''s table not found';
  end if;
  select * into v_char
    from public.characters where id = v_character_id for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  select * into v_ch
    from public.character_changes where id = p_change_id for update;
  if not found then
    raise exception 'change not found';
  end if;
  if v_ch.undone then
    raise exception 'already undone';
  end if;

  if v_char.campaign_id is distinct from v_ch.campaign_id then
    raise exception 'character has moved table or story; this entry can no longer be undone';
  end if;
  -- Original log audience: revision checks are not authorization.
  -- Between-story entries belong to their originating table;
  -- story-linked entries require access to that story. A null
  -- campaign on both sides does not identify the same table.
  if v_ch.campaign_id is null then
    if v_ch.party_id is null
       or v_ch.party_id is distinct from v_char.party_id
       or (not public.is_admin()
           and public.is_party_member(v_ch.party_id) is not true) then
      raise exception 'not allowed';
    end if;
  elsif not public.is_admin()
        and public.is_campaign_member(v_ch.campaign_id) is not true then
    raise exception 'not allowed';
  end if;

  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  if v_ch.kind in ('hp', 'temp_hp', 'xp', 'gold', 'level') then
    v_ok := auth.uid() is not null
      and (public.is_admin() or (v_member and v_dm));
  elsif v_ch.kind in ('item', 'slot', 'cantrip', 'spell', 'ritual') then
    v_ok := auth.uid() is not null
      and (public.is_admin() or (v_member and (v_dm or v_owner)));
  else
    raise exception 'unknown kind: %', v_ch.kind;
  end if;
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  if v_ch.kind = 'hp' then
    if not (v_ch.meta ? 'hp_from' and v_ch.meta ? 'hp_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
    if (v_ch.meta ? 'temp_hp_to') <> (v_ch.meta ? 'temp_hp_from') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'temp_hp' then
    if not (v_ch.meta ? 'temp_hp_from' and v_ch.meta ? 'temp_hp_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'xp' then
    if not (v_ch.meta ? 'xp_from' and v_ch.meta ? 'xp_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'gold' then
    if not (v_ch.meta ? 'gold_from' and v_ch.meta ? 'gold_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'level' then
    if not (v_ch.meta ? 'level_from' and v_ch.meta ? 'level_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'item' then
    if not (v_ch.meta ? 'inventory_from' and v_ch.meta ? 'inventory_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'slot' then
    if not (v_ch.meta ? 'level' and v_ch.meta ? 'from' and v_ch.meta ? 'to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
    if jsonb_typeof(v_ch.meta->'level') <> 'number'
      or (v_ch.meta->>'level')::integer < 1
      or (v_ch.meta->>'level')::integer > 9 then
      raise exception 'malformed undo data';
    end if;
    if jsonb_typeof(v_ch.meta->'from') <> 'number'
      or jsonb_typeof(v_ch.meta->'to') <> 'number'
      or (v_ch.meta->>'from')::integer < 0
      or (v_ch.meta->>'to')::integer < 0
      or (v_ch.meta->>'to')::integer <> (v_ch.meta->>'from')::integer + 1 then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'cantrip' then
    if not (v_ch.meta ? 'spell' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
    -- A cantrip changed no character state, so there is nothing to
    -- check or restore beyond the revision below.
  elsif v_ch.kind = 'spell' then
    if not (v_ch.meta ? 'spells_from' and v_ch.meta ? 'spells_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'ritual' then
    if not (v_ch.meta ? 'spell' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
    -- A ritual changed no character state (no slot spent), so there
    -- is nothing to check or restore beyond the revision below.
  end if;

  -- Every entry records the revision it was made at. A cantrip records
  -- the current revision, so the same rule covers it: a move away and
  -- back, or any other change since, rejects the undo.
  if (v_ch.meta->>'revision')::integer is distinct from v_char.revision then
    raise exception 'stale: this character has changed since';
  end if;

  -- The slot kind changes slots_used, so it sets the narrow slot
  -- flag; every other kind sets the general character flag.
  v_flag := case when v_ch.kind = 'slot' then 'app.slot_change' else 'app.character_change' end;
  perform set_config(v_flag, '1', true);
  case v_ch.kind
    when 'hp' then
      if v_char.hp is distinct from (v_ch.meta->>'hp_to')::integer then
        raise exception 'stale: HP has changed since';
      end if;
      if v_ch.meta ? 'temp_hp_to'
        and v_char.temp_hp is distinct from (v_ch.meta->>'temp_hp_to')::integer then
        raise exception 'stale: temp HP has changed since';
      end if;
      update public.characters set
        hp = (v_ch.meta->>'hp_from')::integer,
        temp_hp = case
          when v_ch.meta ? 'temp_hp_from' then (v_ch.meta->>'temp_hp_from')::integer
          else temp_hp end,
        updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'temp_hp' then
      if v_char.temp_hp is distinct from (v_ch.meta->>'temp_hp_to')::integer then
        raise exception 'stale: temp HP has changed since';
      end if;
      update public.characters set
        temp_hp = (v_ch.meta->>'temp_hp_from')::integer, updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'xp' then
      if v_char.xp is distinct from (v_ch.meta->>'xp_to')::integer then
        raise exception 'stale: XP has changed since';
      end if;
      update public.characters set
        xp = (v_ch.meta->>'xp_from')::integer, updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'gold' then
      if v_char.gold is distinct from (v_ch.meta->>'gold_to')::integer then
        raise exception 'stale: gold has changed since';
      end if;
      update public.characters set
        gold = (v_ch.meta->>'gold_from')::integer, updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'level' then
      if v_char.level is distinct from (v_ch.meta->>'level_to')::integer then
        raise exception 'stale: level has changed since';
      end if;
      update public.characters set
        level = (v_ch.meta->>'level_from')::integer, updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'slot' then
      v_level := v_ch.meta->>'level';
      v_used := coalesce((v_char.slots_used->>v_level)::integer, 0);
      if v_used is distinct from (v_ch.meta->>'to')::integer then
        raise exception 'stale: slots have changed since';
      end if;
      update public.characters set
        slots_used = jsonb_set(
          coalesce(slots_used, '{}'::jsonb),
          array[v_level],
          to_jsonb((v_ch.meta->>'from')::integer),
          true
        ),
        updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'item' then
      if v_char.inventory is distinct from (v_ch.meta->>'inventory_to') then
        raise exception 'stale: inventory has changed since';
      end if;
      update public.characters set
        inventory = v_ch.meta->>'inventory_from', updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'cantrip' then
      -- No character state to restore; the entry is only marked undone.
      null;
    when 'spell' then
      if v_char.spells is distinct from (v_ch.meta->>'spells_to') then
        raise exception 'stale: spells have changed since';
      end if;
      update public.characters set
        spells = v_ch.meta->>'spells_from', updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'ritual' then
      -- No character state to restore; the entry is only marked undone.
      null;
  end case;
  perform set_config(v_flag, '', true);

  select revision into v_new_rev from public.characters where id = v_char.id;
  update public.character_changes set undone = true where id = p_change_id;
  return jsonb_build_object('undone', true, 'revision', v_new_rev);
end;
$function$;

CREATE OR REPLACE FUNCTION public.fire_dm_animation(p_campaign_id uuid, p_animation_id uuid, p_target_character_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_preset record;
  v_event_id uuid;
begin
  if auth.uid() is null
     or public.is_campaign_dm(p_campaign_id) is not true then
    raise exception 'not a DM of this campaign';
  end if;
  select * into v_preset
    from public.dm_animations
    where id = p_animation_id
      and campaign_id = p_campaign_id
      and owner_id = auth.uid();
  if not found then
    raise exception 'animation not found in this campaign';
  end if;
  if p_target_character_id is not null then
    if not exists (
      select 1 from public.characters
      where id = p_target_character_id
        and party_id = (select party_id from public.campaigns where id = p_campaign_id)
    ) then
      raise exception 'target character not found in this campaign';
    end if;
  end if;
  insert into public.dm_events
    (campaign_id, kind, text, effect, target_combatant, target_character, animation_id, created_by)
  values
    (p_campaign_id, 'custom', v_preset.text, v_preset.effect, null, p_target_character_id, p_animation_id, auth.uid())
  returning id into v_event_id;
  return v_event_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.validate_combatant_character()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.character_id is not null then
    if not exists (
      select 1 from public.characters
      where id = new.character_id
        and party_id = (select party_id from public.campaigns where id = new.campaign_id)
    ) then
      raise exception 'combatant character must be in the same campaign';
    end if;
  end if;
  return new;
end;
$function$;

-- Scorecard Q9 decided (Nathan, 2026-12-05): public count source is
-- table party_members (at least 2), not active-story campaign_members,
-- in both the characters list and highest-level branches.
CREATE OR REPLACE FUNCTION public.get_profile_scorecard(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_out jsonb;
  v_is_owner boolean;
begin
  if auth.uid() is null then
    raise exception 'get_profile_scorecard requires a signed-in user.';
  end if;
  if not exists (select 1 from public.profiles where user_id = p_user_id) then
    raise exception 'Profile not found.';
  end if;
  v_is_owner := (p_user_id = auth.uid());
  select jsonb_build_object(
    'user_id', p.user_id,
    'display_name', p.display_name,
    'bio', p.bio,
    'looking_for', p.looking_for,
    'completed_campaigns', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'completed_at', c.completed_at) order by c.completed_at desc)
      from public.campaigns c
      where c.completed_at is not null
        and (v_is_owner or c.is_public is true)
        and (exists (select 1 from public.campaign_members cm where cm.campaign_id = c.id and cm.user_id = p_user_id)
          or exists (select 1 from public.campaign_players cp where cp.campaign_id = c.id and cp.user_id = p_user_id))
    ), '[]'::jsonb),
    'characters', coalesce((
      select jsonb_agg(jsonb_build_object('id', ch.id, 'name', ch.name, 'race', ch.race, 'class', ch.class, 'level', ch.level, 'party_id', ch.party_id, 'campaign_id', p.active_campaign_id, 'campaign_name', c.name) order by ch.level desc nulls last, ch.name)
      from public.characters ch
      left join public.parties p on p.id = ch.party_id
      left join public.campaigns c on c.id = p.active_campaign_id
      where ch.user_id = p_user_id
        and (v_is_owner or ch.status = 'approved')
        and (v_is_owner or (c.id is not null and c.is_public is true
             and (select count(*) from public.party_members pm where pm.party_id = p.id) >= 2))
    ), '[]'::jsonb),
    'highest_level', case when v_is_owner then
      (select max(level) from public.characters where user_id = p_user_id and status = 'approved' and (party_id is not null or coalesce(xp, 0) > 0))
    else
      (select max(ch.level) from public.characters ch
         join public.parties p on p.id = ch.party_id
         join public.campaigns c on c.id = p.active_campaign_id
        where ch.user_id = p_user_id and c.is_public is true and ch.status = 'approved'
          and coalesce(ch.xp, 0) > 0
          and (select count(*) from public.party_members pm where pm.party_id = p.id) >= 2)
    end,
    'achievements', coalesce((
      select jsonb_agg(jsonb_build_object('key', a.key, 'tier', a.tier, 'earned_at', a.earned_at) order by a.earned_at)
      from public.user_achievements a where a.user_id = p_user_id
    ), '[]'::jsonb)
  ) into v_out
  from public.profiles p where p.user_id = p_user_id;
  return v_out;
end;
$function$;


-- Quest activation, party-first (lock-order fix): the previous
-- BEFORE UPDATE trigger took the party lock AFTER the quest row was
-- locked, inverting leave_campaign's party -> campaign -> quest
-- cascade order. Activation now routes through RPCs that lock the
-- party (then campaign, then quest) before touching the quest row,
-- and a guard trigger closes direct activation/reassignment.
-- Direct title/description/delete writes stay allowed (quest row
-- only). Direct insert/status/reassignment are guard-rejected for
-- signed-in callers, Done included, so quest transitions are fully
-- serialized party -> campaign -> quest.
create or replace function public.create_quest(
  p_campaign_id uuid, p_title text, p_description text default null)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_party uuid;
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'create_quest requires a signed-in user.';
  end if;
  if p_title is null or btrim(p_title) = '' then
    raise exception 'Give the quest a title.';
  end if;
  select party_id into v_party from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for update;
  end if;
  perform 1 from public.campaigns where id = p_campaign_id for update;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if public.is_campaign_dm(p_campaign_id) is not true
     and public.is_admin() is not true then
    raise exception 'Only the DM can add quests.';
  end if;
  perform set_config('app.quest_write', '1', true);
  insert into public.quests (campaign_id, title, description, status)
  values (p_campaign_id, btrim(p_title), p_description, 'Active')
  returning id into v_id;
  perform set_config('app.quest_write', '', true);
  return v_id;
end;
$function$;

create or replace function public.set_quest_status(
  p_quest_id uuid, p_status text)
returns boolean
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_campaign uuid;
  v_party uuid;
  v_locked_campaign uuid;
begin
  if auth.uid() is null then
    raise exception 'set_quest_status requires a signed-in user.';
  end if;
  if p_status not in ('Active', 'Done') then
    raise exception 'Quest status must be Active or Done.';
  end if;
  select campaign_id into v_campaign from public.quests where id = p_quest_id;
  if not found then
    raise exception 'Quest not found.';
  end if;
  select party_id into v_party from public.campaigns where id = v_campaign;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for update;
  end if;
  perform 1 from public.campaigns where id = v_campaign for update;
  select campaign_id into v_locked_campaign
    from public.quests where id = p_quest_id for update;
  if not found then
    raise exception 'Quest not found.';
  end if;
  if v_locked_campaign is distinct from v_campaign then
    raise exception 'That quest just moved. Try again.';
  end if;
  if public.is_campaign_dm(v_campaign) is not true
     and public.is_admin() is not true then
    raise exception 'Only the DM can change quests.';
  end if;
  perform set_config('app.quest_write', '1', true);
  update public.quests set status = p_status where id = p_quest_id;
  perform set_config('app.quest_write', '', true);
  return true;
end;
$function$;

create or replace function public.reassign_quest(
  p_quest_id uuid, p_campaign_id uuid)
returns boolean
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_old_campaign uuid;
  v_old_party uuid;
  v_new_party uuid;
  v_locked_campaign uuid;
begin
  if auth.uid() is null then
    raise exception 'reassign_quest requires a signed-in user.';
  end if;
  select campaign_id into v_old_campaign from public.quests where id = p_quest_id;
  if not found then
    raise exception 'Quest not found.';
  end if;
  select party_id into v_old_party from public.campaigns where id = v_old_campaign;
  select party_id into v_new_party from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  -- Parties in ID order, then campaigns in ID order, then quest.
  perform 1 from public.parties
   where id in (v_old_party, v_new_party) order by id for update;
  perform 1 from public.campaigns
   where id in (v_old_campaign, p_campaign_id) order by id for update;
  select campaign_id into v_locked_campaign
    from public.quests where id = p_quest_id for update;
  if not found then
    raise exception 'Quest not found.';
  end if;
  if v_locked_campaign is distinct from v_old_campaign then
    raise exception 'That quest just moved. Try again.';
  end if;
  if public.is_admin() is not true
     and (public.is_campaign_dm(v_old_campaign) is not true
          or public.is_campaign_dm(p_campaign_id) is not true) then
    raise exception 'Only the DM of both stories can move a quest.';
  end if;
  perform set_config('app.quest_write', '1', true);
  update public.quests set campaign_id = p_campaign_id where id = p_quest_id;
  perform set_config('app.quest_write', '', true);
  return true;
end;
$function$;

-- Guard: no direct quest insert, status change (Active OR Done),
-- or reassignment outside the RPCs above (app.quest_write flag).
-- Closing direct Done too removes the Done-vs-story-delete
-- deadlock for signed-in callers (maybe_auto_complete_campaign
-- locks the campaign after the quest row); set_quest_status locks
-- party -> campaign -> quest for both transitions.
-- Trusted server connections (auth.uid() null) are the documented
-- privileged path and must still follow party-first order manually.
create or replace function public.guard_quest_activation()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if auth.uid() is null then
    return new;
  end if;
  if coalesce(current_setting('app.quest_write', true), '') <> '1'
     and (tg_op = 'INSERT'
          or old.status is distinct from new.status
          or old.campaign_id is distinct from new.campaign_id) then
    raise exception 'Quests are created, changed, and moved through create_quest/set_quest_status/reassign_quest.';
  end if;
  return new;
end;
$function$;

drop trigger if exists lock_party_for_active_quest on public.quests;
drop function if exists public.lock_party_for_active_quest();
drop trigger if exists guard_quest_activation on public.quests;
create trigger guard_quest_activation
  before insert or update of status, campaign_id on public.quests
  for each row execute function public.guard_quest_activation();

-- Supported deletion paths only, privileged deletes included:
-- BEFORE DELETE guards preserve the mirror/seat invariants even for
-- postgres/service-role deletes, instead of relying on callers.
-- Lock-order caveat: a direct privileged campaign/party DELETE
-- locks that row first, then characters in the guard, which is NOT
-- the party-first order. Direct deletes are therefore emergency
-- maintenance only while writes are paused (no concurrent traffic),
-- or the operator first locks the party row in the same
-- transaction (select ... from parties where id = ... for update)
-- before deleting. Supported entry points remain the leave RPCs.
-- Campaign delete nulls character mirrors before the FK cascade can
-- delete seated characters. Party delete vaults seated characters
-- (companions ownerless, approved) before characters.party_id
-- SET NULL could strand a mirror. leave_campaign/leave_party remain
-- the only supported entry points; direct deletes are emergency
-- maintenance and inherit these guards.
create or replace function public.guard_campaign_delete()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
  perform set_config('app.character_move', '1', true);
  update public.characters
     set campaign_id = null, updated_at = now()
   where id in (select id from public.characters
                 where campaign_id = old.id order by id for update);
  perform set_config('app.character_move', '', true);
  return old;
end;
$function$;

create or replace function public.guard_party_delete()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
  perform set_config('app.character_move', '1', true);
  update public.characters
     set party_id = null, campaign_id = null,
         status = 'approved', join_mode = null, updated_at = now()
   where id in (select id from public.characters
                 where party_id = old.id order by id for update);
  perform set_config('app.character_move', '', true);
  return old;
end;
$function$;

drop trigger if exists guard_campaign_delete on public.campaigns;
create trigger guard_campaign_delete
  before delete on public.campaigns
  for each row execute function public.guard_campaign_delete();
drop trigger if exists guard_party_delete on public.parties;
create trigger guard_party_delete
  before delete on public.parties
  for each row execute function public.guard_party_delete();


-- ------------------------------------------------------------------
-- Client-contract gate (old-client write block after reopening).
-- PostgREST pre-request function: the reopen step points
-- pgrst.db_pre_request at this function BEFORE restoring browser
-- grants, so there is no window where an old tab/Home Screen build
-- can write. Every non-GET/HEAD/OPTIONS PostgREST request (direct
-- table DML and RPC calls alike, anon and authenticated) must carry
-- header  x-quest-client-contract: table-model-1  which only the
-- Phase B app build sends (supabase-js global headers). GET/HEAD/
-- OPTIONS reads stay open (paused-read helpers above keep them
-- working) so an old client can load and be told to refresh; read
-- RPCs sent as POST are non-GET and are gated like writes.
-- service_role bypasses by design: privileged writers (Edge
-- Functions, cron, push/AI watcher) are paused separately in the
-- runbook and must send the header too once re-enabled.
-- This function is created here but NOT enabled here; enabling it
-- is a cutover step (review note), proved through the actual API
-- while writes are still paused, and disabling it is a
-- legacy-rollback step. Execution permissions are resolved here,
-- not left to rehearsal: the pre-request hook runs in the request
-- role, so authenticator, anon, authenticated, and service_role
-- all hold EXECUTE (never PUBLIC). The header is a compatibility
-- check for stale builds, not an authorization credential, and it
-- does not govern writers outside PostgREST.
--
-- Smoke/reopen boundary is an explicit server-controlled state,
-- never the side effect of an empty allowlist:
-- cutover_gate_state defaults to 'closed' (ordinary writes denied
-- even with correct header/grants); 'smoke' admits non-GET only
-- from cutover_smoke_identities (jwt sub; empty list admits
-- nobody); 'open' admits the current client contract subject to
-- normal permissions. A missing state row fails closed. The
-- commit switching state to 'open' after go/no-go is the
-- ordinary-writes-enabled event and rollback boundary, persisted
-- as first_opened_at by trigger and never resettable; rollback
-- choice reads that record, not the current state. Before it,
-- failed smoke is a pre-reopening rollback (only discardable
-- smoke writes exist); after it, post-write rollback applies.
-- Allowlisting an account admits ALL current-contract sessions
-- for that account, not one tab: use controlled smoke sessions
-- and keep other sessions for those accounts idle during smoke.
-- ------------------------------------------------------------------
create table public.cutover_gate_state (
  id boolean primary key check (id),
  state text not null check (state in ('closed','smoke','open')),
  updated_at timestamptz not null default now(),
  -- Release record: stamped by trigger on the FIRST transition to
  -- 'open' and never resettable (see guard below). Rollback choice
  -- is made from this record, not from the current state: closing
  -- the gate after an incident does not make it pre-open again.
  -- A missing row/table or null-but-uncertain record after cutover
  -- is treated as post-open in the runbook.
  first_opened_at timestamptz
);
insert into public.cutover_gate_state (id, state) values (true, 'closed');
alter table public.cutover_gate_state enable row level security;
revoke all on table public.cutover_gate_state from public, anon, authenticated;

create or replace function public.guard_cutover_gate_state()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if tg_op = 'DELETE' then
    raise exception 'cutover_gate_state row must not be deleted; it is the release record.';
  end if;
  if old.first_opened_at is not null then
    new.first_opened_at := old.first_opened_at;  -- cannot reset
  elsif new.state = 'open' then
    new.first_opened_at := now();  -- first open only; later opens keep it
  else
    new.first_opened_at := null;
  end if;
  return new;
end;
$function$;
create trigger guard_cutover_gate_state
  before update or delete on public.cutover_gate_state
  for each row execute function public.guard_cutover_gate_state();
revoke all on function public.guard_cutover_gate_state() from public, anon, authenticated;

create table public.cutover_smoke_identities (
  user_id uuid primary key,
  note text,
  added_at timestamptz not null default now()
);
alter table public.cutover_smoke_identities enable row level security;
revoke all on table public.cutover_smoke_identities from public, anon, authenticated;

create or replace function public.check_client_version()
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_method text := current_setting('request.method', true);
  v_headers jsonb;
  v_claims jsonb;
  v_role text;
  v_sub text;
  v_state text;
begin
  if v_method is null or v_method in ('GET', 'HEAD', 'OPTIONS') then
    return;
  end if;
  begin
    v_claims := current_setting('request.jwt.claims', true)::jsonb;
    v_role := v_claims ->> 'role';
    v_sub := v_claims ->> 'sub';
  exception when others then
    v_role := null;
    v_sub := null;
  end;
  if v_role = 'service_role' then
    return;
  end if;
  begin
    v_headers := current_setting('request.headers', true)::jsonb;
  exception when others then
    v_headers := null;
  end;
  if coalesce(v_headers ->> 'x-quest-client-contract', '') <> 'table-model-1' then
    raise exception 'This version of The Quest Table is out of date. Refresh the app to keep playing.'
      using errcode = '42501', detail = 'quest_gate:stale_client';
  end if;
  -- Explicit gate state; missing row fails closed. 'closed' denies
  -- every ordinary write; 'smoke' admits only allowlisted test
  -- identities (empty list admits nobody, anon included, POST read
  -- RPCs included); 'open' admits the current contract.
  select state into v_state from public.cutover_gate_state where id;
  if coalesce(v_state, 'closed') = 'closed' then
    raise exception 'The Quest Table is in a maintenance window. Try again shortly.'
      using errcode = '42501', detail = 'quest_gate:maintenance';
  elsif v_state = 'smoke'
     and not exists (select 1 from public.cutover_smoke_identities
                      where user_id::text = v_sub) then
    raise exception 'The Quest Table is in a maintenance window. Try again shortly.'
      using errcode = '42501', detail = 'quest_gate:maintenance';
  end if;
end;
$function$;

-- ------------------------------------------------------------------
-- Grants end PAUSED (write-pause fix): revoke from public, anon,
-- AND authenticated, grant nothing back to browser roles in this
-- transaction. Committing Phase B therefore cannot reopen writes
-- that the pause revoked. The Phase B reopen manifest in the
-- review note grants execute to authenticated (and the two anon
-- read RPCs) only after check_client_version is enabled as the
-- PostgREST pre-request gate and proved through the API while
-- paused; production smoke then runs under the smoke-identity
-- allowlist. Do not add write grants here.
-- vault_character_combat is unchanged, postgres-only.
-- check_client_version EXECUTE is resolved here for every request
-- role (authenticator, anon, authenticated, service_role), never
-- PUBLIC. Paused-read helpers keep authenticated EXECUTE only
-- (audited above); those plus check_client_version are the only
-- execute privileges allowed while paused.
-- ------------------------------------------------------------------
revoke all on function public.create_character_at_table(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.bring_vault_character(uuid, uuid) from public, anon, authenticated;
revoke all on function public.move_character(uuid, uuid) from public, anon, authenticated;
revoke all on function public.leave_table_character(uuid) from public, anon, authenticated;
revoke all on function public.kick_character(uuid) from public, anon, authenticated;
revoke all on function public.leave_campaign(uuid) from public, anon, authenticated;
revoke all on function public.leave_party(uuid) from public, anon, authenticated;
revoke all on function public.remove_party_member(uuid, uuid) from public, anon, authenticated;
revoke all on function public.create_party_campaign(uuid, text, text, text, uuid) from public, anon, authenticated;
revoke all on function public.set_party_active_campaign(uuid, uuid, text, uuid) from public, anon, authenticated;
revoke all on function public.apply_character_change(uuid, jsonb, integer, text, text, integer, text) from public, anon, authenticated;
revoke all on function public.equip_spell(uuid, text, boolean, text, integer) from public, anon, authenticated;
revoke all on function public.spend_spell_slot(uuid, integer, integer, text) from public, anon, authenticated;
revoke all on function public.log_cantrip_cast(uuid, text) from public, anon, authenticated;
revoke all on function public.log_ritual_cast(uuid, text) from public, anon, authenticated;
revoke all on function public.undo_character_change(uuid) from public, anon, authenticated;
revoke all on function public.fire_dm_animation(uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function public.get_profile_scorecard(uuid) from public, anon, authenticated;
-- Trigger-only helpers: no direct execute for anyone signed in.
-- block_party_move is new in this migration, so it would otherwise
-- keep the default PUBLIC execute grant and fail the paused
-- post-check sweep (found in clone rehearsal 2026-12-05).
revoke execute on function public.block_party_move() from public, anon, authenticated;
revoke execute on function public.block_character_stat_change() from public, anon, authenticated;
revoke execute on function public.force_character_pending() from public, anon, authenticated;
revoke all on function public.validate_combatant_character() from public, anon, authenticated;
revoke all on function public.guard_quest_activation() from public, anon, authenticated;
revoke all on function public.guard_campaign_delete() from public, anon, authenticated;
revoke all on function public.guard_party_delete() from public, anon, authenticated;
revoke all on function public.check_client_version() from public, anon, authenticated;
grant execute on function public.check_client_version() to authenticator, anon, authenticated, service_role;
revoke all on function public.is_admin() from public, anon;
revoke all on function public.is_campaign_member(uuid) from public, anon;
revoke all on function public.is_party_member(uuid) from public, anon;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.is_campaign_member(uuid) to authenticated;
grant execute on function public.is_party_member(uuid) to authenticated;
revoke all on function public.create_quest(uuid, text, text) from public, anon, authenticated;
revoke all on function public.set_quest_status(uuid, text) from public, anon, authenticated;
revoke all on function public.reassign_quest(uuid, uuid) from public, anon, authenticated;

-- ------------------------------------------------------------------
-- Post-checks: cutover assertions only, not ongoing enforcement.
-- Policy counts do not prove role behavior; role sessions are
-- verified in the go/no-go smoke list before writes reopen.
-- (raise = rollback)
-- ------------------------------------------------------------------
do $$
declare
  v_bad integer;
  v_rows text;
begin
  select count(*) into v_bad
    from public.characters ch
    left join public.parties p on p.id = ch.party_id
   where (ch.party_id is null and ch.campaign_id is not null)
      or (ch.party_id is not null and ch.campaign_id is distinct from p.active_campaign_id);
  if v_bad > 0 then
    raise exception 'Phase B post-check: % character(s) have party/campaign mirror mismatch.', v_bad;
  end if;
  -- Same filter as membership repair (approved, non-dismissed):
  -- pending/rejected/dismissed seated owners are warned about at
  -- repair time, not a post-check rollback.
  select count(*) into v_bad
    from public.characters ch
   where ch.party_id is not null and ch.user_id is not null
     and ch.status = 'approved'
     and coalesce(ch.dismissed, false) = false
     and not exists (select 1 from public.party_members pm
                      where pm.party_id = ch.party_id and pm.user_id = ch.user_id);
  if v_bad > 0 then
    raise exception 'Phase B post-check: % seated approved character owner(s) are not table members.', v_bad;
  end if;
  select count(*) into v_bad
    from (select party_id, user_id from public.characters
           where party_id is not null and user_id is not null
             and coalesce(dismissed, false) = false
           group by party_id, user_id having count(*) > 1) d;
  if v_bad > 0 then
    raise exception 'Phase B post-check: % owner(s) have two seated characters at one table.', v_bad;
  end if;
  -- Active story belongs to its table.
  select count(*) into v_bad
    from public.parties p
    join public.campaigns c on c.id = p.active_campaign_id
   where c.party_id is distinct from p.id;
  if v_bad > 0 then
    raise exception 'Phase B post-check: % table(s) point at another table''s story.', v_bad;
  end if;
  -- No duplicate table slots.
  select count(*) into v_bad from (
    select party_id, player from public.characters
     where party_id is not null and player is not null
     group by 1, 2 having count(*) > 1
  ) d;
  if v_bad > 0 then
    raise exception 'Phase B post-check: % duplicate (party_id, player) pair(s).', v_bad;
  end if;
  -- Exact policy assertions (name, cmd, permissive, roles, qual,
  -- with_check deparsed exactly as Postgres stores them), so a
  -- stray permissive policy cannot OR-widen and a drifted predicate
  -- fails here instead of passing a count/text heuristic. These
  -- comparisons depend on PostgreSQL's rendered (deparsed)
  -- expressions, which can differ by version: clone rehearsal on
  -- the target version must confirm the exact strings, and an
  -- exact catalog match never substitutes for the real-role
  -- negative tests in the review note.
  if exists (
    (select tablename, policyname, cmd, permissive, roles::text, qual, with_check
       from pg_policies
      where schemaname = 'public' and tablename in ('characters','character_changes'))
    except
    (values
      ('characters','Members read','SELECT','PERMISSIVE','{public}',
       '(((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())) OR is_party_member(party_id) OR is_admin())', null),
      ('characters','Own insert','INSERT','PERMISSIVE','{public}', null,
       '((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid()))'),
      ('characters','Own update','UPDATE','PERMISSIVE','{public}',
       '(((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())) OR (is_party_member(party_id) AND (user_id = auth.uid())) OR is_party_dm(party_id) OR is_admin())',
       '(((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())) OR (is_party_member(party_id) AND (user_id = auth.uid())) OR is_party_dm(party_id) OR is_admin())'),
      ('characters','Vault delete','DELETE','PERMISSIVE','{public}',
       '((party_id IS NULL) AND (campaign_id IS NULL) AND ((user_id = auth.uid()) OR is_admin()))', null),
      ('character_changes','Members read','SELECT','PERMISSIVE','{public}',
       '(((campaign_id IS NOT NULL) AND is_campaign_member(campaign_id)) OR ((campaign_id IS NULL) AND is_party_member(party_id)) OR is_admin())', null)
    )
  ) or exists (
    (values
      ('characters','Members read','SELECT','PERMISSIVE','{public}',
       '(((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())) OR is_party_member(party_id) OR is_admin())', null),
      ('characters','Own insert','INSERT','PERMISSIVE','{public}', null,
       '((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid()))'),
      ('characters','Own update','UPDATE','PERMISSIVE','{public}',
       '(((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())) OR (is_party_member(party_id) AND (user_id = auth.uid())) OR is_party_dm(party_id) OR is_admin())',
       '(((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())) OR (is_party_member(party_id) AND (user_id = auth.uid())) OR is_party_dm(party_id) OR is_admin())'),
      ('characters','Vault delete','DELETE','PERMISSIVE','{public}',
       '((party_id IS NULL) AND (campaign_id IS NULL) AND ((user_id = auth.uid()) OR is_admin()))', null),
      ('character_changes','Members read','SELECT','PERMISSIVE','{public}',
       '(((campaign_id IS NOT NULL) AND is_campaign_member(campaign_id)) OR ((campaign_id IS NULL) AND is_party_member(party_id)) OR is_admin())', null)
    )
    except
    (select tablename, policyname, cmd, permissive, roles::text, qual, with_check
       from pg_policies
      where schemaname = 'public' and tablename in ('characters','character_changes'))
  ) then
    raise exception 'Phase B post-check: characters/character_changes policies do not exactly match the expected set.';
  end if;
  if exists (select 1 from pg_policies
              where schemaname = 'public' and tablename = 'campaigns'
                and cmd in ('DELETE','ALL')) then
    raise exception 'Phase B post-check: a campaigns DELETE/ALL policy still exists.';
  end if;
  if has_table_privilege('authenticated', 'public.campaigns', 'DELETE')
     or has_table_privilege('anon', 'public.campaigns', 'DELETE') then
    raise exception 'Phase B post-check: browser role still holds campaigns DELETE.';
  end if;
  -- Fail-closed pause at commit: the same effective-privilege sweep
  -- as the precheck must still show zero browser write/execute
  -- access, except check_client_version EXECUTE (pre-request hook)
  -- and authenticated EXECUTE on the three paused-read helpers.
  -- Committing must not reopen writes.
  select count(*), string_agg(x, ', ') into v_bad, v_rows from (
    select r.rolname || ' ' || priv || ' on table ' || c.relname as x
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
      cross join (select 'anon' as rolname union all select 'authenticated') r
      cross join unnest(array['INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER','REFERENCES']) priv
     where c.relkind in ('r','p','v','m','f')
       and has_table_privilege(r.rolname, c.oid, priv)
    union all
    select r.rolname || ' ' || priv || ' on column ' || c.relname || '.' || a.attname
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public'
      join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
      cross join (select 'anon' as rolname union all select 'authenticated') r
      cross join unnest(array['INSERT','UPDATE','REFERENCES']) priv
     where c.relkind in ('r','p','v','m','f')
       and has_column_privilege(r.rolname, c.oid, a.attname, priv)
    union all
    select r.rolname || ' EXECUTE on function ' || pr.oid::regprocedure::text
      from pg_proc pr
      join pg_namespace n on n.oid = pr.pronamespace and n.nspname = 'public'
      cross join (select 'anon' as rolname union all select 'authenticated') r
     where has_function_privilege(r.rolname, pr.oid, 'EXECUTE')
       -- Signature-exact exceptions by routine OID, never proname.
       and pr.oid is distinct from to_regprocedure('public.check_client_version()')
       and not (r.rolname = 'authenticated'
                and pr.oid = any (array[
                      to_regprocedure('public.is_admin()'),
                      to_regprocedure('public.is_campaign_member(uuid)'),
                      to_regprocedure('public.is_party_member(uuid)')]))
  ) leaks;
  if v_bad > 0 then
    raise exception 'Phase B post-check: % effective browser write/execute privilege(s) remain at commit (first listed): %; pause is not in force.', v_bad, left(v_rows, 500);
  end if;
  -- Gate starts closed, allowlist empty, both locked down; the
  -- operator inserts smoke identities and sets state='smoke'
  -- during cutover. Empty allowlist alone never means open.
  if exists (select 1 from public.cutover_smoke_identities)
     or not exists (select 1 from public.cutover_gate_state where id and state = 'closed' and first_opened_at is null)
     or has_table_privilege('anon', 'public.cutover_smoke_identities', 'SELECT')
     or has_table_privilege('authenticated', 'public.cutover_smoke_identities', 'SELECT')
     or has_table_privilege('anon', 'public.cutover_gate_state', 'SELECT')
     or has_table_privilege('authenticated', 'public.cutover_gate_state', 'SELECT') then
    raise exception 'Phase B post-check: gate state is not closed / smoke tables not empty/locked down.';
  end if;
  if not (has_function_privilege('authenticated', 'public.is_admin()', 'EXECUTE')
      and has_function_privilege('authenticated', 'public.is_campaign_member(uuid)', 'EXECUTE')
      and has_function_privilege('authenticated', 'public.is_party_member(uuid)', 'EXECUTE')) then
    raise exception 'Phase B post-check: paused-read helpers lost authenticated EXECUTE.';
  end if;
  -- Every table member belongs to the table's active story (the
  -- second repair invariant, not just repaired owners).
  select count(*) into v_bad
    from public.parties p
    join public.party_members pm on pm.party_id = p.id
   where p.active_campaign_id is not null
     and not exists (select 1 from public.campaign_members cm
                      where cm.campaign_id = p.active_campaign_id
                        and cm.user_id = pm.user_id);
  if v_bad > 0 then
    raise exception 'Phase B post-check: % table member(s) are not members of the active story.', v_bad;
  end if;
  -- Historical character_changes audience: story-linked rows carry
  -- no party attribution, so they cannot leak to a new table.
  select count(*) into v_bad
    from public.character_changes cc
   where cc.campaign_id is not null and cc.party_id is not null;
  if v_bad > 0 then
    raise exception 'Phase B post-check: % story-linked change row(s) carry party attribution.', v_bad;
  end if;
end $$;

commit;

-- Verification (read-only, after commit): expect Milo + Sylvara at
-- a84ec9c9 with campaign mirror = active story be05183e, Bram pending
-- at 3602345e, Borg/Cassian/Faelar vault (both null); Nathan present
-- in party_members for a84ec9c9 as player (general repair).
select ch.name, ch.player, ch.status, ch.join_mode, ch.party_id, ch.campaign_id
  from public.characters ch order by ch.name;
select party_id, user_id, role from public.party_members order by party_id, joined_at;
select policyname, cmd from pg_policies
 where schemaname = 'public' and tablename = 'characters' order by policyname;
select has_table_privilege('anon', 'public.campaigns', 'DELETE') as anon_campaign_delete,
       has_table_privilege('authenticated', 'public.campaigns', 'DELETE') as authenticated_campaign_delete;

