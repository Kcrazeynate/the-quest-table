-- Reverse migration: Phase B table model -> legacy schema.
-- Built from legacy clone copy (02_functions, 07_triggers_rls, 08_policies)
-- and legacy-rollback-manifest.sql. Post-open rollback only:
-- preserves representable writes, archives between-story logs,
-- vaults between-story seats. Run under pause, gate still on.
-- Exact losses: between-story seat (party_id/status/join_mode) is
-- vaulted; between-story logs leave character_changes for
-- character_changes_archive_phase_b (party_id retained there);
-- cutover gate/smoke tables and first_opened_at record are dropped
-- (record it externally before running); Phase B-only RPCs dropped.
begin;
set local lock_timeout='5s';
do $$ begin
  if not exists (select 1 from public.cutover_gate_state where first_opened_at is not null) then
    raise exception 'first_opened_at null/missing: use snapshot rollback, not reverse migration';
  end if;
  if to_regclass('public.character_changes_archive_phase_b') is not null then
    raise exception 'archive table already exists';
  end if;
end $$;
-- Pause: revoke every browser privilege (table, column, function).
revoke all on all tables in schema public from public, anon, authenticated;
revoke all on all sequences in schema public from public, anon, authenticated;
revoke all on all functions in schema public from public, anon, authenticated;
do $$ declare r record; begin
  for r in select c.relname tbl, a.attname col, acl.grantee::regrole::text grantee
    from pg_class c join pg_namespace n on n.oid=c.relnamespace
    join pg_attribute a on a.attrelid=c.oid and a.attnum>0 and not a.attisdropped
    cross join lateral aclexplode(a.attacl) acl
    where n.nspname='public' and acl.grantee in (0,'anon'::regrole::oid,'authenticated'::regrole::oid)
  loop
    execute format('revoke all (%I) on table public.%I from %s', r.col, r.tbl,
      case when r.grantee='-' then 'public' else quote_ident(r.grantee) end);
  end loop;
end $$;
-- Archive between-story logs before legacy NOT NULL returns.
create table public.character_changes_archive_phase_b as
  select * from public.character_changes where campaign_id is null;
delete from public.character_changes where campaign_id is null;
-- Vault between-story seats; restore Phase A party snapshot for seated.
select set_config('app.character_move','1',true);
update public.characters set party_id=null, status='approved', join_mode=null
  where party_id is not null and campaign_id is null;
update public.characters c set party_id=cam.party_id
  from public.campaigns cam where c.campaign_id=cam.id;
update public.characters set party_id=null where campaign_id is null;
select set_config('app.character_move','',true);
-- Drop Phase B triggers/indexes/policies.
drop trigger if exists block_party_move on public.characters;
drop trigger if exists guard_quest_activation on public.quests;
drop trigger if exists guard_campaign_delete on public.campaigns;
drop trigger if exists guard_party_delete on public.parties;
drop index if exists public.characters_party_player_key;
drop index if exists public.characters_party_owner_key;
do $$ declare r record; begin
  for r in select tablename, policyname from pg_policies where schemaname='public' loop
    execute format('drop policy %I on public.%I', r.policyname, r.tablename);
  end loop;
  for r in select event_object_table tbl, trigger_name trg
    from information_schema.triggers where trigger_schema='public'
    group by event_object_table, trigger_name loop
    execute format('drop trigger %I on public.%I', r.trg, r.tbl);
  end loop;
end $$;
-- character_changes back to legacy shape.
alter table public.character_changes drop constraint if exists character_changes_party_id_fkey;
alter table public.character_changes drop column if exists party_id;
alter table public.character_changes alter column campaign_id set not null;
-- Drop Phase B artifacts.
drop table public.cutover_smoke_identities;
drop table public.cutover_gate_state;
drop function public.create_character_at_table(uuid,jsonb);
drop function public.leave_table_character(uuid);
drop function public.create_quest(uuid,text,text);
drop function public.set_quest_status(uuid,text);
drop function public.reassign_quest(uuid,uuid);
drop function public.check_client_version();
drop function public.guard_cutover_gate_state();
drop function public.guard_campaign_delete();
drop function public.guard_party_delete();
drop function public.guard_quest_activation();
drop function public.block_party_move();
drop function public.set_party_active_campaign(uuid,uuid,text,uuid);
-- Archive is operator-only.
alter table public.character_changes_archive_phase_b enable row level security;
revoke all on table public.character_changes_archive_phase_b from public, anon, authenticated, service_role;
comment on table public.character_changes_archive_phase_b is
  'Phase B between-story character_changes archived by reverse migration; party_id retained.';

-- Phase B renamed some parameters; drop remaining functions so legacy
-- bodies restore exactly (policies/triggers already dropped above).
do $$ declare r record; begin
  for r in select oid::regprocedure::text sig from pg_proc
    where pronamespace='public'::regnamespace loop
    execute 'drop function public.' || r.sig;
  end loop;
end $$;
-- ===== Legacy function bodies verbatim (clone/02_functions.sql) =====
set check_function_bodies = off;
CREATE OR REPLACE FUNCTION public.ai_key_clear(p_owner uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  delete from vault.secrets where name = 'ai-key-' || p_owner::text;
  delete from public.ai_connections where owner_id = p_owner;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.ai_key_read(p_owner uuid, p_secret_id uuid)
 RETURNS text
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select decrypted_secret
  from vault.decrypted_secrets
  where id = p_secret_id
    and name = 'ai-key-' || p_owner::text
  limit 1;
$function$
;
CREATE OR REPLACE FUNCTION public.ai_key_save(p_owner uuid, p_secret text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_name text := 'ai-key-' || p_owner::text;
  v_id uuid;
begin
  if p_secret is null or char_length(p_secret) = 0 or char_length(p_secret) > 512 then
    raise exception 'bad key';
  end if;
  select id into v_id from vault.secrets where name = v_name;
  if v_id is not null then
    perform vault.update_secret(v_id, p_secret, v_name, 'Quest Table host AI key');
  else
    v_id := vault.create_secret(p_secret, v_name, 'Quest Table host AI key');
  end if;
  insert into public.ai_connections (owner_id, provider, vault_secret_id, api_key, enabled)
    values (p_owner, 'gemini', v_id, null, true)
    on conflict (owner_id) do update set
      vault_secret_id = excluded.vault_secret_id,
      api_key = null;
  return v_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.ai_usage_today()
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select count(*)::integer
  from public.ai_usage_log
  where owner_id = auth.uid()
    and created_at >= now() - interval '24 hours';
$function$
;
CREATE OR REPLACE FUNCTION public.apply_character_change(p_character_id uuid, p_patch jsonb, p_expected_revision integer, p_kind text, p_detail text, p_amount integer DEFAULT NULL::integer, p_source text DEFAULT 'app'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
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

  select id, campaign_id, user_id, hp, temp_hp, xp, gold, level, inventory, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  v_campaign := v_char.campaign_id;
  if v_campaign is null then
    raise exception 'character is not on a campaign';
  end if;

  -- Fail closed: a NULL anywhere is not TRUE, so the request is denied.
  -- The caller must still be a campaign member, and stats are DM-only
  -- (the phase-1 rule); inventory is owner-editable.
  v_member := public.is_campaign_member(v_campaign);
  v_dm := public.is_campaign_dm(v_campaign) or public.is_admin();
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
    (campaign_id, character_id, kind, detail, amount, source, meta)
    values (v_campaign, p_character_id, p_kind, p_detail, p_amount, p_source, v_meta)
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.block_campaign_move()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  -- Server-side connections (service_role, postgres/SQL editor) have no
  -- auth.uid() and are trusted; see block_character_stat_change. This
  -- lets a real move be done by direct SQL, deliberately.
  if auth.uid() is null then
    return NEW;
  end if;
  if NEW.campaign_id is distinct from OLD.campaign_id then
    -- Sanctioned character move only: move_character() sets
    -- app.character_move for this transaction before its update.
    -- A plain API update has no flag, so it stays blocked.
    if TG_TABLE_SCHEMA = 'public' and TG_TABLE_NAME = 'characters'
       and current_setting('app.character_move', true) = '1' then
      return NEW;
    end if;
    raise exception 'campaign_id cannot be changed directly; use move_character() to move a character.';
  end if;
  return NEW;
end;
$function$
;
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
  if public.is_campaign_dm(OLD.campaign_id) or public.is_admin() then
    return NEW;
  end if;
  -- Sanctioned character move: move_character() sets the
  -- app.character_move flag for this transaction. Only campaign_id,
  -- join_mode, status, and updated_at may change.
  if current_setting('app.character_move', true) = '1'
     and NEW.campaign_id is distinct from OLD.campaign_id then
    if (to_jsonb(NEW) - array['campaign_id','join_mode','status','updated_at','revision'])
       is distinct from
       (to_jsonb(OLD) - array['campaign_id','join_mode','status','updated_at','revision']) then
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
$function$
;
CREATE OR REPLACE FUNCTION public.block_direct_campaign_state_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  -- Server-side connections (service_role, postgres/SQL editor) have
  -- no auth.uid(). They are trusted; the SQL editor is Nathan.
  if auth.uid() is null then
    return new;
  end if;
  if tg_op = 'INSERT' then
    if new.party_id is not null
       and current_setting('app.campaign_state_change', true) is distinct from '1' then
      raise exception 'Campaigns join a party only through the party tools.';
    end if;
    return new;
  end if;
  if old.completed_at is distinct from new.completed_at
     or old.party_id is distinct from new.party_id
     or old.starter_id is distinct from new.starter_id then
    if current_setting('app.campaign_state_change', true) is distinct from '1' then
      raise exception 'Campaign completion, party assignment, and starter attribution change only through the party tools.';
    end if;
  end if;
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.block_direct_share_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if (new.shared is distinct from old.shared)
     or (new.shared_at is distinct from old.shared_at) then
    if current_setting('app.share_story_bypass', true) = '1' then
      return new;
    end if;
    raise exception 'Use the Share button in the Story Creator to share or unshare a story.';
  end if;
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.block_last_owner_leave()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    return OLD;
  end if;
  -- A sanctioned campaign-state change (leave_campaign deleting
  -- the campaign as the sole owner) sets this flag; the delete
  -- is allowed because no campaign remains to be orphaned.
  if current_setting('app.campaign_state_change', true) = '1' then
    return OLD;
  end if;
  if OLD.role = 'owner' and not exists (
    select 1 from public.campaign_members
    where campaign_id = OLD.campaign_id
      and role = 'owner'
      and user_id <> OLD.user_id
  ) then
    raise exception 'The last owner cannot leave the campaign; transfer ownership first.';
  end if;
  return OLD;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.bring_vault_character(p_character_id uuid, p_target_campaign_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
  v_old_campaign uuid;
  v_slot text;
  v_base text;
  v_n integer := 1;
  v_is_dm boolean;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  select user_id, campaign_id into v_owner, v_old_campaign
  from public.characters where id = p_character_id
  for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_owner is distinct from auth.uid() then
    raise exception 'You can only bring in your own character.';
  end if;
  if v_old_campaign is not null then
    raise exception 'That character is already in a campaign. Use the character move instead.';
  end if;
  if not public.is_campaign_member(p_target_campaign_id) then
    raise exception 'You are not a member of that campaign.';
  end if;
  perform 1 from public.campaigns where id = p_target_campaign_id for update;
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
      where campaign_id = p_target_campaign_id and player = v_slot
    );
    v_n := v_n + 1;
    v_slot := v_base || '-' || v_n;
  end loop;
  v_is_dm := public.is_campaign_dm(p_target_campaign_id);
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_target_campaign_id,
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
$function$
;
CREATE OR REPLACE FUNCTION public.bump_character_revision()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  new.revision := coalesce(old.revision, 0) + 1;
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.can_be_dm(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select true;
$function$
;
CREATE OR REPLACE FUNCTION public.can_rate_campaign(p_campaign_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select
    auth.uid() is not null
    and exists (
      select 1 from public.campaign_players p
      where p.campaign_id = p_campaign_id and p.user_id = auth.uid()
    )
    and not exists (
      select 1 from public.campaigns c
      where c.id = p_campaign_id and c.owner_id = auth.uid()
    )
    and (
      exists (
        select 1 from public.campaigns c
        where c.id = p_campaign_id and c.completed_at is not null
      )
      or exists (
        select 1 from public.campaign_players p
        where p.campaign_id = p_campaign_id
          and p.user_id = auth.uid()
          and p.left_at is not null
      )
      or (
        exists (select 1 from public.quests q where q.campaign_id = p_campaign_id)
        and not exists (
          select 1 from public.quests q
          where q.campaign_id = p_campaign_id and q.status is distinct from 'Done'
        )
      )
    );
$function$
;
CREATE OR REPLACE FUNCTION public.can_rate_starter(p_starter_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select
    auth.uid() is not null
    and p_starter_id is not null
    and exists (
      select 1
      from public.campaign_players p
      join public.campaigns c on c.id = p.campaign_id
      where c.starter_id = p_starter_id
        and p.user_id = auth.uid()
        and (
          c.completed_at is not null
          or p.left_at is not null
          or (
            exists (select 1 from public.quests q where q.campaign_id = c.id)
            and not exists (
              select 1 from public.quests q
              where q.campaign_id = c.id and q.status is distinct from 'Done'
            )
          )
        )
    );
$function$
;
CREATE OR REPLACE FUNCTION public.can_rate_story(p_story_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select
    auth.uid() is not null
    and exists (select 1 from public.stories s where s.id = p_story_id)
    and not exists (
      select 1 from public.stories s
      where s.id = p_story_id and s.owner_id = auth.uid()
    )
    and exists (
      select 1
      from public.stories snap
      join public.campaigns c on c.id = snap.campaign_id
      join public.campaign_players p on p.campaign_id = c.id and p.user_id = auth.uid()
      where snap.source_story_id = p_story_id
        and snap.campaign_id is not null
        and not public.is_campaign_dm(snap.campaign_id)
        and (
          c.completed_at is not null
          or p.left_at is not null
          or (
            exists (select 1 from public.quests q where q.campaign_id = c.id)
            and not exists (
              select 1 from public.quests q
              where q.campaign_id = c.id and q.status <> 'Done'
            )
          )
        )
    );
$function$
;
CREATE OR REPLACE FUNCTION public.cancel_campaign_invite(p_invite_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_from uuid;
begin
  if auth.uid() is null then
    raise exception 'cancel_campaign_invite requires a signed-in user.';
  end if;
  select from_user_id into v_from
  from public.campaign_invites where id = p_invite_id for update;
  if not found then
    raise exception 'Campaign invite not found.';
  end if;
  if v_from <> auth.uid() then
    raise exception 'Only the player who sent it can cancel it.';
  end if;
  if exists (select 1 from public.campaign_invites where id = p_invite_id and status <> 'pending') then
    raise exception 'That campaign invite was already answered.';
  end if;
  -- Keep the row as 'cancelled' instead of deleting it, so a
  -- send/cancel loop still counts toward the hourly rate limit
  -- in send_campaign_invite.
  update public.campaign_invites
  set status = 'cancelled', responded_at = now()
  where id = p_invite_id;
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.cancel_friend_request(p_request_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_from uuid;
begin
  if auth.uid() is null then
    raise exception 'cancel_friend_request requires a signed-in user.';
  end if;
  select from_user_id into v_from
  from public.friend_requests where id = p_request_id for update;
  if not found then
    raise exception 'Friend request not found.';
  end if;
  if v_from <> auth.uid() then
    raise exception 'Only the player who sent it can cancel it.';
  end if;
  if exists (select 1 from public.friend_requests where id = p_request_id and status <> 'pending') then
    raise exception 'That friend request was already answered.';
  end if;
  -- Keep the row as 'cancelled' instead of deleting it, so a
  -- send/cancel loop still counts toward the hourly rate limit
  -- in send_friend_request.
  update public.friend_requests
  set status = 'cancelled', responded_at = now()
  where id = p_request_id;
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.check_achievements()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_created int;
  v_completed int;
  v_dm int;
  v_hosted int;
  v_friends int;
  v_played_friend boolean;
  v_played_full boolean;
  v_new jsonb := '[]'::jsonb;
  v_key text;
  v_count int;
  v_tier int;
  v_rk text;
  v_rt int;
begin
  if auth.uid() is null then
    raise exception 'check_achievements requires a signed-in user.';
  end if;

  select count(*) into v_created
  from public.campaigns c
  where c.owner_id = auth.uid()
    and (select count(*) from public.campaign_members cm where cm.campaign_id = c.id) >= 2;

  select count(distinct c.id) into v_completed
  from public.campaigns c
  where c.completed_at is not null
    and (select count(*) from public.campaign_members cm where cm.campaign_id = c.id) >= 2
    and (exists (select 1 from public.campaign_members cm where cm.campaign_id = c.id and cm.user_id = auth.uid())
      or exists (select 1 from public.campaign_players cp where cp.campaign_id = c.id and cp.user_id = auth.uid()));

  select count(distinct c.id) into v_dm
  from public.campaigns c
  where c.completed_at is not null
    and (c.owner_id = auth.uid()
     or exists (select 1 from public.party_members pm
                where pm.party_id = c.party_id and pm.user_id = auth.uid() and pm.role = 'dm'))
    and (select count(*) from public.campaign_members cm where cm.campaign_id = c.id) >= 2;

  select count(distinct c.id) into v_hosted
  from public.campaigns c
  where c.completed_at is not null
    and (c.owner_id = auth.uid()
     or exists (select 1 from public.party_members pm
                where pm.party_id = c.party_id and pm.user_id = auth.uid() and pm.role = 'dm'));

  select count(*) into v_friends
  from public.friendships where user_id = auth.uid();

  select exists (
    select 1 from public.campaign_members cm
    join public.campaign_members other
      on other.campaign_id = cm.campaign_id and other.user_id <> auth.uid()
    join public.friendships f
      on f.user_id = auth.uid() and f.friend_id = other.user_id
    where cm.user_id = auth.uid()
  ) into v_played_friend;

  select exists (
    select 1 from public.campaign_members cm
    where cm.user_id = auth.uid()
      and (select count(*) from public.campaign_members m where m.campaign_id = cm.campaign_id) >= 3
      and not exists (
        select 1 from public.campaign_members other
        where other.campaign_id = cm.campaign_id and other.user_id <> auth.uid()
          and not exists (select 1 from public.friendships f where f.user_id = auth.uid() and f.friend_id = other.user_id)
      )
  ) into v_played_full;

  -- Tiered keys: 1, then every 5 up to 100.
  for v_key, v_count in
    select * from (values
      ('campaign_created', v_created),
      ('campaign_completed', v_completed),
      ('campaign_dm', v_dm),
      ('campaign_hosted', v_hosted),
      ('friends', v_friends)) as t(k, c)
  loop
    for v_tier in select unnest(array[1,5,10,15,20,25,30,35,40,45,50,55,60,65,70,75,80,85,90,95,100]) loop
      if v_count >= v_tier then
        insert into public.user_achievements (user_id, key, tier)
        values (auth.uid(), v_key, v_tier)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;
    end loop;
  end loop;

  -- Single-tier keys.
  if v_played_friend then
    insert into public.user_achievements (user_id, key, tier)
    values (auth.uid(), 'played_with_friend', 1)
    on conflict do nothing
    returning key, tier into v_rk, v_rt;
    if found then
      v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
    end if;
  end if;
  if v_played_full then
    insert into public.user_achievements (user_id, key, tier)
    values (auth.uid(), 'played_full_party_friends', 1)
    on conflict do nothing
    returning key, tier into v_rk, v_rt;
    if found then
      v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
    end if;
  end if;

  return v_new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.copy_shared_story(p_shared_story_id uuid, p_campaign_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_new_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Sign in to start a campaign from a shared story.';
  end if;
  if p_campaign_id is null or not public.is_campaign_owner(p_campaign_id) then
    raise exception 'You can only start a campaign you own.';
  end if;
  insert into public.stories (
    owner_id, source_story_id, campaign_id,
    title, premise, blurb, level_min, level_max, party_size, start_level,
    setting, tone, length, hook, hook_alt, players_know, dm_background,
    villain_name, villain_goal, villain_plan, villain_motive,
    stakes, failure_condition, climax, rewards, progression, structure, status,
    fields, visibility, checklist
  )
  select
    auth.uid(), s.id, p_campaign_id,
    s.title, s.premise, s.blurb, s.level_min, s.level_max, s.party_size, s.start_level,
    s.setting, s.tone, s.length, s.hook, s.hook_alt, s.players_know, s.dm_background,
    s.villain_name, s.villain_goal, s.villain_plan, s.villain_motive,
    s.stakes, s.failure_condition, s.climax, s.rewards, s.progression, s.structure, s.status,
    s.fields, s.visibility, s.checklist
  from public.stories s
  where s.id = p_shared_story_id and s.shared = true
  returning id into v_new_id;
  if v_new_id is null then
    raise exception 'This story is no longer shared on the Mission Board.';
  end if;
  return v_new_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.create_party(p_name text, p_code text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
  v_code text;
begin
  if auth.uid() is null then
    raise exception 'create_party requires a signed-in user.';
  end if;
  if p_name is null or btrim(p_name) = '' then
    raise exception 'Give the party a name.';
  end if;
  v_code := nullif(btrim(coalesce(p_code, '')), '');
  if v_code is null then
    v_code := 'party-' || lower(substr(md5(gen_random_uuid()::text), 1, 6));
  end if;
  insert into public.parties (name, join_code, created_by)
  values (btrim(p_name), v_code, auth.uid())
  returning id into v_id;
  insert into public.party_members (party_id, user_id, role)
  values (v_id, auth.uid(), 'dm');
  return v_id;
end;
$function$
;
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
  -- provided" (old clients that omit it get no protection during
  -- the transition). An explicit NULL means "expected no active
  -- room", and the check runs for it: a stale request that
  -- expected no room but finds one is rejected, instead of
  -- silently replacing the newer active room. The app passes
  -- p_expected_active_id explicitly at all four start call sites.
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
  -- Q4 companion carry (see the header of this function): copy the
  -- old room's active companions into the new room. Player
  -- characters are NOT copied here; each player brings their own
  -- character in through the app's carry-or-new prompt, as before.
  if v_old_campaign is not null then
    insert into public.characters (
      campaign_id, player, name, race, class, background, skills,
      level, hp, max_hp, ac, str, dex, con, int, wis, cha,
      gold, inventory, notes, image_url, attacks, spells, features,
      personality_traits, ideals, bonds, flaws, xp, alignment,
      temp_hp, hit_dice_used, death_save_successes, death_save_failures,
      dismissed, join_mode, user_id, status, slots_used, revision, spellbook,
      updated_at
    )
    select
      v_new_id, player, name, race, class, background, skills,
      level, hp, max_hp, ac, str, dex, con, int, wis, cha,
      gold, inventory, notes, image_url, attacks, spells, features,
      personality_traits, ideals, bonds, flaws, xp, alignment,
      temp_hp, hit_dice_used, death_save_successes, death_save_failures,
      false, join_mode, user_id, status, slots_used, revision, spellbook,
      now()
    from public.characters
    where campaign_id = v_old_campaign
      and left(player, 4) = 'npc_'
      and coalesce(dismissed, false) = false;
  end if;
  update public.parties set active_campaign_id = v_new_id where id = p_party_id;
  perform set_config('app.campaign_state_change', '', true);
  return v_new_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.equip_spell(p_character_id uuid, p_spell text, p_equip boolean, p_new_spells text, p_expected_revision integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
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

  select id, campaign_id, user_id, spells, spellbook, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  v_campaign := v_char.campaign_id;
  if v_campaign is null then
    raise exception 'character is not on a campaign';
  end if;

  -- Owner-or-DM, like item Use. Fail closed: a NULL anywhere is
  -- not TRUE, so the request is denied.
  v_member := public.is_campaign_member(v_campaign);
  v_dm := public.is_campaign_dm(v_campaign) or public.is_admin();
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
    (campaign_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, p_character_id, 'spell', v_detail, null, 'app',
      jsonb_build_object('spell', p_spell, 'spells_from', v_char.spells, 'spells_to', v_new_spells, 'revision', v_new_rev)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev);
end;
$function$
;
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
        and campaign_id = p_campaign_id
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
$function$
;
CREATE OR REPLACE FUNCTION public.force_character_pending()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    return NEW;
  end if;
  if NEW.campaign_id is null then
    return NEW;
  end if;
  if public.is_campaign_dm(NEW.campaign_id) or public.is_admin() then
    return NEW;
  end if;
  NEW.status := 'pending';
  return NEW;
end;
$function$
;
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
      select jsonb_agg(jsonb_build_object('id', ch.id, 'name', ch.name, 'race', ch.race, 'class', ch.class, 'level', ch.level, 'campaign_id', ch.campaign_id, 'campaign_name', c.name) order by ch.level desc nulls last, ch.name)
      from public.characters ch
      left join public.campaigns c on c.id = ch.campaign_id
      where ch.user_id = p_user_id
        and (v_is_owner or ch.status = 'approved')
        and (v_is_owner or (ch.campaign_id is not null and c.is_public is true))
    ), '[]'::jsonb),
    'highest_level', case when v_is_owner then
      (select max(level) from public.characters where user_id = p_user_id and status = 'approved' and (campaign_id is not null or coalesce(xp, 0) > 0))
    else
      (select max(ch.level) from public.characters ch join public.campaigns c on c.id = ch.campaign_id where ch.user_id = p_user_id and c.is_public is true and ch.status = 'approved' and coalesce(ch.xp, 0) > 0 and (select count(*) from public.campaign_members cm where cm.campaign_id = c.id) >= 2)
    end,
    'achievements', coalesce((
      select jsonb_agg(jsonb_build_object('key', a.key, 'tier', a.tier, 'earned_at', a.earned_at) order by a.earned_at)
      from public.user_achievements a where a.user_id = p_user_id
    ), '[]'::jsonb)
  ) into v_out
  from public.profiles p where p.user_id = p_user_id;
  return v_out;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.admins where user_id = auth.uid()
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_campaign_dm(p_campaign uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.campaign_members
    where campaign_id = p_campaign
      and user_id = auth.uid()
      and role in ('owner', 'dm')
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_campaign_member(p_campaign uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.campaign_members
    where campaign_id = p_campaign and user_id = auth.uid()
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_campaign_owner(p_campaign uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.campaign_members
    where campaign_id = p_campaign
      and user_id = auth.uid()
      and role = 'owner'
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_gamer_tag_taken(p_display_name text)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.profiles
    where display_name is not null
      and lower(btrim(display_name)) = lower(btrim(p_display_name))
      and (auth.uid() is null or user_id <> auth.uid())
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_my_story(p_story uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.stories
    where id = p_story
      and owner_id = auth.uid()
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_party_dm(p_party uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.party_members
    where party_id = p_party
      and user_id = auth.uid()
      and role = 'dm'
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_party_member(p_party uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.party_members
    where party_id = p_party and user_id = auth.uid()
  );
$function$
;
CREATE OR REPLACE FUNCTION public.join_campaign(p_campaign_id uuid, p_code text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_is_public boolean;
  v_code text;
  v_completed timestamptz;
  v_party uuid;
  v_party_active uuid;
  v_party_locked uuid;
  v_allowed boolean;
  v_inserted uuid;
begin
  if auth.uid() is null then
    raise exception 'join_campaign requires a signed-in user.';
  end if;
  -- Lock order is party, then campaign: the same order
  -- create_party_campaign and transfer_party_dm use, so a join
  -- racing a leave or a start cannot deadlock. Read the party id
  -- without a lock, lock that party row, then lock the campaign
  -- row and re-read its fields from the locked row. A campaign's
  -- party never changes after creation, so the re-read matches
  -- the party locked above; if it ever did not, the call fails
  -- cleanly instead of touching a party it has not locked.
  select party_id into v_party
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    select active_campaign_id into v_party_active
    from public.parties where id = v_party for update;
  end if;
  select is_public, join_code, completed_at, party_id
    into v_is_public, v_code, v_completed, v_party_locked
    from public.campaigns where id = p_campaign_id for update;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party_locked is distinct from v_party then
    raise exception 'The campaign changed. Try joining again.';
  end if;
  if v_completed is not null then
    raise exception 'This campaign is finished.';
  end if;
  if exists (
    select 1 from public.campaign_members
    where campaign_id = p_campaign_id and user_id = auth.uid()
  ) then
    raise exception 'Already a member of this campaign.';
  end if;
  if v_is_public then
    v_allowed := true;
  else
    v_allowed := v_code is not null
      and p_code is not null
      and btrim(p_code) = btrim(v_code);
  end if;
  if not v_allowed then
    raise exception 'Wrong join code.';
  end if;
  insert into public.campaign_members (campaign_id, user_id, role)
  values (p_campaign_id, auth.uid(), 'player')
  on conflict (campaign_id, user_id) do nothing
  returning campaign_id into v_inserted;
  if v_inserted is null then
    raise exception 'Already a member of this campaign.';
  end if;
  -- Q5: this campaign is the party's current room, so the joiner
  -- joins the group too. The party row is already locked above,
  -- so v_party_active (read from the locked row) cannot have
  -- changed between that read and the roster insert. A saved room
  -- or a standalone room inserts nothing. on conflict covers
  -- someone already on the roster (in the party but not yet in
  -- the room).
  if v_party is not null then
    if v_party_active = p_campaign_id then
      insert into public.party_members (party_id, user_id, role)
      values (v_party, auth.uid(), 'player')
      on conflict (party_id, user_id) do nothing;
    end if;
  end if;
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.join_party(p_party_id uuid, p_code text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_name text;
  v_is_public boolean;
  v_code text;
  v_allowed boolean;
  v_active_campaign uuid;
  v_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'join_party requires a signed-in user.';
  end if;
  -- Lock the party row first, so active_campaign_id cannot change
  -- under us and a join racing a leave or a start serializes here.
  select name, is_public, join_code, active_campaign_id
    into v_name, v_is_public, v_code, v_active_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  if exists (
    select 1 from public.party_members
    where party_id = p_party_id and user_id = auth.uid()
  ) then
    raise exception 'Already a member of this party.';
  end if;
  if v_is_public then
    v_allowed := true;
  else
    v_allowed := v_code is not null
      and p_code is not null
      and btrim(p_code) = btrim(v_code);
  end if;
  if not v_allowed then
    raise exception 'Wrong join code.';
  end if;
  insert into public.party_members (party_id, user_id, role)
  values (p_party_id, auth.uid(), 'player')
  on conflict (party_id, user_id) do nothing;
  -- Current room only. A party with no current room adds the joiner
  -- to the party only; saved rooms are never joined.
  if v_active_campaign is not null then
    select completed_at into v_completed
    from public.campaigns where id = v_active_campaign for update;
    if found and v_completed is null then
      insert into public.campaign_members (campaign_id, user_id, role)
      values (v_active_campaign, auth.uid(), 'player')
      on conflict (campaign_id, user_id) do nothing;
    end if;
  end if;
  return v_name;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.kick_character(p_character_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign uuid;
  v_is_owner boolean;
  v_char_name text;
  v_char_player text;
  v_char_norm text;
  v_char_first text;
  v_cur_cb uuid;
  v_cur_init integer;
  v_cur_created timestamp with time zone;
  v_cb_hp integer;
  v_next_cb uuid;
  v_cb_ids uuid[];
  v_cb record;
begin
  if auth.uid() is null then
    raise exception 'kick_character requires a signed-in user.';
  end if;
  select campaign_id, name, player into v_campaign, v_char_name, v_char_player
  from public.characters where id = p_character_id for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_campaign is null then
    raise exception 'That character is already in the vault.';
  end if;
  -- Only the campaign owner can kick a character out.
  select exists (
    select 1 from public.campaign_members
    where campaign_id = v_campaign and user_id = auth.uid() and role = 'owner'
  ) or exists (
    select 1 from public.campaigns
    where id = v_campaign and owner_id = auth.uid()
  ) into v_is_owner;
  if not v_is_owner then
    raise exception 'Only the campaign owner can kick a character out.';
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
            where o.campaign_id = v_campaign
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
  set campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  return true;
end;
$function$
;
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
      -- Sole member and owner: vault EVERY character in the
      -- campaign, then delete it. Characters are moved first
      -- because their foreign key cascades on campaign delete,
      -- which would delete them instead of vaulting them. The
      -- campaign-state-change flag lets the delete pass
      -- block_last_owner_leave (no campaign remains to orphan).
      -- The party's active_campaign_id nulls itself through its
      -- foreign key (on delete set null) when the room goes.
      -- Combat cleanup first, for every character in the room:
      -- write back each one's combat HP and clear its combatant
      -- rows, the same as kick_character does for one character.
      -- The room is about to be deleted (its combatant rows
      -- cascade away), but the HP write-back still matters: the
      -- characters keep their combat HP in the vault.
      for v_char_id in
        select id from public.characters where campaign_id = p_campaign_id
      loop
        perform public.vault_character_combat(v_char_id, p_campaign_id);
      end loop;
      perform set_config('app.character_move', '1', true);
      update public.characters
      set campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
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
    -- Regular leave (and the owner-after-handoff path): the
    -- character goes to the vault as a clean vault character.
    -- Scoped to THIS campaign only; no other room is touched.
    -- Combat cleanup first, for each of the leaver's characters
    -- in this room: HP write-back and combatant removal, the same
    -- as kick_character, so no stale combatant remains in a room
    -- that stays and no tracker HP is lost.
    for v_char_id in
      select id from public.characters
      where user_id = auth.uid() and campaign_id = p_campaign_id
    loop
      perform public.vault_character_combat(v_char_id, p_campaign_id);
    end loop;
    perform set_config('app.character_move', '1', true);
    update public.characters
    set campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
    where user_id = auth.uid() and campaign_id = p_campaign_id;
    perform set_config('app.character_move', '', true);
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
      perform set_config('app.campaign_state_change', '1', true);
      delete from public.parties where id = v_party;
      perform set_config('app.campaign_state_change', '', true);
    end if;
  end if;
  return true;
end;
$function$
;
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
    where user_id = auth.uid() and campaign_id = v_current
  loop
    perform public.vault_character_combat(v_char_id, v_current);
  end loop;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = null,
      status = 'approved',
      join_mode = null,
      updated_at = now()
  where user_id = auth.uid()
    and campaign_id = v_current;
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
$function$
;
CREATE OR REPLACE FUNCTION public.list_shared_stories()
 RETURNS TABLE(id uuid, author_name text, title text, blurb text, level_min integer, level_max integer, party_size integer, start_level integer, setting text, tone text, length text, hook text, hook_alt text, players_know text, structure text, cover_image text, checklist jsonb, fields jsonb, players bigint, rating_avg numeric, rating_count bigint, my_rating integer, shared_at timestamp with time zone, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select
    s.id, coalesce(nullif(pr.display_name, ''), 'Host'), s.title,
    case when coalesce(s.visibility ->> 'blurb', 'player') = 'player' then s.blurb end,
    s.level_min, s.level_max, s.party_size, s.start_level,
    case when s.visibility ->> 'setting' = 'player' then s.setting end,
    case when s.visibility ->> 'tone' = 'player' then s.tone end,
    case when s.visibility ->> 'length' = 'player' then s.length end,
    case when coalesce(s.visibility ->> 'hook', 'player') = 'player' then s.hook end,
    case when coalesce(s.visibility ->> 'hook_alt', 'player') = 'player' then s.hook_alt end,
    case when coalesce(s.visibility ->> 'players_know', 'player') = 'player' then s.players_know end,
    case when s.visibility ->> 'structure' = 'player' then s.structure end,
    -- The stored cover is an object path, never a URL. The
    -- helper builds the public URL only for a path the story
    -- owner actually owns; anything else returns null.
    public.story_image_public_url(s.owner_id, s.fields ->> 'cover_image'),
    coalesce(s.checklist, '{}'::jsonb),
    jsonb_build_object(
      'locations', case when jsonb_typeof(s.fields -> 'locations') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'name', v ->> 'name',
          'readaloud', v ->> 'readaloud',
          'map_id', v ->> 'map_id',
          'map_section', v ->> 'map_section'
        ))
        from jsonb_array_elements(s.fields -> 'locations') as loc(v)
        where jsonb_typeof(v) = 'object' and coalesce(lower(v ->> 'hidden'), 'false') = 'false'
      ), '[]'::jsonb) else '[]'::jsonb end,
      'npcs', case when jsonb_typeof(s.fields -> 'npcs') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'name', v ->> 'name',
          'role', v ->> 'role',
          -- The portrait is validated the same way as the cover,
          -- through the same helper, so the two cannot drift.
          'portrait', public.story_image_public_url(s.owner_id, v ->> 'portrait')
        ))
        from jsonb_array_elements(s.fields -> 'npcs') as npc(v)
        where jsonb_typeof(v) = 'object' and coalesce(lower(v ->> 'hidden'), 'false') = 'false'
      ), '[]'::jsonb) else '[]'::jsonb end,
      'quests', case when jsonb_typeof(s.fields -> 'quests') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'giver', v ->> 'giver',
          'goal', v ->> 'goal',
          'reward', v ->> 'reward'
        ))
        from jsonb_array_elements(s.fields -> 'quests') as q(v)
        where jsonb_typeof(v) = 'object' and coalesce(lower(v ->> 'hidden'), 'false') = 'false'
      ), '[]'::jsonb) else '[]'::jsonb end
    ),
    (
      select count(distinct p.user_id)
      from public.campaign_players p
      where p.campaign_id in (
        select snap.campaign_id from public.stories snap
        where snap.source_story_id = s.id and snap.campaign_id is not null
      )
    ),
    (select round(avg(r.rating), 2) from public.story_ratings r where r.story_id = s.id),
    (select count(*) from public.story_ratings r where r.story_id = s.id),
    (select r.rating from public.story_ratings r where r.story_id = s.id and r.user_id = auth.uid()),
    s.shared_at, s.created_at
  from public.stories s
  left join public.profiles pr on pr.user_id = s.owner_id
  where s.shared = true
  order by s.shared_at desc nulls last, s.created_at desc;
$function$
;
CREATE OR REPLACE FUNCTION public.log_cantrip_cast(p_character_id uuid, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_change_id uuid;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  select id, campaign_id, user_id, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  v_campaign := v_char.campaign_id;
  if v_campaign is null then
    raise exception 'character is not on a campaign';
  end if;

  v_member := public.is_campaign_member(v_campaign);
  v_dm := public.is_campaign_dm(v_campaign) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  insert into public.character_changes
    (campaign_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, p_character_id, 'cantrip',
      'Cast ' || p_spell || ' (cantrip)',
      0, 'cast',
      jsonb_build_object('spell', p_spell, 'revision', v_char.revision)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_char.revision);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.log_ritual_cast(p_character_id uuid, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_change_id uuid;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  select id, campaign_id, user_id, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  v_campaign := v_char.campaign_id;
  if v_campaign is null then
    raise exception 'character is not on a campaign';
  end if;

  v_member := public.is_campaign_member(v_campaign);
  v_dm := public.is_campaign_dm(v_campaign) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  insert into public.character_changes
    (campaign_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, p_character_id, 'ritual',
      'Cast ' || p_spell || ' as a ritual',
      0, 'cast',
      jsonb_build_object('spell', p_spell, 'revision', v_char.revision)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_char.revision);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.maybe_auto_complete_campaign()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign uuid;
  v_prev text;
begin
  -- Only a quest becoming Done can complete a campaign.
  if tg_op = 'INSERT' then
    if new.status is distinct from 'Done' then
      return new;
    end if;
    v_campaign := new.campaign_id;
  elsif tg_op = 'UPDATE' then
    if new.status is not distinct from old.status then
      return new;
    end if;
    if new.status is distinct from 'Done' then
      return new;
    end if;
    v_campaign := new.campaign_id;
  else
    return coalesce(new, old);
  end if;
  if v_campaign is null then
    return coalesce(new, old);
  end if;
  -- Lock the campaign row first so two quests marked Done in
  -- separate transactions cannot both miss the completion.
  perform 1 from public.campaigns where id = v_campaign for update;
  -- Save the caller's flag and restore it, so a surrounding
  -- function (leave_campaign deleting a campaign, which cascades
  -- to quests) is not broken by this trigger clearing the flag.
  v_prev := current_setting('app.campaign_state_change', true);
  perform set_config('app.campaign_state_change', '1', true);
  update public.campaigns c
  set completed_at = now()
  where c.id = v_campaign
    and c.completed_at is null
    and exists (select 1 from public.quests q where q.campaign_id = c.id)
    and not exists (select 1 from public.quests q where q.campaign_id = c.id and q.status is distinct from 'Done');
  perform set_config('app.campaign_state_change', coalesce(v_prev, ''), true);
  return coalesce(new, old);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.move_character(p_character_id uuid, p_target_campaign_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
  v_old_campaign uuid;
  v_target_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  select user_id, campaign_id into v_owner, v_old_campaign
  from public.characters where id = p_character_id
  for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_owner is distinct from auth.uid() then
    raise exception 'You can only move your own character.';
  end if;
  if v_old_campaign = p_target_campaign_id then
    raise exception 'Your character is already in that campaign.';
  end if;
  select completed_at into v_target_completed
  from public.campaigns where id = p_target_campaign_id;
  if not found then
    raise exception 'That campaign does not exist.';
  end if;
  if v_target_completed is not null then
    raise exception 'That campaign is finished.';
  end if;
  if public.is_campaign_owner(v_old_campaign) then
    raise exception 'You own this campaign, so you cannot abandon it. Transfer ownership or delete the campaign first.';
  end if;
  if not public.is_campaign_member(p_target_campaign_id) then
    raise exception 'You are not a member of that campaign.';
  end if;
  if exists (select 1 from public.quests where campaign_id = p_target_campaign_id and status = 'Active') then
    raise exception 'That campaign is in the middle of a mission. You can move once they are between missions.';
  end if;
  if exists (select 1 from public.quests where campaign_id = v_old_campaign and status = 'Active') then
    raise exception 'Your current campaign is in the middle of a mission. You can move once they are between missions.';
  end if;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_target_campaign_id,
      join_mode = 'pending',
      status = 'pending',
      updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  if not exists (
    select 1 from public.characters
    where user_id = auth.uid()
      and campaign_id = v_old_campaign
      and id <> p_character_id
  ) then
    if not exists (
      select 1 from public.campaigns c
      where c.id = v_old_campaign
        and c.party_id is not null
        and public.is_party_member(c.party_id)
    ) then
      delete from public.campaign_members
      where campaign_id = v_old_campaign and user_id = auth.uid();
      update public.campaign_players set left_at = now()
      where campaign_id = v_old_campaign and user_id = auth.uid();
    end if;
  end if;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.rate_campaign(p_campaign_id uuid, p_rating integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'Sign in to rate.';
  end if;
  if p_rating is null or p_rating < 1 or p_rating > 5 then
    raise exception 'Rating must be between 1 and 5' using errcode = '22023';
  end if;
  if not public.can_rate_campaign(p_campaign_id) then
    raise exception 'You cannot rate this campaign' using errcode = '42501';
  end if;
  insert into public.campaign_ratings (campaign_id, user_id, rating)
  values (p_campaign_id, auth.uid(), p_rating)
  on conflict (campaign_id, user_id)
  do update set rating = excluded.rating, updated_at = now();
end;
$function$
;
CREATE OR REPLACE FUNCTION public.rate_starter(p_starter_id text, p_rating integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'Sign in to rate.';
  end if;
  if p_rating is null or p_rating < 1 or p_rating > 5 then
    raise exception 'Rating must be between 1 and 5' using errcode = '22023';
  end if;
  if not public.can_rate_starter(p_starter_id) then
    raise exception 'You cannot rate this starter' using errcode = '42501';
  end if;
  insert into public.starter_ratings (starter_id, user_id, rating)
  values (p_starter_id, auth.uid(), p_rating)
  on conflict (starter_id, user_id)
  do update set rating = excluded.rating, updated_at = now();
end;
$function$
;
CREATE OR REPLACE FUNCTION public.rate_story(p_story_id uuid, p_rating integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'Sign in to rate.';
  end if;
  if p_rating is null or p_rating < 1 or p_rating > 5 then
    raise exception 'Rating must be between 1 and 5' using errcode = '22023';
  end if;
  if not public.can_rate_story(p_story_id) then
    raise exception 'You cannot rate this story' using errcode = '42501';
  end if;
  insert into public.story_ratings (story_id, user_id, rating)
  values (p_story_id, auth.uid(), p_rating)
  on conflict (story_id, user_id)
  do update set rating = excluded.rating, updated_at = now();
end;
$function$
;
CREATE OR REPLACE FUNCTION public.reflash_dm_turn(p_campaign_id uuid, p_combatant_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_combatant record;
  v_event_id uuid;
begin
  if auth.uid() is null
     or public.is_campaign_dm(p_campaign_id) is not true then
    raise exception 'not a DM of this campaign';
  end if;
  select * into v_combatant
    from public.combatants
    where id = p_combatant_id
      and campaign_id = p_campaign_id;
  if not found then
    raise exception 'combatant not found in this campaign';
  end if;
  insert into public.dm_events
    (campaign_id, kind, text, effect, target_combatant, target_character, animation_id, created_by)
  values
    (p_campaign_id, 'turn', 'Your turn!', 'turn', p_combatant_id, null, null, auth.uid())
  returning id into v_event_id;
  return v_event_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.remove_friend(p_friend_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'remove_friend requires a signed-in user.';
  end if;
  delete from public.friendships
  where (user_id = auth.uid() and friend_id = p_friend_id)
     or (user_id = p_friend_id and friend_id = auth.uid());
  return true;
end;
$function$
;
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
    where user_id = p_user_id and campaign_id = v_current
  loop
    perform public.vault_character_combat(v_char_id, v_current);
  end loop;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
  where user_id = p_user_id
    and campaign_id = v_current;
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
$function$
;
CREATE OR REPLACE FUNCTION public.respond_campaign_invite(p_invite_id uuid, p_accept boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign uuid;
  v_to uuid;
  v_from uuid;
  v_created timestamptz;
  v_party uuid;
  v_party_first uuid;
  v_owner uuid;
  v_completed timestamptz;
  v_active uuid;
begin
  if auth.uid() is null then
    raise exception 'respond_campaign_invite requires a signed-in user.';
  end if;
  select campaign_id, to_user_id, from_user_id, created_at into v_campaign, v_to, v_from, v_created
  from public.campaign_invites where id = p_invite_id for update;
  if not found then
    raise exception 'Campaign invite not found.';
  end if;
  if v_to <> auth.uid() then
    raise exception 'Only the player it was sent to can answer it.';
  end if;
  if exists (select 1 from public.campaign_invites where id = p_invite_id and status <> 'pending') then
    raise exception 'That campaign invite was already answered.';
  end if;
  if p_accept then
    -- Re-check everything at accept time. The invite may be old,
    -- the DM role may have moved, or the room may have finished
    -- or changed since it was sent. Any failure raises here, so
    -- nothing is inserted.
    if v_created < now() - interval '14 days' then
      raise exception 'That invite has expired. Ask the host to send a fresh one.';
    end if;
    -- Lock order is party first, then campaign, the same order
    -- join_party uses. Locking the campaign first and the party
    -- after would deadlock against it. Read the party id first
    -- (plain read, just to know which party to lock).
    select party_id into v_party
    from public.campaigns where id = v_campaign;
    if not found then
      raise exception 'Campaign not found.';
    end if;
    -- Remember which party was locked, so the re-read below can
    -- tell whether the campaign moved to a different party.
    v_party_first := v_party;
    if v_party is not null then
      select active_campaign_id into v_active
      from public.parties where id = v_party for update;
      if not found then
        raise exception 'Party not found.';
      end if;
    end if;
    -- Now lock the campaign row and re-read the room state from
    -- it. The party id is overwritten with the re-read value for
    -- the inserts below.
    select owner_id, party_id, completed_at into v_owner, v_party, v_completed
    from public.campaigns where id = v_campaign for update;
    if not found then
      raise exception 'Campaign not found.';
    end if;
    -- If the campaign moved to a different party between the two
    -- reads, the active room was read from the old party and is
    -- meaningless. Fail safe and make the caller try again.
    if v_party is distinct from v_party_first then
      raise exception 'The campaign changed. Try again.';
    end if;
    -- The inviter must still have host rights. is_campaign_dm and
    -- is_party_dm check the caller, so the same rule is written
    -- out here for the inviter (v_from): the campaign owner, a
    -- campaign owner/dm role, or the party DM.
    if not (v_owner = v_from
         or exists (select 1 from public.campaign_members
                    where campaign_id = v_campaign and user_id = v_from and role in ('owner', 'dm'))
         or (v_party is not null and exists (select 1 from public.party_members
                    where party_id = v_party and user_id = v_from and role = 'dm'))) then
      raise exception 'The host no longer runs this campaign. Ask them to send a fresh invite.';
    end if;
    if v_completed is not null then
      raise exception 'That campaign is finished.';
    end if;
    -- The room must still be the one the party is playing. The
    -- active room was read from the locked party row above, so it
    -- cannot have moved between the check and the inserts.
    if v_party is not null then
      if v_active is distinct from v_campaign then
        raise exception 'That campaign is no longer the one the party is playing.';
      end if;
    end if;
    -- They go right into the campaign AND the party (both). The
    -- character they bring still needs DM approval through the
    -- existing pending flow; nothing here touches characters.
    insert into public.campaign_members (campaign_id, user_id, role)
    values (v_campaign, auth.uid(), 'player')
    on conflict (campaign_id, user_id) do nothing;
    if v_party is not null then
      insert into public.party_members (party_id, user_id, role)
      values (v_party, auth.uid(), 'player')
      on conflict (party_id, user_id) do nothing;
    end if;
    update public.campaign_invites
    set status = 'accepted', responded_at = now()
    where id = p_invite_id;
  else
    update public.campaign_invites
    set status = 'declined', responded_at = now()
    where id = p_invite_id;
  end if;
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.respond_friend_request(p_request_id uuid, p_accept boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_from uuid;
  v_to uuid;
begin
  if auth.uid() is null then
    raise exception 'respond_friend_request requires a signed-in user.';
  end if;
  select from_user_id, to_user_id into v_from, v_to
  from public.friend_requests where id = p_request_id for update;
  if not found then
    raise exception 'Friend request not found.';
  end if;
  if v_to <> auth.uid() then
    raise exception 'Only the player it was sent to can answer it.';
  end if;
  if exists (select 1 from public.friend_requests where id = p_request_id and status <> 'pending') then
    raise exception 'That friend request was already answered.';
  end if;
  if p_accept then
    insert into public.friendships (user_id, friend_id)
    values (v_from, v_to), (v_to, v_from)
    on conflict do nothing;
    update public.friend_requests
    set status = 'accepted', responded_at = now()
    where id = p_request_id;
  else
    update public.friend_requests
    set status = 'declined', responded_at = now()
    where id = p_request_id;
  end if;
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.search_profiles_by_tag(p_query text)
 RETURNS TABLE(user_id uuid, display_name text, bio text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_pattern text;
begin
  if auth.uid() is null then
    raise exception 'search_profiles_by_tag requires a signed-in user.';
  end if;
  -- Minimum length is defense in depth (the app already enforces
  -- it): a one-letter probe is a cheap way to list names, ten at
  -- a time. Short queries simply return nothing.
  if length(btrim(coalesce(p_query, ''))) < 2 then
    return;
  end if;
  -- Escape the backslash FIRST, then % and _, with single
  -- backslashes (standard_conforming_strings is on, so '\' is one
  -- backslash and '\\' is two). With ESCAPE '\', \\ is a literal
  -- backslash, \% a literal %, \_ a literal _.
  v_pattern := '%' || replace(replace(replace(coalesce(p_query,''), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  return query
  select p.user_id, p.display_name, p.bio
  from public.profiles p
  where p.display_name ilike v_pattern escape '\'
  order by p.display_name
  limit 10;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.send_campaign_invite(p_campaign_id uuid, p_to_user_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
  v_owner uuid;
  v_party uuid;
  v_name text;
  v_completed timestamptz;
  v_active uuid;
begin
  if auth.uid() is null then
    raise exception 'send_campaign_invite requires a signed-in user.';
  end if;
  select owner_id, party_id, name, completed_at into v_owner, v_party, v_name, v_completed
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_completed is not null then
    raise exception 'That campaign is finished.';
  end if;
  -- Only the host/DM invites for now: the campaign owner, a
  -- campaign owner/dm role, or the party DM. Players inviting
  -- people to a campaign someone else hosts is a later feature.
  if not (v_owner = auth.uid()
       or public.is_campaign_dm(p_campaign_id)
       or (v_party is not null and public.is_party_dm(v_party))) then
    raise exception 'Only the host of the campaign can invite players to it.';
  end if;
  -- A party is the group in one room. An invite must be to the
  -- room the party is currently playing, never to a saved room,
  -- or the invitee would be in the party but not in its room.
  if v_party is not null then
    select active_campaign_id into v_active
    from public.parties where id = v_party;
    if not found or v_active is distinct from p_campaign_id then
      raise exception 'You can only invite players to the campaign the party is currently playing.';
    end if;
  end if;
  if p_to_user_id = auth.uid() then
    raise exception 'You cannot invite yourself.';
  end if;
  if not exists (select 1 from public.profiles where user_id = p_to_user_id) then
    raise exception 'That player does not exist.';
  end if;
  -- Invites are friends-only: only someone you are already
  -- friends with can be invited to your campaign.
  if not exists (select 1 from public.friendships where user_id = auth.uid() and friend_id = p_to_user_id) then
    raise exception 'You can only invite friends to your campaign.';
  end if;
  if exists (select 1 from public.campaign_members where campaign_id = p_campaign_id and user_id = p_to_user_id) then
    raise exception 'That player is already in the campaign.';
  end if;
  if exists (select 1 from public.campaign_invites
             where campaign_id = p_campaign_id and to_user_id = p_to_user_id and status = 'pending') then
    raise exception 'That player already has a pending invite to this campaign.';
  end if;
  -- A declined invite cools down for 7 days, same as a friend
  -- request, so a decline cannot be followed by an immediate
  -- repeat invite.
  if exists (select 1 from public.campaign_invites
             where campaign_id = p_campaign_id and from_user_id = auth.uid() and to_user_id = p_to_user_id
               and status = 'declined' and responded_at > now() - interval '7 days') then
    raise exception 'Wait a little before sending another invite.';
  end if;
  -- Rate limit: count every invite the caller sent in the last
  -- hour, whatever its status, so a send/cancel loop cannot spam
  -- notifications. Cancelled invites are kept as rows.
  if (select count(*) from public.campaign_invites
      where from_user_id = auth.uid()
        and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'You are sending too many invites. Wait a little before sending another.';
  end if;
  -- The campaign name is copied onto the invite, because the
  -- invitee cannot read a private campaign they are not in yet,
  -- and the notification still has to say which campaign it is.
  insert into public.campaign_invites (campaign_id, campaign_name, from_user_id, to_user_id)
  values (p_campaign_id, v_name, auth.uid(), p_to_user_id)
  returning id into v_id;
  return v_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.send_friend_request(p_to_user_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'send_friend_request requires a signed-in user.';
  end if;
  if p_to_user_id = auth.uid() then
    raise exception 'You cannot friend yourself.';
  end if;
  if not exists (select 1 from public.profiles where user_id = p_to_user_id) then
    raise exception 'That player does not exist.';
  end if;
  if exists (select 1 from public.friendships where user_id = auth.uid() and friend_id = p_to_user_id) then
    raise exception 'You are already friends.';
  end if;
  if exists (select 1 from public.friend_requests
             where status = 'pending'
               and ((from_user_id = auth.uid() and to_user_id = p_to_user_id)
                 or (from_user_id = p_to_user_id and to_user_id = auth.uid()))) then
    raise exception 'There is already a pending friend request between you.';
  end if;
  -- A declined request cools down for 7 days before a fresh one
  -- can be sent, so a decline cannot be followed by an immediate
  -- repeat request.
  if exists (select 1 from public.friend_requests
             where from_user_id = auth.uid() and to_user_id = p_to_user_id
               and status = 'declined' and responded_at > now() - interval '7 days') then
    raise exception 'Wait a little before sending another request.';
  end if;
  -- Rate limit: count every row the caller sent in the last hour,
  -- whatever its status. Cancelling keeps the row now, so a
  -- send/cancel loop still counts toward this limit and cannot
  -- spam notifications without ever reaching the pending cap.
  if (select count(*) from public.friend_requests
      where from_user_id = auth.uid()
        and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'You are sending too many requests. Wait a little before sending another.';
  end if;
  -- Cap pending outgoing requests so one account cannot spray
  -- requests at every player on the board. Only requests from the
  -- last 30 days count, so old ignored requests do not trap the
  -- sender at the cap forever; the sender can also withdraw one
  -- with cancel_friend_request.
  if (select count(*) from public.friend_requests
      where from_user_id = auth.uid() and status = 'pending'
        and created_at > now() - interval '30 days') >= 20 then
    raise exception 'You have too many friend requests waiting.';
  end if;
  insert into public.friend_requests (from_user_id, to_user_id)
  values (auth.uid(), p_to_user_id)
  returning id into v_id;
  return v_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.set_campaign_complete(p_campaign_id uuid, p_complete boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'set_campaign_complete requires a signed-in user.';
  end if;
  if not public.is_campaign_owner(p_campaign_id)
     and not public.is_admin()
     and not exists (
       select 1 from public.campaigns
       where id = p_campaign_id and owner_id = auth.uid()
     ) then
    raise exception 'Only the campaign owner can change this.';
  end if;
  perform set_config('app.campaign_state_change', '1', true);
  update public.campaigns
  set completed_at = case when p_complete then now() else null end
  where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.set_campaign_rating_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.set_party_active_campaign(p_party_id uuid, p_campaign_id uuid, p_old_action text)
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
  if not public.is_party_dm(p_party_id) then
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
  select active_campaign_id into v_old_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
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
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.set_starter_rating_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.set_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.share_story(p_id uuid, p_shared boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
  v_status text;
  v_checklist jsonb;
  v_keys text[] := array['three_leads', 'twists', 'real_choice', 'win_and_lose', 'npcs_want_and_lie', 'consequence'];
  v_key text;
begin
  select owner_id, status, checklist into v_owner, v_status, v_checklist
  from public.stories where id = p_id;
  if v_owner is null then
    raise exception 'Story not found.';
  end if;
  if v_owner <> auth.uid() then
    raise exception 'You can only share your own story.';
  end if;
  if p_shared then
    if v_status <> 'ready' then
      raise exception 'Mark the story Ready to run before sharing it.';
    end if;
    foreach v_key in array v_keys loop
      if not (coalesce(v_checklist, '{}'::jsonb) ? v_key) then
        raise exception 'Review the adventure checklist before sharing it.';
      end if;
    end loop;
    perform set_config('app.share_story_bypass', '1', true);
    update public.stories set shared = true, shared_at = now() where id = p_id;
  else
    perform set_config('app.share_story_bypass', '1', true);
    update public.stories set shared = false, shared_at = null where id = p_id;
  end if;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.spell_level(p_text text, p_spell text)
 RETURNS integer
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_line text;
  v_label text;
  v_rest text;
  v_part text;
  v_idx integer;
  v_l text;
  v_m text[];
begin
  if p_text is null or p_spell is null or btrim(p_text) = '' then
    return null;
  end if;
  foreach v_line in array string_to_array(p_text, E'\n') loop
    v_idx := position(':' in v_line);
    if v_idx > 0 then
      v_label := btrim(substr(v_line, 1, v_idx - 1));
      v_rest := btrim(substr(v_line, v_idx + 1));
      foreach v_part in array string_to_array(v_rest, ',') loop
        if btrim(v_part) = p_spell then
          v_l := lower(v_label);
          if v_l in ('cantrip', 'cantrips') then
            return 0;
          end if;
          v_m := regexp_match(v_l, '^([0-9]+)(st|nd|rd|th)?(\s+level)?$');
          if v_m is not null then
            return v_m[1]::integer;
          end if;
          return null;
        end if;
      end loop;
    end if;
  end loop;
  return null;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.spell_names(p_text text)
 RETURNS text[]
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_names text[] := '{}';
  v_line text;
  v_rest text;
  v_part text;
  v_idx integer;
begin
  if p_text is null or btrim(p_text) = '' then
    return v_names;
  end if;
  foreach v_line in array string_to_array(p_text, E'\n') loop
    v_idx := position(':' in v_line);
    if v_idx > 0 then
      v_rest := btrim(substr(v_line, v_idx + 1));
    else
      v_rest := btrim(v_line);
    end if;
    if v_rest <> '' then
      foreach v_part in array string_to_array(v_rest, ',') loop
        v_part := btrim(v_part);
        if v_part <> '' and not (v_part = any(v_names)) then
          v_names := array_append(v_names, v_part);
        end if;
      end loop;
    end if;
  end loop;
  select array_agg(x order by x) into v_names from unnest(v_names) as x;
  return coalesce(v_names, '{}');
end;
$function$
;
CREATE OR REPLACE FUNCTION public.spell_slot_total(p_class text, p_level integer, p_slot_level integer)
 RETURNS integer
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_key text := lower(btrim(coalesce(p_class, '')));
  v_lvl integer := least(greatest(coalesce(p_level, 1), 1), 20);
  v_full integer[][] := array[
    array[2,0,0,0,0,0,0,0,0], array[3,0,0,0,0,0,0,0,0],
    array[4,2,0,0,0,0,0,0,0], array[4,3,0,0,0,0,0,0,0],
    array[4,3,2,0,0,0,0,0,0], array[4,3,3,0,0,0,0,0,0],
    array[4,3,3,1,0,0,0,0,0], array[4,3,3,2,0,0,0,0,0],
    array[4,3,3,3,1,0,0,0,0], array[4,3,3,3,2,0,0,0,0],
    array[4,3,3,3,2,1,0,0,0], array[4,3,3,3,2,1,0,0,0],
    array[4,3,3,3,2,1,1,0,0], array[4,3,3,3,2,1,1,0,0],
    array[4,3,3,3,2,1,1,1,0], array[4,3,3,3,2,1,1,1,0],
    array[4,3,3,3,2,1,1,1,1], array[4,3,3,3,3,1,1,1,1],
    array[4,3,3,3,3,2,1,1,1], array[4,3,3,3,3,2,2,1,1]
  ];
  v_half integer[][] := array[
    array[0,0,0,0,0], array[2,0,0,0,0], array[3,0,0,0,0],
    array[3,0,0,0,0], array[4,2,0,0,0], array[4,2,0,0,0],
    array[4,3,0,0,0], array[4,3,0,0,0], array[4,3,2,0,0],
    array[4,3,2,0,0], array[4,3,3,0,0], array[4,3,3,0,0],
    array[4,3,3,1,0], array[4,3,3,1,0], array[4,3,3,2,0],
    array[4,3,3,2,0], array[4,3,3,3,1], array[4,3,3,3,1],
    array[4,3,3,3,2], array[4,3,3,3,2]
  ];
  v_pact_level integer;
  v_pact_count integer;
  v_total integer;
begin
  if p_slot_level is null or p_slot_level < 1 or p_slot_level > 9 then
    return null;
  end if;
  if v_key = 'warlock' then
    v_pact_level := case when v_lvl < 3 then 1 when v_lvl < 5 then 2 when v_lvl < 7 then 3 when v_lvl < 9 then 4 else 5 end;
    v_pact_count := case when v_lvl < 2 then 1 when v_lvl < 11 then 2 when v_lvl < 17 then 3 else 4 end;
    if p_slot_level = v_pact_level then
      return v_pact_count;
    end if;
    return null;
  end if;
  if v_key in ('bard', 'cleric', 'druid', 'sorcerer', 'wizard') then
    v_total := v_full[v_lvl][p_slot_level];
    return case when v_total > 0 then v_total else null end;
  end if;
  if v_key in ('paladin', 'ranger') then
    v_total := v_half[v_lvl][p_slot_level];
    return case when v_total > 0 then v_total else null end;
  end if;
  return null;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.spend_spell_slot(p_character_id uuid, p_level integer, p_total integer, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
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

  select id, campaign_id, user_id, slots_used, class, level
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  v_campaign := v_char.campaign_id;
  if v_campaign is null then
    raise exception 'character is not on a campaign';
  end if;

  v_member := public.is_campaign_member(v_campaign);
  v_dm := public.is_campaign_dm(v_campaign) or public.is_admin();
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
    (campaign_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, p_character_id, 'slot',
      'Cast ' || p_spell || ' (' || p_level::text || v_ord || '-level slot)',
      p_level, 'cast',
      jsonb_build_object('level', p_level, 'spell', p_spell, 'from', v_used, 'to', v_stored_used, 'revision', v_new_rev)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev, 'used', v_stored_used);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.story_image_public_url(p_owner uuid, p_path text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case
    when p_path ~ ('^' || p_owner::text || '/(cover|portrait)/[0-9a-f-]{36}\.(jpe?g|png|webp|gif)$')
    then 'https://lstaouwvgalwceswnwvi.supabase.co/storage/v1/object/public/story-images/' || p_path
  end
$function$
;
CREATE OR REPLACE FUNCTION public.sync_campaign_players()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if tg_op = 'INSERT' then
    insert into public.campaign_players (campaign_id, user_id, joined_at)
    values (new.campaign_id, new.user_id, new.joined_at)
    on conflict (campaign_id, user_id) do update set left_at = null;
    return new;
  end if;
  if tg_op = 'DELETE' then
    update public.campaign_players
    set left_at = now()
    where campaign_id = old.campaign_id and user_id = old.user_id;
    return old;
  end if;
  return null;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.transfer_party_dm(p_party_id uuid, p_new_dm_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_member_count integer;
  v_party uuid;
  v_current uuid;
begin
  if auth.uid() is null then
    raise exception 'transfer_party_dm requires a signed-in user.';
  end if;
  -- Lock the party row first, the same lock create_party_campaign
  -- takes, so a handover and a start serialize instead of racing.
  select id, active_campaign_id into v_party, v_current
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can hand over the DM role.';
  end if;
  if p_new_dm_id = auth.uid() then
    raise exception 'You are already the DM.';
  end if;
  if not exists (
    select 1 from public.party_members
    where party_id = p_party_id and user_id = p_new_dm_id
  ) then
    raise exception 'That player is not in this party.';
  end if;
  -- Being DM is a privilege: only a paying subscriber (or a
  -- Founders Pass holder) can be DM of a party with more than two
  -- people. A party of two or fewer is the free tier, so anyone
  -- can be DM there. can_be_dm is a stub until the subscription
  -- system is built; it returns true for everyone for now.
  select count(*) into v_member_count
  from public.party_members where party_id = p_party_id;
  if v_member_count > 2 and not public.can_be_dm(p_new_dm_id) then
    raise exception 'Only a paying subscriber can be the DM of a party with more than two players.';
  end if;
  -- Votes against the new DM go: the DM cannot be voted on.
  delete from public.party_kick_votes
  where party_id = p_party_id and target_user_id = p_new_dm_id;
  update public.party_members set role = 'player'
  where party_id = p_party_id and user_id = auth.uid();
  update public.party_members set role = 'dm'
  where party_id = p_party_id and user_id = p_new_dm_id;
  -- Owner sync, current room only (v_current is null when the
  -- party has no current room; then nothing matches, correctly).
  update public.campaigns set owner_id = p_new_dm_id
  where id = v_current and owner_id = auth.uid();
  update public.campaign_members set role = 'player'
  where user_id = auth.uid()
    and role = 'owner'
    and campaign_id = v_current;
  update public.campaign_members set role = 'owner'
  where user_id = p_new_dm_id
    and campaign_id = v_current;
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.undo_character_change(p_change_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_character_id uuid;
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
  -- Learn the character without locking the log, lock the character,
  -- then lock and re-read the log before checking anything about it.
  select character_id into v_character_id
    from public.character_changes where id = p_change_id;
  if not found then
    raise exception 'change not found';
  end if;

  select * into v_char
    from public.characters where id = v_character_id for update;
  if not found then
    raise exception 'character not found';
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
    raise exception 'character has moved campaign; this entry can no longer be undone';
  end if;

  v_member := public.is_campaign_member(v_ch.campaign_id);
  v_dm := public.is_campaign_dm(v_ch.campaign_id) or public.is_admin();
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
$function$
;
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
        and campaign_id = new.campaign_id
    ) then
      raise exception 'combatant character must be in the same campaign';
    end if;
  end if;
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.vault_character_combat(p_character_id uuid, p_campaign_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char_name text;
  v_char_player text;
  v_char_norm text;
  v_char_first text;
  v_cur_cb uuid;
  v_cur_init integer;
  v_cur_created timestamp with time zone;
  v_cb_hp integer;
  v_next_cb uuid;
  v_cb_ids uuid[];
  v_cb record;
begin
  -- Lock the character row and read its name/player for the
  -- legacy name match. The caller passes the campaign; the match
  -- is scoped to that campaign either way.
  select name, player into v_char_name, v_char_player
  from public.characters where id = p_character_id for update;
  if not found then
    return;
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
    where c.campaign_id = p_campaign_id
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
            where o.campaign_id = p_campaign_id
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
  where campaign_id = p_campaign_id for update;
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
    where campaign_id = p_campaign_id
      and (initiative < v_cur_init
           or (initiative = v_cur_init and created_at > v_cur_created)
           or (initiative = v_cur_init and created_at = v_cur_created and id > v_cur_cb))
    order by initiative desc, created_at asc, id asc limit 1 for update;
    if v_next_cb is null then
      select id into v_next_cb from public.combatants
      where campaign_id = p_campaign_id
      order by initiative desc, created_at asc, id asc limit 1 for update;
    end if;
    update public.battle_state
    set current_combatant_id = v_next_cb, updated_at = now()
    where campaign_id = p_campaign_id;
  end if;
  -- Write the combat HP back first, under the character_change
  -- flag (which permits hp). This is a separate update from the
  -- vault move, because the move flag's allowlist excludes hp:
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
end;
$function$
;
CREATE OR REPLACE FUNCTION public.vote_to_kick(p_party_id uuid, p_target_user_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_target_role text;
begin
  if auth.uid() is null then
    raise exception 'vote_to_kick requires a signed-in user.';
  end if;
  if p_target_user_id = auth.uid() then
    raise exception 'You cannot vote to kick yourself.';
  end if;
  if public.is_party_dm(p_party_id) then
    raise exception 'The DM kicks directly. Voting is for players.';
  end if;
  if not public.is_party_member(p_party_id) then
    raise exception 'You are not a member of this party.';
  end if;
  select role into v_target_role
  from public.party_members
  where party_id = p_party_id and user_id = p_target_user_id;
  if not found then
    raise exception 'That player is not in this party.';
  end if;
  if v_target_role = 'dm' then
    raise exception 'The DM cannot be voted on.';
  end if;
  if exists (
    select 1 from public.party_kick_votes
    where party_id = p_party_id
      and target_user_id = p_target_user_id
      and voter_user_id = auth.uid()
  ) then
    delete from public.party_kick_votes
    where party_id = p_party_id
      and target_user_id = p_target_user_id
      and voter_user_id = auth.uid();
    return false;
  end if;
  insert into public.party_kick_votes (party_id, target_user_id, voter_user_id)
  values (p_party_id, p_target_user_id, auth.uid());
  return true;
end;
$function$
;

-- ===== Legacy triggers + RLS verbatim (clone/07_triggers_rls.sql) =====
CREATE TRIGGER ai_connections_updated_at BEFORE UPDATE ON public.ai_connections FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.character_changes FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.messages FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.log_entries FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.quests FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.npcs FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.rolls FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.combatants FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.music_state FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.maps FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.map_markers FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.push_subscriptions FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.log_effects FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.party_locations FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.battle_state FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.area_markers FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.map_cells FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_last_owner_leave BEFORE DELETE ON public.campaign_members FOR EACH ROW EXECUTE FUNCTION block_last_owner_leave();
CREATE TRIGGER campaign_members_sync_players AFTER INSERT OR DELETE ON public.campaign_members FOR EACH ROW EXECUTE FUNCTION sync_campaign_players();
CREATE TRIGGER campaign_ratings_updated_at BEFORE UPDATE ON public.campaign_ratings FOR EACH ROW EXECUTE FUNCTION set_campaign_rating_updated_at();
CREATE TRIGGER campaigns_block_direct_state_change BEFORE INSERT OR UPDATE ON public.campaigns FOR EACH ROW EXECUTE FUNCTION block_direct_campaign_state_change();
CREATE TRIGGER characters_block_stat_change BEFORE UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION block_character_stat_change();
CREATE TRIGGER characters_bump_revision BEFORE UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION bump_character_revision();
CREATE TRIGGER characters_force_pending BEFORE INSERT ON public.characters FOR EACH ROW EXECUTE FUNCTION force_character_pending();
CREATE TRIGGER combatants_character_campaign BEFORE INSERT OR UPDATE OF character_id, campaign_id ON public.combatants FOR EACH ROW EXECUTE FUNCTION validate_combatant_character();
CREATE TRIGGER quests_auto_complete_campaign AFTER INSERT OR UPDATE OF status ON public.quests FOR EACH ROW EXECUTE FUNCTION maybe_auto_complete_campaign();
CREATE TRIGGER site_settings_updated_at BEFORE UPDATE ON public.site_settings FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER starter_ratings_updated_at BEFORE UPDATE ON public.starter_ratings FOR EACH ROW EXECUTE FUNCTION set_starter_rating_updated_at();
CREATE TRIGGER stories_block_direct_share BEFORE UPDATE OF shared, shared_at ON public.stories FOR EACH ROW EXECUTE FUNCTION block_direct_share_change();
CREATE TRIGGER stories_updated_at BEFORE UPDATE ON public.stories FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER story_ratings_updated_at BEFORE UPDATE ON public.story_ratings FOR EACH ROW EXECUTE FUNCTION set_updated_at();
alter table public.admins enable row level security;
alter table public.ai_connections enable row level security;
alter table public.ai_usage_log enable row level security;
alter table public.area_markers enable row level security;
alter table public.battle_state enable row level security;
alter table public.campaign_invites enable row level security;
alter table public.campaign_members enable row level security;
alter table public.campaign_players enable row level security;
alter table public.campaign_ratings enable row level security;
alter table public.campaigns enable row level security;
alter table public.character_changes enable row level security;
alter table public.characters enable row level security;
alter table public.combatants enable row level security;
alter table public.dm_animations enable row level security;
alter table public.dm_events enable row level security;
alter table public.friend_requests enable row level security;
alter table public.friendships enable row level security;
alter table public.log_effects enable row level security;
alter table public.log_entries enable row level security;
alter table public.map_cells enable row level security;
alter table public.map_markers enable row level security;
alter table public.maps enable row level security;
alter table public.messages enable row level security;
alter table public.music_state enable row level security;
alter table public.npcs enable row level security;
alter table public.parties enable row level security;
alter table public.party_kick_votes enable row level security;
alter table public.party_locations enable row level security;
alter table public.party_members enable row level security;
alter table public.profiles enable row level security;
alter table public.push_subscriptions enable row level security;
alter table public.quests enable row level security;
alter table public.rolls enable row level security;
alter table public.site_settings enable row level security;
alter table public.starter_ratings enable row level security;
alter table public.starters enable row level security;
alter table public.stories enable row level security;
alter table public.story_ratings enable row level security;
alter table public.user_achievements enable row level security;

-- ===== Legacy policies verbatim (clone/08_policies.sql) =====
create policy "Admins readable by admins" on public.admins as PERMISSIVE for select to public using (is_admin());
create policy "owner all" on public.ai_connections as PERMISSIVE for all to authenticated using ((auth.uid() = owner_id)) with check ((auth.uid() = owner_id));
create policy "DM delete" on public.area_markers as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.area_markers as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.area_markers as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.area_markers as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "anon all" on public.area_markers as PERMISSIVE for all to anon using (true);
create policy "DM delete" on public.battle_state as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.battle_state as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.battle_state as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.battle_state as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "anon all" on public.battle_state as PERMISSIVE for all to public using (true) with check (true);
create policy "Own invites read" on public.campaign_invites as PERMISSIVE for select to public using (((from_user_id = auth.uid()) OR (to_user_id = auth.uid())));
create policy "Join or invite" on public.campaign_members as PERMISSIVE for insert to public with check ((((user_id = auth.uid()) AND (role = 'player'::text) AND (EXISTS ( SELECT 1
   FROM campaigns
  WHERE ((campaigns.id = campaign_members.campaign_id) AND (campaigns.is_public = true))))) OR ((user_id = auth.uid()) AND (role = 'owner'::text) AND (EXISTS ( SELECT 1
   FROM campaigns
  WHERE ((campaigns.id = campaign_members.campaign_id) AND (campaigns.owner_id = auth.uid()))))) OR (is_campaign_owner(campaign_id) AND (role = ANY (ARRAY['player'::text, 'dm'::text]))) OR (is_campaign_dm(campaign_id) AND (role = 'player'::text)) OR is_admin()));
create policy "Members read roster" on public.campaign_members as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Owner update role" on public.campaign_members as PERMISSIVE for update to public using ((is_campaign_owner(campaign_id) OR is_admin())) with check ((is_campaign_owner(campaign_id) OR is_admin()));
create policy "Remove or leave" on public.campaign_members as PERMISSIVE for delete to public using (((user_id = auth.uid()) OR is_campaign_owner(campaign_id) OR is_admin() OR (is_campaign_dm(campaign_id) AND (role = 'player'::text))));
create policy "Players read" on public.campaign_players as PERMISSIVE for select to public using ((auth.uid() IS NOT NULL));
create policy "Own rating delete" on public.campaign_ratings as PERMISSIVE for delete to public using ((user_id = auth.uid()));
create policy "Own rating update" on public.campaign_ratings as PERMISSIVE for update to public using (((user_id = auth.uid()) AND can_rate_campaign(campaign_id))) with check (((user_id = auth.uid()) AND can_rate_campaign(campaign_id)));
create policy "Own rating write" on public.campaign_ratings as PERMISSIVE for insert to public with check (((user_id = auth.uid()) AND can_rate_campaign(campaign_id)));
create policy "Ratings read" on public.campaign_ratings as PERMISSIVE for select to public using ((auth.uid() IS NOT NULL));
create policy "Owner delete" on public.campaigns as PERMISSIVE for delete to public using (((owner_id = auth.uid()) OR is_admin()));
create policy "Owner update" on public.campaigns as PERMISSIVE for update to public using (((owner_id = auth.uid()) OR is_admin())) with check (((owner_id = auth.uid()) OR is_admin()));
create policy "Public campaigns readable" on public.campaigns as PERMISSIVE for select to public using (((is_public = true) OR is_campaign_member(id) OR is_admin() OR (owner_id = auth.uid())));
create policy "Signed-in create" on public.campaigns as PERMISSIVE for insert to public with check (((auth.uid() IS NOT NULL) AND ((owner_id = auth.uid()) OR is_admin())));
create policy "Members read" on public.character_changes as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.characters as PERMISSIVE for delete to public using ((((campaign_id IS NULL) AND (user_id = auth.uid())) OR is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.characters as PERMISSIVE for select to public using ((((campaign_id IS NULL) AND (user_id = auth.uid())) OR is_campaign_member(campaign_id) OR is_admin()));
create policy "Own insert" on public.characters as PERMISSIVE for insert to public with check ((((campaign_id IS NULL) AND (user_id = auth.uid())) OR (is_campaign_member(campaign_id) AND (user_id = auth.uid()) AND (status = 'pending'::text)) OR is_campaign_dm(campaign_id) OR is_admin()));
create policy "Own update" on public.characters as PERMISSIVE for update to public using ((((campaign_id IS NULL) AND (user_id = auth.uid())) OR (is_campaign_member(campaign_id) AND (user_id = auth.uid())) OR is_campaign_dm(campaign_id) OR is_admin())) with check ((((campaign_id IS NULL) AND (user_id = auth.uid())) OR (is_campaign_member(campaign_id) AND (user_id = auth.uid())) OR is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM delete" on public.combatants as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.combatants as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.combatants as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.combatants as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Owner delete" on public.dm_animations as PERMISSIVE for delete to public using (((owner_id = auth.uid()) AND is_campaign_dm(campaign_id)));
create policy "Owner insert" on public.dm_animations as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) AND (owner_id = auth.uid())));
create policy "Owner read" on public.dm_animations as PERMISSIVE for select to public using (((owner_id = auth.uid()) OR is_admin()));
create policy "Owner update" on public.dm_animations as PERMISSIVE for update to public using (((owner_id = auth.uid()) AND is_campaign_dm(campaign_id))) with check (((owner_id = auth.uid()) AND is_campaign_dm(campaign_id)));
create policy "Members read" on public.dm_events as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Own requests read" on public.friend_requests as PERMISSIVE for select to public using (((from_user_id = auth.uid()) OR (to_user_id = auth.uid())));
create policy "Own friendships read" on public.friendships as PERMISSIVE for select to public using ((user_id = auth.uid()));
create policy "DM delete" on public.log_effects as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.log_effects as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.log_effects as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.log_effects as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "anon all" on public.log_effects as PERMISSIVE for all to public using (true) with check (true);
create policy "DM delete" on public.log_entries as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.log_entries as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.log_entries as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.log_entries as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.map_cells as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.map_cells as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.map_cells as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.map_cells as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.map_markers as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.map_markers as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.map_markers as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.map_markers as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.maps as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.maps as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.maps as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.maps as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.messages as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.messages as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members insert" on public.messages as PERMISSIVE for insert to public with check ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Members read" on public.messages as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.music_state as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.music_state as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.music_state as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.music_state as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "anon all" on public.music_state as PERMISSIVE for all to anon using (true);
create policy "DM delete" on public.npcs as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.npcs as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.npcs as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.npcs as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Party members read" on public.parties as PERMISSIVE for select to public using (is_party_member(id));
create policy "Party members read kick votes" on public.party_kick_votes as PERMISSIVE for select to public using (is_party_member(party_id));
create policy "Voter manages own kick vote" on public.party_kick_votes as PERMISSIVE for insert to public with check (((voter_user_id = auth.uid()) AND is_party_member(party_id)));
create policy "Voter removes own kick vote" on public.party_kick_votes as PERMISSIVE for delete to public using ((voter_user_id = auth.uid()));
create policy "DM delete" on public.party_locations as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.party_locations as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.party_locations as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.party_locations as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "anon all" on public.party_locations as PERMISSIVE for all to public using (true) with check (true);
create policy "Party members read" on public.party_members as PERMISSIVE for select to public using (((user_id = auth.uid()) OR is_party_member(party_id)));
create policy "Own profile delete" on public.profiles as PERMISSIVE for delete to public using ((user_id = auth.uid()));
create policy "Own profile update" on public.profiles as PERMISSIVE for update to public using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "Own profile write" on public.profiles as PERMISSIVE for insert to public with check ((user_id = auth.uid()));
create policy "Profiles read" on public.profiles as PERMISSIVE for select to public using ((auth.uid() IS NOT NULL));
create policy "owner all" on public.push_subscriptions as PERMISSIVE for all to public using ((auth.uid() = user_id)) with check ((auth.uid() = user_id));
create policy "DM delete" on public.quests as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.quests as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.quests as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.quests as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.rolls as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.rolls as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members insert" on public.rolls as PERMISSIVE for insert to public with check ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Members read" on public.rolls as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Admins update site settings" on public.site_settings as PERMISSIVE for update to public using (is_admin()) with check (is_admin());
create policy "Admins write site settings" on public.site_settings as PERMISSIVE for insert to public with check (is_admin());
create policy "Signed-in read site settings" on public.site_settings as PERMISSIVE for select to public using (((auth.uid() IS NOT NULL) AND (key = ANY (ARRAY['ai_chat_start'::text, 'ai_chat_end'::text]))));
create policy "Own rating delete" on public.starter_ratings as PERMISSIVE for delete to public using ((user_id = auth.uid()));
create policy "Own rating update" on public.starter_ratings as PERMISSIVE for update to public using (((user_id = auth.uid()) AND can_rate_starter(starter_id))) with check (((user_id = auth.uid()) AND can_rate_starter(starter_id)));
create policy "Own rating write" on public.starter_ratings as PERMISSIVE for insert to public with check (((user_id = auth.uid()) AND can_rate_starter(starter_id)));
create policy "Ratings read" on public.starter_ratings as PERMISSIVE for select to public using ((auth.uid() IS NOT NULL));
create policy "Starters read" on public.starters as PERMISSIVE for select to public using (true);
create policy "owner all" on public.stories as PERMISSIVE for all to authenticated using ((auth.uid() = owner_id)) with check (((auth.uid() = owner_id) AND ((campaign_id IS NULL) OR is_campaign_owner(campaign_id)) AND ((source_story_id IS NULL) OR is_my_story(source_story_id))));
create policy "Own story rating delete" on public.story_ratings as PERMISSIVE for delete to public using ((user_id = auth.uid()));
create policy "Own story rating insert" on public.story_ratings as PERMISSIVE for insert to public with check (((user_id = auth.uid()) AND can_rate_story(story_id)));
create policy "Own story rating update" on public.story_ratings as PERMISSIVE for update to public using (((user_id = auth.uid()) AND can_rate_story(story_id))) with check (((user_id = auth.uid()) AND can_rate_story(story_id)));
create policy "Story ratings read" on public.story_ratings as PERMISSIVE for select to public using ((user_id = auth.uid()));
create policy "Achievements read" on public.user_achievements as PERMISSIVE for select to public using ((auth.uid() IS NOT NULL));

-- Recreated functions carry default PUBLIC execute; reset browser
-- privileges to zero so the legacy manifest below is exact, not additive.
revoke all on all tables in schema public from public, anon, authenticated;
revoke all on all sequences in schema public from public, anon, authenticated;
revoke all on all functions in schema public from public, anon, authenticated;
do $$ declare r record; begin
  for r in select c.relname tbl, a.attname col, acl.grantee::regrole::text grantee
    from pg_class c join pg_namespace n on n.oid=c.relnamespace
    join pg_attribute a on a.attrelid=c.oid and a.attnum>0 and not a.attisdropped
    cross join lateral aclexplode(a.attacl) acl
    where n.nspname='public' and acl.grantee in (0,'anon'::regrole::oid,'authenticated'::regrole::oid)
  loop
    execute format('revoke all (%I) on table public.%I from %s', r.col, r.tbl,
      case when r.grantee='-' then 'public' else quote_ident(r.grantee) end);
  end loop;
end $$;
revoke all on table public.character_changes_archive_phase_b from public, anon, authenticated, service_role;
commit;
-- Disable client gate, then restore exact legacy ACL snapshot.
alter role authenticator reset pgrst.db_pre_request;
notify pgrst, 'reload config';
-- generated legacy rollback manifest (exact snapshot)
begin;
grant REFERENCES,TRIGGER,TRUNCATE on table public."admins" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."area_markers" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."battle_state" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."campaign_members" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."campaign_players" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."campaign_ratings" to anon;
grant REFERENCES,SELECT,TRIGGER,TRUNCATE on table public."campaigns" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."character_changes" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."characters" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."combatants" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."dm_animations" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."dm_events" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."log_effects" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."log_entries" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."map_cells" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."map_markers" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."maps" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."messages" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."music_state" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."npcs" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."parties" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."party_kick_votes" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."party_locations" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."party_members" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."profiles" to anon;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."push_subscriptions" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."quests" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."rolls" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."site_settings" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."starter_ratings" to anon;
grant REFERENCES,SELECT,TRIGGER,TRUNCATE on table public."starters" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."stories" to anon;
grant REFERENCES,TRIGGER,TRUNCATE on table public."story_ratings" to anon;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."admins" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."area_markers" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."battle_state" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."campaign_invites" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."campaign_members" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."campaign_players" to authenticated;
grant DELETE,REFERENCES,SELECT,TRIGGER,TRUNCATE on table public."campaign_ratings" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."campaigns" to authenticated;
grant REFERENCES,SELECT,TRIGGER,TRUNCATE on table public."character_changes" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."characters" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."combatants" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE on table public."dm_animations" to authenticated;
grant REFERENCES,SELECT,TRIGGER,TRUNCATE on table public."dm_events" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."friend_requests" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."friendships" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."log_effects" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."log_entries" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."map_cells" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."map_markers" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."maps" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."messages" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."music_state" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."npcs" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."parties" to authenticated;
grant DELETE,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."party_kick_votes" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."party_locations" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."party_members" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."profiles" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."push_subscriptions" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."quests" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."rolls" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."site_settings" to authenticated;
grant DELETE,REFERENCES,SELECT,TRIGGER,TRUNCATE on table public."starter_ratings" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."starters" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."stories" to authenticated;
grant DELETE,REFERENCES,SELECT,TRIGGER,TRUNCATE on table public."story_ratings" to authenticated;
grant DELETE,INSERT,REFERENCES,SELECT,TRIGGER,TRUNCATE,UPDATE on table public."user_achievements" to authenticated;
grant REFERENCES ("created_at") on table public."admins" to anon;
grant REFERENCES ("user_id") on table public."admins" to anon;
grant REFERENCES ("area_map_url") on table public."area_markers" to anon;
grant REFERENCES ("campaign_id") on table public."area_markers" to anon;
grant REFERENCES ("created_at") on table public."area_markers" to anon;
grant REFERENCES ("grid_x") on table public."area_markers" to anon;
grant REFERENCES ("grid_y") on table public."area_markers" to anon;
grant REFERENCES ("id") on table public."area_markers" to anon;
grant REFERENCES ("kind") on table public."area_markers" to anon;
grant REFERENCES ("label") on table public."area_markers" to anon;
grant REFERENCES ("area_map_url") on table public."battle_state" to anon;
grant REFERENCES ("campaign_id") on table public."battle_state" to anon;
grant REFERENCES ("current_combatant_id") on table public."battle_state" to anon;
grant REFERENCES ("id") on table public."battle_state" to anon;
grant REFERENCES ("round") on table public."battle_state" to anon;
grant REFERENCES ("updated_at") on table public."battle_state" to anon;
grant REFERENCES ("campaign_id") on table public."campaign_members" to anon;
grant REFERENCES ("joined_at") on table public."campaign_members" to anon;
grant REFERENCES ("role") on table public."campaign_members" to anon;
grant REFERENCES ("user_id") on table public."campaign_members" to anon;
grant REFERENCES ("campaign_id") on table public."campaign_players" to anon;
grant REFERENCES ("joined_at") on table public."campaign_players" to anon;
grant REFERENCES ("left_at") on table public."campaign_players" to anon;
grant REFERENCES ("user_id") on table public."campaign_players" to anon;
grant REFERENCES ("campaign_id") on table public."campaign_ratings" to anon;
grant REFERENCES ("created_at") on table public."campaign_ratings" to anon;
grant REFERENCES ("rating") on table public."campaign_ratings" to anon;
grant REFERENCES ("updated_at") on table public."campaign_ratings" to anon;
grant REFERENCES ("user_id") on table public."campaign_ratings" to anon;
grant REFERENCES ("categories") on table public."campaigns" to anon;
grant SELECT ("categories") on table public."campaigns" to anon;
grant REFERENCES ("completed_at") on table public."campaigns" to anon;
grant SELECT ("completed_at") on table public."campaigns" to anon;
grant REFERENCES ("created_at") on table public."campaigns" to anon;
grant SELECT ("created_at") on table public."campaigns" to anon;
grant REFERENCES ("id") on table public."campaigns" to anon;
grant SELECT ("id") on table public."campaigns" to anon;
grant REFERENCES ("is_public") on table public."campaigns" to anon;
grant SELECT ("is_public") on table public."campaigns" to anon;
grant REFERENCES ("join_code") on table public."campaigns" to anon;
grant SELECT ("join_code") on table public."campaigns" to anon;
grant REFERENCES ("name") on table public."campaigns" to anon;
grant SELECT ("name") on table public."campaigns" to anon;
grant REFERENCES ("owner_id") on table public."campaigns" to anon;
grant SELECT ("owner_id") on table public."campaigns" to anon;
grant REFERENCES ("party_id") on table public."campaigns" to anon;
grant SELECT ("party_id") on table public."campaigns" to anon;
grant REFERENCES ("starter_id") on table public."campaigns" to anon;
grant SELECT ("starter_id") on table public."campaigns" to anon;
grant REFERENCES ("amount") on table public."character_changes" to anon;
grant REFERENCES ("campaign_id") on table public."character_changes" to anon;
grant REFERENCES ("character_id") on table public."character_changes" to anon;
grant REFERENCES ("created_at") on table public."character_changes" to anon;
grant REFERENCES ("detail") on table public."character_changes" to anon;
grant REFERENCES ("id") on table public."character_changes" to anon;
grant REFERENCES ("kind") on table public."character_changes" to anon;
grant REFERENCES ("meta") on table public."character_changes" to anon;
grant REFERENCES ("source") on table public."character_changes" to anon;
grant REFERENCES ("undone") on table public."character_changes" to anon;
grant REFERENCES ("ac") on table public."characters" to anon;
grant REFERENCES ("alignment") on table public."characters" to anon;
grant REFERENCES ("attacks") on table public."characters" to anon;
grant REFERENCES ("background") on table public."characters" to anon;
grant REFERENCES ("bonds") on table public."characters" to anon;
grant REFERENCES ("campaign_id") on table public."characters" to anon;
grant REFERENCES ("cha") on table public."characters" to anon;
grant REFERENCES ("class") on table public."characters" to anon;
grant REFERENCES ("con") on table public."characters" to anon;
grant REFERENCES ("death_save_failures") on table public."characters" to anon;
grant REFERENCES ("death_save_successes") on table public."characters" to anon;
grant REFERENCES ("dex") on table public."characters" to anon;
grant REFERENCES ("dismissed") on table public."characters" to anon;
grant REFERENCES ("features") on table public."characters" to anon;
grant REFERENCES ("flaws") on table public."characters" to anon;
grant REFERENCES ("gold") on table public."characters" to anon;
grant REFERENCES ("hit_dice_used") on table public."characters" to anon;
grant REFERENCES ("hp") on table public."characters" to anon;
grant REFERENCES ("id") on table public."characters" to anon;
grant REFERENCES ("ideals") on table public."characters" to anon;
grant REFERENCES ("image_url") on table public."characters" to anon;
grant REFERENCES ("int") on table public."characters" to anon;
grant REFERENCES ("inventory") on table public."characters" to anon;
grant REFERENCES ("join_mode") on table public."characters" to anon;
grant REFERENCES ("level") on table public."characters" to anon;
grant REFERENCES ("max_hp") on table public."characters" to anon;
grant REFERENCES ("name") on table public."characters" to anon;
grant REFERENCES ("notes") on table public."characters" to anon;
grant REFERENCES ("party_id") on table public."characters" to anon;
grant REFERENCES ("personality_traits") on table public."characters" to anon;
grant REFERENCES ("player") on table public."characters" to anon;
grant REFERENCES ("race") on table public."characters" to anon;
grant REFERENCES ("revision") on table public."characters" to anon;
grant REFERENCES ("skills") on table public."characters" to anon;
grant REFERENCES ("slots_used") on table public."characters" to anon;
grant REFERENCES ("spellbook") on table public."characters" to anon;
grant REFERENCES ("spells") on table public."characters" to anon;
grant REFERENCES ("status") on table public."characters" to anon;
grant REFERENCES ("str") on table public."characters" to anon;
grant REFERENCES ("temp_hp") on table public."characters" to anon;
grant REFERENCES ("updated_at") on table public."characters" to anon;
grant REFERENCES ("user_id") on table public."characters" to anon;
grant REFERENCES ("wis") on table public."characters" to anon;
grant REFERENCES ("xp") on table public."characters" to anon;
grant REFERENCES ("campaign_id") on table public."combatants" to anon;
grant REFERENCES ("character_id") on table public."combatants" to anon;
grant REFERENCES ("created_at") on table public."combatants" to anon;
grant REFERENCES ("grid_x") on table public."combatants" to anon;
grant REFERENCES ("grid_y") on table public."combatants" to anon;
grant REFERENCES ("hp") on table public."combatants" to anon;
grant REFERENCES ("id") on table public."combatants" to anon;
grant REFERENCES ("initiative") on table public."combatants" to anon;
grant REFERENCES ("max_hp") on table public."combatants" to anon;
grant REFERENCES ("name") on table public."combatants" to anon;
grant REFERENCES ("note") on table public."combatants" to anon;
grant REFERENCES ("side") on table public."combatants" to anon;
grant REFERENCES ("speed") on table public."combatants" to anon;
grant REFERENCES ("campaign_id") on table public."dm_animations" to anon;
grant REFERENCES ("created_at") on table public."dm_animations" to anon;
grant REFERENCES ("effect") on table public."dm_animations" to anon;
grant REFERENCES ("id") on table public."dm_animations" to anon;
grant REFERENCES ("name") on table public."dm_animations" to anon;
grant REFERENCES ("owner_id") on table public."dm_animations" to anon;
grant REFERENCES ("text") on table public."dm_animations" to anon;
grant REFERENCES ("animation_id") on table public."dm_events" to anon;
grant REFERENCES ("campaign_id") on table public."dm_events" to anon;
grant REFERENCES ("created_at") on table public."dm_events" to anon;
grant REFERENCES ("created_by") on table public."dm_events" to anon;
grant REFERENCES ("effect") on table public."dm_events" to anon;
grant REFERENCES ("id") on table public."dm_events" to anon;
grant REFERENCES ("kind") on table public."dm_events" to anon;
grant REFERENCES ("target_character") on table public."dm_events" to anon;
grant REFERENCES ("target_combatant") on table public."dm_events" to anon;
grant REFERENCES ("text") on table public."dm_events" to anon;
grant REFERENCES ("amount") on table public."log_effects" to anon;
grant REFERENCES ("campaign_id") on table public."log_effects" to anon;
grant REFERENCES ("created_at") on table public."log_effects" to anon;
grant REFERENCES ("id") on table public."log_effects" to anon;
grant REFERENCES ("item") on table public."log_effects" to anon;
grant REFERENCES ("kind") on table public."log_effects" to anon;
grant REFERENCES ("log_id") on table public."log_effects" to anon;
grant REFERENCES ("target") on table public."log_effects" to anon;
grant REFERENCES ("area_map_url") on table public."log_entries" to anon;
grant REFERENCES ("body") on table public."log_entries" to anon;
grant REFERENCES ("campaign_id") on table public."log_entries" to anon;
grant REFERENCES ("created_at") on table public."log_entries" to anon;
grant REFERENCES ("id") on table public."log_entries" to anon;
grant REFERENCES ("is_mechanics") on table public."log_entries" to anon;
grant REFERENCES ("title") on table public."log_entries" to anon;
grant REFERENCES ("campaign_id") on table public."map_cells" to anon;
grant REFERENCES ("created_at") on table public."map_cells" to anon;
grant REFERENCES ("id") on table public."map_cells" to anon;
grant REFERENCES ("map_id") on table public."map_cells" to anon;
grant REFERENCES ("revealed") on table public."map_cells" to anon;
grant REFERENCES ("x") on table public."map_cells" to anon;
grant REFERENCES ("y") on table public."map_cells" to anon;
grant REFERENCES ("area_map_url") on table public."map_markers" to anon;
grant REFERENCES ("campaign_id") on table public."map_markers" to anon;
grant REFERENCES ("created_at") on table public."map_markers" to anon;
grant REFERENCES ("id") on table public."map_markers" to anon;
grant REFERENCES ("kind") on table public."map_markers" to anon;
grant REFERENCES ("label") on table public."map_markers" to anon;
grant REFERENCES ("map_id") on table public."map_markers" to anon;
grant REFERENCES ("visited") on table public."map_markers" to anon;
grant REFERENCES ("x") on table public."map_markers" to anon;
grant REFERENCES ("y") on table public."map_markers" to anon;
grant REFERENCES ("campaign_id") on table public."maps" to anon;
grant REFERENCES ("created_at") on table public."maps" to anon;
grant REFERENCES ("id") on table public."maps" to anon;
grant REFERENCES ("image_url") on table public."maps" to anon;
grant REFERENCES ("name") on table public."maps" to anon;
grant REFERENCES ("author") on table public."messages" to anon;
grant REFERENCES ("body") on table public."messages" to anon;
grant REFERENCES ("campaign_id") on table public."messages" to anon;
grant REFERENCES ("created_at") on table public."messages" to anon;
grant REFERENCES ("id") on table public."messages" to anon;
grant REFERENCES ("campaign_id") on table public."music_state" to anon;
grant REFERENCES ("id") on table public."music_state" to anon;
grant REFERENCES ("mood") on table public."music_state" to anon;
grant REFERENCES ("playing") on table public."music_state" to anon;
grant REFERENCES ("started_at") on table public."music_state" to anon;
grant REFERENCES ("started_by") on table public."music_state" to anon;
grant REFERENCES ("track") on table public."music_state" to anon;
grant REFERENCES ("updated_at") on table public."music_state" to anon;
grant REFERENCES ("area_map_url") on table public."npcs" to anon;
grant REFERENCES ("campaign_id") on table public."npcs" to anon;
grant REFERENCES ("created_at") on table public."npcs" to anon;
grant REFERENCES ("id") on table public."npcs" to anon;
grant REFERENCES ("image_url") on table public."npcs" to anon;
grant REFERENCES ("kind") on table public."npcs" to anon;
grant REFERENCES ("name") on table public."npcs" to anon;
grant REFERENCES ("notes") on table public."npcs" to anon;
grant REFERENCES ("visited") on table public."npcs" to anon;
grant REFERENCES ("active_campaign_id") on table public."parties" to anon;
grant REFERENCES ("created_at") on table public."parties" to anon;
grant REFERENCES ("created_by") on table public."parties" to anon;
grant REFERENCES ("id") on table public."parties" to anon;
grant REFERENCES ("is_public") on table public."parties" to anon;
grant REFERENCES ("join_code") on table public."parties" to anon;
grant REFERENCES ("name") on table public."parties" to anon;
grant REFERENCES ("created_at") on table public."party_kick_votes" to anon;
grant REFERENCES ("party_id") on table public."party_kick_votes" to anon;
grant REFERENCES ("target_user_id") on table public."party_kick_votes" to anon;
grant REFERENCES ("voter_user_id") on table public."party_kick_votes" to anon;
grant REFERENCES ("campaign_id") on table public."party_locations" to anon;
grant REFERENCES ("created_at") on table public."party_locations" to anon;
grant REFERENCES ("id") on table public."party_locations" to anon;
grant REFERENCES ("label") on table public."party_locations" to anon;
grant REFERENCES ("log_id") on table public."party_locations" to anon;
grant REFERENCES ("marker_id") on table public."party_locations" to anon;
grant REFERENCES ("joined_at") on table public."party_members" to anon;
grant REFERENCES ("party_id") on table public."party_members" to anon;
grant REFERENCES ("role") on table public."party_members" to anon;
grant REFERENCES ("user_id") on table public."party_members" to anon;
grant REFERENCES ("bio") on table public."profiles" to anon;
grant REFERENCES ("display_name") on table public."profiles" to anon;
grant REFERENCES ("looking_for") on table public."profiles" to anon;
grant REFERENCES ("updated_at") on table public."profiles" to anon;
grant REFERENCES ("user_id") on table public."profiles" to anon;
grant INSERT ("auth") on table public."push_subscriptions" to anon;
grant REFERENCES ("auth") on table public."push_subscriptions" to anon;
grant SELECT ("auth") on table public."push_subscriptions" to anon;
grant UPDATE ("auth") on table public."push_subscriptions" to anon;
grant INSERT ("campaign_id") on table public."push_subscriptions" to anon;
grant REFERENCES ("campaign_id") on table public."push_subscriptions" to anon;
grant SELECT ("campaign_id") on table public."push_subscriptions" to anon;
grant UPDATE ("campaign_id") on table public."push_subscriptions" to anon;
grant INSERT ("created_at") on table public."push_subscriptions" to anon;
grant REFERENCES ("created_at") on table public."push_subscriptions" to anon;
grant SELECT ("created_at") on table public."push_subscriptions" to anon;
grant UPDATE ("created_at") on table public."push_subscriptions" to anon;
grant INSERT ("enabled") on table public."push_subscriptions" to anon;
grant REFERENCES ("enabled") on table public."push_subscriptions" to anon;
grant SELECT ("enabled") on table public."push_subscriptions" to anon;
grant UPDATE ("enabled") on table public."push_subscriptions" to anon;
grant INSERT ("endpoint") on table public."push_subscriptions" to anon;
grant REFERENCES ("endpoint") on table public."push_subscriptions" to anon;
grant SELECT ("endpoint") on table public."push_subscriptions" to anon;
grant UPDATE ("endpoint") on table public."push_subscriptions" to anon;
grant INSERT ("id") on table public."push_subscriptions" to anon;
grant REFERENCES ("id") on table public."push_subscriptions" to anon;
grant SELECT ("id") on table public."push_subscriptions" to anon;
grant UPDATE ("id") on table public."push_subscriptions" to anon;
grant INSERT ("label") on table public."push_subscriptions" to anon;
grant REFERENCES ("label") on table public."push_subscriptions" to anon;
grant SELECT ("label") on table public."push_subscriptions" to anon;
grant UPDATE ("label") on table public."push_subscriptions" to anon;
grant INSERT ("p256dh") on table public."push_subscriptions" to anon;
grant REFERENCES ("p256dh") on table public."push_subscriptions" to anon;
grant SELECT ("p256dh") on table public."push_subscriptions" to anon;
grant UPDATE ("p256dh") on table public."push_subscriptions" to anon;
grant INSERT ("user_id") on table public."push_subscriptions" to anon;
grant REFERENCES ("user_id") on table public."push_subscriptions" to anon;
grant SELECT ("user_id") on table public."push_subscriptions" to anon;
grant UPDATE ("user_id") on table public."push_subscriptions" to anon;
grant REFERENCES ("campaign_id") on table public."quests" to anon;
grant REFERENCES ("created_at") on table public."quests" to anon;
grant REFERENCES ("description") on table public."quests" to anon;
grant REFERENCES ("id") on table public."quests" to anon;
grant REFERENCES ("status") on table public."quests" to anon;
grant REFERENCES ("title") on table public."quests" to anon;
grant REFERENCES ("campaign_id") on table public."rolls" to anon;
grant REFERENCES ("created_at") on table public."rolls" to anon;
grant REFERENCES ("detail") on table public."rolls" to anon;
grant REFERENCES ("id") on table public."rolls" to anon;
grant REFERENCES ("label") on table public."rolls" to anon;
grant REFERENCES ("result") on table public."rolls" to anon;
grant REFERENCES ("roller") on table public."rolls" to anon;
grant REFERENCES ("key") on table public."site_settings" to anon;
grant REFERENCES ("updated_at") on table public."site_settings" to anon;
grant REFERENCES ("value") on table public."site_settings" to anon;
grant REFERENCES ("created_at") on table public."starter_ratings" to anon;
grant REFERENCES ("rating") on table public."starter_ratings" to anon;
grant REFERENCES ("starter_id") on table public."starter_ratings" to anon;
grant REFERENCES ("updated_at") on table public."starter_ratings" to anon;
grant REFERENCES ("user_id") on table public."starter_ratings" to anon;
grant REFERENCES ("created_at") on table public."starters" to anon;
grant SELECT ("created_at") on table public."starters" to anon;
grant REFERENCES ("id") on table public."starters" to anon;
grant SELECT ("id") on table public."starters" to anon;
grant REFERENCES ("title") on table public."starters" to anon;
grant SELECT ("title") on table public."starters" to anon;
grant REFERENCES ("blurb") on table public."stories" to anon;
grant REFERENCES ("campaign_id") on table public."stories" to anon;
grant REFERENCES ("checklist") on table public."stories" to anon;
grant REFERENCES ("climax") on table public."stories" to anon;
grant REFERENCES ("created_at") on table public."stories" to anon;
grant REFERENCES ("dm_background") on table public."stories" to anon;
grant REFERENCES ("failure_condition") on table public."stories" to anon;
grant REFERENCES ("fields") on table public."stories" to anon;
grant REFERENCES ("hook") on table public."stories" to anon;
grant REFERENCES ("hook_alt") on table public."stories" to anon;
grant REFERENCES ("id") on table public."stories" to anon;
grant REFERENCES ("length") on table public."stories" to anon;
grant REFERENCES ("level_max") on table public."stories" to anon;
grant REFERENCES ("level_min") on table public."stories" to anon;
grant REFERENCES ("owner_id") on table public."stories" to anon;
grant REFERENCES ("party_size") on table public."stories" to anon;
grant REFERENCES ("players_know") on table public."stories" to anon;
grant REFERENCES ("premise") on table public."stories" to anon;
grant REFERENCES ("progression") on table public."stories" to anon;
grant REFERENCES ("rewards") on table public."stories" to anon;
grant REFERENCES ("setting") on table public."stories" to anon;
grant REFERENCES ("shared") on table public."stories" to anon;
grant REFERENCES ("shared_at") on table public."stories" to anon;
grant REFERENCES ("source_story_id") on table public."stories" to anon;
grant REFERENCES ("stakes") on table public."stories" to anon;
grant REFERENCES ("start_level") on table public."stories" to anon;
grant REFERENCES ("status") on table public."stories" to anon;
grant REFERENCES ("structure") on table public."stories" to anon;
grant REFERENCES ("title") on table public."stories" to anon;
grant REFERENCES ("tone") on table public."stories" to anon;
grant REFERENCES ("updated_at") on table public."stories" to anon;
grant REFERENCES ("villain_goal") on table public."stories" to anon;
grant REFERENCES ("villain_motive") on table public."stories" to anon;
grant REFERENCES ("villain_name") on table public."stories" to anon;
grant REFERENCES ("villain_plan") on table public."stories" to anon;
grant REFERENCES ("visibility") on table public."stories" to anon;
grant REFERENCES ("created_at") on table public."story_ratings" to anon;
grant REFERENCES ("rating") on table public."story_ratings" to anon;
grant REFERENCES ("story_id") on table public."story_ratings" to anon;
grant REFERENCES ("updated_at") on table public."story_ratings" to anon;
grant REFERENCES ("user_id") on table public."story_ratings" to anon;
grant INSERT ("created_at") on table public."admins" to authenticated;
grant REFERENCES ("created_at") on table public."admins" to authenticated;
grant SELECT ("created_at") on table public."admins" to authenticated;
grant UPDATE ("created_at") on table public."admins" to authenticated;
grant INSERT ("user_id") on table public."admins" to authenticated;
grant REFERENCES ("user_id") on table public."admins" to authenticated;
grant SELECT ("user_id") on table public."admins" to authenticated;
grant UPDATE ("user_id") on table public."admins" to authenticated;
grant SELECT ("enabled") on table public."ai_connections" to authenticated;
grant UPDATE ("enabled") on table public."ai_connections" to authenticated;
grant SELECT ("owner_id") on table public."ai_connections" to authenticated;
grant INSERT ("area_map_url") on table public."area_markers" to authenticated;
grant REFERENCES ("area_map_url") on table public."area_markers" to authenticated;
grant SELECT ("area_map_url") on table public."area_markers" to authenticated;
grant UPDATE ("area_map_url") on table public."area_markers" to authenticated;
grant INSERT ("campaign_id") on table public."area_markers" to authenticated;
grant REFERENCES ("campaign_id") on table public."area_markers" to authenticated;
grant SELECT ("campaign_id") on table public."area_markers" to authenticated;
grant UPDATE ("campaign_id") on table public."area_markers" to authenticated;
grant INSERT ("created_at") on table public."area_markers" to authenticated;
grant REFERENCES ("created_at") on table public."area_markers" to authenticated;
grant SELECT ("created_at") on table public."area_markers" to authenticated;
grant UPDATE ("created_at") on table public."area_markers" to authenticated;
grant INSERT ("grid_x") on table public."area_markers" to authenticated;
grant REFERENCES ("grid_x") on table public."area_markers" to authenticated;
grant SELECT ("grid_x") on table public."area_markers" to authenticated;
grant UPDATE ("grid_x") on table public."area_markers" to authenticated;
grant INSERT ("grid_y") on table public."area_markers" to authenticated;
grant REFERENCES ("grid_y") on table public."area_markers" to authenticated;
grant SELECT ("grid_y") on table public."area_markers" to authenticated;
grant UPDATE ("grid_y") on table public."area_markers" to authenticated;
grant INSERT ("id") on table public."area_markers" to authenticated;
grant REFERENCES ("id") on table public."area_markers" to authenticated;
grant SELECT ("id") on table public."area_markers" to authenticated;
grant UPDATE ("id") on table public."area_markers" to authenticated;
grant INSERT ("kind") on table public."area_markers" to authenticated;
grant REFERENCES ("kind") on table public."area_markers" to authenticated;
grant SELECT ("kind") on table public."area_markers" to authenticated;
grant UPDATE ("kind") on table public."area_markers" to authenticated;
grant INSERT ("label") on table public."area_markers" to authenticated;
grant REFERENCES ("label") on table public."area_markers" to authenticated;
grant SELECT ("label") on table public."area_markers" to authenticated;
grant UPDATE ("label") on table public."area_markers" to authenticated;
grant INSERT ("area_map_url") on table public."battle_state" to authenticated;
grant REFERENCES ("area_map_url") on table public."battle_state" to authenticated;
grant SELECT ("area_map_url") on table public."battle_state" to authenticated;
grant UPDATE ("area_map_url") on table public."battle_state" to authenticated;
grant INSERT ("campaign_id") on table public."battle_state" to authenticated;
grant REFERENCES ("campaign_id") on table public."battle_state" to authenticated;
grant SELECT ("campaign_id") on table public."battle_state" to authenticated;
grant UPDATE ("campaign_id") on table public."battle_state" to authenticated;
grant INSERT ("current_combatant_id") on table public."battle_state" to authenticated;
grant REFERENCES ("current_combatant_id") on table public."battle_state" to authenticated;
grant SELECT ("current_combatant_id") on table public."battle_state" to authenticated;
grant UPDATE ("current_combatant_id") on table public."battle_state" to authenticated;
grant INSERT ("id") on table public."battle_state" to authenticated;
grant REFERENCES ("id") on table public."battle_state" to authenticated;
grant SELECT ("id") on table public."battle_state" to authenticated;
grant UPDATE ("id") on table public."battle_state" to authenticated;
grant INSERT ("round") on table public."battle_state" to authenticated;
grant REFERENCES ("round") on table public."battle_state" to authenticated;
grant SELECT ("round") on table public."battle_state" to authenticated;
grant UPDATE ("round") on table public."battle_state" to authenticated;
grant INSERT ("updated_at") on table public."battle_state" to authenticated;
grant REFERENCES ("updated_at") on table public."battle_state" to authenticated;
grant SELECT ("updated_at") on table public."battle_state" to authenticated;
grant UPDATE ("updated_at") on table public."battle_state" to authenticated;
grant INSERT ("campaign_id") on table public."campaign_invites" to authenticated;
grant REFERENCES ("campaign_id") on table public."campaign_invites" to authenticated;
grant SELECT ("campaign_id") on table public."campaign_invites" to authenticated;
grant UPDATE ("campaign_id") on table public."campaign_invites" to authenticated;
grant INSERT ("campaign_name") on table public."campaign_invites" to authenticated;
grant REFERENCES ("campaign_name") on table public."campaign_invites" to authenticated;
grant SELECT ("campaign_name") on table public."campaign_invites" to authenticated;
grant UPDATE ("campaign_name") on table public."campaign_invites" to authenticated;
grant INSERT ("created_at") on table public."campaign_invites" to authenticated;
grant REFERENCES ("created_at") on table public."campaign_invites" to authenticated;
grant SELECT ("created_at") on table public."campaign_invites" to authenticated;
grant UPDATE ("created_at") on table public."campaign_invites" to authenticated;
grant INSERT ("from_user_id") on table public."campaign_invites" to authenticated;
grant REFERENCES ("from_user_id") on table public."campaign_invites" to authenticated;
grant SELECT ("from_user_id") on table public."campaign_invites" to authenticated;
grant UPDATE ("from_user_id") on table public."campaign_invites" to authenticated;
grant INSERT ("id") on table public."campaign_invites" to authenticated;
grant REFERENCES ("id") on table public."campaign_invites" to authenticated;
grant SELECT ("id") on table public."campaign_invites" to authenticated;
grant UPDATE ("id") on table public."campaign_invites" to authenticated;
grant INSERT ("responded_at") on table public."campaign_invites" to authenticated;
grant REFERENCES ("responded_at") on table public."campaign_invites" to authenticated;
grant SELECT ("responded_at") on table public."campaign_invites" to authenticated;
grant UPDATE ("responded_at") on table public."campaign_invites" to authenticated;
grant INSERT ("status") on table public."campaign_invites" to authenticated;
grant REFERENCES ("status") on table public."campaign_invites" to authenticated;
grant SELECT ("status") on table public."campaign_invites" to authenticated;
grant UPDATE ("status") on table public."campaign_invites" to authenticated;
grant INSERT ("to_user_id") on table public."campaign_invites" to authenticated;
grant REFERENCES ("to_user_id") on table public."campaign_invites" to authenticated;
grant SELECT ("to_user_id") on table public."campaign_invites" to authenticated;
grant UPDATE ("to_user_id") on table public."campaign_invites" to authenticated;
grant INSERT ("campaign_id") on table public."campaign_members" to authenticated;
grant REFERENCES ("campaign_id") on table public."campaign_members" to authenticated;
grant SELECT ("campaign_id") on table public."campaign_members" to authenticated;
grant UPDATE ("campaign_id") on table public."campaign_members" to authenticated;
grant INSERT ("joined_at") on table public."campaign_members" to authenticated;
grant REFERENCES ("joined_at") on table public."campaign_members" to authenticated;
grant SELECT ("joined_at") on table public."campaign_members" to authenticated;
grant UPDATE ("joined_at") on table public."campaign_members" to authenticated;
grant INSERT ("role") on table public."campaign_members" to authenticated;
grant REFERENCES ("role") on table public."campaign_members" to authenticated;
grant SELECT ("role") on table public."campaign_members" to authenticated;
grant UPDATE ("role") on table public."campaign_members" to authenticated;
grant INSERT ("user_id") on table public."campaign_members" to authenticated;
grant REFERENCES ("user_id") on table public."campaign_members" to authenticated;
grant SELECT ("user_id") on table public."campaign_members" to authenticated;
grant UPDATE ("user_id") on table public."campaign_members" to authenticated;
grant INSERT ("campaign_id") on table public."campaign_players" to authenticated;
grant REFERENCES ("campaign_id") on table public."campaign_players" to authenticated;
grant SELECT ("campaign_id") on table public."campaign_players" to authenticated;
grant UPDATE ("campaign_id") on table public."campaign_players" to authenticated;
grant INSERT ("joined_at") on table public."campaign_players" to authenticated;
grant REFERENCES ("joined_at") on table public."campaign_players" to authenticated;
grant SELECT ("joined_at") on table public."campaign_players" to authenticated;
grant UPDATE ("joined_at") on table public."campaign_players" to authenticated;
grant INSERT ("left_at") on table public."campaign_players" to authenticated;
grant REFERENCES ("left_at") on table public."campaign_players" to authenticated;
grant SELECT ("left_at") on table public."campaign_players" to authenticated;
grant UPDATE ("left_at") on table public."campaign_players" to authenticated;
grant INSERT ("user_id") on table public."campaign_players" to authenticated;
grant REFERENCES ("user_id") on table public."campaign_players" to authenticated;
grant SELECT ("user_id") on table public."campaign_players" to authenticated;
grant UPDATE ("user_id") on table public."campaign_players" to authenticated;
grant REFERENCES ("campaign_id") on table public."campaign_ratings" to authenticated;
grant SELECT ("campaign_id") on table public."campaign_ratings" to authenticated;
grant REFERENCES ("created_at") on table public."campaign_ratings" to authenticated;
grant SELECT ("created_at") on table public."campaign_ratings" to authenticated;
grant REFERENCES ("rating") on table public."campaign_ratings" to authenticated;
grant SELECT ("rating") on table public."campaign_ratings" to authenticated;
grant REFERENCES ("updated_at") on table public."campaign_ratings" to authenticated;
grant SELECT ("updated_at") on table public."campaign_ratings" to authenticated;
grant REFERENCES ("user_id") on table public."campaign_ratings" to authenticated;
grant SELECT ("user_id") on table public."campaign_ratings" to authenticated;
grant INSERT ("categories") on table public."campaigns" to authenticated;
grant REFERENCES ("categories") on table public."campaigns" to authenticated;
grant SELECT ("categories") on table public."campaigns" to authenticated;
grant UPDATE ("categories") on table public."campaigns" to authenticated;
grant INSERT ("completed_at") on table public."campaigns" to authenticated;
grant REFERENCES ("completed_at") on table public."campaigns" to authenticated;
grant SELECT ("completed_at") on table public."campaigns" to authenticated;
grant UPDATE ("completed_at") on table public."campaigns" to authenticated;
grant INSERT ("created_at") on table public."campaigns" to authenticated;
grant REFERENCES ("created_at") on table public."campaigns" to authenticated;
grant SELECT ("created_at") on table public."campaigns" to authenticated;
grant UPDATE ("created_at") on table public."campaigns" to authenticated;
grant INSERT ("id") on table public."campaigns" to authenticated;
grant REFERENCES ("id") on table public."campaigns" to authenticated;
grant SELECT ("id") on table public."campaigns" to authenticated;
grant UPDATE ("id") on table public."campaigns" to authenticated;
grant INSERT ("is_public") on table public."campaigns" to authenticated;
grant REFERENCES ("is_public") on table public."campaigns" to authenticated;
grant SELECT ("is_public") on table public."campaigns" to authenticated;
grant UPDATE ("is_public") on table public."campaigns" to authenticated;
grant INSERT ("join_code") on table public."campaigns" to authenticated;
grant REFERENCES ("join_code") on table public."campaigns" to authenticated;
grant SELECT ("join_code") on table public."campaigns" to authenticated;
grant UPDATE ("join_code") on table public."campaigns" to authenticated;
grant INSERT ("name") on table public."campaigns" to authenticated;
grant REFERENCES ("name") on table public."campaigns" to authenticated;
grant SELECT ("name") on table public."campaigns" to authenticated;
grant UPDATE ("name") on table public."campaigns" to authenticated;
grant INSERT ("owner_id") on table public."campaigns" to authenticated;
grant REFERENCES ("owner_id") on table public."campaigns" to authenticated;
grant SELECT ("owner_id") on table public."campaigns" to authenticated;
grant UPDATE ("owner_id") on table public."campaigns" to authenticated;
grant INSERT ("party_id") on table public."campaigns" to authenticated;
grant REFERENCES ("party_id") on table public."campaigns" to authenticated;
grant SELECT ("party_id") on table public."campaigns" to authenticated;
grant UPDATE ("party_id") on table public."campaigns" to authenticated;
grant INSERT ("starter_id") on table public."campaigns" to authenticated;
grant REFERENCES ("starter_id") on table public."campaigns" to authenticated;
grant SELECT ("starter_id") on table public."campaigns" to authenticated;
grant UPDATE ("starter_id") on table public."campaigns" to authenticated;
grant REFERENCES ("amount") on table public."character_changes" to authenticated;
grant SELECT ("amount") on table public."character_changes" to authenticated;
grant REFERENCES ("campaign_id") on table public."character_changes" to authenticated;
grant SELECT ("campaign_id") on table public."character_changes" to authenticated;
grant REFERENCES ("character_id") on table public."character_changes" to authenticated;
grant SELECT ("character_id") on table public."character_changes" to authenticated;
grant REFERENCES ("created_at") on table public."character_changes" to authenticated;
grant SELECT ("created_at") on table public."character_changes" to authenticated;
grant REFERENCES ("detail") on table public."character_changes" to authenticated;
grant SELECT ("detail") on table public."character_changes" to authenticated;
grant REFERENCES ("id") on table public."character_changes" to authenticated;
grant SELECT ("id") on table public."character_changes" to authenticated;
grant REFERENCES ("kind") on table public."character_changes" to authenticated;
grant SELECT ("kind") on table public."character_changes" to authenticated;
grant REFERENCES ("meta") on table public."character_changes" to authenticated;
grant SELECT ("meta") on table public."character_changes" to authenticated;
grant REFERENCES ("source") on table public."character_changes" to authenticated;
grant SELECT ("source") on table public."character_changes" to authenticated;
grant REFERENCES ("undone") on table public."character_changes" to authenticated;
grant SELECT ("undone") on table public."character_changes" to authenticated;
grant INSERT ("ac") on table public."characters" to authenticated;
grant REFERENCES ("ac") on table public."characters" to authenticated;
grant SELECT ("ac") on table public."characters" to authenticated;
grant UPDATE ("ac") on table public."characters" to authenticated;
grant INSERT ("alignment") on table public."characters" to authenticated;
grant REFERENCES ("alignment") on table public."characters" to authenticated;
grant SELECT ("alignment") on table public."characters" to authenticated;
grant UPDATE ("alignment") on table public."characters" to authenticated;
grant INSERT ("attacks") on table public."characters" to authenticated;
grant REFERENCES ("attacks") on table public."characters" to authenticated;
grant SELECT ("attacks") on table public."characters" to authenticated;
grant UPDATE ("attacks") on table public."characters" to authenticated;
grant INSERT ("background") on table public."characters" to authenticated;
grant REFERENCES ("background") on table public."characters" to authenticated;
grant SELECT ("background") on table public."characters" to authenticated;
grant UPDATE ("background") on table public."characters" to authenticated;
grant INSERT ("bonds") on table public."characters" to authenticated;
grant REFERENCES ("bonds") on table public."characters" to authenticated;
grant SELECT ("bonds") on table public."characters" to authenticated;
grant UPDATE ("bonds") on table public."characters" to authenticated;
grant INSERT ("campaign_id") on table public."characters" to authenticated;
grant REFERENCES ("campaign_id") on table public."characters" to authenticated;
grant SELECT ("campaign_id") on table public."characters" to authenticated;
grant UPDATE ("campaign_id") on table public."characters" to authenticated;
grant INSERT ("cha") on table public."characters" to authenticated;
grant REFERENCES ("cha") on table public."characters" to authenticated;
grant SELECT ("cha") on table public."characters" to authenticated;
grant UPDATE ("cha") on table public."characters" to authenticated;
grant INSERT ("class") on table public."characters" to authenticated;
grant REFERENCES ("class") on table public."characters" to authenticated;
grant SELECT ("class") on table public."characters" to authenticated;
grant UPDATE ("class") on table public."characters" to authenticated;
grant INSERT ("con") on table public."characters" to authenticated;
grant REFERENCES ("con") on table public."characters" to authenticated;
grant SELECT ("con") on table public."characters" to authenticated;
grant UPDATE ("con") on table public."characters" to authenticated;
grant INSERT ("death_save_failures") on table public."characters" to authenticated;
grant REFERENCES ("death_save_failures") on table public."characters" to authenticated;
grant SELECT ("death_save_failures") on table public."characters" to authenticated;
grant UPDATE ("death_save_failures") on table public."characters" to authenticated;
grant INSERT ("death_save_successes") on table public."characters" to authenticated;
grant REFERENCES ("death_save_successes") on table public."characters" to authenticated;
grant SELECT ("death_save_successes") on table public."characters" to authenticated;
grant UPDATE ("death_save_successes") on table public."characters" to authenticated;
grant INSERT ("dex") on table public."characters" to authenticated;
grant REFERENCES ("dex") on table public."characters" to authenticated;
grant SELECT ("dex") on table public."characters" to authenticated;
grant UPDATE ("dex") on table public."characters" to authenticated;
grant INSERT ("dismissed") on table public."characters" to authenticated;
grant REFERENCES ("dismissed") on table public."characters" to authenticated;
grant SELECT ("dismissed") on table public."characters" to authenticated;
grant UPDATE ("dismissed") on table public."characters" to authenticated;
grant INSERT ("features") on table public."characters" to authenticated;
grant REFERENCES ("features") on table public."characters" to authenticated;
grant SELECT ("features") on table public."characters" to authenticated;
grant UPDATE ("features") on table public."characters" to authenticated;
grant INSERT ("flaws") on table public."characters" to authenticated;
grant REFERENCES ("flaws") on table public."characters" to authenticated;
grant SELECT ("flaws") on table public."characters" to authenticated;
grant UPDATE ("flaws") on table public."characters" to authenticated;
grant INSERT ("gold") on table public."characters" to authenticated;
grant REFERENCES ("gold") on table public."characters" to authenticated;
grant SELECT ("gold") on table public."characters" to authenticated;
grant UPDATE ("gold") on table public."characters" to authenticated;
grant INSERT ("hit_dice_used") on table public."characters" to authenticated;
grant REFERENCES ("hit_dice_used") on table public."characters" to authenticated;
grant SELECT ("hit_dice_used") on table public."characters" to authenticated;
grant UPDATE ("hit_dice_used") on table public."characters" to authenticated;
grant INSERT ("hp") on table public."characters" to authenticated;
grant REFERENCES ("hp") on table public."characters" to authenticated;
grant SELECT ("hp") on table public."characters" to authenticated;
grant UPDATE ("hp") on table public."characters" to authenticated;
grant INSERT ("id") on table public."characters" to authenticated;
grant REFERENCES ("id") on table public."characters" to authenticated;
grant SELECT ("id") on table public."characters" to authenticated;
grant UPDATE ("id") on table public."characters" to authenticated;
grant INSERT ("ideals") on table public."characters" to authenticated;
grant REFERENCES ("ideals") on table public."characters" to authenticated;
grant SELECT ("ideals") on table public."characters" to authenticated;
grant UPDATE ("ideals") on table public."characters" to authenticated;
grant INSERT ("image_url") on table public."characters" to authenticated;
grant REFERENCES ("image_url") on table public."characters" to authenticated;
grant SELECT ("image_url") on table public."characters" to authenticated;
grant UPDATE ("image_url") on table public."characters" to authenticated;
grant INSERT ("int") on table public."characters" to authenticated;
grant REFERENCES ("int") on table public."characters" to authenticated;
grant SELECT ("int") on table public."characters" to authenticated;
grant UPDATE ("int") on table public."characters" to authenticated;
grant INSERT ("inventory") on table public."characters" to authenticated;
grant REFERENCES ("inventory") on table public."characters" to authenticated;
grant SELECT ("inventory") on table public."characters" to authenticated;
grant UPDATE ("inventory") on table public."characters" to authenticated;
grant INSERT ("join_mode") on table public."characters" to authenticated;
grant REFERENCES ("join_mode") on table public."characters" to authenticated;
grant SELECT ("join_mode") on table public."characters" to authenticated;
grant UPDATE ("join_mode") on table public."characters" to authenticated;
grant INSERT ("level") on table public."characters" to authenticated;
grant REFERENCES ("level") on table public."characters" to authenticated;
grant SELECT ("level") on table public."characters" to authenticated;
grant UPDATE ("level") on table public."characters" to authenticated;
grant INSERT ("max_hp") on table public."characters" to authenticated;
grant REFERENCES ("max_hp") on table public."characters" to authenticated;
grant SELECT ("max_hp") on table public."characters" to authenticated;
grant UPDATE ("max_hp") on table public."characters" to authenticated;
grant INSERT ("name") on table public."characters" to authenticated;
grant REFERENCES ("name") on table public."characters" to authenticated;
grant SELECT ("name") on table public."characters" to authenticated;
grant UPDATE ("name") on table public."characters" to authenticated;
grant INSERT ("notes") on table public."characters" to authenticated;
grant REFERENCES ("notes") on table public."characters" to authenticated;
grant SELECT ("notes") on table public."characters" to authenticated;
grant UPDATE ("notes") on table public."characters" to authenticated;
grant INSERT ("party_id") on table public."characters" to authenticated;
grant REFERENCES ("party_id") on table public."characters" to authenticated;
grant SELECT ("party_id") on table public."characters" to authenticated;
grant UPDATE ("party_id") on table public."characters" to authenticated;
grant INSERT ("personality_traits") on table public."characters" to authenticated;
grant REFERENCES ("personality_traits") on table public."characters" to authenticated;
grant SELECT ("personality_traits") on table public."characters" to authenticated;
grant UPDATE ("personality_traits") on table public."characters" to authenticated;
grant INSERT ("player") on table public."characters" to authenticated;
grant REFERENCES ("player") on table public."characters" to authenticated;
grant SELECT ("player") on table public."characters" to authenticated;
grant UPDATE ("player") on table public."characters" to authenticated;
grant INSERT ("race") on table public."characters" to authenticated;
grant REFERENCES ("race") on table public."characters" to authenticated;
grant SELECT ("race") on table public."characters" to authenticated;
grant UPDATE ("race") on table public."characters" to authenticated;
grant INSERT ("revision") on table public."characters" to authenticated;
grant REFERENCES ("revision") on table public."characters" to authenticated;
grant SELECT ("revision") on table public."characters" to authenticated;
grant UPDATE ("revision") on table public."characters" to authenticated;
grant INSERT ("skills") on table public."characters" to authenticated;
grant REFERENCES ("skills") on table public."characters" to authenticated;
grant SELECT ("skills") on table public."characters" to authenticated;
grant UPDATE ("skills") on table public."characters" to authenticated;
grant INSERT ("slots_used") on table public."characters" to authenticated;
grant REFERENCES ("slots_used") on table public."characters" to authenticated;
grant SELECT ("slots_used") on table public."characters" to authenticated;
grant UPDATE ("slots_used") on table public."characters" to authenticated;
grant INSERT ("spellbook") on table public."characters" to authenticated;
grant REFERENCES ("spellbook") on table public."characters" to authenticated;
grant SELECT ("spellbook") on table public."characters" to authenticated;
grant UPDATE ("spellbook") on table public."characters" to authenticated;
grant INSERT ("spells") on table public."characters" to authenticated;
grant REFERENCES ("spells") on table public."characters" to authenticated;
grant SELECT ("spells") on table public."characters" to authenticated;
grant UPDATE ("spells") on table public."characters" to authenticated;
grant INSERT ("status") on table public."characters" to authenticated;
grant REFERENCES ("status") on table public."characters" to authenticated;
grant SELECT ("status") on table public."characters" to authenticated;
grant UPDATE ("status") on table public."characters" to authenticated;
grant INSERT ("str") on table public."characters" to authenticated;
grant REFERENCES ("str") on table public."characters" to authenticated;
grant SELECT ("str") on table public."characters" to authenticated;
grant UPDATE ("str") on table public."characters" to authenticated;
grant INSERT ("temp_hp") on table public."characters" to authenticated;
grant REFERENCES ("temp_hp") on table public."characters" to authenticated;
grant SELECT ("temp_hp") on table public."characters" to authenticated;
grant UPDATE ("temp_hp") on table public."characters" to authenticated;
grant INSERT ("updated_at") on table public."characters" to authenticated;
grant REFERENCES ("updated_at") on table public."characters" to authenticated;
grant SELECT ("updated_at") on table public."characters" to authenticated;
grant UPDATE ("updated_at") on table public."characters" to authenticated;
grant INSERT ("user_id") on table public."characters" to authenticated;
grant REFERENCES ("user_id") on table public."characters" to authenticated;
grant SELECT ("user_id") on table public."characters" to authenticated;
grant UPDATE ("user_id") on table public."characters" to authenticated;
grant INSERT ("wis") on table public."characters" to authenticated;
grant REFERENCES ("wis") on table public."characters" to authenticated;
grant SELECT ("wis") on table public."characters" to authenticated;
grant UPDATE ("wis") on table public."characters" to authenticated;
grant INSERT ("xp") on table public."characters" to authenticated;
grant REFERENCES ("xp") on table public."characters" to authenticated;
grant SELECT ("xp") on table public."characters" to authenticated;
grant UPDATE ("xp") on table public."characters" to authenticated;
grant INSERT ("campaign_id") on table public."combatants" to authenticated;
grant REFERENCES ("campaign_id") on table public."combatants" to authenticated;
grant SELECT ("campaign_id") on table public."combatants" to authenticated;
grant UPDATE ("campaign_id") on table public."combatants" to authenticated;
grant INSERT ("character_id") on table public."combatants" to authenticated;
grant REFERENCES ("character_id") on table public."combatants" to authenticated;
grant SELECT ("character_id") on table public."combatants" to authenticated;
grant UPDATE ("character_id") on table public."combatants" to authenticated;
grant INSERT ("created_at") on table public."combatants" to authenticated;
grant REFERENCES ("created_at") on table public."combatants" to authenticated;
grant SELECT ("created_at") on table public."combatants" to authenticated;
grant UPDATE ("created_at") on table public."combatants" to authenticated;
grant INSERT ("grid_x") on table public."combatants" to authenticated;
grant REFERENCES ("grid_x") on table public."combatants" to authenticated;
grant SELECT ("grid_x") on table public."combatants" to authenticated;
grant UPDATE ("grid_x") on table public."combatants" to authenticated;
grant INSERT ("grid_y") on table public."combatants" to authenticated;
grant REFERENCES ("grid_y") on table public."combatants" to authenticated;
grant SELECT ("grid_y") on table public."combatants" to authenticated;
grant UPDATE ("grid_y") on table public."combatants" to authenticated;
grant INSERT ("hp") on table public."combatants" to authenticated;
grant REFERENCES ("hp") on table public."combatants" to authenticated;
grant SELECT ("hp") on table public."combatants" to authenticated;
grant UPDATE ("hp") on table public."combatants" to authenticated;
grant INSERT ("id") on table public."combatants" to authenticated;
grant REFERENCES ("id") on table public."combatants" to authenticated;
grant SELECT ("id") on table public."combatants" to authenticated;
grant UPDATE ("id") on table public."combatants" to authenticated;
grant INSERT ("initiative") on table public."combatants" to authenticated;
grant REFERENCES ("initiative") on table public."combatants" to authenticated;
grant SELECT ("initiative") on table public."combatants" to authenticated;
grant UPDATE ("initiative") on table public."combatants" to authenticated;
grant INSERT ("max_hp") on table public."combatants" to authenticated;
grant REFERENCES ("max_hp") on table public."combatants" to authenticated;
grant SELECT ("max_hp") on table public."combatants" to authenticated;
grant UPDATE ("max_hp") on table public."combatants" to authenticated;
grant INSERT ("name") on table public."combatants" to authenticated;
grant REFERENCES ("name") on table public."combatants" to authenticated;
grant SELECT ("name") on table public."combatants" to authenticated;
grant UPDATE ("name") on table public."combatants" to authenticated;
grant INSERT ("note") on table public."combatants" to authenticated;
grant REFERENCES ("note") on table public."combatants" to authenticated;
grant SELECT ("note") on table public."combatants" to authenticated;
grant UPDATE ("note") on table public."combatants" to authenticated;
grant INSERT ("side") on table public."combatants" to authenticated;
grant REFERENCES ("side") on table public."combatants" to authenticated;
grant SELECT ("side") on table public."combatants" to authenticated;
grant UPDATE ("side") on table public."combatants" to authenticated;
grant INSERT ("speed") on table public."combatants" to authenticated;
grant REFERENCES ("speed") on table public."combatants" to authenticated;
grant SELECT ("speed") on table public."combatants" to authenticated;
grant UPDATE ("speed") on table public."combatants" to authenticated;
grant INSERT ("campaign_id") on table public."dm_animations" to authenticated;
grant REFERENCES ("campaign_id") on table public."dm_animations" to authenticated;
grant SELECT ("campaign_id") on table public."dm_animations" to authenticated;
grant INSERT ("created_at") on table public."dm_animations" to authenticated;
grant REFERENCES ("created_at") on table public."dm_animations" to authenticated;
grant SELECT ("created_at") on table public."dm_animations" to authenticated;
grant INSERT ("effect") on table public."dm_animations" to authenticated;
grant REFERENCES ("effect") on table public."dm_animations" to authenticated;
grant SELECT ("effect") on table public."dm_animations" to authenticated;
grant UPDATE ("effect") on table public."dm_animations" to authenticated;
grant INSERT ("id") on table public."dm_animations" to authenticated;
grant REFERENCES ("id") on table public."dm_animations" to authenticated;
grant SELECT ("id") on table public."dm_animations" to authenticated;
grant INSERT ("name") on table public."dm_animations" to authenticated;
grant REFERENCES ("name") on table public."dm_animations" to authenticated;
grant SELECT ("name") on table public."dm_animations" to authenticated;
grant UPDATE ("name") on table public."dm_animations" to authenticated;
grant INSERT ("owner_id") on table public."dm_animations" to authenticated;
grant REFERENCES ("owner_id") on table public."dm_animations" to authenticated;
grant SELECT ("owner_id") on table public."dm_animations" to authenticated;
grant INSERT ("text") on table public."dm_animations" to authenticated;
grant REFERENCES ("text") on table public."dm_animations" to authenticated;
grant SELECT ("text") on table public."dm_animations" to authenticated;
grant UPDATE ("text") on table public."dm_animations" to authenticated;
grant REFERENCES ("animation_id") on table public."dm_events" to authenticated;
grant SELECT ("animation_id") on table public."dm_events" to authenticated;
grant REFERENCES ("campaign_id") on table public."dm_events" to authenticated;
grant SELECT ("campaign_id") on table public."dm_events" to authenticated;
grant REFERENCES ("created_at") on table public."dm_events" to authenticated;
grant SELECT ("created_at") on table public."dm_events" to authenticated;
grant REFERENCES ("created_by") on table public."dm_events" to authenticated;
grant SELECT ("created_by") on table public."dm_events" to authenticated;
grant REFERENCES ("effect") on table public."dm_events" to authenticated;
grant SELECT ("effect") on table public."dm_events" to authenticated;
grant REFERENCES ("id") on table public."dm_events" to authenticated;
grant SELECT ("id") on table public."dm_events" to authenticated;
grant REFERENCES ("kind") on table public."dm_events" to authenticated;
grant SELECT ("kind") on table public."dm_events" to authenticated;
grant REFERENCES ("target_character") on table public."dm_events" to authenticated;
grant SELECT ("target_character") on table public."dm_events" to authenticated;
grant REFERENCES ("target_combatant") on table public."dm_events" to authenticated;
grant SELECT ("target_combatant") on table public."dm_events" to authenticated;
grant REFERENCES ("text") on table public."dm_events" to authenticated;
grant SELECT ("text") on table public."dm_events" to authenticated;
grant INSERT ("created_at") on table public."friend_requests" to authenticated;
grant REFERENCES ("created_at") on table public."friend_requests" to authenticated;
grant SELECT ("created_at") on table public."friend_requests" to authenticated;
grant UPDATE ("created_at") on table public."friend_requests" to authenticated;
grant INSERT ("from_user_id") on table public."friend_requests" to authenticated;
grant REFERENCES ("from_user_id") on table public."friend_requests" to authenticated;
grant SELECT ("from_user_id") on table public."friend_requests" to authenticated;
grant UPDATE ("from_user_id") on table public."friend_requests" to authenticated;
grant INSERT ("id") on table public."friend_requests" to authenticated;
grant REFERENCES ("id") on table public."friend_requests" to authenticated;
grant SELECT ("id") on table public."friend_requests" to authenticated;
grant UPDATE ("id") on table public."friend_requests" to authenticated;
grant INSERT ("responded_at") on table public."friend_requests" to authenticated;
grant REFERENCES ("responded_at") on table public."friend_requests" to authenticated;
grant SELECT ("responded_at") on table public."friend_requests" to authenticated;
grant UPDATE ("responded_at") on table public."friend_requests" to authenticated;
grant INSERT ("status") on table public."friend_requests" to authenticated;
grant REFERENCES ("status") on table public."friend_requests" to authenticated;
grant SELECT ("status") on table public."friend_requests" to authenticated;
grant UPDATE ("status") on table public."friend_requests" to authenticated;
grant INSERT ("to_user_id") on table public."friend_requests" to authenticated;
grant REFERENCES ("to_user_id") on table public."friend_requests" to authenticated;
grant SELECT ("to_user_id") on table public."friend_requests" to authenticated;
grant UPDATE ("to_user_id") on table public."friend_requests" to authenticated;
grant INSERT ("created_at") on table public."friendships" to authenticated;
grant REFERENCES ("created_at") on table public."friendships" to authenticated;
grant SELECT ("created_at") on table public."friendships" to authenticated;
grant UPDATE ("created_at") on table public."friendships" to authenticated;
grant INSERT ("friend_id") on table public."friendships" to authenticated;
grant REFERENCES ("friend_id") on table public."friendships" to authenticated;
grant SELECT ("friend_id") on table public."friendships" to authenticated;
grant UPDATE ("friend_id") on table public."friendships" to authenticated;
grant INSERT ("user_id") on table public."friendships" to authenticated;
grant REFERENCES ("user_id") on table public."friendships" to authenticated;
grant SELECT ("user_id") on table public."friendships" to authenticated;
grant UPDATE ("user_id") on table public."friendships" to authenticated;
grant INSERT ("amount") on table public."log_effects" to authenticated;
grant REFERENCES ("amount") on table public."log_effects" to authenticated;
grant SELECT ("amount") on table public."log_effects" to authenticated;
grant UPDATE ("amount") on table public."log_effects" to authenticated;
grant INSERT ("campaign_id") on table public."log_effects" to authenticated;
grant REFERENCES ("campaign_id") on table public."log_effects" to authenticated;
grant SELECT ("campaign_id") on table public."log_effects" to authenticated;
grant UPDATE ("campaign_id") on table public."log_effects" to authenticated;
grant INSERT ("created_at") on table public."log_effects" to authenticated;
grant REFERENCES ("created_at") on table public."log_effects" to authenticated;
grant SELECT ("created_at") on table public."log_effects" to authenticated;
grant UPDATE ("created_at") on table public."log_effects" to authenticated;
grant INSERT ("id") on table public."log_effects" to authenticated;
grant REFERENCES ("id") on table public."log_effects" to authenticated;
grant SELECT ("id") on table public."log_effects" to authenticated;
grant UPDATE ("id") on table public."log_effects" to authenticated;
grant INSERT ("item") on table public."log_effects" to authenticated;
grant REFERENCES ("item") on table public."log_effects" to authenticated;
grant SELECT ("item") on table public."log_effects" to authenticated;
grant UPDATE ("item") on table public."log_effects" to authenticated;
grant INSERT ("kind") on table public."log_effects" to authenticated;
grant REFERENCES ("kind") on table public."log_effects" to authenticated;
grant SELECT ("kind") on table public."log_effects" to authenticated;
grant UPDATE ("kind") on table public."log_effects" to authenticated;
grant INSERT ("log_id") on table public."log_effects" to authenticated;
grant REFERENCES ("log_id") on table public."log_effects" to authenticated;
grant SELECT ("log_id") on table public."log_effects" to authenticated;
grant UPDATE ("log_id") on table public."log_effects" to authenticated;
grant INSERT ("target") on table public."log_effects" to authenticated;
grant REFERENCES ("target") on table public."log_effects" to authenticated;
grant SELECT ("target") on table public."log_effects" to authenticated;
grant UPDATE ("target") on table public."log_effects" to authenticated;
grant INSERT ("area_map_url") on table public."log_entries" to authenticated;
grant REFERENCES ("area_map_url") on table public."log_entries" to authenticated;
grant SELECT ("area_map_url") on table public."log_entries" to authenticated;
grant UPDATE ("area_map_url") on table public."log_entries" to authenticated;
grant INSERT ("body") on table public."log_entries" to authenticated;
grant REFERENCES ("body") on table public."log_entries" to authenticated;
grant SELECT ("body") on table public."log_entries" to authenticated;
grant UPDATE ("body") on table public."log_entries" to authenticated;
grant INSERT ("campaign_id") on table public."log_entries" to authenticated;
grant REFERENCES ("campaign_id") on table public."log_entries" to authenticated;
grant SELECT ("campaign_id") on table public."log_entries" to authenticated;
grant UPDATE ("campaign_id") on table public."log_entries" to authenticated;
grant INSERT ("created_at") on table public."log_entries" to authenticated;
grant REFERENCES ("created_at") on table public."log_entries" to authenticated;
grant SELECT ("created_at") on table public."log_entries" to authenticated;
grant UPDATE ("created_at") on table public."log_entries" to authenticated;
grant INSERT ("id") on table public."log_entries" to authenticated;
grant REFERENCES ("id") on table public."log_entries" to authenticated;
grant SELECT ("id") on table public."log_entries" to authenticated;
grant UPDATE ("id") on table public."log_entries" to authenticated;
grant INSERT ("is_mechanics") on table public."log_entries" to authenticated;
grant REFERENCES ("is_mechanics") on table public."log_entries" to authenticated;
grant SELECT ("is_mechanics") on table public."log_entries" to authenticated;
grant UPDATE ("is_mechanics") on table public."log_entries" to authenticated;
grant INSERT ("title") on table public."log_entries" to authenticated;
grant REFERENCES ("title") on table public."log_entries" to authenticated;
grant SELECT ("title") on table public."log_entries" to authenticated;
grant UPDATE ("title") on table public."log_entries" to authenticated;
grant INSERT ("campaign_id") on table public."map_cells" to authenticated;
grant REFERENCES ("campaign_id") on table public."map_cells" to authenticated;
grant SELECT ("campaign_id") on table public."map_cells" to authenticated;
grant UPDATE ("campaign_id") on table public."map_cells" to authenticated;
grant INSERT ("created_at") on table public."map_cells" to authenticated;
grant REFERENCES ("created_at") on table public."map_cells" to authenticated;
grant SELECT ("created_at") on table public."map_cells" to authenticated;
grant UPDATE ("created_at") on table public."map_cells" to authenticated;
grant INSERT ("id") on table public."map_cells" to authenticated;
grant REFERENCES ("id") on table public."map_cells" to authenticated;
grant SELECT ("id") on table public."map_cells" to authenticated;
grant UPDATE ("id") on table public."map_cells" to authenticated;
grant INSERT ("map_id") on table public."map_cells" to authenticated;
grant REFERENCES ("map_id") on table public."map_cells" to authenticated;
grant SELECT ("map_id") on table public."map_cells" to authenticated;
grant UPDATE ("map_id") on table public."map_cells" to authenticated;
grant INSERT ("revealed") on table public."map_cells" to authenticated;
grant REFERENCES ("revealed") on table public."map_cells" to authenticated;
grant SELECT ("revealed") on table public."map_cells" to authenticated;
grant UPDATE ("revealed") on table public."map_cells" to authenticated;
grant INSERT ("x") on table public."map_cells" to authenticated;
grant REFERENCES ("x") on table public."map_cells" to authenticated;
grant SELECT ("x") on table public."map_cells" to authenticated;
grant UPDATE ("x") on table public."map_cells" to authenticated;
grant INSERT ("y") on table public."map_cells" to authenticated;
grant REFERENCES ("y") on table public."map_cells" to authenticated;
grant SELECT ("y") on table public."map_cells" to authenticated;
grant UPDATE ("y") on table public."map_cells" to authenticated;
grant INSERT ("area_map_url") on table public."map_markers" to authenticated;
grant REFERENCES ("area_map_url") on table public."map_markers" to authenticated;
grant SELECT ("area_map_url") on table public."map_markers" to authenticated;
grant UPDATE ("area_map_url") on table public."map_markers" to authenticated;
grant INSERT ("campaign_id") on table public."map_markers" to authenticated;
grant REFERENCES ("campaign_id") on table public."map_markers" to authenticated;
grant SELECT ("campaign_id") on table public."map_markers" to authenticated;
grant UPDATE ("campaign_id") on table public."map_markers" to authenticated;
grant INSERT ("created_at") on table public."map_markers" to authenticated;
grant REFERENCES ("created_at") on table public."map_markers" to authenticated;
grant SELECT ("created_at") on table public."map_markers" to authenticated;
grant UPDATE ("created_at") on table public."map_markers" to authenticated;
grant INSERT ("id") on table public."map_markers" to authenticated;
grant REFERENCES ("id") on table public."map_markers" to authenticated;
grant SELECT ("id") on table public."map_markers" to authenticated;
grant UPDATE ("id") on table public."map_markers" to authenticated;
grant INSERT ("kind") on table public."map_markers" to authenticated;
grant REFERENCES ("kind") on table public."map_markers" to authenticated;
grant SELECT ("kind") on table public."map_markers" to authenticated;
grant UPDATE ("kind") on table public."map_markers" to authenticated;
grant INSERT ("label") on table public."map_markers" to authenticated;
grant REFERENCES ("label") on table public."map_markers" to authenticated;
grant SELECT ("label") on table public."map_markers" to authenticated;
grant UPDATE ("label") on table public."map_markers" to authenticated;
grant INSERT ("map_id") on table public."map_markers" to authenticated;
grant REFERENCES ("map_id") on table public."map_markers" to authenticated;
grant SELECT ("map_id") on table public."map_markers" to authenticated;
grant UPDATE ("map_id") on table public."map_markers" to authenticated;
grant INSERT ("visited") on table public."map_markers" to authenticated;
grant REFERENCES ("visited") on table public."map_markers" to authenticated;
grant SELECT ("visited") on table public."map_markers" to authenticated;
grant UPDATE ("visited") on table public."map_markers" to authenticated;
grant INSERT ("x") on table public."map_markers" to authenticated;
grant REFERENCES ("x") on table public."map_markers" to authenticated;
grant SELECT ("x") on table public."map_markers" to authenticated;
grant UPDATE ("x") on table public."map_markers" to authenticated;
grant INSERT ("y") on table public."map_markers" to authenticated;
grant REFERENCES ("y") on table public."map_markers" to authenticated;
grant SELECT ("y") on table public."map_markers" to authenticated;
grant UPDATE ("y") on table public."map_markers" to authenticated;
grant INSERT ("campaign_id") on table public."maps" to authenticated;
grant REFERENCES ("campaign_id") on table public."maps" to authenticated;
grant SELECT ("campaign_id") on table public."maps" to authenticated;
grant UPDATE ("campaign_id") on table public."maps" to authenticated;
grant INSERT ("created_at") on table public."maps" to authenticated;
grant REFERENCES ("created_at") on table public."maps" to authenticated;
grant SELECT ("created_at") on table public."maps" to authenticated;
grant UPDATE ("created_at") on table public."maps" to authenticated;
grant INSERT ("id") on table public."maps" to authenticated;
grant REFERENCES ("id") on table public."maps" to authenticated;
grant SELECT ("id") on table public."maps" to authenticated;
grant UPDATE ("id") on table public."maps" to authenticated;
grant INSERT ("image_url") on table public."maps" to authenticated;
grant REFERENCES ("image_url") on table public."maps" to authenticated;
grant SELECT ("image_url") on table public."maps" to authenticated;
grant UPDATE ("image_url") on table public."maps" to authenticated;
grant INSERT ("name") on table public."maps" to authenticated;
grant REFERENCES ("name") on table public."maps" to authenticated;
grant SELECT ("name") on table public."maps" to authenticated;
grant UPDATE ("name") on table public."maps" to authenticated;
grant INSERT ("author") on table public."messages" to authenticated;
grant REFERENCES ("author") on table public."messages" to authenticated;
grant SELECT ("author") on table public."messages" to authenticated;
grant UPDATE ("author") on table public."messages" to authenticated;
grant INSERT ("body") on table public."messages" to authenticated;
grant REFERENCES ("body") on table public."messages" to authenticated;
grant SELECT ("body") on table public."messages" to authenticated;
grant UPDATE ("body") on table public."messages" to authenticated;
grant INSERT ("campaign_id") on table public."messages" to authenticated;
grant REFERENCES ("campaign_id") on table public."messages" to authenticated;
grant SELECT ("campaign_id") on table public."messages" to authenticated;
grant UPDATE ("campaign_id") on table public."messages" to authenticated;
grant INSERT ("created_at") on table public."messages" to authenticated;
grant REFERENCES ("created_at") on table public."messages" to authenticated;
grant SELECT ("created_at") on table public."messages" to authenticated;
grant UPDATE ("created_at") on table public."messages" to authenticated;
grant INSERT ("id") on table public."messages" to authenticated;
grant REFERENCES ("id") on table public."messages" to authenticated;
grant SELECT ("id") on table public."messages" to authenticated;
grant UPDATE ("id") on table public."messages" to authenticated;
grant INSERT ("campaign_id") on table public."music_state" to authenticated;
grant REFERENCES ("campaign_id") on table public."music_state" to authenticated;
grant SELECT ("campaign_id") on table public."music_state" to authenticated;
grant UPDATE ("campaign_id") on table public."music_state" to authenticated;
grant INSERT ("id") on table public."music_state" to authenticated;
grant REFERENCES ("id") on table public."music_state" to authenticated;
grant SELECT ("id") on table public."music_state" to authenticated;
grant UPDATE ("id") on table public."music_state" to authenticated;
grant INSERT ("mood") on table public."music_state" to authenticated;
grant REFERENCES ("mood") on table public."music_state" to authenticated;
grant SELECT ("mood") on table public."music_state" to authenticated;
grant UPDATE ("mood") on table public."music_state" to authenticated;
grant INSERT ("playing") on table public."music_state" to authenticated;
grant REFERENCES ("playing") on table public."music_state" to authenticated;
grant SELECT ("playing") on table public."music_state" to authenticated;
grant UPDATE ("playing") on table public."music_state" to authenticated;
grant INSERT ("started_at") on table public."music_state" to authenticated;
grant REFERENCES ("started_at") on table public."music_state" to authenticated;
grant SELECT ("started_at") on table public."music_state" to authenticated;
grant UPDATE ("started_at") on table public."music_state" to authenticated;
grant INSERT ("started_by") on table public."music_state" to authenticated;
grant REFERENCES ("started_by") on table public."music_state" to authenticated;
grant SELECT ("started_by") on table public."music_state" to authenticated;
grant UPDATE ("started_by") on table public."music_state" to authenticated;
grant INSERT ("track") on table public."music_state" to authenticated;
grant REFERENCES ("track") on table public."music_state" to authenticated;
grant SELECT ("track") on table public."music_state" to authenticated;
grant UPDATE ("track") on table public."music_state" to authenticated;
grant INSERT ("updated_at") on table public."music_state" to authenticated;
grant REFERENCES ("updated_at") on table public."music_state" to authenticated;
grant SELECT ("updated_at") on table public."music_state" to authenticated;
grant UPDATE ("updated_at") on table public."music_state" to authenticated;
grant INSERT ("area_map_url") on table public."npcs" to authenticated;
grant REFERENCES ("area_map_url") on table public."npcs" to authenticated;
grant SELECT ("area_map_url") on table public."npcs" to authenticated;
grant UPDATE ("area_map_url") on table public."npcs" to authenticated;
grant INSERT ("campaign_id") on table public."npcs" to authenticated;
grant REFERENCES ("campaign_id") on table public."npcs" to authenticated;
grant SELECT ("campaign_id") on table public."npcs" to authenticated;
grant UPDATE ("campaign_id") on table public."npcs" to authenticated;
grant INSERT ("created_at") on table public."npcs" to authenticated;
grant REFERENCES ("created_at") on table public."npcs" to authenticated;
grant SELECT ("created_at") on table public."npcs" to authenticated;
grant UPDATE ("created_at") on table public."npcs" to authenticated;
grant INSERT ("id") on table public."npcs" to authenticated;
grant REFERENCES ("id") on table public."npcs" to authenticated;
grant SELECT ("id") on table public."npcs" to authenticated;
grant UPDATE ("id") on table public."npcs" to authenticated;
grant INSERT ("image_url") on table public."npcs" to authenticated;
grant REFERENCES ("image_url") on table public."npcs" to authenticated;
grant SELECT ("image_url") on table public."npcs" to authenticated;
grant UPDATE ("image_url") on table public."npcs" to authenticated;
grant INSERT ("kind") on table public."npcs" to authenticated;
grant REFERENCES ("kind") on table public."npcs" to authenticated;
grant SELECT ("kind") on table public."npcs" to authenticated;
grant UPDATE ("kind") on table public."npcs" to authenticated;
grant INSERT ("name") on table public."npcs" to authenticated;
grant REFERENCES ("name") on table public."npcs" to authenticated;
grant SELECT ("name") on table public."npcs" to authenticated;
grant UPDATE ("name") on table public."npcs" to authenticated;
grant INSERT ("notes") on table public."npcs" to authenticated;
grant REFERENCES ("notes") on table public."npcs" to authenticated;
grant SELECT ("notes") on table public."npcs" to authenticated;
grant UPDATE ("notes") on table public."npcs" to authenticated;
grant INSERT ("visited") on table public."npcs" to authenticated;
grant REFERENCES ("visited") on table public."npcs" to authenticated;
grant SELECT ("visited") on table public."npcs" to authenticated;
grant UPDATE ("visited") on table public."npcs" to authenticated;
grant INSERT ("active_campaign_id") on table public."parties" to authenticated;
grant REFERENCES ("active_campaign_id") on table public."parties" to authenticated;
grant SELECT ("active_campaign_id") on table public."parties" to authenticated;
grant UPDATE ("active_campaign_id") on table public."parties" to authenticated;
grant INSERT ("created_at") on table public."parties" to authenticated;
grant REFERENCES ("created_at") on table public."parties" to authenticated;
grant SELECT ("created_at") on table public."parties" to authenticated;
grant UPDATE ("created_at") on table public."parties" to authenticated;
grant INSERT ("created_by") on table public."parties" to authenticated;
grant REFERENCES ("created_by") on table public."parties" to authenticated;
grant SELECT ("created_by") on table public."parties" to authenticated;
grant UPDATE ("created_by") on table public."parties" to authenticated;
grant INSERT ("id") on table public."parties" to authenticated;
grant REFERENCES ("id") on table public."parties" to authenticated;
grant SELECT ("id") on table public."parties" to authenticated;
grant UPDATE ("id") on table public."parties" to authenticated;
grant INSERT ("is_public") on table public."parties" to authenticated;
grant REFERENCES ("is_public") on table public."parties" to authenticated;
grant SELECT ("is_public") on table public."parties" to authenticated;
grant UPDATE ("is_public") on table public."parties" to authenticated;
grant INSERT ("join_code") on table public."parties" to authenticated;
grant REFERENCES ("join_code") on table public."parties" to authenticated;
grant SELECT ("join_code") on table public."parties" to authenticated;
grant UPDATE ("join_code") on table public."parties" to authenticated;
grant INSERT ("name") on table public."parties" to authenticated;
grant REFERENCES ("name") on table public."parties" to authenticated;
grant SELECT ("name") on table public."parties" to authenticated;
grant UPDATE ("name") on table public."parties" to authenticated;
grant REFERENCES ("created_at") on table public."party_kick_votes" to authenticated;
grant SELECT ("created_at") on table public."party_kick_votes" to authenticated;
grant UPDATE ("created_at") on table public."party_kick_votes" to authenticated;
grant REFERENCES ("party_id") on table public."party_kick_votes" to authenticated;
grant SELECT ("party_id") on table public."party_kick_votes" to authenticated;
grant UPDATE ("party_id") on table public."party_kick_votes" to authenticated;
grant REFERENCES ("target_user_id") on table public."party_kick_votes" to authenticated;
grant SELECT ("target_user_id") on table public."party_kick_votes" to authenticated;
grant UPDATE ("target_user_id") on table public."party_kick_votes" to authenticated;
grant REFERENCES ("voter_user_id") on table public."party_kick_votes" to authenticated;
grant SELECT ("voter_user_id") on table public."party_kick_votes" to authenticated;
grant UPDATE ("voter_user_id") on table public."party_kick_votes" to authenticated;
grant INSERT ("campaign_id") on table public."party_locations" to authenticated;
grant REFERENCES ("campaign_id") on table public."party_locations" to authenticated;
grant SELECT ("campaign_id") on table public."party_locations" to authenticated;
grant UPDATE ("campaign_id") on table public."party_locations" to authenticated;
grant INSERT ("created_at") on table public."party_locations" to authenticated;
grant REFERENCES ("created_at") on table public."party_locations" to authenticated;
grant SELECT ("created_at") on table public."party_locations" to authenticated;
grant UPDATE ("created_at") on table public."party_locations" to authenticated;
grant INSERT ("id") on table public."party_locations" to authenticated;
grant REFERENCES ("id") on table public."party_locations" to authenticated;
grant SELECT ("id") on table public."party_locations" to authenticated;
grant UPDATE ("id") on table public."party_locations" to authenticated;
grant INSERT ("label") on table public."party_locations" to authenticated;
grant REFERENCES ("label") on table public."party_locations" to authenticated;
grant SELECT ("label") on table public."party_locations" to authenticated;
grant UPDATE ("label") on table public."party_locations" to authenticated;
grant INSERT ("log_id") on table public."party_locations" to authenticated;
grant REFERENCES ("log_id") on table public."party_locations" to authenticated;
grant SELECT ("log_id") on table public."party_locations" to authenticated;
grant UPDATE ("log_id") on table public."party_locations" to authenticated;
grant INSERT ("marker_id") on table public."party_locations" to authenticated;
grant REFERENCES ("marker_id") on table public."party_locations" to authenticated;
grant SELECT ("marker_id") on table public."party_locations" to authenticated;
grant UPDATE ("marker_id") on table public."party_locations" to authenticated;
grant INSERT ("joined_at") on table public."party_members" to authenticated;
grant REFERENCES ("joined_at") on table public."party_members" to authenticated;
grant SELECT ("joined_at") on table public."party_members" to authenticated;
grant UPDATE ("joined_at") on table public."party_members" to authenticated;
grant INSERT ("party_id") on table public."party_members" to authenticated;
grant REFERENCES ("party_id") on table public."party_members" to authenticated;
grant SELECT ("party_id") on table public."party_members" to authenticated;
grant UPDATE ("party_id") on table public."party_members" to authenticated;
grant INSERT ("role") on table public."party_members" to authenticated;
grant REFERENCES ("role") on table public."party_members" to authenticated;
grant SELECT ("role") on table public."party_members" to authenticated;
grant UPDATE ("role") on table public."party_members" to authenticated;
grant INSERT ("user_id") on table public."party_members" to authenticated;
grant REFERENCES ("user_id") on table public."party_members" to authenticated;
grant SELECT ("user_id") on table public."party_members" to authenticated;
grant UPDATE ("user_id") on table public."party_members" to authenticated;
grant INSERT ("bio") on table public."profiles" to authenticated;
grant REFERENCES ("bio") on table public."profiles" to authenticated;
grant SELECT ("bio") on table public."profiles" to authenticated;
grant UPDATE ("bio") on table public."profiles" to authenticated;
grant INSERT ("display_name") on table public."profiles" to authenticated;
grant REFERENCES ("display_name") on table public."profiles" to authenticated;
grant SELECT ("display_name") on table public."profiles" to authenticated;
grant UPDATE ("display_name") on table public."profiles" to authenticated;
grant INSERT ("looking_for") on table public."profiles" to authenticated;
grant REFERENCES ("looking_for") on table public."profiles" to authenticated;
grant SELECT ("looking_for") on table public."profiles" to authenticated;
grant UPDATE ("looking_for") on table public."profiles" to authenticated;
grant INSERT ("updated_at") on table public."profiles" to authenticated;
grant REFERENCES ("updated_at") on table public."profiles" to authenticated;
grant SELECT ("updated_at") on table public."profiles" to authenticated;
grant UPDATE ("updated_at") on table public."profiles" to authenticated;
grant INSERT ("user_id") on table public."profiles" to authenticated;
grant REFERENCES ("user_id") on table public."profiles" to authenticated;
grant SELECT ("user_id") on table public."profiles" to authenticated;
grant UPDATE ("user_id") on table public."profiles" to authenticated;
grant INSERT ("auth") on table public."push_subscriptions" to authenticated;
grant REFERENCES ("auth") on table public."push_subscriptions" to authenticated;
grant SELECT ("auth") on table public."push_subscriptions" to authenticated;
grant UPDATE ("auth") on table public."push_subscriptions" to authenticated;
grant INSERT ("campaign_id") on table public."push_subscriptions" to authenticated;
grant REFERENCES ("campaign_id") on table public."push_subscriptions" to authenticated;
grant SELECT ("campaign_id") on table public."push_subscriptions" to authenticated;
grant UPDATE ("campaign_id") on table public."push_subscriptions" to authenticated;
grant INSERT ("created_at") on table public."push_subscriptions" to authenticated;
grant REFERENCES ("created_at") on table public."push_subscriptions" to authenticated;
grant SELECT ("created_at") on table public."push_subscriptions" to authenticated;
grant UPDATE ("created_at") on table public."push_subscriptions" to authenticated;
grant INSERT ("enabled") on table public."push_subscriptions" to authenticated;
grant REFERENCES ("enabled") on table public."push_subscriptions" to authenticated;
grant SELECT ("enabled") on table public."push_subscriptions" to authenticated;
grant UPDATE ("enabled") on table public."push_subscriptions" to authenticated;
grant INSERT ("endpoint") on table public."push_subscriptions" to authenticated;
grant REFERENCES ("endpoint") on table public."push_subscriptions" to authenticated;
grant SELECT ("endpoint") on table public."push_subscriptions" to authenticated;
grant UPDATE ("endpoint") on table public."push_subscriptions" to authenticated;
grant INSERT ("id") on table public."push_subscriptions" to authenticated;
grant REFERENCES ("id") on table public."push_subscriptions" to authenticated;
grant SELECT ("id") on table public."push_subscriptions" to authenticated;
grant UPDATE ("id") on table public."push_subscriptions" to authenticated;
grant INSERT ("label") on table public."push_subscriptions" to authenticated;
grant REFERENCES ("label") on table public."push_subscriptions" to authenticated;
grant SELECT ("label") on table public."push_subscriptions" to authenticated;
grant UPDATE ("label") on table public."push_subscriptions" to authenticated;
grant INSERT ("p256dh") on table public."push_subscriptions" to authenticated;
grant REFERENCES ("p256dh") on table public."push_subscriptions" to authenticated;
grant SELECT ("p256dh") on table public."push_subscriptions" to authenticated;
grant UPDATE ("p256dh") on table public."push_subscriptions" to authenticated;
grant INSERT ("user_id") on table public."push_subscriptions" to authenticated;
grant REFERENCES ("user_id") on table public."push_subscriptions" to authenticated;
grant SELECT ("user_id") on table public."push_subscriptions" to authenticated;
grant UPDATE ("user_id") on table public."push_subscriptions" to authenticated;
grant INSERT ("campaign_id") on table public."quests" to authenticated;
grant REFERENCES ("campaign_id") on table public."quests" to authenticated;
grant SELECT ("campaign_id") on table public."quests" to authenticated;
grant UPDATE ("campaign_id") on table public."quests" to authenticated;
grant INSERT ("created_at") on table public."quests" to authenticated;
grant REFERENCES ("created_at") on table public."quests" to authenticated;
grant SELECT ("created_at") on table public."quests" to authenticated;
grant UPDATE ("created_at") on table public."quests" to authenticated;
grant INSERT ("description") on table public."quests" to authenticated;
grant REFERENCES ("description") on table public."quests" to authenticated;
grant SELECT ("description") on table public."quests" to authenticated;
grant UPDATE ("description") on table public."quests" to authenticated;
grant INSERT ("id") on table public."quests" to authenticated;
grant REFERENCES ("id") on table public."quests" to authenticated;
grant SELECT ("id") on table public."quests" to authenticated;
grant UPDATE ("id") on table public."quests" to authenticated;
grant INSERT ("status") on table public."quests" to authenticated;
grant REFERENCES ("status") on table public."quests" to authenticated;
grant SELECT ("status") on table public."quests" to authenticated;
grant UPDATE ("status") on table public."quests" to authenticated;
grant INSERT ("title") on table public."quests" to authenticated;
grant REFERENCES ("title") on table public."quests" to authenticated;
grant SELECT ("title") on table public."quests" to authenticated;
grant UPDATE ("title") on table public."quests" to authenticated;
grant INSERT ("campaign_id") on table public."rolls" to authenticated;
grant REFERENCES ("campaign_id") on table public."rolls" to authenticated;
grant SELECT ("campaign_id") on table public."rolls" to authenticated;
grant UPDATE ("campaign_id") on table public."rolls" to authenticated;
grant INSERT ("created_at") on table public."rolls" to authenticated;
grant REFERENCES ("created_at") on table public."rolls" to authenticated;
grant SELECT ("created_at") on table public."rolls" to authenticated;
grant UPDATE ("created_at") on table public."rolls" to authenticated;
grant INSERT ("detail") on table public."rolls" to authenticated;
grant REFERENCES ("detail") on table public."rolls" to authenticated;
grant SELECT ("detail") on table public."rolls" to authenticated;
grant UPDATE ("detail") on table public."rolls" to authenticated;
grant INSERT ("id") on table public."rolls" to authenticated;
grant REFERENCES ("id") on table public."rolls" to authenticated;
grant SELECT ("id") on table public."rolls" to authenticated;
grant UPDATE ("id") on table public."rolls" to authenticated;
grant INSERT ("label") on table public."rolls" to authenticated;
grant REFERENCES ("label") on table public."rolls" to authenticated;
grant SELECT ("label") on table public."rolls" to authenticated;
grant UPDATE ("label") on table public."rolls" to authenticated;
grant INSERT ("result") on table public."rolls" to authenticated;
grant REFERENCES ("result") on table public."rolls" to authenticated;
grant SELECT ("result") on table public."rolls" to authenticated;
grant UPDATE ("result") on table public."rolls" to authenticated;
grant INSERT ("roller") on table public."rolls" to authenticated;
grant REFERENCES ("roller") on table public."rolls" to authenticated;
grant SELECT ("roller") on table public."rolls" to authenticated;
grant UPDATE ("roller") on table public."rolls" to authenticated;
grant INSERT ("key") on table public."site_settings" to authenticated;
grant REFERENCES ("key") on table public."site_settings" to authenticated;
grant SELECT ("key") on table public."site_settings" to authenticated;
grant UPDATE ("key") on table public."site_settings" to authenticated;
grant INSERT ("updated_at") on table public."site_settings" to authenticated;
grant REFERENCES ("updated_at") on table public."site_settings" to authenticated;
grant SELECT ("updated_at") on table public."site_settings" to authenticated;
grant UPDATE ("updated_at") on table public."site_settings" to authenticated;
grant INSERT ("value") on table public."site_settings" to authenticated;
grant REFERENCES ("value") on table public."site_settings" to authenticated;
grant SELECT ("value") on table public."site_settings" to authenticated;
grant UPDATE ("value") on table public."site_settings" to authenticated;
grant REFERENCES ("created_at") on table public."starter_ratings" to authenticated;
grant SELECT ("created_at") on table public."starter_ratings" to authenticated;
grant REFERENCES ("rating") on table public."starter_ratings" to authenticated;
grant SELECT ("rating") on table public."starter_ratings" to authenticated;
grant REFERENCES ("starter_id") on table public."starter_ratings" to authenticated;
grant SELECT ("starter_id") on table public."starter_ratings" to authenticated;
grant REFERENCES ("updated_at") on table public."starter_ratings" to authenticated;
grant SELECT ("updated_at") on table public."starter_ratings" to authenticated;
grant REFERENCES ("user_id") on table public."starter_ratings" to authenticated;
grant SELECT ("user_id") on table public."starter_ratings" to authenticated;
grant INSERT ("created_at") on table public."starters" to authenticated;
grant REFERENCES ("created_at") on table public."starters" to authenticated;
grant SELECT ("created_at") on table public."starters" to authenticated;
grant UPDATE ("created_at") on table public."starters" to authenticated;
grant INSERT ("id") on table public."starters" to authenticated;
grant REFERENCES ("id") on table public."starters" to authenticated;
grant SELECT ("id") on table public."starters" to authenticated;
grant UPDATE ("id") on table public."starters" to authenticated;
grant INSERT ("title") on table public."starters" to authenticated;
grant REFERENCES ("title") on table public."starters" to authenticated;
grant SELECT ("title") on table public."starters" to authenticated;
grant UPDATE ("title") on table public."starters" to authenticated;
grant INSERT ("blurb") on table public."stories" to authenticated;
grant REFERENCES ("blurb") on table public."stories" to authenticated;
grant SELECT ("blurb") on table public."stories" to authenticated;
grant UPDATE ("blurb") on table public."stories" to authenticated;
grant INSERT ("campaign_id") on table public."stories" to authenticated;
grant REFERENCES ("campaign_id") on table public."stories" to authenticated;
grant SELECT ("campaign_id") on table public."stories" to authenticated;
grant UPDATE ("campaign_id") on table public."stories" to authenticated;
grant INSERT ("checklist") on table public."stories" to authenticated;
grant REFERENCES ("checklist") on table public."stories" to authenticated;
grant SELECT ("checklist") on table public."stories" to authenticated;
grant UPDATE ("checklist") on table public."stories" to authenticated;
grant INSERT ("climax") on table public."stories" to authenticated;
grant REFERENCES ("climax") on table public."stories" to authenticated;
grant SELECT ("climax") on table public."stories" to authenticated;
grant UPDATE ("climax") on table public."stories" to authenticated;
grant INSERT ("created_at") on table public."stories" to authenticated;
grant REFERENCES ("created_at") on table public."stories" to authenticated;
grant SELECT ("created_at") on table public."stories" to authenticated;
grant UPDATE ("created_at") on table public."stories" to authenticated;
grant INSERT ("dm_background") on table public."stories" to authenticated;
grant REFERENCES ("dm_background") on table public."stories" to authenticated;
grant SELECT ("dm_background") on table public."stories" to authenticated;
grant UPDATE ("dm_background") on table public."stories" to authenticated;
grant INSERT ("failure_condition") on table public."stories" to authenticated;
grant REFERENCES ("failure_condition") on table public."stories" to authenticated;
grant SELECT ("failure_condition") on table public."stories" to authenticated;
grant UPDATE ("failure_condition") on table public."stories" to authenticated;
grant INSERT ("fields") on table public."stories" to authenticated;
grant REFERENCES ("fields") on table public."stories" to authenticated;
grant SELECT ("fields") on table public."stories" to authenticated;
grant UPDATE ("fields") on table public."stories" to authenticated;
grant INSERT ("hook") on table public."stories" to authenticated;
grant REFERENCES ("hook") on table public."stories" to authenticated;
grant SELECT ("hook") on table public."stories" to authenticated;
grant UPDATE ("hook") on table public."stories" to authenticated;
grant INSERT ("hook_alt") on table public."stories" to authenticated;
grant REFERENCES ("hook_alt") on table public."stories" to authenticated;
grant SELECT ("hook_alt") on table public."stories" to authenticated;
grant UPDATE ("hook_alt") on table public."stories" to authenticated;
grant INSERT ("id") on table public."stories" to authenticated;
grant REFERENCES ("id") on table public."stories" to authenticated;
grant SELECT ("id") on table public."stories" to authenticated;
grant UPDATE ("id") on table public."stories" to authenticated;
grant INSERT ("length") on table public."stories" to authenticated;
grant REFERENCES ("length") on table public."stories" to authenticated;
grant SELECT ("length") on table public."stories" to authenticated;
grant UPDATE ("length") on table public."stories" to authenticated;
grant INSERT ("level_max") on table public."stories" to authenticated;
grant REFERENCES ("level_max") on table public."stories" to authenticated;
grant SELECT ("level_max") on table public."stories" to authenticated;
grant UPDATE ("level_max") on table public."stories" to authenticated;
grant INSERT ("level_min") on table public."stories" to authenticated;
grant REFERENCES ("level_min") on table public."stories" to authenticated;
grant SELECT ("level_min") on table public."stories" to authenticated;
grant UPDATE ("level_min") on table public."stories" to authenticated;
grant INSERT ("owner_id") on table public."stories" to authenticated;
grant REFERENCES ("owner_id") on table public."stories" to authenticated;
grant SELECT ("owner_id") on table public."stories" to authenticated;
grant UPDATE ("owner_id") on table public."stories" to authenticated;
grant INSERT ("party_size") on table public."stories" to authenticated;
grant REFERENCES ("party_size") on table public."stories" to authenticated;
grant SELECT ("party_size") on table public."stories" to authenticated;
grant UPDATE ("party_size") on table public."stories" to authenticated;
grant INSERT ("players_know") on table public."stories" to authenticated;
grant REFERENCES ("players_know") on table public."stories" to authenticated;
grant SELECT ("players_know") on table public."stories" to authenticated;
grant UPDATE ("players_know") on table public."stories" to authenticated;
grant INSERT ("premise") on table public."stories" to authenticated;
grant REFERENCES ("premise") on table public."stories" to authenticated;
grant SELECT ("premise") on table public."stories" to authenticated;
grant UPDATE ("premise") on table public."stories" to authenticated;
grant INSERT ("progression") on table public."stories" to authenticated;
grant REFERENCES ("progression") on table public."stories" to authenticated;
grant SELECT ("progression") on table public."stories" to authenticated;
grant UPDATE ("progression") on table public."stories" to authenticated;
grant INSERT ("rewards") on table public."stories" to authenticated;
grant REFERENCES ("rewards") on table public."stories" to authenticated;
grant SELECT ("rewards") on table public."stories" to authenticated;
grant UPDATE ("rewards") on table public."stories" to authenticated;
grant INSERT ("setting") on table public."stories" to authenticated;
grant REFERENCES ("setting") on table public."stories" to authenticated;
grant SELECT ("setting") on table public."stories" to authenticated;
grant UPDATE ("setting") on table public."stories" to authenticated;
grant INSERT ("shared") on table public."stories" to authenticated;
grant REFERENCES ("shared") on table public."stories" to authenticated;
grant SELECT ("shared") on table public."stories" to authenticated;
grant UPDATE ("shared") on table public."stories" to authenticated;
grant INSERT ("shared_at") on table public."stories" to authenticated;
grant REFERENCES ("shared_at") on table public."stories" to authenticated;
grant SELECT ("shared_at") on table public."stories" to authenticated;
grant UPDATE ("shared_at") on table public."stories" to authenticated;
grant INSERT ("source_story_id") on table public."stories" to authenticated;
grant REFERENCES ("source_story_id") on table public."stories" to authenticated;
grant SELECT ("source_story_id") on table public."stories" to authenticated;
grant UPDATE ("source_story_id") on table public."stories" to authenticated;
grant INSERT ("stakes") on table public."stories" to authenticated;
grant REFERENCES ("stakes") on table public."stories" to authenticated;
grant SELECT ("stakes") on table public."stories" to authenticated;
grant UPDATE ("stakes") on table public."stories" to authenticated;
grant INSERT ("start_level") on table public."stories" to authenticated;
grant REFERENCES ("start_level") on table public."stories" to authenticated;
grant SELECT ("start_level") on table public."stories" to authenticated;
grant UPDATE ("start_level") on table public."stories" to authenticated;
grant INSERT ("status") on table public."stories" to authenticated;
grant REFERENCES ("status") on table public."stories" to authenticated;
grant SELECT ("status") on table public."stories" to authenticated;
grant UPDATE ("status") on table public."stories" to authenticated;
grant INSERT ("structure") on table public."stories" to authenticated;
grant REFERENCES ("structure") on table public."stories" to authenticated;
grant SELECT ("structure") on table public."stories" to authenticated;
grant UPDATE ("structure") on table public."stories" to authenticated;
grant INSERT ("title") on table public."stories" to authenticated;
grant REFERENCES ("title") on table public."stories" to authenticated;
grant SELECT ("title") on table public."stories" to authenticated;
grant UPDATE ("title") on table public."stories" to authenticated;
grant INSERT ("tone") on table public."stories" to authenticated;
grant REFERENCES ("tone") on table public."stories" to authenticated;
grant SELECT ("tone") on table public."stories" to authenticated;
grant UPDATE ("tone") on table public."stories" to authenticated;
grant INSERT ("updated_at") on table public."stories" to authenticated;
grant REFERENCES ("updated_at") on table public."stories" to authenticated;
grant SELECT ("updated_at") on table public."stories" to authenticated;
grant UPDATE ("updated_at") on table public."stories" to authenticated;
grant INSERT ("villain_goal") on table public."stories" to authenticated;
grant REFERENCES ("villain_goal") on table public."stories" to authenticated;
grant SELECT ("villain_goal") on table public."stories" to authenticated;
grant UPDATE ("villain_goal") on table public."stories" to authenticated;
grant INSERT ("villain_motive") on table public."stories" to authenticated;
grant REFERENCES ("villain_motive") on table public."stories" to authenticated;
grant SELECT ("villain_motive") on table public."stories" to authenticated;
grant UPDATE ("villain_motive") on table public."stories" to authenticated;
grant INSERT ("villain_name") on table public."stories" to authenticated;
grant REFERENCES ("villain_name") on table public."stories" to authenticated;
grant SELECT ("villain_name") on table public."stories" to authenticated;
grant UPDATE ("villain_name") on table public."stories" to authenticated;
grant INSERT ("villain_plan") on table public."stories" to authenticated;
grant REFERENCES ("villain_plan") on table public."stories" to authenticated;
grant SELECT ("villain_plan") on table public."stories" to authenticated;
grant UPDATE ("villain_plan") on table public."stories" to authenticated;
grant INSERT ("visibility") on table public."stories" to authenticated;
grant REFERENCES ("visibility") on table public."stories" to authenticated;
grant SELECT ("visibility") on table public."stories" to authenticated;
grant UPDATE ("visibility") on table public."stories" to authenticated;
grant REFERENCES ("created_at") on table public."story_ratings" to authenticated;
grant SELECT ("created_at") on table public."story_ratings" to authenticated;
grant REFERENCES ("rating") on table public."story_ratings" to authenticated;
grant SELECT ("rating") on table public."story_ratings" to authenticated;
grant REFERENCES ("story_id") on table public."story_ratings" to authenticated;
grant SELECT ("story_id") on table public."story_ratings" to authenticated;
grant REFERENCES ("updated_at") on table public."story_ratings" to authenticated;
grant SELECT ("updated_at") on table public."story_ratings" to authenticated;
grant REFERENCES ("user_id") on table public."story_ratings" to authenticated;
grant SELECT ("user_id") on table public."story_ratings" to authenticated;
grant INSERT ("earned_at") on table public."user_achievements" to authenticated;
grant REFERENCES ("earned_at") on table public."user_achievements" to authenticated;
grant SELECT ("earned_at") on table public."user_achievements" to authenticated;
grant UPDATE ("earned_at") on table public."user_achievements" to authenticated;
grant INSERT ("key") on table public."user_achievements" to authenticated;
grant REFERENCES ("key") on table public."user_achievements" to authenticated;
grant SELECT ("key") on table public."user_achievements" to authenticated;
grant UPDATE ("key") on table public."user_achievements" to authenticated;
grant INSERT ("tier") on table public."user_achievements" to authenticated;
grant REFERENCES ("tier") on table public."user_achievements" to authenticated;
grant SELECT ("tier") on table public."user_achievements" to authenticated;
grant UPDATE ("tier") on table public."user_achievements" to authenticated;
grant INSERT ("user_id") on table public."user_achievements" to authenticated;
grant REFERENCES ("user_id") on table public."user_achievements" to authenticated;
grant SELECT ("user_id") on table public."user_achievements" to authenticated;
grant UPDATE ("user_id") on table public."user_achievements" to authenticated;
grant execute on function public.block_campaign_move() to public;
grant execute on function public.block_character_stat_change() to public;
grant execute on function public.block_direct_campaign_state_change() to public;
grant execute on function public.block_direct_share_change() to public;
grant execute on function public.block_last_owner_leave() to public;
grant execute on function public.bump_character_revision() to public;
grant execute on function public.force_character_pending() to public;
grant execute on function public.set_campaign_rating_updated_at() to public;
grant execute on function public.set_starter_rating_updated_at() to public;
grant execute on function public.set_updated_at() to public;
grant execute on function public.spell_level(text,text) to public;
grant execute on function public.spell_names(text) to public;
grant execute on function public.spell_slot_total(text,integer,integer) to public;
grant execute on function public.sync_campaign_players() to public;
grant execute on function public.validate_combatant_character() to public;
grant execute on function public.is_gamer_tag_taken(text) to anon;
grant execute on function public.list_shared_stories() to anon;
grant execute on function public.ai_usage_today() to authenticated;
grant execute on function public.apply_character_change(uuid,jsonb,integer,text,text,integer,text) to authenticated;
grant execute on function public.bring_vault_character(uuid,uuid) to authenticated;
grant execute on function public.can_be_dm(uuid) to authenticated;
grant execute on function public.can_rate_campaign(uuid) to authenticated;
grant execute on function public.can_rate_starter(text) to authenticated;
grant execute on function public.can_rate_story(uuid) to authenticated;
grant execute on function public.cancel_campaign_invite(uuid) to authenticated;
grant execute on function public.cancel_friend_request(uuid) to authenticated;
grant execute on function public.check_achievements() to authenticated;
grant execute on function public.copy_shared_story(uuid,uuid) to authenticated;
grant execute on function public.create_party_campaign(uuid,text,text,text,uuid) to authenticated;
grant execute on function public.create_party(text,text) to authenticated;
grant execute on function public.equip_spell(uuid,text,boolean,text,integer) to authenticated;
grant execute on function public.fire_dm_animation(uuid,uuid,uuid) to authenticated;
grant execute on function public.get_profile_scorecard(uuid) to authenticated;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.is_campaign_dm(uuid) to authenticated;
grant execute on function public.is_campaign_member(uuid) to authenticated;
grant execute on function public.is_campaign_owner(uuid) to authenticated;
grant execute on function public.is_gamer_tag_taken(text) to authenticated;
grant execute on function public.is_my_story(uuid) to authenticated;
grant execute on function public.is_party_dm(uuid) to authenticated;
grant execute on function public.is_party_member(uuid) to authenticated;
grant execute on function public.join_campaign(uuid,text) to authenticated;
grant execute on function public.join_party(uuid,text) to authenticated;
grant execute on function public.kick_character(uuid) to authenticated;
grant execute on function public.leave_campaign(uuid) to authenticated;
grant execute on function public.leave_party(uuid) to authenticated;
grant execute on function public.list_shared_stories() to authenticated;
grant execute on function public.log_cantrip_cast(uuid,text) to authenticated;
grant execute on function public.log_ritual_cast(uuid,text) to authenticated;
grant execute on function public.move_character(uuid,uuid) to authenticated;
grant execute on function public.rate_campaign(uuid,integer) to authenticated;
grant execute on function public.rate_starter(text,integer) to authenticated;
grant execute on function public.rate_story(uuid,integer) to authenticated;
grant execute on function public.reflash_dm_turn(uuid,uuid) to authenticated;
grant execute on function public.remove_friend(uuid) to authenticated;
grant execute on function public.remove_party_member(uuid,uuid) to authenticated;
grant execute on function public.respond_campaign_invite(uuid,boolean) to authenticated;
grant execute on function public.respond_friend_request(uuid,boolean) to authenticated;
grant execute on function public.search_profiles_by_tag(text) to authenticated;
grant execute on function public.send_campaign_invite(uuid,uuid) to authenticated;
grant execute on function public.send_friend_request(uuid) to authenticated;
grant execute on function public.set_campaign_complete(uuid,boolean) to authenticated;
grant execute on function public.set_party_active_campaign(uuid,uuid,text) to authenticated;
grant execute on function public.share_story(uuid,boolean) to authenticated;
grant execute on function public.spend_spell_slot(uuid,integer,integer,text) to authenticated;
grant execute on function public.story_image_public_url(uuid,text) to authenticated;
grant execute on function public.transfer_party_dm(uuid,uuid) to authenticated;
grant execute on function public.undo_character_change(uuid) to authenticated;
grant execute on function public.vote_to_kick(uuid,uuid) to authenticated;
commit;
