-- ===========================================================================
-- Achievement Tracker — Healing & Revival Attribution chunk
-- ===========================================================================
-- Status: CLONE-REHEARSED 2026-12-10 (project yenjnwgshqattyxbsnra;
-- see achievement-rehearsal/2026-12-10-healing/REPORT.md).
-- NOT APPROVED FOR PRODUCTION. Activation is a SEPARATE chunk
-- (achievement-activation-healing.sql) and is not in this file.
--
-- Design: healing-tracking-design.md, LOCKED 2026-12-10 ~18:22 PT
-- (Amendments 1-2, Decisions 1-10 all RULED):
--   1A stabilizing counts for Lifesaver; 2A self-saves do not;
--   3A companion saves recorded, nobody awarded; 4A tracker
--   heals count; 5A method recorded; 6+9 AUTOMATIC attribution
--   (the action names the actor: cast target, item flow, turn
--   context, tapper); 7A potions rolled by the app; 8A editor
--   loophole left open; 10 Healing Hands (others only, effective
--   HP only, amount labels, tiers 25..5000).
--
-- Contents:
--   §1  apply_character_change: + p_actor_character_id / p_method
--       (defaulted, backwards-compatible), same-table actor
--       validation, meta write, and the automatic-flow permission
--       exception (a player whose own character is the actor may
--       apply an HP increase via spell/potion methods).
--       Body otherwise VERBATIM from production (captured
--       2026-12-10, probe/apply_prod.sql).
--   §2  trg_achievement_heal replaced: attribution-aware. Attributed
--       events go to the ACTOR character's owner with the full
--       payload (hp_healed, healed_other, lifesave, method,
--       in_battle, party_id); companion actors emit nothing;
--       unattributed rows emit exactly the wave-2 event plus
--       attributed:false / lifesave:false / hp_healed /
--       healed_other:false. source='battle' exclusion absolute.
--   §3  stabilize_character RPC (help_up / spare_the_dying).
--   §4  record_heal_attribution RPC (battle-tracker per-heal
--       records; changes no HP).
--   §5  Evaluator sum_payload rule type: evaluate_achievements
--       branch (body otherwise VERBATIM, probe/evaluate_prod.sql),
--       validate_achievement_definition_row branch (otherwise
--       VERBATIM, probe/validate_row_prod.sql), rule_type CHECK
--       extended.
--   §6  healing_hands definition inserted INACTIVE.
--   §7  Post-checks: 23 definitions, lifesaver + healing_hands
--       inactive, validator clean, RLS intact on touched tables.
--
-- Idempotent: safe to re-run. One transaction.
-- ===========================================================================

begin;

-- ===========================================================================
-- §1. apply_character_change — actor/method params
-- ===========================================================================

-- The new params change the signature, so CREATE OR REPLACE alone
-- would leave the old 7-arg function behind as an overload. Drop
-- it: every trailing param of the new signature is defaulted, so
-- all existing callers resolve to the new function unchanged.
drop function if exists public.apply_character_change(
  uuid, jsonb, integer, text, text, integer, text);

CREATE OR REPLACE FUNCTION public.apply_character_change(p_character_id uuid, p_patch jsonb, p_expected_revision integer, p_kind text, p_detail text, p_amount integer DEFAULT NULL::integer, p_source text DEFAULT 'app'::text, p_actor_character_id uuid DEFAULT NULL::uuid, p_method text DEFAULT NULL::text)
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
  v_actor record;
  v_actor_ok boolean := false;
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
  -- Healing attribution (healing phase, LOCKED Amendment 2):
  -- validate the asserted actor character once, here, against the
  -- target's table. An invalid actor is ignored (the change
  -- applies unattributed), never an error that blocks a heal.
  -- A companion actor validates too: the meta records the
  -- companion faithfully, and the heal trigger awards nobody.
  if p_actor_character_id is not null then
    select id, party_id, user_id,
           coalesce(dismissed, false) as is_dismissed,
           coalesce(join_mode, '') as join_mode
      into v_actor
      from public.characters where id = p_actor_character_id;
    if found
       and v_actor.party_id is not distinct from v_party
       and not v_actor.is_dismissed
       and v_actor.join_mode <> 'pending' then
      v_actor_ok := true;
    end if;
  end if;
  -- Automatic-attribution flows (Amendment 2): a player whose own
  -- character is the recorded actor may apply an HP INCREASE via
  -- the cast / potion paths without being the DM. Arbitrary HP
  -- edits (no actor, someone else's actor, any decrease) stay
  -- DM-only exactly as before.
  if p_kind = 'hp' and v_ok is not true
     and v_actor_ok
     and p_method in ('spell', 'potion_given', 'potion_self')
     and (p_patch ->> 'hp')::integer > v_char.hp then
    -- v_actor is only dereferenced here, where v_actor_ok proves
    -- the validation SELECT assigned it.
    if v_actor.user_id = auth.uid() then
      v_ok := true;
    end if;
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
  if p_kind = 'hp' and v_actor_ok then
    v_meta := v_meta || jsonb_build_object(
      'actor_character_id', p_actor_character_id,
      'method', case when p_method in
        ('spell', 'potion_given', 'potion_self', 'help_up',
         'spare_the_dying', 'other')
        then p_method else 'other' end);
  end if;

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, p_kind, p_detail, p_amount, p_source, v_meta)
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev);
end;
$function$;


-- ===========================================================================
-- §2. 'heal' events — attribution-aware trigger
-- ===========================================================================

create or replace function public.trg_achievement_heal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_from integer;
  v_to integer;
  v_target record;
  v_actor_id uuid;
  v_actor record;
  v_attributed boolean := false;
  v_recipient uuid;
  v_method text;
  v_payload jsonb;
begin
  if new.kind <> 'hp' then
    return new;
  end if;
  if coalesce(new.undone, false) then
    return new;
  end if;
  if coalesce(new.source, '') = 'battle' then
    return new;
  end if;
  v_from := public.achievement_safe_int(new.meta, 'hp_from');
  v_to := public.achievement_safe_int(new.meta, 'hp_to');
  if v_from is null or v_to is null or v_to <= v_from then
    return new;
  end if;
  select user_id, player, party_id into v_target
    from public.characters where id = new.character_id;
  if not found or v_target.user_id is null then
    return new;
  end if;
  if left(coalesce(v_target.player, ''), 4) = 'npc_' then
    return new;
  end if;

  -- Attribution: the change row's meta may carry a server-validated
  -- actor character (written by apply_character_change, §1).
  v_actor_id := null;
  if (new.meta ->> 'actor_character_id')
       ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
    v_actor_id := (new.meta ->> 'actor_character_id')::uuid;
  end if;
  if v_actor_id is not null then
    select user_id, player into v_actor
      from public.characters where id = v_actor_id;
    if found then
      if v_actor.user_id is null
         or left(coalesce(v_actor.player, ''), 4) = 'npc_' then
        -- Companion actor (Decision 3A): the deed is the companion's;
        -- the audit trail lives in character_changes.meta. No event,
        -- no award, and the DM is NOT credited in their place.
        return new;
      end if;
      v_attributed := true;
      v_recipient := v_actor.user_id;
      v_method := coalesce(new.meta ->> 'method', 'other');
    end if;
  end if;
  if not v_attributed then
    -- Wave-2 behaviour, unchanged: the applier is credited.
    v_recipient := auth.uid();
    if v_recipient is null then
      return new;
    end if;
  end if;

  v_payload := jsonb_build_object(
    'target_character_id', new.character_id,
    'target_was_down', (v_from = 0),
    'hp_before', v_from,
    'hp_after', v_to,
    'hp_healed', v_to - v_from,
    'attributed', v_attributed,
    'healed_other', (v_attributed and v_actor_id <> new.character_id),
    'lifesave', (v_attributed and v_from = 0 and v_to > 0
                 and v_actor_id <> new.character_id),
    'in_battle', (new.campaign_id is not null and exists (
      select 1 from public.combatants
       where campaign_id = new.campaign_id)));
  if v_attributed then
    v_payload := v_payload || jsonb_build_object(
      'actor_character_id', v_actor_id,
      'method', v_method);
  end if;

  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  perform public.record_achievement_event(
    v_recipient, 'heal',
    new.campaign_id, v_target.party_id, new.character_id,
    v_payload,
    'heal:' || new.id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_heal on public.character_changes;
create trigger achievements_heal
  after insert on public.character_changes
  for each row execute function public.trg_achievement_heal();

-- ===========================================================================
-- §3a. block_character_stat_change — stabilize flag branch
-- ===========================================================================
-- Body VERBATIM from production (probe/guard_prod.sql) plus one
-- branch: the app.stabilize_change sanctioned flag, following the
-- function's own app.slot_change pattern. Without it, a player
-- calling stabilize_character is blocked by the guard (only the
-- DM may touch death-save columns) — rehearsal-caught 2026-12-10.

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
  -- Sanctioned stabilize: only stabilize_character() sets the
  -- app.stabilize_change flag, and only death_save_successes may
  -- differ under it (healing phase, 2026-12-10). This is what lets
  -- a PLAYER help a downed character up from their own phone:
  -- every other path to the death-save columns stays DM-only.
  if current_setting('app.stabilize_change', true) = '1' then
    if (to_jsonb(NEW) - array['death_save_successes','revision','updated_at'])
       is distinct from
       (to_jsonb(OLD) - array['death_save_successes','revision','updated_at']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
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


-- ===========================================================================
-- §3. stabilize_character — Help up / Spare the Dying
-- ===========================================================================
-- Sets the target's death-save successes to 3 through the normal
-- character write path (the wave-2 death-save trigger then fires
-- back_from_the_brink for the target exactly as for DM-set dots)
-- and emits the heal event directly: a stabilization has no HP
-- change row to ride. Idempotency key
-- stabilize:<target>:<actor>:<txid> — one transaction cannot
-- double-record the same actor stabilizing the same target,
-- while two different actors in one batch stay distinct
-- (rehearsal-caught 2026-12-10). lifesave is computed here
-- (Decisions 1A/2A):
-- a stabilization by ANOTHER character counts; actor = target
-- never does. Companion actor: stabilizes, emits nothing (3A).

create or replace function public.stabilize_character(
  p_target_character_id uuid,
  p_actor_character_id uuid,
  p_method text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_target record;
  v_actor record;
  v_campaign uuid;
  v_method text;
  v_result jsonb;
  v_recorded integer := 0;
begin
  if auth.uid() is null then
    raise exception 'stabilize_character requires a signed-in caller.';
  end if;
  v_method := case when p_method in ('help_up', 'spare_the_dying')
                   then p_method else 'help_up' end;
  select id, party_id, campaign_id, user_id, player,
         coalesce(dismissed, false) as is_dismissed,
         coalesce(join_mode, '') as join_mode
    into v_target
    from public.characters where id = p_target_character_id;
  if not found then
    raise exception 'stabilize_character: target character not found.';
  end if;
  select id, party_id, user_id, player,
         coalesce(dismissed, false) as is_dismissed,
         coalesce(join_mode, '') as join_mode
    into v_actor
    from public.characters where id = p_actor_character_id;
  if not found then
    raise exception 'stabilize_character: actor character not found.';
  end if;
  if v_actor.party_id is distinct from v_target.party_id then
    raise exception 'stabilize_character: actor and target are not at the same table.';
  end if;
  if v_actor.is_dismissed or v_actor.join_mode = 'pending'
     or v_target.is_dismissed then
    raise exception 'stabilize_character: actor or target is not seated.';
  end if;
  if not (public.is_party_dm(v_target.party_id) or public.is_admin()
          or v_actor.user_id = auth.uid()) then
    raise exception 'stabilize_character: caller may not act for this character.';
  end if;

  select active_campaign_id into v_campaign
    from public.parties where id = v_target.party_id;
  v_campaign := coalesce(v_target.campaign_id, v_campaign);

  perform set_config('app.stabilize_change', '1', true);
  update public.characters
     set death_save_successes = 3, updated_at = now()
   where id = p_target_character_id;
  perform set_config('app.stabilize_change', '', true);

  if v_actor.user_id is not null
     and left(coalesce(v_actor.player, ''), 4) <> 'npc_' then
    perform public.achievement_pre_lock_campaign_chain(v_campaign);
    v_result := public.record_achievement_event(
      v_actor.user_id, 'heal',
      v_campaign, v_target.party_id, p_target_character_id,
      jsonb_build_object(
        'target_character_id', p_target_character_id,
        'target_was_down', true,
        'hp_before', 0,
        'hp_after', 0,
        'hp_healed', 0,
        'attributed', true,
        'stabilized', true,
        'healed_other', (p_actor_character_id <> p_target_character_id),
        'lifesave', (p_actor_character_id <> p_target_character_id),
        'actor_character_id', p_actor_character_id,
        'method', v_method,
        'in_battle', (v_campaign is not null and exists (
          select 1 from public.combatants
           where campaign_id = v_campaign))),
      'stabilize:' || p_target_character_id::text
        || ':' || p_actor_character_id::text
        || ':' || txid_current()::text);
    v_recorded := case when coalesce((v_result ->> 'inserted')::boolean, false)
                       then 1 else 0 end;
  end if;

  return jsonb_build_object(
    'stabilized', true,
    'recorded', v_recorded,
    'target_character_id', p_target_character_id,
    'actor_character_id', p_actor_character_id,
    'method', v_method);
end;
$function$;

revoke execute on function public.stabilize_character(uuid, uuid, text)
  from public, anon;
grant execute on function public.stabilize_character(uuid, uuid, text)
  to authenticated;

-- ===========================================================================
-- §4. record_heal_attribution — battle-tracker per-heal records
-- ===========================================================================
-- The tracker accumulates one entry per heal during a battle
-- (Amendment 1: the Clear Battle write-back collapses a fight
-- into one net row and can never carry per-heal actors). At
-- Clear Battle the app calls this once per entry. It changes NO
-- HP — the write-back already landed it — and emits the heal
-- event directly. DM/admin only: the tracker is DM-driven.
-- Idempotency key battle-heal:<battle key>:<seq>, so a retried
-- Clear Battle records nothing twice.

create or replace function public.record_heal_attribution(
  p_target_character_id uuid,
  p_actor_character_id uuid,
  p_method text,
  p_hp_before integer,
  p_hp_after integer,
  p_battle_key text,
  p_seq integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_target record;
  v_actor record;
  v_campaign uuid;
  v_method text;
  v_result jsonb;
begin
  if auth.uid() is null then
    raise exception 'record_heal_attribution requires a signed-in caller.';
  end if;
  if p_battle_key is null or btrim(p_battle_key) = '' then
    raise exception 'record_heal_attribution requires a battle key.';
  end if;
  v_method := case when p_method in
    ('spell', 'potion_given', 'potion_self', 'help_up',
     'spare_the_dying', 'other')
    then p_method else 'other' end;
  select id, party_id, campaign_id, user_id, player,
         coalesce(dismissed, false) as is_dismissed,
         coalesce(join_mode, '') as join_mode
    into v_target
    from public.characters where id = p_target_character_id;
  if not found then
    raise exception 'record_heal_attribution: target character not found.';
  end if;
  if not (public.is_party_dm(v_target.party_id) or public.is_admin()) then
    raise exception 'record_heal_attribution: caller is not the table DM.';
  end if;
  select id, party_id, user_id, player,
         coalesce(dismissed, false) as is_dismissed,
         coalesce(join_mode, '') as join_mode
    into v_actor
    from public.characters where id = p_actor_character_id;
  if not found
     or v_actor.party_id is distinct from v_target.party_id
     or v_actor.is_dismissed or v_actor.join_mode = 'pending' then
    return jsonb_build_object('recorded', 0,
      'note', 'actor not valid at this table');
  end if;
  if v_target.user_id is null
     or left(coalesce(v_target.player, ''), 4) = 'npc_'
     or v_target.is_dismissed then
    return jsonb_build_object('recorded', 0,
      'note', 'target is not an eligible player character');
  end if;
  if p_hp_after is null or p_hp_before is null
     or p_hp_after <= p_hp_before then
    return jsonb_build_object('recorded', 0,
      'note', 'not an HP increase');
  end if;
  if v_actor.user_id is null
     or left(coalesce(v_actor.player, ''), 4) = 'npc_' then
    -- Companion actor (3A): no event, no award.
    return jsonb_build_object('recorded', 0,
      'note', 'companion actor: no event (Decision 3A)');
  end if;

  select active_campaign_id into v_campaign
    from public.parties where id = v_target.party_id;
  v_campaign := coalesce(v_target.campaign_id, v_campaign);

  perform public.achievement_pre_lock_campaign_chain(v_campaign);
  v_result := public.record_achievement_event(
    v_actor.user_id, 'heal',
    v_campaign, v_target.party_id, p_target_character_id,
    jsonb_build_object(
      'target_character_id', p_target_character_id,
      'target_was_down', (p_hp_before = 0),
      'hp_before', p_hp_before,
      'hp_after', p_hp_after,
      'hp_healed', p_hp_after - p_hp_before,
      'attributed', true,
      'healed_other', (p_actor_character_id <> p_target_character_id),
      'lifesave', (p_hp_before = 0
                   and p_actor_character_id <> p_target_character_id),
      'actor_character_id', p_actor_character_id,
      'method', v_method,
      'in_battle', true),
    'battle-heal:' || p_battle_key || ':' || p_seq::text);
  return jsonb_build_object(
    'recorded', case when coalesce((v_result ->> 'inserted')::boolean, false)
                     then 1 else 0 end);
end;
$function$;

revoke execute on function public.record_heal_attribution(
  uuid, uuid, text, integer, integer, text, integer)
  from public, anon;
grant execute on function public.record_heal_attribution(
  uuid, uuid, text, integer, integer, text, integer)
  to authenticated;


-- §5 (cont.): evaluate_achievements — sum_payload branch; body otherwise verbatim from production.

CREATE OR REPLACE FUNCTION public.evaluate_achievements(p_event_id uuid, p_strict boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ev record;
  v_def record;
  v_new jsonb := '[]'::jsonb;
  -- Per-definition accumulator (fourth hold review, 2026-12-06):
  -- awards a definition earned are collected here and merged into
  -- v_new ONLY at the end of that definition's guarded block (see
  -- the merge just before the exception handler). If the block
  -- raises after inserting an award, the subtransaction rolls the
  -- insert back — and the award must not survive in the returned
  -- list. Appending straight to v_new kept rolled-back rows in
  -- the recorder's {"awards": [...]} return.
  v_def_new jsonb := '[]'::jsonb;
  v_count integer;
  v_value integer;
  v_max_tier integer;
  v_tier integer;
  v_rk text;
  v_rt integer;
  v_ok boolean;
begin
  select id, user_id, event_type, campaign_id, party_id, character_id,
         payload, created_at
    into v_ev
    from public.achievement_events where id = p_event_id;
  if not found then
    raise exception 'evaluate_achievements: event % not found.', p_event_id;
  end if;

  for v_def in
    select *
      from public.achievement_definitions
     where active is true
       and event_type = v_ev.event_type
     order by key
  loop
  begin
    v_ok := false;
    v_count := null;
    v_value := null;
    v_def_new := '[]'::jsonb;

    if v_def.rule_type = 'first_event' then
      -- Current event included: count >= 1 means "has happened".
      select count(*)::integer into v_count
        from public.achievement_events e
       where e.user_id = v_ev.user_id
         and e.event_type = v_def.event_type
         and (v_def.payload_filter is null
              or e.payload @> v_def.payload_filter);
      if v_count >= 1 then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    elsif v_def.rule_type = 'count_events' then
      select count(*)::integer into v_count
        from public.achievement_events e
       where e.user_id = v_ev.user_id
         and e.event_type = v_def.event_type
         and (v_def.payload_filter is null
              or e.payload @> v_def.payload_filter);
      if v_def.tier_steps is not null then
        foreach v_tier in array v_def.tier_steps loop
          if v_count >= v_tier then
            insert into public.user_achievements (user_id, key, tier)
            values (v_ev.user_id, v_def.key, v_tier)
            on conflict do nothing
            returning key, tier into v_rk, v_rt;
            if found then
              v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
            end if;
          end if;
        end loop;
      end if;

    elsif v_def.rule_type = 'count_distinct' then
      select count(distinct (e.payload ->> v_def.distinct_field))::integer
        into v_count
        from public.achievement_events e
       where e.user_id = v_ev.user_id
         and e.event_type = v_def.event_type
         and (v_def.payload_filter is null
              or e.payload @> v_def.payload_filter)
         and nullif(e.payload ->> v_def.distinct_field, '') is not null;
      if v_def.tier_steps is not null then
        foreach v_tier in array v_def.tier_steps loop
          if v_count >= v_tier then
            insert into public.user_achievements (user_id, key, tier)
            values (v_ev.user_id, v_def.key, v_tier)
            on conflict do nothing
            returning key, tier into v_rk, v_rt;
            if found then
              v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
            end if;
          end if;
        end loop;
      end if;

    elsif v_def.rule_type = 'threshold' then
      -- Event-only (third hold review, 2026-12-06): the value comes
      -- from THIS event's payload, never from a fresh read of a
      -- source table. For treasure_hunter that is gold_to — the
      -- balance recorded when the gold changed (Q1 LOCKED: current
      -- gold on hand; spending afterwards never revokes). The old
      -- live max(characters.gold) read is gone: it let recheck
      -- award from a current balance with no gold event behind it.
      -- A balance that reached 500 GP without an event earns
      -- nothing, on insert or on recheck.
      if v_def.value_field is not null then
        v_value := public.achievement_safe_int(v_ev.payload, v_def.value_field);
      else
        -- No usable value in this event's payload: skip it. A bad
        -- payload must not fail the gameplay transaction that emitted
        -- the event (safe-int read above returns NULL for a malformed
        -- value; the per-definition exception guard is the backstop).
        -- Malformed definitions are caught at migration time by
        -- validate_achievement_definitions() and at edit time by the
        -- definitions row trigger, not here.
        v_value := null;
      end if;
      if v_value is not null then
        if v_def.tier_steps is not null then
          foreach v_tier in array v_def.tier_steps loop
            if v_value >= v_tier then
              insert into public.user_achievements (user_id, key, tier)
              values (v_ev.user_id, v_def.key, v_tier)
              on conflict do nothing
              returning key, tier into v_rk, v_rt;
              if found then
                v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
              end if;
            end if;
          end loop;
        elsif v_def.tier_step is not null then
          -- Every multiple of tier_step up to tier_cap (treasure: 500s).
          v_max_tier := least(
            (v_value / v_def.tier_step) * v_def.tier_step,
            coalesce(v_def.tier_cap, 2147483647));
          for v_tier in
            select generate_series(v_def.tier_step, v_max_tier, v_def.tier_step)
          loop
            insert into public.user_achievements (user_id, key, tier)
            values (v_ev.user_id, v_def.key, v_tier)
            on conflict do nothing
            returning key, tier into v_rk, v_rt;
            if found then
              v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
            end if;
          end loop;
        end if;
      end if;

    elsif v_def.rule_type = 'sum_payload' then
      -- Healing Hands (healing phase, Amendments 1-2): sum one
      -- payload field across the user's events of this type
      -- matching the payload filter. Mirrors count_events, but
      -- the accumulator is a SUM, not a row count. Events whose
      -- payload lacks the field contribute nothing
      -- (achievement_safe_int reads NULL), so pre-system events
      -- can never mint totals on a recheck.
      if v_def.value_field is not null then
        select coalesce(sum(public.achievement_safe_int(
                 e.payload, v_def.value_field)), 0)::integer
          into v_count
          from public.achievement_events e
         where e.user_id = v_ev.user_id
           and e.event_type = v_def.event_type
           and (v_def.payload_filter is null
                or e.payload @> v_def.payload_filter);
        if v_def.tier_steps is not null then
          foreach v_tier in array v_def.tier_steps loop
            if v_count >= v_tier then
              insert into public.user_achievements (user_id, key, tier)
              values (v_ev.user_id, v_def.key, v_tier)
              on conflict do nothing
              returning key, tier into v_rk, v_rt;
              if found then
                v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
              end if;
            end if;
          end loop;
        end if;
      end if;

    elsif v_def.rule_type = 'event_flag' then
      -- Text comparison, not a ::boolean cast: a malformed payload
      -- value ('yes', '1') reads as false instead of raising.
      if (v_ev.payload ->> v_def.flag_field) = 'true' then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    elsif v_def.rule_type = 'state_check' then
      v_ok := false;
      if v_def.state_rule = 'both_sides' then
        -- One completed campaign as player, a different one as DM/owner.
        -- Roles come from the campaign_completed events' payloads,
        -- snapshotted from campaign_members.role at completion time.
        v_ok := exists (
          select 1 from public.achievement_events e
           where e.user_id = v_ev.user_id
             and e.event_type = 'campaign_completed'
             and e.payload ->> 'role' in ('dm', 'owner'))
          and exists (
          select 1 from public.achievement_events e
           where e.user_id = v_ev.user_id
             and e.event_type = 'campaign_completed'
             and e.payload ->> 'role' = 'player'
             and e.payload ->> 'campaign_id' not in (
               select x.payload ->> 'campaign_id'
                 from public.achievement_events x
                where x.user_id = v_ev.user_id
                  and x.event_type = 'campaign_completed'
                  and x.payload ->> 'role' in ('dm', 'owner')));
      elsif v_def.state_rule = 'table_regular' then
        -- 3 completed campaigns at this table (Q3 LOCKED), with the
        -- promised two-member gate: only completions whose snapshot
        -- member_count was >= 2 count. member_count is snapshotted
        -- into the campaign_completed payload at trigger time.
        select count(distinct (e.payload ->> 'campaign_id'))::integer
          into v_count
          from public.achievement_events e
         where e.user_id = v_ev.user_id
           and e.event_type = 'campaign_completed'
           and e.payload ->> 'party_id' = v_ev.payload ->> 'party_id'
           and coalesce(public.achievement_safe_int(e.payload, 'member_count'), 0) >= 2;
        v_ok := v_count >= 3;
      elsif v_def.state_rule = 'story_continues' then
        -- Q4 LOCKED, snapshot-based: everything comes from this
        -- story_started event's own payload (predecessor roster and
        -- new roster snapshotted at trigger time). No live reads of
        -- campaigns / campaign_members here.
        -- "Players" means people at the table, DM included: a duo of
        -- player + DM must be able to earn it.
        v_ok := (v_ev.payload ->> 'predecessor_campaign_id') is not null
          and coalesce(public.achievement_safe_int(v_ev.payload, 'overlap'), 0) >= 2
          and (v_ev.payload -> 'predecessor_members') ? v_ev.user_id::text
          and (v_ev.payload -> 'new_members') ? v_ev.user_id::text;
      elsif v_def.state_rule = 'story_worth_playing' then
        -- Another player started one of my published stories.
        -- INERT IN WAVE 1 (seventh hold review, 2026-12-06): the
        -- definition is inactive and no author event is emitted
        -- anywhere, so this branch can never award. It is kept
        -- (not deleted) so the rule survives for the day the badge
        -- returns with a start-flow binding. The sixth-hold
        -- design counted canonical author events (key
        -- 'story-copy:<source>:<campaign>'); roster events carry
        -- author_id NULL and can never count here.
        select count(distinct (e.payload ->> 'campaign_id'))::integer
          into v_count
          from public.achievement_events e
         where e.user_id = v_ev.user_id
           and e.event_type = 'story_started'
           and e.payload ->> 'author_id' = v_ev.user_id::text
           and e.payload ->> 'starter_id' is distinct from v_ev.user_id::text;
        v_ok := v_count >= 1;
      else
        raise exception 'unknown state_rule % for %.',
          v_def.state_rule, v_def.key;
      end if;
      if v_ok then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    else
      raise exception 'unknown rule_type % for %.',
        v_def.rule_type, v_def.key;
    end if;
    -- Merge point (fourth hold review, 2026-12-06): this line runs
    -- only if the whole definition block above completed without
    -- raising, so every award in v_def_new has a surviving insert
    -- behind it. An exception anywhere above skips this merge and
    -- the handler below reports the definition as skipped — its
    -- rolled-back awards never reach the recorder's return value.
    v_new := v_new || v_def_new;
  exception when others then
    -- Runtime guard (second hold review, 2026-12-06): one bad
    -- definition or malformed payload must not abort the gameplay
    -- transaction that emitted the event. The failing definition is
    -- skipped with a warning (visible in Postgres logs); the other
    -- definitions for this event still evaluate. The subtransaction
    -- rolls back any partial award the failed definition made, and
    -- its per-definition accumulator (v_def_new) is never merged
    -- into the returned list (fourth hold review, 2026-12-06), so
    -- the recorder cannot report a rolled-back award as earned.
    -- Migration-time validation + the definitions row trigger catch
    -- bad definitions at write time; this is the last line of
    -- defence, not the first.
    -- STRICT MODE (thirteenth hold review, 2026-12-07): the
    -- backfill must NOT fail soft — a warning there would let the
    -- recorder report an inserted event, the section count it,
    -- and the run finish, while on rerun the duplicate key returns
    -- without reevaluating. In strict mode the failure RAISES
    -- instead, so the calling section transaction rolls back
    -- whole and the run cannot complete until it is fixed.
    if coalesce(p_strict, false) then
      raise exception 'evaluate_achievements: definition % failed for event %: %',
        v_def.key, p_event_id, sqlerrm;
    end if;
    raise warning 'evaluate_achievements: skipping definition % for event %: %',
      v_def.key, p_event_id, sqlerrm;
  end;
  end loop;

  return v_new;
end;
$function$;


-- §5 (cont.): validate_achievement_definition_row — sum_payload branch; body otherwise verbatim from production.

CREATE OR REPLACE FUNCTION public.validate_achievement_definition_row(p_def achievement_definitions)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_step integer;
  v_prev integer;
begin
    -- Every rule type fires on an event_type: a definition with no
    -- event_type can never be loaded by the evaluator, so it is
    -- rejected here instead of sitting in the registry looking live.
    if p_def.event_type is null or btrim(p_def.event_type) = '' then
      raise exception 'achievement definition % (%): event_type is required.',
        p_def.key, p_def.rule_type;
    end if;

    if p_def.rule_type = 'count_distinct'
       and (p_def.distinct_field is null
            or btrim(p_def.distinct_field) = '') then
      raise exception 'achievement definition % (count_distinct): distinct_field is required.',
        p_def.key;
    end if;

    if p_def.rule_type = 'event_flag'
       and (p_def.flag_field is null or btrim(p_def.flag_field) = '') then
      raise exception 'achievement definition % (event_flag): flag_field is required.',
        p_def.key;
    end if;

    if p_def.tier_steps is not null then
      -- tier_steps values must be integers >= 1 (integer[] by type).
      foreach v_step in array p_def.tier_steps loop
        if v_step < 1 then
          raise exception 'achievement definition %: tier_steps must be >= 1 (got %).',
            p_def.key, v_step;
        end if;
      end loop;
    end if;

    if p_def.rule_type in ('count_events', 'count_distinct') then
      if p_def.tier_steps is null or cardinality(p_def.tier_steps) = 0 then
        raise exception 'achievement definition % (%): tier_steps must be non-empty.',
          p_def.key, p_def.rule_type;
      end if;
      v_prev := null;
      foreach v_step in array p_def.tier_steps loop
        if v_step <= 0 then
          raise exception 'achievement definition %: tier_steps must be > 0 (got %).',
            p_def.key, v_step;
        end if;
        if v_prev is not null and v_step <= v_prev then
          raise exception 'achievement definition %: tier_steps must be strictly ascending.',
            p_def.key;
        end if;
        v_prev := v_step;
      end loop;
    end if;

    if p_def.rule_type = 'threshold' then
      -- A bare threshold can never award: the evaluator only awards
      -- from tier_steps (a list) or tier_step (a step + cap). A
      -- threshold-only row would sit in the registry looking live
      -- while no event could ever earn it, so it is rejected here
      -- (second hold review, 2026-12-06). `threshold` is
      -- documentation of the first tier, not an award path.
      if p_def.tier_steps is null and p_def.tier_step is null then
        raise exception 'achievement definition % (threshold): needs tier_steps or tier_step; a bare threshold cannot award.',
          p_def.key;
      end if;
      if p_def.tier_step is not null and p_def.tier_step <= 0 then
        raise exception 'achievement definition %: tier_step must be > 0 (got %).',
          p_def.key, p_def.tier_step;
      end if;
      if p_def.tier_cap is not null
         and p_def.tier_step is not null
         and p_def.tier_cap < p_def.tier_step then
        raise exception 'achievement definition %: tier_cap (%) must be >= tier_step (%).',
          p_def.key, p_def.tier_cap, p_def.tier_step;
      end if;
      -- A threshold awards from a payload field (third hold review,
      -- 2026-12-06): value_source 'max_gold_on_hand' is retired —
      -- the evaluator never reads live balances, so no definition
      -- may use it.
      if p_def.value_field is null then
        raise exception 'achievement definition % (threshold): needs value_field (a payload field).',
          p_def.key;
      end if;
      if p_def.value_source = 'max_gold_on_hand' then
        raise exception 'achievement definition % (threshold): value_source ''max_gold_on_hand'' is retired (2026-12-06); the evaluator never reads live balances.',
          p_def.key;
      end if;
    end if;

    if p_def.rule_type = 'sum_payload' then
      if p_def.value_field is null
         or btrim(p_def.value_field) = '' then
        raise exception 'achievement definition % (sum_payload): value_field is required.',
          p_def.key;
      end if;
      if p_def.tier_steps is null or cardinality(p_def.tier_steps) = 0 then
        raise exception 'achievement definition % (sum_payload): tier_steps must be non-empty.',
          p_def.key;
      end if;
      v_prev := null;
      foreach v_step in array p_def.tier_steps loop
        if v_step <= 0 then
          raise exception 'achievement definition %: tier_steps must be > 0 (got %).',
            p_def.key, v_step;
        end if;
        if v_prev is not null and v_step <= v_prev then
          raise exception 'achievement definition %: tier_steps must be strictly ascending.',
            p_def.key;
        end if;
        v_prev := v_step;
      end loop;
    end if;

    if p_def.rule_type = 'state_check'
       and (p_def.state_rule is null or btrim(p_def.state_rule) = '') then
      raise exception 'achievement definition % (state_check): state_rule is required.',
        p_def.key;
    end if;

    if p_def.payload_filter is not null
       and jsonb_typeof(p_def.payload_filter) <> 'object' then
      raise exception 'achievement definition %: payload_filter must be a JSON object.',
        p_def.key;
    end if;
end;
$function$;


-- ===========================================================================
-- §5. Evaluator: sum_payload rule type
-- ===========================================================================

alter table public.achievement_definitions
  drop constraint if exists achievement_definitions_rule_type_check;
alter table public.achievement_definitions
  add constraint achievement_definitions_rule_type_check
  check (rule_type = any (array['first_event', 'count_events',
    'count_distinct', 'threshold', 'event_flag', 'state_check',
    'sum_payload']));

-- ===========================================================================
-- §6. Healing Hands definition — INACTIVE (activation is separate)
-- ===========================================================================

insert into public.achievement_definitions
  (key, name, image, how, rule_type, event_type, value_field,
   value_source, payload_filter, tier_steps, active)
values
  ('healing_hands', 'Healing Hands', 'healing-hands',
   'Heal other party members. Higher tiers land as your total healing grows: 25, 50, 100, 200, 350, 500, 750, 1000, 1500, 2000, 3000, and 5000 HP healed.',
   'sum_payload', 'heal', 'hp_healed', 'payload',
   '{"attributed": true, "healed_other": true}'::jsonb,
   array[25, 50, 100, 200, 350, 500, 750, 1000, 1500, 2000, 3000, 5000],
   false)
on conflict (key) do nothing;

-- ===========================================================================
-- §7. Post-checks
-- ===========================================================================

do $do$
declare
  v_total integer;
  v_active integer;
begin
  perform public.validate_achievement_definitions();
  select count(*), count(*) filter (where active)
    into v_total, v_active
    from public.achievement_definitions;
  if v_total <> 23 then
    raise exception 'achievement_definitions has % rows, expected 23 (22 + healing_hands).', v_total;
  end if;
  if v_active <> 20 then
    raise exception 'achievement_definitions has % active rows, expected 20 (activation is a separate step).', v_active;
  end if;
  if exists (select 1 from public.achievement_definitions
              where key = 'lifesaver' and active is true) then
    raise exception 'lifesaver must stay inactive in this chunk (activation is separate).';
  end if;
  if exists (select 1 from public.achievement_definitions
              where key = 'healing_hands' and active is true) then
    raise exception 'healing_hands must stay inactive in this chunk (activation is separate).';
  end if;
  if (select flag_field from public.achievement_definitions
       where key = 'lifesaver') <> 'target_was_down' then
    raise exception 'lifesaver flag_field must stay target_was_down until the activation chunk.';
  end if;
  if not (select relrowsecurity from pg_class
           where oid = 'public.character_changes'::regclass) then
    raise exception 'character_changes must have RLS enabled.';
  end if;
  if not (select relrowsecurity from pg_class
           where oid = 'public.achievement_definitions'::regclass) then
    raise exception 'achievement_definitions must have RLS enabled.';
  end if;
end
$do$;

commit;
