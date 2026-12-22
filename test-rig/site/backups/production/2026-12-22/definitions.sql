-- The Quest Table production definitions snapshot
-- Captured 2026-12-22T18:00:47

-- ===== FUNCTIONS (193) =====
CREATE OR REPLACE FUNCTION public.achievement_acquire_emitter_lock()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform pg_advisory_xact_lock(hashtext('achievement:emitter'));
end;
$function$

CREATE OR REPLACE FUNCTION public.achievement_backfill_candidates_hash()
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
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
$function$

CREATE OR REPLACE FUNCTION public.achievement_backfill_section_hash(p_section text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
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
$function$

CREATE OR REPLACE FUNCTION public.achievement_check_story_switch_destination(p_campaign_id uuid, p_party_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_party uuid;
  v_completed timestamptz;
begin
  select party_id, completed_at into v_party, v_completed
    from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is distinct from p_party_id then
    raise exception 'That campaign is not in this party.';
  end if;
  if v_completed is not null then
    raise exception 'That campaign is finished.';
  end if;
end;
$function$

CREATE OR REPLACE FUNCTION public.achievement_lock_recipients(p_user_ids uuid[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid;
begin
  -- Emitter lock first: establishes the transaction-wide order
  -- before the first per-user lock in this transaction is taken.
  perform public.achievement_acquire_emitter_lock();
  -- Then the full recipient list, ascending, deduplicated. The
  -- caller must pass the COMPLETE list for its emission pass --
  -- roster plus off-roster author, rater plus author, joiner plus
  -- inviter -- never a partial list followed by a second pass
  -- that adds a recipient sorting earlier than one already locked.
  for v_uid in
    select distinct uid from unnest(coalesce(p_user_ids, '{}'::uuid[])) as uid
     where uid is not null
     order by uid
  loop
    perform pg_advisory_xact_lock(hashtext('achievement:' || v_uid::text));
  end loop;
end;
$function$

CREATE OR REPLACE FUNCTION public.achievement_pre_lock_campaign_chain(p_campaign_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_party uuid;
  v_party_under_lock uuid;
begin
  if p_campaign_id is null then
    return;
  end if;
  select party_id into v_party
    from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'achievement: campaign % not found; refusing to emit against a missing campaign.', p_campaign_id;
  end if;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for no key update;
  end if;
  perform 1 from public.campaigns where id = p_campaign_id for no key update;
  -- TENTH HOLD REVIEW (2026-12-07): recheck UNCONDITIONALLY.
  -- The old code only rechecked when the first read saw a party,
  -- so a campaign that gained a party between the plain read and
  -- the campaign lock (null -> party) sailed through with no
  -- party row locked at all, and a campaign deleted between the
  -- reads was never noticed. The re-read below always runs: a
  -- missing row fails closed, and any party change — including
  -- null -> party — raises instead of emitting against the wrong
  -- (or unlocked) party.
  select party_id into v_party_under_lock
    from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'achievement: campaign % vanished mid-transaction; refusing to emit.', p_campaign_id;
  end if;
  if v_party_under_lock is distinct from v_party then
    raise exception 'achievement: campaign % moved parties mid-transaction; refusing to emit against a stale party.', p_campaign_id;
  end if;
end;
$function$

CREATE OR REPLACE FUNCTION public.achievement_pre_lock_story_switch_emitters(p_old_campaign uuid, p_party_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.achievement_lock_recipients(
    array(select user_id from (
      select user_id from public.campaign_members
       where campaign_id = p_old_campaign
      union
      select user_id from public.party_members
       where party_id = p_party_id
    ) s order by user_id));
end;
$function$

CREATE OR REPLACE FUNCTION public.achievement_pre_lock_story_switch_rows(p_old_campaign uuid, p_new_campaign uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  -- (2) old campaign row, even when already completed.
  if p_old_campaign is not null then
    perform 1 from public.campaigns where id = p_old_campaign for update;
  end if;
  -- (3) new campaign row, when it already exists (set path, or the
  -- row create just inserted — the INSERT already locked it, and
  -- this re-acquires the same lock in the same transaction).
  if p_new_campaign is not null then
    perform 1 from public.campaigns where id = p_new_campaign for update;
  end if;
end;
$function$

CREATE OR REPLACE FUNCTION public.achievement_safe_int(p_payload jsonb, p_field text)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case
    when p_payload is null or p_field is null then null
    when (p_payload ->> p_field) ~ '^-?[0-9]+$'
      then (p_payload ->> p_field)::integer
    else null
  end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_apply_character_change_impl(p_character_id uuid, p_patch jsonb, p_expected_revision integer, p_kind text, p_detail text, p_amount integer, p_source text, p_meta_extra jsonb, p_verified_context boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_meta jsonb := coalesce(p_meta_extra, '{}'::jsonb);
  v_new_hp integer; v_new_temp_hp integer; v_new_xp integer;
  v_new_gold integer; v_new_level integer; v_new_inventory text;
  v_new_conditions jsonb; v_new_concentration jsonb;
  v_new_rev integer; v_change_id uuid;
begin
  if p_verified_context is not true then
    raise exception 'ai_dm_apply_character_change_impl requires a verified context.';
  end if;
  if not public.ai_dm_patch_is_valid(p_kind, p_patch) then
    raise exception 'invalid patch for kind %', p_kind;
  end if;
  if p_expected_revision is null then
    raise exception 'expected revision is required';
  end if;
  if p_detail is null or btrim(p_detail) = '' then
    raise exception 'detail is required';
  end if;
  -- Party-first lock order, identical to the public RPC.
  select party_id into v_party from public.characters where id = p_character_id;
  if not found then raise exception 'character not found'; end if;
  if v_party is null then raise exception 'character is not at a table'; end if;
  select active_campaign_id into v_campaign from public.parties where id = v_party for update;
  if not found then raise exception 'character is not at a table'; end if;
  select id, party_id, user_id, hp, temp_hp, xp, gold, level, inventory, conditions, concentration, revision
    into v_char from public.characters where id = p_character_id for update;
  if not found then raise exception 'character not found'; end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;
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
    conditions = coalesce(p_patch->'conditions', conditions),
    concentration = case when p_patch ? 'concentration'
      then case when p_patch->'concentration' = 'null'::jsonb then null else p_patch->'concentration' end
      else concentration end,
    updated_at = now()
    where id = p_character_id
    returning hp, temp_hp, xp, gold, level, inventory, conditions, concentration, revision
    into v_new_hp, v_new_temp_hp, v_new_xp, v_new_gold, v_new_level, v_new_inventory, v_new_conditions, v_new_concentration, v_new_rev;
  if not found then raise exception 'character update did not apply'; end if;
  perform set_config('app.character_change', '', true);
  if p_patch ? 'hp' then v_meta := v_meta || jsonb_build_object('hp_from', v_char.hp, 'hp_to', v_new_hp); end if;
  if p_patch ? 'temp_hp' then v_meta := v_meta || jsonb_build_object('temp_hp_from', v_char.temp_hp, 'temp_hp_to', v_new_temp_hp); end if;
  if p_patch ? 'xp' then v_meta := v_meta || jsonb_build_object('xp_from', v_char.xp, 'xp_to', v_new_xp); end if;
  if p_patch ? 'gold' then v_meta := v_meta || jsonb_build_object('gold_from', v_char.gold, 'gold_to', v_new_gold); end if;
  if p_patch ? 'level' then v_meta := v_meta || jsonb_build_object('level_from', v_char.level, 'level_to', v_new_level); end if;
  if p_patch ? 'inventory' then v_meta := v_meta || jsonb_build_object('inventory_from', v_char.inventory, 'inventory_to', v_new_inventory); end if;
  -- Same undo-data rule as apply_character_change (checker Note 1):
  -- whenever the kind is conditions or either field is touched, record
  -- the full before/after of BOTH fields, so a concentration-only AI
  -- effect (concentration_set/clear) can be undone like any other.
  if p_kind = 'conditions' or p_patch ? 'conditions' or p_patch ? 'concentration' then v_meta := v_meta || jsonb_build_object('conditions_from', coalesce(v_char.conditions, '[]'::jsonb), 'conditions_to', v_new_conditions, 'concentration_from', v_char.concentration, 'concentration_to', v_new_concentration); end if;
  v_meta := v_meta || jsonb_build_object('revision', v_new_rev);
  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (v_campaign, case when v_campaign is null then v_char.party_id end,
            p_character_id, p_kind, p_detail, p_amount, coalesce(p_source,'ai_dm'), v_meta)
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev,
                            'campaign_id', v_campaign);
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_award_xp_impl(p_character_id uuid, p_amount integer, p_detail text, p_meta_extra jsonb, p_verified_context boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_party uuid;
  v_campaign uuid;
  v_xp_from integer;
  v_xp_to integer;
  v_level_from integer;
  v_target integer;
  v_level integer;
  v_cd jsonb;
  v_hit_die integer;
  v_con_mod integer;
  v_roll integer;
  v_delta integer;
  v_hp integer;
  v_max_hp integer;
  v_features text;
  v_step jsonb;
  v_grant jsonb;
  v_levels jsonb := '[]'::jsonb;
  v_owed jsonb := '[]'::jsonb;
  v_new_rev integer;
  v_i integer;
  v_change_id uuid;
  v_change_ids jsonb := '[]'::jsonb;
begin
  if p_verified_context is not true then
    raise exception 'ai_dm_award_xp_impl requires a verified context.';
  end if;
  if p_amount is null or p_amount = 0 then
    raise exception 'amount must be a non-zero whole number';
  end if;
  if p_detail is null or btrim(p_detail) = '' then
    raise exception 'detail is required';
  end if;

  -- Party-first lock order, same protocol as apply_character_change
  -- and as the real award_xp.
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
  select * into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;
  if coalesce(v_char.dismissed, false) then
    raise exception 'character is dismissed';
  end if;

  v_xp_from := coalesce(v_char.xp, 0);
  v_xp_to := greatest(0, v_xp_from + p_amount);
  v_level_from := coalesce(v_char.level, 1);
  v_target := greatest(v_level_from, public.level_for_xp(v_xp_to));
  v_target := least(v_target, 20);
  v_level := v_level_from;
  v_hp := coalesce(v_char.hp, 0);
  v_max_hp := coalesce(v_char.max_hp, 0);
  v_features := v_char.features;

  select data into v_cd from public.class_data
  where class_key = public.class_key_of(v_char.class);

  if v_target > v_level_from then
    if v_cd is null then
      raise exception 'no class data for class %', v_char.class;
    end if;
    v_hit_die := (v_cd ->> 'hitDie')::integer;
    v_con_mod := floor((coalesce(v_char.con, 10) - 10) / 2.0)::integer;

    while v_level < v_target loop
      v_level := v_level + 1;
      -- The system rolls the hit die at the award moment and shows
      -- its work (character_level_ups + the change log).
      v_roll := 1 + floor(random() * v_hit_die)::integer;
      v_delta := greatest(1, v_roll + v_con_mod);
      v_hp := v_hp + v_delta;
      v_max_hp := v_max_hp + v_delta;

      v_step := public.grants_at_level(v_cd, v_level, v_char.subclass);
      v_features := public.append_text_lines(
        v_features,
        (select coalesce(array_agg(x), array[]::text[])
         from jsonb_array_elements_text(v_step -> 'automatic') x));

      insert into public.character_level_ups
        (character_id, campaign_id, party_id, from_level, to_level,
         hit_die, die_roll, con_modifier, hp_delta, xp_after,
         source, source_ref)
      values
        (p_character_id, v_campaign, v_party, v_level - 1, v_level,
         v_hit_die, v_roll, v_con_mod, v_delta, v_xp_to,
         'award_xp', p_meta_extra ->> 'source_ref');

      for v_grant in select * from jsonb_array_elements(v_step -> 'grants') loop
        insert into public.character_owed_choices
          (character_id, level_granted, kind, grant_key, detail)
        values
          (p_character_id, v_level, v_grant ->> 'kind',
           v_grant ->> 'grant_key',
           jsonb_build_object(
             'picks', coalesce((v_grant ->> 'picks')::integer, 1),
             'feature', v_grant ->> 'feature',
             'choice', coalesce(v_grant -> 'detail', '{}'::jsonb),
             'source', 'levelup'))
        on conflict (character_id, grant_key) do nothing;
        v_owed := v_owed || jsonb_build_array(v_grant ->> 'grant_key');
      end loop;

      v_levels := v_levels || jsonb_build_array(jsonb_build_object(
        'level', v_level, 'hit_die', v_hit_die, 'die_roll', v_roll,
        'con_modifier', v_con_mod, 'hp_delta', v_delta));
    end loop;
  end if;

  perform set_config('app.levelup_change', '1', true);
  update public.characters set
    xp = v_xp_to,
    level = v_level,
    hp = v_hp,
    max_hp = v_max_hp,
    features = v_features,
    updated_at = now()
    where id = p_character_id
    returning revision into v_new_rev;
  if not found then
    raise exception 'character update did not apply';
  end if;
  perform set_config('app.levelup_change', '', true);

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
  values
    (v_campaign, case when v_campaign is null then v_party end,
     p_character_id, 'xp', p_detail, p_amount, 'ai_dm',
     coalesce(p_meta_extra, '{}'::jsonb) || jsonb_build_object(
       'xp_from', v_xp_from, 'xp_to', v_xp_to,
       'revision', v_new_rev))
  returning id into v_change_id;
  v_change_ids := v_change_ids || jsonb_build_array(v_change_id);

  -- One 'level' change row per level gained: this is the row kind
  -- the app's animation mapping plays the "Level up!" burst from,
  -- and its detail shows the hit-die roll's work in the log.
  for v_i in 1 .. jsonb_array_length(v_levels) loop
    v_step := v_levels -> (v_i - 1);
    insert into public.character_changes
      (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values
      (v_campaign, case when v_campaign is null then v_party end,
       p_character_id, 'level',
       'Level ' || (v_level_from + v_i - 1)::text || ' -> ' ||
         (v_level_from + v_i)::text ||
         ' — hit die d' || (v_step ->> 'hit_die') || ' rolled ' ||
         (v_step ->> 'die_roll') || ', ' ||
         (case when (v_step ->> 'con_modifier')::integer >= 0 then '+' else '' end) ||
         (v_step ->> 'con_modifier') || ' Con -> +' ||
         (v_step ->> 'hp_delta') || ' HP',
       v_level_from + v_i, 'auto',
       jsonb_build_object(
         'level_from', v_level_from + v_i - 1,
         'level_to', v_level_from + v_i,
         'hit_die', (v_step ->> 'hit_die')::integer,
         'die_roll', (v_step ->> 'die_roll')::integer,
         'con_modifier', (v_step ->> 'con_modifier')::integer,
         'hp_delta', (v_step ->> 'hp_delta')::integer,
         'revision', v_new_rev))
    returning id into v_change_id;
    v_change_ids := v_change_ids || jsonb_build_array(v_change_id);
  end loop;

  return jsonb_build_object(
    'change_ids', v_change_ids,
    'change_id', v_change_ids ->> 0,
    'character_id', p_character_id,
    'xp_from', v_xp_from, 'xp_to', v_xp_to, 'xp', v_xp_to,
    'level_from', v_level_from, 'level_to', v_level,
    'levels', v_levels, 'owed', v_owed, 'revision', v_new_rev);
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_battle_apply_hp(p_campaign_id uuid, p_turn_id uuid, p_lock_token uuid, p_combatant_id uuid, p_delta integer, p_actor_character_id uuid, p_battle_key text, p_seq integer, p_why text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_state record;
  v_bs record;
  v_c record;
  v_new_hp integer;
  v_key text;
  v_terminal text;
begin
  if auth.uid() is not null then
    raise exception 'ai_dm_battle_apply_hp is not available to signed-in callers.';
  end if;
  if p_delta is null or p_delta = 0 then
    raise exception 'battle hp delta must be non-zero';
  end if;
  select * into v_state from public.ai_dm_state where campaign_id = p_campaign_id;
  if not found or v_state.lock_token is null or v_state.lock_token <> p_lock_token then
    raise exception 'turn lock token does not match the campaign''s current lock';
  end if;
  select * into v_bs from public.battle_state where campaign_id = p_campaign_id;
  if not found then raise exception 'no battle state for this campaign'; end if;
  if v_bs.terminal_result is not null then
    raise exception 'the battle is already decided';
  end if;
  select * into v_c from public.combatants
   where id = p_combatant_id and campaign_id = p_campaign_id for update;
  if not found then raise exception 'combatant not found for this campaign'; end if;
  -- changeCombatantHp's clamp, exactly: 0..max_hp.
  v_new_hp := least(v_c.max_hp, greatest(0, v_c.hp + p_delta));
  update public.combatants set hp = v_new_hp where id = p_combatant_id;
  -- Durable heal attribution (design 9.3): only a real raise on a
  -- character-linked target, only with a named actor, and a
  -- companion actor earns no event (the standing ruling, enforced
  -- inside record_heal_attribution's own eligibility rules — here
  -- we record the durable key and the turn record carries the
  -- attribution payload the audit reads; the flush into the
  -- achievement machinery happens through the same internal
  -- eligibility check the public RPC performs, replicated below).
  if p_delta > 0 and v_new_hp > v_c.hp and v_c.character_id is not null
     and p_actor_character_id is not null then
    v_key := 'battle-heal:' || coalesce(p_battle_key,'') || ':ai:'
             || p_turn_id::text || ':' || coalesce(p_seq,0)::text;
    insert into public.ai_dm_battle_heal_keys (idempotency_key, campaign_id, turn_id)
    values (v_key, p_campaign_id, p_turn_id)
    on conflict (idempotency_key) do nothing;
    if found then
      -- Same call shape as the public RPC; the service role has no
      -- auth.uid(), so the public RPC's DM-caller check cannot be
      -- reused directly — the attribution row is written by the
      -- achievement system's own table contract instead, through
      -- the heal-attribution event insert the RPC performs. See
      -- BUILD-NOTES: this is the one place the internal seam is a
      -- faithful re-implementation, rehearsed against the public
      -- RPC's outcomes.
      perform public.ai_dm_record_heal_attribution_impl(
        v_c.character_id, p_actor_character_id, 'spell',
        v_c.hp, v_new_hp, coalesce(p_battle_key,''),
        p_turn_id, coalesce(p_seq,0), true);
    end if;
  end if;
  v_terminal := public.ai_dm_battle_terminal_eval_impl(p_campaign_id, p_battle_key, true);
  return jsonb_build_object('ok', true, 'combatant_id', p_combatant_id,
                            'hp_from', v_c.hp, 'hp_to', v_new_hp,
                            'terminal', v_terminal);
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_battle_terminal_eval_impl(p_campaign_id uuid, p_battle_key text, p_verified_context boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_bs record;
  v_enemy_stands boolean; v_party_stands boolean; v_party_present integer;
  v_party_down boolean; v_enemy_down boolean; v_enemies_seen boolean;
  v_result text := null;
  v_event_id uuid;
  v_text text; v_effect text;
  v_created_by uuid;
begin
  if p_verified_context is not true then
    raise exception 'ai_dm_battle_terminal_eval_impl requires a verified context.';
  end if;
  if p_battle_key is null or btrim(p_battle_key) = '' then return null; end if;
  select * into v_bs from public.battle_state where campaign_id = p_campaign_id for update;
  if not found or v_bs.terminal_result is not null then return null; end if;
  if v_bs.terminal_battle_key is not distinct from p_battle_key
     and v_bs.terminal_battle_key is not null then
    return null; -- this battle was already celebrated
  end if;
  select exists(select 1 from public.combatants where campaign_id = p_campaign_id and side='enemy' and hp > 0),
         exists(select 1 from public.combatants where campaign_id = p_campaign_id and side='party' and hp > 0),
         (select count(*) from public.combatants where campaign_id = p_campaign_id and side='party'),
         exists(select 1 from public.combatants where campaign_id = p_campaign_id and side='party' and hp <= 0),
         exists(select 1 from public.combatants where campaign_id = p_campaign_id and side='enemy' and hp <= 0)
    into v_enemy_stands, v_party_stands, v_party_present, v_party_down, v_enemy_down;
  -- Enemies-seen, mirrored from fire_battle_terminal_once
  -- (migrations/auto-animation-synth-victory.sql, Fix Pass 2 /
  -- checker N5): the RPC's victory test is "no enemy standing AND
  -- (an enemy is down OR p_enemies_seen) AND a party member
  -- standing" — it deliberately does NOT require an enemy row to
  -- still exist, because rows can be removed after being downed
  -- and the seen fact is what proves it was a battle. This impl's
  -- only caller is ai_dm_battle_apply_hp, mid-battle, applying an
  -- HP change to a combatant of this battle — enemies have
  -- necessarily been seen, which is exactly the `true` this impl
  -- already passes as p_enemies_seen to the RPC below. The old
  -- "no enemy row exists at all -> return null" test was narrower
  -- than the RPC's and blocked the fallback's celebration for a
  -- battle whose downed enemy rows had been removed; it is gone.
  v_enemies_seen := true;
  if not v_enemy_stands and (v_enemy_down or v_enemies_seen) and v_party_stands then v_result := 'victory';
  elsif v_enemy_stands and not v_party_stands and (v_party_present > 0 or v_party_down) then v_result := 'defeat';
  end if;
  if v_result is null then return null; end if;
  -- Fire through the existing RPC when it can run (a signed-in DM
  -- context); it re-verifies and holds the marker itself.
  begin
    select public.fire_battle_terminal_once(
      p_campaign_id, p_battle_key, v_result, true, v_party_down)
      into v_event_id;
    if v_event_id is not null then
      return v_result;
    end if;
    -- The RPC returned null: it either found the marker already
    -- set (already celebrated — nothing more to do) or its
    -- re-verification declined. Respect it; do not force a second
    -- celebration over its refusal.
    return null;
  exception when others then
    -- Expected on every service-role call: the RPC requires a
    -- signed-in campaign DM (auth.uid()), which the service role
    -- does not have. Fall through to the identical-event fallback
    -- below — never to a marker-only write.
    v_event_id := null;
  end;
  -- Fallback: insert the identical dm_events celebration row the
  -- RPC inserts, then set the marker — atomically, exactly once.
  -- A manual Victory! for this battle already celebrated it (the
  -- RPC's own guard, mirrored): take the marker without a second
  -- event, exactly as the RPC does in that case.
  if v_result = 'victory' and p_battle_key ~ '^\d{4}-\d{2}-\d{2}[T ]'
     and exists (
       select 1 from public.dm_events
        where campaign_id = p_campaign_id
          and kind = 'custom' and effect = 'sparkle' and text = 'Victory!'
          and target_character is null
          and created_at >= p_battle_key::timestamptz
     ) then
    update public.battle_state
       set terminal_battle_key = p_battle_key, terminal_result = 'victory'
     where campaign_id = p_campaign_id and terminal_result is null;
    return case when found then v_result else null end;
  end if;
  if v_result = 'victory' then v_text := 'Victory!'; v_effect := 'sparkle';
  else v_text := 'Defeat!'; v_effect := 'down'; end if;
  -- The celebration row's author (Fix Pass 5, finding J):
  -- dm_events.created_by is NOT NULL, and the service role has no
  -- auth.uid() to borrow — the row is authored by the campaign's
  -- owner, or by the party/table's creator when the campaign has
  -- no owner. If neither exists there is no real user to credit,
  -- so no celebration is written and the marker stays unset (the
  -- deciding HP change that reached this impl still lands; a
  -- later client-observed firing can still celebrate) rather
  -- than raising and rolling that HP change back with it.
  select owner_id into v_created_by
    from public.campaigns where id = p_campaign_id;
  if v_created_by is null then
    select pt.created_by into v_created_by
      from public.campaigns c
      join public.parties pt on pt.id = c.party_id
     where c.id = p_campaign_id;
  end if;
  if v_created_by is null then return null; end if;
  insert into public.dm_events
    (campaign_id, kind, text, effect, target_combatant, target_character, animation_id, created_by)
  values
    (p_campaign_id, 'custom', v_text, v_effect, null, null, null, v_created_by)
  returning id into v_event_id;
  update public.battle_state
     set terminal_battle_key = p_battle_key, terminal_result = v_result
   where campaign_id = p_campaign_id and terminal_result is null;
  if not found then
    -- Lost a race with another firing (near-unreachable: the row
    -- lock above serialises evaluations): remove this call's
    -- event row so no second celebration survives.
    delete from public.dm_events where id = v_event_id;
    return null;
  end if;
  return v_result;
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_challenge_create(p_campaign_id uuid, p_turn_id uuid, p_reason text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'ai_dm_challenge_create requires a signed-in user.';
  end if;
  if not public.can_control_ai_dm(p_campaign_id) then
    raise exception 'Only the campaign DM or the host can challenge an AI DM decision.';
  end if;
  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'Say what looks wrong, in a line or two.';
  end if;
  if not exists (select 1 from public.ai_dm_turns
                  where id = p_turn_id and campaign_id = p_campaign_id) then
    raise exception 'That AI turn does not belong to this campaign.';
  end if;
  if exists (select 1 from public.ai_dm_challenges
              where turn_id = p_turn_id and status = 'open') then
    raise exception 'That turn already has an open challenge.';
  end if;
  insert into public.ai_dm_challenges (campaign_id, turn_id, raised_by, reason)
  values (p_campaign_id, p_turn_id, auth.uid(), btrim(p_reason))
  returning id into v_id;
  insert into public.ai_dm_state (campaign_id) values (p_campaign_id)
    on conflict (campaign_id) do nothing;
  update public.ai_dm_state
     set correction_queue = correction_queue || jsonb_build_array(jsonb_build_object(
           'kind', 'challenge_opened', 'challenge_id', v_id,
           'turn_id', p_turn_id, 'reason', btrim(p_reason),
           'at', now()))
   where campaign_id = p_campaign_id;
  return v_id;
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_challenge_rule(p_challenge_id uuid, p_uphold boolean, p_note text, p_correction_log_entry_id uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ch record;
begin
  if auth.uid() is null then
    raise exception 'ai_dm_challenge_rule requires a signed-in user.';
  end if;
  select * into v_ch from public.ai_dm_challenges where id = p_challenge_id for update;
  if not found then raise exception 'That challenge does not exist.'; end if;
  if not public.can_control_ai_dm(v_ch.campaign_id) then
    raise exception 'Only the campaign DM or the host can rule on a challenge.';
  end if;
  if v_ch.status <> 'open' then
    raise exception 'That challenge has already been ruled on.';
  end if;
  update public.ai_dm_challenges
     set status = case when p_uphold then 'upheld' else 'corrected' end,
         ruling_note = p_note,
         correction_log_entry_id = p_correction_log_entry_id,
         ruled_at = now(), ruled_by = auth.uid()
   where id = p_challenge_id;
  update public.ai_dm_state
     set correction_queue = correction_queue || jsonb_build_array(jsonb_build_object(
           'kind', case when p_uphold then 'challenge_upheld' else 'challenge_corrected' end,
           'challenge_id', p_challenge_id, 'turn_id', v_ch.turn_id,
           'reason', v_ch.reason, 'ruling_note', p_note,
           'correction_log_entry_id', p_correction_log_entry_id,
           'at', now()))
   where campaign_id = v_ch.campaign_id;
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_create_quest_impl(p_campaign_id uuid, p_title text, p_description text, p_verified_context boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_party uuid; v_id uuid;
begin
  if p_verified_context is not true then
    raise exception 'ai_dm_create_quest_impl requires a verified context.';
  end if;
  if p_title is null or btrim(p_title) = '' then
    raise exception 'Give the quest a title.';
  end if;
  select party_id into v_party from public.campaigns where id = p_campaign_id;
  if not found then raise exception 'Campaign not found.'; end if;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for update;
  end if;
  perform 1 from public.campaigns where id = p_campaign_id for update;
  if not found then raise exception 'Campaign not found.'; end if;
  perform set_config('app.quest_write', '1', true);
  insert into public.quests (campaign_id, title, description, status)
  values (p_campaign_id, btrim(p_title), p_description, 'Active')
  returning id into v_id;
  perform set_config('app.quest_write', '', true);
  return v_id;
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_patch_is_valid(p_kind text, p_patch jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_allowed text[];
  v_required text[];
  v_key text;
  v_req text;
begin
  if p_patch is null or jsonb_typeof(p_patch) <> 'object' then return false; end if;
  if p_kind = 'hp' then
    v_allowed := array['hp','temp_hp']; v_required := array['hp'];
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
  elsif p_kind = 'conditions' then
    v_allowed := array['conditions','concentration']; v_required := array[]::text[];
  else
    return false;
  end if;
  for v_key in select * from jsonb_object_keys(p_patch) loop
    if not (v_key = any(v_allowed)) then return false; end if;
    if v_key in ('conditions','concentration') then
      null; -- jsonb shape checked below for the conditions kind
    elsif v_key = 'inventory' then
      if jsonb_typeof(p_patch->v_key) <> 'string' then return false; end if;
    elsif jsonb_typeof(p_patch->v_key) <> 'number'
       or (p_patch->>v_key)::numeric % 1 <> 0 then
      return false;
    end if;
  end loop;
  foreach v_req in array v_required loop
    if not (p_patch ? v_req) then return false; end if;
  end loop;
  if p_kind = 'conditions' then
    return public.conditions_is_valid(
      coalesce(p_patch->'conditions', '[]'::jsonb),
      case when p_patch ? 'concentration' then p_patch->'concentration' else null end);
  end if;
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_record_heal_attribution_impl(p_target_character_id uuid, p_actor_character_id uuid, p_method text, p_hp_before integer, p_hp_after integer, p_battle_key text, p_turn_id uuid, p_seq integer, p_verified_context boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_target record; v_actor record; v_campaign uuid; v_method text; v_result jsonb;
begin
  if p_verified_context is not true then
    raise exception 'ai_dm_record_heal_attribution_impl requires a verified context.';
  end if;
  if p_battle_key is null or btrim(p_battle_key) = '' then
    raise exception 'record_heal_attribution requires a battle key.';
  end if;
  v_method := case when p_method in
    ('spell','potion_given','potion_self','help_up','spare_the_dying','other')
    then p_method else 'other' end;
  select id, party_id, campaign_id, user_id, player,
         coalesce(dismissed,false) as is_dismissed,
         coalesce(join_mode,'') as join_mode
    into v_target from public.characters where id = p_target_character_id;
  if not found then
    raise exception 'record_heal_attribution: target character not found.';
  end if;
  select id, party_id, user_id, player,
         coalesce(dismissed,false) as is_dismissed,
         coalesce(join_mode,'') as join_mode
    into v_actor from public.characters where id = p_actor_character_id;
  if not found
     or v_actor.party_id is distinct from v_target.party_id
     or v_actor.is_dismissed or v_actor.join_mode = 'pending' then
    return false;
  end if;
  if v_target.user_id is null
     or left(coalesce(v_target.player,''),4) = 'npc_'
     or v_target.is_dismissed then
    return false;
  end if;
  if p_hp_after is null or p_hp_before is null or p_hp_after <= p_hp_before then
    return false;
  end if;
  if v_actor.user_id is null
     or left(coalesce(v_actor.player,''),4) = 'npc_' then
    return false; -- companion actor: no event, no award (Decision 3A)
  end if;
  select active_campaign_id into v_campaign from public.parties where id = v_target.party_id;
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
      'lifesave', (p_hp_before = 0 and p_actor_character_id <> p_target_character_id),
      'actor_character_id', p_actor_character_id,
      'method', v_method,
      'in_battle', true),
    'battle-heal:' || p_battle_key || ':ai:' || p_turn_id::text || ':' || p_seq::text);
  return coalesce((v_result->>'inserted')::boolean, false);
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_release_round(p_round_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_round record;
  v_is_dm_seat boolean;
  v_answered boolean;
  v_dm_release_ok boolean := false;
begin
  if auth.uid() is null then
    raise exception 'ai_dm_release_round requires a signed-in user.';
  end if;
  select * into v_round from public.ai_dm_collection_rounds
   where id = p_round_id for update;
  if not found then
    raise exception 'That round does not exist.';
  end if;
  if v_round.status <> 'collecting' then
    raise exception 'That round is not waiting on anyone.';
  end if;
  if not public.is_campaign_member(v_round.campaign_id) then
    raise exception 'You are not a member of that campaign.';
  end if;
  v_is_dm_seat := public.can_control_ai_dm(v_round.campaign_id);
  v_answered := exists (
    select 1 from public.ai_dm_collection_answers a
    where a.round_id = p_round_id and a.user_id = auth.uid() and a.is_current
  );
  -- DM seat (Rec 2A, checker F6): nudge-due alone is NOT enough —
  -- a round opened at 02:00 is nudge-due at 02:30 but no push can
  -- be sent until 09:00, so the nudge has not had its chance. The
  -- DM seat may release only when a nudge was actually recorded
  -- for at least one MISSING participant (nudged_user_ids
  -- intersects the still-unanswered set), or a full in-window
  -- opportunity (12 hours, mirroring the function's auto-release
  -- fallback) has passed since the nudge fell due.
  if v_is_dm_seat
     and v_round.nudge_due_at is not null
     and v_round.nudge_due_at <= now() then
    v_dm_release_ok :=
      exists (
        select 1
          from jsonb_array_elements(coalesce(v_round.participants, '[]'::jsonb)) p
         where (p ->> 'user_id') in (
                 select e from jsonb_array_elements_text(
                   coalesce(v_round.nudged_user_ids, '[]'::jsonb)) e)
           and not exists (
                 select 1 from public.ai_dm_collection_answers a
                  where a.round_id = p_round_id
                    and a.user_id = (p ->> 'user_id')::uuid
                    and a.is_current)
      )
      or v_round.nudge_due_at <= now() - interval '12 hours';
  end if;
  if v_dm_release_ok then
    null; -- DM seat, after the nudge has had its chance: allowed.
  elsif v_answered and v_round.opened_at <= now() - interval '4 hours' then
    null; -- Answered player, after 4 hours: allowed.
  else
    raise exception 'This round cannot be released yet.';
  end if;
  update public.ai_dm_collection_rounds
     set released_by = auth.uid(),
         released_at = now(),
         release_kind = case when v_is_dm_seat then 'dm_seat' else 'answered_player' end,
         version = version + 1
   where id = p_round_id;
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_set_quest_status_impl(p_quest_id uuid, p_status text, p_verified_context boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign uuid; v_party uuid; v_locked_campaign uuid;
begin
  if p_verified_context is not true then
    raise exception 'ai_dm_set_quest_status_impl requires a verified context.';
  end if;
  if p_status not in ('Active','Done') then
    raise exception 'Quest status must be Active or Done.';
  end if;
  select campaign_id into v_campaign from public.quests where id = p_quest_id;
  if not found then raise exception 'Quest not found.'; end if;
  select party_id into v_party from public.campaigns where id = v_campaign;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for update;
  end if;
  perform 1 from public.campaigns where id = v_campaign for update;
  select campaign_id into v_locked_campaign from public.quests where id = p_quest_id for update;
  if not found then raise exception 'Quest not found.'; end if;
  if v_locked_campaign is distinct from v_campaign then
    raise exception 'That quest just moved. Try again.';
  end if;
  perform set_config('app.quest_write', '1', true);
  update public.quests set status = p_status where id = p_quest_id;
  perform set_config('app.quest_write', '', true);
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_state_build_data(p_campaign_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_camp record;
  v_party_name text;
  v_quests jsonb;
  v_npcs jsonb;
  v_party jsonb;
begin
  select id, name, party_id into v_camp
    from public.campaigns where id = p_campaign_id;
  if not found then
    return null;
  end if;
  if v_camp.party_id is not null then
    select name into v_party_name from public.parties where id = v_camp.party_id;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'name', q.title,
           'status', q.status,
           'hook', left(coalesce(q.description, ''), 200))
         order by q.created_at), '[]'::jsonb)
    into v_quests
    from public.quests q
   where q.campaign_id = p_campaign_id;

  select coalesce(jsonb_agg(jsonb_build_object(
           'name', n.name,
           'where', n.met_where)
         order by n.created_at), '[]'::jsonb)
    into v_npcs
    from public.npcs n
   where n.campaign_id = p_campaign_id and n.met = true;

  -- The party, from the sheets at write time: the table's
  -- characters (party_id), falling back to campaign-carried rows,
  -- exactly the function's own lookup order. Pending and
  -- dismissed characters are not the party. played_by is the
  -- player's display name where one is recorded, else the sheet's
  -- own player text. hp mirrors the State file's "hp/max_hp".
  select coalesce(jsonb_agg(jsonb_build_object(
           'name', c.name,
           'class', c.class,
           'played_by', coalesce(nullif(p.display_name, ''), nullif(c.player, '')),
           'level', coalesce(c.level, 1),
           'xp', coalesce(c.xp, 0),
           'hp', coalesce(c.hp, 0)::text || '/' || coalesce(c.max_hp, 0)::text,
           'gold', coalesce(c.gold, 0))
         order by c.name), '[]'::jsonb)
    into v_party
    from public.characters c
    left join public.profiles p on p.user_id = c.user_id
   where (case when v_camp.party_id is not null
               then c.party_id = v_camp.party_id
               else c.campaign_id = p_campaign_id end)
     and coalesce(c.dismissed, false) = false
     and coalesce(c.join_mode, '') <> 'pending';

  return jsonb_build_object(
    'campaign_id', v_camp.id,
    'campaign_name', v_camp.name,
    'party_id', v_camp.party_id,
    'party_name', v_party_name,
    'quests', coalesce(v_quests, '[]'::jsonb),
    'npcs_met', coalesce(v_npcs, '[]'::jsonb),
    'party', coalesce(v_party, '[]'::jsonb));
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_state_insert_version(p_campaign_id uuid, p_prose jsonb, p_writer text, p_writer_user_id uuid DEFAULT NULL::uuid, p_source_turn_id uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_data jsonb;
  v_state jsonb;
  v_version integer;
begin
  v_data := public.ai_dm_state_build_data(p_campaign_id);
  if v_data is null then
    return null;
  end if;
  -- Prose keys ONLY are taken from p_prose; everything else in the
  -- composed State comes from the record (v_data) or the clock.
  v_state := v_data || jsonb_build_object(
    'location', coalesce(p_prose -> 'location', '""'::jsonb),
    'situation', coalesce(p_prose -> 'situation', '""'::jsonb),
    'current_goal', coalesce(p_prose -> 'current_goal', '""'::jsonb),
    'open_threads', coalesce(p_prose -> 'open_threads', '[]'::jsonb),
    'waiting_on', coalesce(p_prose -> 'waiting_on', '""'::jsonb),
    'key_facts', coalesce(p_prose -> 'key_facts', '[]'::jsonb),
    'canon_facts', coalesce(p_prose -> 'canon_facts', '[]'::jsonb),
    'last_scene', coalesce(p_prose -> 'last_scene', 'null'::jsonb),
    'updated_at', to_jsonb(now()));
  select coalesce(max(version), 0) + 1 into v_version
    from public.ai_dm_state_versions
   where campaign_id = p_campaign_id;
  insert into public.ai_dm_state_versions
    (campaign_id, version, state, writer, writer_user_id, source_turn_id, note)
  values
    (p_campaign_id, v_version, v_state, p_writer, p_writer_user_id,
     p_source_turn_id, p_note);
  return v_version;
end;
$function$

CREATE OR REPLACE FUNCTION public.ai_dm_write_answer(p_round_id uuid, p_answer_type text, p_endorsed_message_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_round record;
  v_new_id uuid;
begin
  if auth.uid() is null then
    raise exception 'ai_dm_write_answer requires a signed-in user.';
  end if;
  if p_answer_type is null or p_answer_type not in ('follow', 'endorse') then
    raise exception 'Only a follow or endorse answer can be written this way.';
  end if;
  if p_answer_type = 'follow' and p_endorsed_message_id is not null then
    raise exception 'A follow answer does not name a message.';
  end if;
  if p_answer_type = 'endorse' and p_endorsed_message_id is null then
    raise exception 'An endorse answer must name the message it endorses.';
  end if;

  select * into v_round from public.ai_dm_collection_rounds
   where id = p_round_id for update;
  if not found then
    raise exception 'That round does not exist.';
  end if;
  if v_round.status <> 'collecting' then
    raise exception 'That round just wrapped up.';
  end if;
  if not public.is_campaign_member(v_round.campaign_id) then
    raise exception 'You are not a member of that campaign.';
  end if;
  if not (v_round.participants @> jsonb_build_array(jsonb_build_object('user_id', auth.uid()))) then
    raise exception 'You are not a participant in that round.';
  end if;
  if p_answer_type = 'endorse' and not exists (
    select 1 from public.messages m
     where m.id = p_endorsed_message_id
       and m.campaign_id = v_round.campaign_id
  ) then
    raise exception 'That message is not part of this campaign.';
  end if;

  -- The supersede the server itself performs: the old answer
  -- stays in the table, marked superseded, for the turn audit.
  update public.ai_dm_collection_answers
     set is_current = false,
         superseded_at = now()
   where round_id = p_round_id
     and user_id = auth.uid()
     and is_current;

  insert into public.ai_dm_collection_answers
    (round_id, campaign_id, user_id, answer_type, message_id, endorsed_message_id)
  values
    (p_round_id, v_round.campaign_id, auth.uid(), p_answer_type, null, p_endorsed_message_id)
  returning id into v_new_id;

  return v_new_id;
end;
$function$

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

CREATE OR REPLACE FUNCTION public.append_text_lines(p_text text, p_lines text[])
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_existing text[] := case
    when p_text is null or btrim(p_text) = '' then array[]::text[]
    else string_to_array(p_text, E'\n') end;
  v_line text;
  v_out text := coalesce(p_text, '');
begin
  if p_lines is null then
    return p_text;
  end if;
  foreach v_line in array p_lines loop
    if v_line is null or btrim(v_line) = '' then
      continue;
    end if;
    if exists (select 1 from unnest(v_existing) e where btrim(e) = btrim(v_line)) then
      continue;
    end if;
    v_out := case when v_out = '' then v_line else v_out || E'\n' || v_line end;
    v_existing := v_existing || v_line;
  end loop;
  return v_out;
end;
$function$

CREATE OR REPLACE FUNCTION public.apply_ai_dm_effect_group(p_campaign_id uuid, p_turn_id uuid, p_round_id uuid, p_expected_round_version integer, p_lock_token uuid, p_effects jsonb, p_quest_effects jsonb, p_log_title text, p_log_body text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign record;
  v_state record;
  v_round record;
  v_turn record;
  v_fx jsonb;
  v_idx integer;
  v_kind text;
  v_char record;
  v_patch jsonb;
  v_meta jsonb;
  v_result jsonb;
  v_change_ids jsonb := '[]'::jsonb;
  v_applied jsonb;
  v_existing jsonb;
  v_log_id uuid := null;
  v_quest_changes jsonb := '[]'::jsonb;
  v_q jsonb;
  v_quest record;
  v_new_quest_id uuid;
  v_inv text;
  v_lines text[];
  v_line text;
  v_kept text[];
  v_any_new boolean := false;
  v_qidx integer;
  v_qpos integer := 0;
  v_rm_count integer;
  v_rm_name text;
  v_rm_style text;
  v_new_conds jsonb;
  v_entry jsonb;
  v_cond_id text;
  v_cond_level integer;
begin
  -- Service role only: a signed-in client caller is refused even
  -- before the grant check (the grant below is the real wall; this
  -- is belt and braces so a future grant mistake fails closed).
  if auth.uid() is not null then
    raise exception 'apply_ai_dm_effect_group is not available to signed-in callers.';
  end if;
  select * into v_campaign from public.campaigns where id = p_campaign_id;
  if not found then raise exception 'campaign not found'; end if;
  if v_campaign.ai_dm_enabled is not true then
    raise exception 'the AI DM is not enabled for this campaign';
  end if;
  if v_campaign.ai_dm_books_enabled is not true then
    raise exception 'AI DM bookkeeping is not enabled for this campaign';
  end if;
  select * into v_state from public.ai_dm_state where campaign_id = p_campaign_id;
  if not found then raise exception 'no AI DM state for this campaign'; end if;
  if v_state.lock_token is null or v_state.lock_token <> p_lock_token then
    raise exception 'turn lock token does not match the campaign''s current lock';
  end if;
  select * into v_round from public.ai_dm_collection_rounds
   where id = p_round_id and campaign_id = p_campaign_id for update;
  if not found then raise exception 'round not found for this campaign'; end if;
  if v_round.status <> 'resolving' then
    raise exception 'round is not in resolving state';
  end if;
  if v_round.version <> p_expected_round_version then
    raise exception 'round version mismatch';
  end if;
  select * into v_turn from public.ai_dm_turns
   where id = p_turn_id and campaign_id = p_campaign_id for update;
  if not found then raise exception 'turn not found for this campaign'; end if;
  if v_turn.status <> 'resolving' then
    raise exception 'turn is not in resolving state';
  end if;
  if v_turn.round_id is distinct from p_round_id then
    raise exception 'turn does not belong to this round';
  end if;

  v_applied := coalesce(v_turn.applied_effects, '[]'::jsonb);

  -- Idempotency scan BEFORE the log entry (checker F5): the log
  -- entry is inserted only when this call will actually apply
  -- something new, and a retry reuses the turn's existing entry —
  -- a full retry never writes a second, empty, orphaned log
  -- entry. Quest effects carry indexes in the 10000+ space (the
  -- function assigns them), recorded in applied_effects alongside
  -- the sheet effects.
  v_log_id := v_turn.log_entry_id;
  for v_fx in select * from jsonb_array_elements(coalesce(p_effects,'[]'::jsonb)) loop
    if not exists (select 1 from jsonb_array_elements(v_applied) e
                    where (e->>'effect_index')::integer = (v_fx->>'effect_index')::integer) then
      v_any_new := true;
    end if;
  end loop;
  v_qpos := 0;
  for v_q in select * from jsonb_array_elements(coalesce(p_quest_effects,'[]'::jsonb)) loop
    v_qpos := v_qpos + 1;
    if not exists (select 1 from jsonb_array_elements(v_applied) e
                    where (e->>'effect_index')::integer
                          = coalesce((v_q->>'effect_index')::integer, 10000 + v_qpos)) then
      v_any_new := true;
    end if;
  end loop;
  -- The campaign log entry (design 7.3): one entry per resolution
  -- that applies anything, its log_effects rows in the site's
  -- existing effect language.
  if v_any_new and v_log_id is null then
    insert into public.log_entries (campaign_id, title, body)
    values (p_campaign_id,
            coalesce(nullif(btrim(p_log_title),''), 'AI DM turn'),
            coalesce(p_log_body, ''))
    returning id into v_log_id;
  end if;

  for v_fx in select * from jsonb_array_elements(coalesce(p_effects,'[]'::jsonb)) loop
    v_idx := (v_fx->>'effect_index')::integer;
    v_kind := v_fx->>'kind';
    if v_kind not in ('xp','gold','hp','temp_hp','add_item','remove_item',
                      'condition_apply','condition_clear','concentration_set','concentration_clear') then
      raise exception 'effect kind % is not an allowed kind', v_kind;
    end if;
    -- Idempotency: already applied under this turn? Return the
    -- original change id, apply nothing.
    select e into v_existing from jsonb_array_elements(v_applied) e
     where (e->>'effect_index')::integer = v_idx limit 1;
    if v_existing is not null then
      v_change_ids := v_change_ids || jsonb_build_array(v_existing->>'change_id');
      continue;
    end if;
    select * into v_char from public.characters
     where id = (v_fx->>'target_character_id')::uuid;
    if not found then
      raise exception 'effect target is not a character';
    end if;
    if v_char.party_id is distinct from v_campaign.party_id then
      raise exception 'effect target does not belong to this campaign''s table';
    end if;
    v_meta := jsonb_build_object(
      'ai_dm_turn_id', p_turn_id, 'ai_dm_round_id', p_round_id,
      'why', coalesce(v_fx->>'why',''),
      'roll_ids', coalesce(v_fx->'roll_ids','[]'::jsonb),
      'effect_index', v_idx);
    if v_kind = 'xp' then
      v_result := public.ai_dm_award_xp_impl(
        v_char.id, (v_fx->>'amount')::integer,
        coalesce(v_fx->>'why','AI DM'), v_meta, true);
      v_change_ids := v_change_ids || (v_result->'change_ids');
      v_applied := v_applied || jsonb_build_array(jsonb_build_object(
        'effect_index', v_idx, 'kind', v_kind,
        'target_character_id', v_char.id,
        'change_id', (v_result->'change_ids'->>0),
        'change_ids', v_result->'change_ids',
        'amount', (v_fx->>'amount')::integer,
        'why', coalesce(v_fx->>'why',''),
        'roll_ids', coalesce(v_fx->'roll_ids','[]'::jsonb)));
    else
      if v_kind = 'gold' then
        v_patch := jsonb_build_object('gold', coalesce(v_char.gold,0) + (v_fx->>'amount')::integer);
        v_result := public.ai_dm_apply_character_change_impl(
          v_char.id, v_patch, v_char.revision, 'gold',
          coalesce(v_fx->>'why','AI DM'), (v_fx->>'amount')::integer, 'ai_dm', v_meta, true);
      elsif v_kind = 'hp' then
        v_patch := jsonb_build_object('hp',
          least(coalesce(v_char.max_hp, coalesce(v_char.hp,0)),
                greatest(0, coalesce(v_char.hp,0) + (v_fx->>'amount')::integer)));
        v_result := public.ai_dm_apply_character_change_impl(
          v_char.id, v_patch, v_char.revision, 'hp',
          coalesce(v_fx->>'why','AI DM'), (v_fx->>'amount')::integer, 'ai_dm', v_meta, true);
      elsif v_kind = 'temp_hp' then
        v_patch := jsonb_build_object('temp_hp', greatest(0, (v_fx->>'amount')::integer));
        v_result := public.ai_dm_apply_character_change_impl(
          v_char.id, v_patch, v_char.revision, 'temp_hp',
          coalesce(v_fx->>'why','AI DM'), (v_fx->>'amount')::integer, 'ai_dm', v_meta, true);
      elsif v_kind = 'add_item' then
        v_inv := coalesce(v_char.inventory, '');
        v_inv := case when v_inv = '' then (v_fx->>'item')
                      else v_inv || E'\n' || (v_fx->>'item') end;
        v_patch := jsonb_build_object('inventory', v_inv);
        v_result := public.ai_dm_apply_character_change_impl(
          v_char.id, v_patch, v_char.revision, 'item',
          coalesce(v_fx->>'why','AI DM'), null, 'ai_dm', v_meta, true);
      elsif v_kind = 'remove_item' then
        -- The door and the function's validator now agree on the
        -- formats (checker F5): the validator's inventoryHas
        -- accepts an exact line and the app's three count formats
        -- ("3x Healing potion", "Healing potion x3",
        -- "Healing potion (x3)"), so the door removes ONE of the
        -- item in exactly those formats — a counted line is
        -- decremented in its own format (dropping the line when
        -- the count reaches zero), an exact line is dropped. No
        -- match at all raises, so a removal is never logged as
        -- applied when nothing was removed.
        v_lines := string_to_array(coalesce(v_char.inventory,''), E'\n');
        v_kept := array[]::text[];
        declare v_done boolean := false;
        begin
          foreach v_line in array v_lines loop
            if v_done then
              v_kept := array_append(v_kept, v_line);
              continue;
            end if;
            v_rm_count := null; v_rm_name := null; v_rm_style := null;
            if v_line ~* '^\s*\d+\s*x\s+.+$' then
              v_rm_count := (regexp_replace(v_line, '^\s*(\d+)\s*x\s+.*$', '\1', 'i'))::integer;
              v_rm_name := btrim(regexp_replace(v_line, '^\s*\d+\s*x\s+', '', 'i'));
              v_rm_style := 'prefix';
            elsif v_line ~* '.+\s+x\d+\s*$' then
              v_rm_count := (regexp_replace(v_line, '^.*\s+x(\d+)\s*$', '\1', 'i'))::integer;
              v_rm_name := btrim(regexp_replace(v_line, '\s+x\d+\s*$', '', 'i'));
              v_rm_style := 'suffix';
            elsif v_line ~* '.+\s*\(x\d+\)\s*$' then
              v_rm_count := (regexp_replace(v_line, '^.*\s*\(x(\d+)\)\s*$', '\1', 'i'))::integer;
              v_rm_name := btrim(regexp_replace(v_line, '\s*\(x\d+\)\s*$', '', 'i'));
              v_rm_style := 'paren';
            elsif lower(btrim(v_line)) = lower(btrim(v_fx->>'item')) then
              v_rm_count := 1; v_rm_name := btrim(v_line); v_rm_style := 'exact';
            end if;
            if v_rm_name is not null
               and lower(v_rm_name) = lower(btrim(v_fx->>'item')) then
              v_done := true;
              if v_rm_count > 1 then
                v_kept := array_append(v_kept,
                  case v_rm_style
                    when 'prefix' then (v_rm_count - 1)::text || 'x ' || v_rm_name
                    when 'suffix' then v_rm_name || ' x' || (v_rm_count - 1)::text
                    when 'paren'  then v_rm_name || ' (x' || (v_rm_count - 1)::text || ')'
                    else v_rm_name end);
              end if;
              -- count = 1 (or an exact line): the line is dropped.
            else
              v_kept := array_append(v_kept, v_line);
            end if;
          end loop;
          if not v_done then
            raise exception 'remove_item: % is not in the inventory in a removable format', v_fx->>'item';
          end if;
        end;
        v_patch := jsonb_build_object('inventory', array_to_string(v_kept, E'\n'));
        v_result := public.ai_dm_apply_character_change_impl(
          v_char.id, v_patch, v_char.revision, 'item',
          coalesce(v_fx->>'why','AI DM'), null, 'ai_dm', v_meta, true);
      elsif v_kind = 'condition_apply' then
        -- Item 5: the AI DM gains condition state. The effect
        -- names a standard condition in "condition"; for
        -- exhaustion, "amount" is the level to set (no amount
        -- raises the current level by one, capped at 6).
        v_cond_id := lower(btrim(coalesce(v_fx->>'condition','')));
        if v_cond_id = '' then
          raise exception 'condition_apply names no condition';
        end if;
        v_new_conds := '[]'::jsonb;
        for v_entry in select * from jsonb_array_elements(coalesce(v_char.conditions, '[]'::jsonb)) loop
          if v_entry->>'id' is distinct from v_cond_id then
            v_new_conds := v_new_conds || jsonb_build_array(v_entry);
          end if;
        end loop;
        if v_cond_id = 'exhaustion' then
          v_cond_level := coalesce((v_fx->>'amount')::integer,
            coalesce((select (e->>'level')::integer from jsonb_array_elements(coalesce(v_char.conditions, '[]'::jsonb)) e where e->>'id' = 'exhaustion'), 0) + 1);
          v_cond_level := least(6, greatest(1, v_cond_level));
          v_new_conds := v_new_conds || jsonb_build_array(jsonb_build_object('id', 'exhaustion', 'level', v_cond_level));
        else
          v_new_conds := v_new_conds || jsonb_build_array(jsonb_build_object('id', v_cond_id));
        end if;
        v_patch := jsonb_build_object('conditions', v_new_conds);
        v_result := public.ai_dm_apply_character_change_impl(
          v_char.id, v_patch, v_char.revision, 'conditions',
          coalesce(v_fx->>'why','AI DM'), null, 'ai_dm', v_meta, true);
      elsif v_kind = 'condition_clear' then
        -- Clears the named condition. For exhaustion with an
        -- amount, the level drops by that amount instead and the
        -- condition ends when the level reaches zero.
        v_cond_id := lower(btrim(coalesce(v_fx->>'condition','')));
        if v_cond_id = '' then
          raise exception 'condition_clear names no condition';
        end if;
        v_new_conds := '[]'::jsonb;
        for v_entry in select * from jsonb_array_elements(coalesce(v_char.conditions, '[]'::jsonb)) loop
          if v_entry->>'id' is distinct from v_cond_id then
            v_new_conds := v_new_conds || jsonb_build_array(v_entry);
          elsif v_cond_id = 'exhaustion' and v_fx->>'amount' is not null then
            v_cond_level := (v_entry->>'level')::integer - (v_fx->>'amount')::integer;
            if v_cond_level >= 1 then
              v_new_conds := v_new_conds || jsonb_build_array(jsonb_build_object('id', 'exhaustion', 'level', v_cond_level));
            end if;
          end if;
        end loop;
        v_patch := jsonb_build_object('conditions', v_new_conds);
        v_result := public.ai_dm_apply_character_change_impl(
          v_char.id, v_patch, v_char.revision, 'conditions',
          coalesce(v_fx->>'why','AI DM'), null, 'ai_dm', v_meta, true);
      elsif v_kind = 'concentration_set' then
        -- The spell name rides the effect's "item" field.
        if coalesce(btrim(v_fx->>'item'),'') = '' then
          raise exception 'concentration_set names no spell';
        end if;
        v_patch := jsonb_build_object('concentration', jsonb_build_object('spell', btrim(v_fx->>'item')));
        v_result := public.ai_dm_apply_character_change_impl(
          v_char.id, v_patch, v_char.revision, 'conditions',
          coalesce(v_fx->>'why','AI DM'), null, 'ai_dm', v_meta, true);
      elsif v_kind = 'concentration_clear' then
        v_patch := jsonb_build_object('concentration', 'null'::jsonb);
        v_result := public.ai_dm_apply_character_change_impl(
          v_char.id, v_patch, v_char.revision, 'conditions',
          coalesce(v_fx->>'why','AI DM'), null, 'ai_dm', v_meta, true);
      end if;
      v_change_ids := v_change_ids || jsonb_build_array(v_result->>'change_id');
      v_applied := v_applied || jsonb_build_array(jsonb_build_object(
        'effect_index', v_idx, 'kind', v_kind,
        'target_character_id', v_char.id,
        'change_id', v_result->>'change_id',
        'amount', case when v_fx->>'amount' is null then null
                       else (v_fx->>'amount')::integer end,
        'item', v_fx->>'item',
        'why', coalesce(v_fx->>'why',''),
        'roll_ids', coalesce(v_fx->'roll_ids','[]'::jsonb)));
    end if;
    -- The log_effects row, in the site's existing effect language
    -- (target = the character's player key, as the log writes it).
    if v_log_id is not null then
      insert into public.log_effects (log_id, campaign_id, target, kind, amount, item)
      values (v_log_id, p_campaign_id, v_char.player,
              case v_kind when 'add_item' then 'item'
                          when 'remove_item' then 'item'
                          when 'condition_apply' then 'condition'
                          when 'condition_clear' then 'condition'
                          when 'concentration_set' then 'condition'
                          when 'concentration_clear' then 'condition'
                          else v_kind end,
              case when v_kind in ('add_item','remove_item') then null
                   else (v_fx->>'amount')::integer end,
              case when v_kind in ('add_item','remove_item','concentration_set') then (v_fx->>'item')
                   when v_kind in ('condition_apply','condition_clear') then (v_fx->>'condition')
                   else null end);
    end if;
    -- Re-read the turn's applied list so a second effect on the
    -- same character in this group sees the first one's revision
    -- already handled by the impl's own lock; v_char is re-read
    -- per effect above, so revisions stay current.
    select * into v_char from public.characters where id = (v_fx->>'target_character_id')::uuid;
  end loop;

  v_qpos := 0;
  for v_q in select * from jsonb_array_elements(coalesce(p_quest_effects,'[]'::jsonb)) loop
    v_qpos := v_qpos + 1;
    v_qidx := coalesce((v_q->>'effect_index')::integer, 10000 + v_qpos);
    if (v_q->>'to') not in ('Active','Done') then
      raise exception 'quest effect status must be Active or Done';
    end if;
    -- Quest idempotency (checker F5): a quest effect already
    -- recorded in applied_effects under its index is skipped —
    -- no duplicate quest, no duplicate quest_changes — and its
    -- recorded change is returned again so the caller sees the
    -- same result as the first call.
    select e into v_existing from jsonb_array_elements(v_applied) e
     where (e->>'effect_index')::integer = v_qidx limit 1;
    if v_existing is not null then
      v_quest_changes := v_quest_changes || jsonb_build_array(jsonb_build_object(
        'quest_id', v_existing->>'quest_id', 'title', v_existing->>'title',
        'from', v_existing->'from', 'to', v_existing->>'to',
        'why', coalesce(v_existing->>'why','')));
      continue;
    end if;
    if v_q->>'quest_id' is not null then
      select * into v_quest from public.quests
       where id = (v_q->>'quest_id')::uuid and campaign_id = p_campaign_id;
      if not found then raise exception 'quest effect target is not a quest of this campaign'; end if;
      perform public.ai_dm_set_quest_status_impl(v_quest.id, v_q->>'to', true);
      v_quest_changes := v_quest_changes || jsonb_build_array(jsonb_build_object(
        'quest_id', v_quest.id, 'title', v_quest.title,
        'from', v_quest.status, 'to', v_q->>'to',
        'why', coalesce(v_q->>'why','')));
      v_applied := v_applied || jsonb_build_array(jsonb_build_object(
        'effect_index', v_qidx, 'kind', 'quest',
        'quest_id', v_quest.id, 'title', v_quest.title,
        'from', v_quest.status, 'to', v_q->>'to',
        'why', coalesce(v_q->>'why','')));
    else
      if (v_q->>'to') <> 'Active' then
        raise exception 'a new quest effect must create the quest as Active';
      end if;
      v_new_quest_id := public.ai_dm_create_quest_impl(
        p_campaign_id, v_q->>'quest', v_q->>'description', true);
      v_quest_changes := v_quest_changes || jsonb_build_array(jsonb_build_object(
        'quest_id', v_new_quest_id, 'title', v_q->>'quest',
        'from', null, 'to', 'Active',
        'why', coalesce(v_q->>'why','')));
      v_applied := v_applied || jsonb_build_array(jsonb_build_object(
        'effect_index', v_qidx, 'kind', 'quest',
        'quest_id', v_new_quest_id, 'title', v_q->>'quest',
        'from', null, 'to', 'Active',
        'why', coalesce(v_q->>'why','')));
    end if;
  end loop;

  update public.ai_dm_turns
     set applied_effects = v_applied,
         quest_changes = v_quest_changes,
         log_entry_id = coalesce(log_entry_id, v_log_id)
   where id = p_turn_id;

  return jsonb_build_object('ok', true, 'change_ids', v_change_ids,
                            'log_entry_id', v_log_id,
                            'quest_changes', v_quest_changes);
end;
$function$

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
  v_new_conditions jsonb; v_new_concentration jsonb;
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
  elsif p_kind = 'conditions' then
    -- Conditions & concentration (item 5): the patch carries the
    -- full new conditions array and/or the new concentration
    -- object; either key may ride alone.
    v_allowed := array['conditions', 'concentration']; v_required := array[]::text[];
  else
    raise exception 'unknown kind: %', p_kind;
  end if;
  for v_key in select * from jsonb_object_keys(p_patch) loop
    if not (v_key = any(v_allowed)) then
      raise exception 'patch key % not allowed for kind %', v_key, p_kind;
    end if;
    if v_key in ('conditions', 'concentration') then
      null; -- jsonb shape validated above, not a whole number
    elsif v_key = 'inventory' then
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
  select id, party_id, user_id, hp, temp_hp, xp, gold, level, inventory, conditions, concentration, revision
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
  if p_kind in ('item', 'conditions') then
    -- Items and conditions: the owner or the DM (the app's Use
    -- button; the sheet and tracker condition controls).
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

  if p_kind = 'conditions' then
    if not public.conditions_is_valid(
         coalesce(p_patch->'conditions', v_char.conditions),
         case when p_patch ? 'concentration' then p_patch->'concentration'
              else v_char.concentration end) then
      raise exception 'invalid conditions or concentration';
    end if;
  end if;

  perform set_config('app.character_change', '1', true);
  update public.characters set
    hp = coalesce((p_patch->>'hp')::integer, hp),
    temp_hp = coalesce((p_patch->>'temp_hp')::integer, temp_hp),
    xp = coalesce((p_patch->>'xp')::integer, xp),
    gold = coalesce((p_patch->>'gold')::integer, gold),
    level = coalesce((p_patch->>'level')::integer, level),
    inventory = coalesce(p_patch->>'inventory', inventory),
    conditions = coalesce(p_patch->'conditions', conditions),
    concentration = case when p_patch ? 'concentration'
      then case when p_patch->'concentration' = 'null'::jsonb then null
                else p_patch->'concentration' end
      else concentration end,
    updated_at = now()
    where id = p_character_id
    returning hp, temp_hp, xp, gold, level, inventory, conditions, concentration, revision
    into v_new_hp, v_new_temp_hp, v_new_xp, v_new_gold, v_new_level, v_new_inventory, v_new_conditions, v_new_concentration, v_new_rev;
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
  if p_kind = 'conditions' or p_patch ? 'conditions' or p_patch ? 'concentration' then
    -- Undo data for conditions/concentration: record the full
    -- before/after of BOTH fields whenever either is touched (or the
    -- kind is conditions). undo_character_change requires the
    -- conditions pair for the kind and restores concentration from
    -- its pair when present, so a concentration-only patch (the
    -- Concentrate toggle, the sheet concentration ×, AI
    -- concentration_set/clear) previously recorded no conditions
    -- pair and its undo failed with "malformed undo data" (checker
    -- Note 1). The untouched field's pair holds its unchanged values.
    v_meta := v_meta || jsonb_build_object(
      'conditions_from', coalesce(v_char.conditions, '[]'::jsonb), 'conditions_to', v_new_conditions,
      'concentration_from', v_char.concentration, 'concentration_to', v_new_concentration);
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
$function$

CREATE OR REPLACE FUNCTION public.apply_character_rest(p_character_id uuid, p_rest_kind text, p_expected_revision integer)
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
  v_summary jsonb;
  v_dice_spent integer := 0;
  v_dice_healed integer := 0;
  v_log_id uuid;
  v_body text;
  v_hp_gain integer;
begin
  if p_rest_kind is null or p_rest_kind not in ('short', 'long') then
    raise exception 'rest kind must be short or long';
  end if;
  if p_expected_revision is null then
    raise exception 'expected revision is required';
  end if;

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
  if v_campaign is not null then
    perform 1 from public.campaigns where id = v_campaign for update;
  end if;
  select * into v_char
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
  if v_char.revision is distinct from p_expected_revision then
    raise exception 'stale: this character has changed since you loaded it; reload and try again';
  end if;
  if coalesce(v_char.hp, 0) < 1 then
    raise exception 'a rest needs at least 1 HP; this character needs healing first';
  end if;
  if v_campaign is not null and exists (
    select 1 from public.combatants
    where campaign_id = v_campaign and character_id = p_character_id) then
    raise exception 'in combat: the sheet rests when the fight is over';
  end if;

  -- The hit dice rolled on the way into this rest (since this
  -- character's last finished rest) belong to its story.
  select count(*), coalesce(sum(amount), 0) into v_dice_spent, v_dice_healed
    from public.character_changes
    where character_id = p_character_id and kind = 'hit_die'
      and undone is not true
      and created_at > coalesce(
        (select max(created_at) from public.character_changes
         where character_id = p_character_id and kind = 'rest'),
        '-infinity'::timestamptz);

  v_summary := public.rest_apply_finish(p_character_id, p_rest_kind, 'rest', v_campaign);

  -- A finished solo rest also settles any party-rest hit-dice
  -- prompt still waiting on this sheet.
  update public.rest_prompts
    set resolved_at = now()
    where character_id = p_character_id and resolved_at is null;

  if v_campaign is not null then
    v_body := coalesce(v_char.name, 'A character') || ' took a ' || p_rest_kind || ' rest.';
    if v_dice_spent > 0 then
      v_body := v_body || ' Rolled ' || v_dice_spent || ' hit ' ||
        case when v_dice_spent = 1 then 'die' else 'dice' end ||
        ' and regained ' || v_dice_healed || ' HP.';
    end if;
    if p_rest_kind = 'long' then
      v_body := v_body || ' HP is back to full (' || (v_summary ->> 'hp_to') || ' of ' ||
        coalesce(v_char.max_hp, (v_summary ->> 'hp_to')::integer) || ').';
    end if;
    if (v_summary ->> 'slots_restored')::integer > 0 then
      v_body := v_body || ' ' || (v_summary ->> 'slots_restored') || ' spell slot' ||
        case when (v_summary ->> 'slots_restored')::integer = 1 then '' else 's' end ||
        ' came back.';
    end if;
    if (v_summary ->> 'dice_regained')::integer > 0 then
      v_body := v_body || ' ' || (v_summary ->> 'dice_regained') || ' hit ' ||
        case when (v_summary ->> 'dice_regained')::integer = 1 then 'die was' else 'dice were' end ||
        ' regained.';
    end if;
    if (v_summary ->> 'concentration_cleared')::boolean then
      v_body := v_body || ' Concentration ended.';
    end if;
    if (v_summary ->> 'conditions_changed')::boolean then
      v_body := v_body || ' Conditions eased.';
    end if;

    insert into public.log_entries (campaign_id, title, body)
    values (v_campaign,
            case when p_rest_kind = 'long' then 'Long rest' else 'Short rest' end,
            v_body)
    returning id into v_log_id;

    v_hp_gain := v_dice_healed + ((v_summary ->> 'hp_to')::integer - (v_summary ->> 'hp_from')::integer);
    if v_hp_gain > 0 then
      insert into public.log_effects (log_id, campaign_id, target, kind, amount)
      values (v_log_id, v_campaign, v_char.player, 'hp', v_hp_gain);
    end if;
    if v_dice_spent > 0 then
      insert into public.log_effects (log_id, campaign_id, target, kind, amount)
      values (v_log_id, v_campaign, v_char.player, 'hit_dice', v_dice_spent);
    end if;
    if (v_summary ->> 'slots_restored')::integer > 0 then
      insert into public.log_effects (log_id, campaign_id, target, kind, amount)
      values (v_log_id, v_campaign, v_char.player, 'slots', (v_summary ->> 'slots_restored')::integer);
    end if;
    if (v_summary ->> 'dice_regained')::integer > 0 then
      insert into public.log_effects (log_id, campaign_id, target, kind, amount)
      values (v_log_id, v_campaign, v_char.player, 'hit_dice',
              -(v_summary ->> 'dice_regained')::integer);
    end if;
  end if;

  return v_summary || jsonb_build_object('log_id', v_log_id);
end;
$function$

CREATE OR REPLACE FUNCTION public.apply_levelup_choices(p_character_id uuid, p_choice_id uuid, p_payload jsonb, p_expected_revision integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_party uuid;
  v_campaign uuid;
  v_row record;
  v_cd jsonb;
  v_new_rev integer;
  v_want integer;
  v_detail_out text;
  v_skills text;
  v_features text;
  v_spells text;
  v_spellbook text;
  v_class text;
  v_subclass text;
  v_expertise jsonb;
  v_abilities jsonb;
  v_ab text;
  v_delta integer;
  v_total integer;
  v_picks jsonb;
  v_pick jsonb;
  v_pick_name text;
  v_names text[] := array[]::text[];
  v_lines text[] := array[]::text[];
  v_subobj jsonb;
  v_feature jsonb;
  v_g jsonb;
  v_grant jsonb;
  v_max_slot integer;
  v_l integer;
  v_ord text;
begin
  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    raise exception 'payload must be an object';
  end if;
  if p_expected_revision is null then
    raise exception 'expected revision is required';
  end if;

  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is not null then
    select active_campaign_id into v_campaign
      from public.parties where id = v_party for update;
  end if;
  select * into v_char
    from public.characters where id = p_character_id for update;
  if not found then
    raise exception 'character not found';
  end if;

  -- Ruling 4: only the owner. The DM does not get this path, and
  -- neither does admin: the owner levels their own character.
  if auth.uid() is null or v_char.user_id is distinct from auth.uid() then
    raise exception 'not allowed';
  end if;
  if v_char.revision is distinct from p_expected_revision then
    raise exception 'stale: this character has changed since you loaded it; reload and try again';
  end if;

  select * into v_row
    from public.character_owed_choices
    where id = p_choice_id and character_id = p_character_id
    for update;
  if not found then
    raise exception 'choice not found';
  end if;
  if v_row.status <> 'owed' then
    raise exception 'choice already made';
  end if;

  select data into v_cd from public.class_data
  where class_key = public.class_key_of(v_char.class);
  if v_cd is null then
    raise exception 'no class data for class %', v_char.class;
  end if;

  v_want := coalesce((v_row.detail ->> 'picks')::integer, 1);
  v_skills := v_char.skills;
  v_features := v_char.features;
  v_spells := v_char.spells;
  v_spellbook := v_char.spellbook;
  v_class := v_char.class;
  v_subclass := v_char.subclass;
  v_expertise := coalesce(v_char.expertise, '[]'::jsonb);
  v_abilities := jsonb_build_object(
    'str', v_char.str, 'dex', v_char.dex, 'con', v_char.con,
    'int', v_char.int, 'wis', v_char.wis, 'cha', v_char.cha);

  if v_row.kind = 'subclass' then
    v_pick_name := p_payload ->> 'name';
    select elem into v_subobj
      from jsonb_array_elements(coalesce(v_cd -> 'subclasses', '[]'::jsonb)) as elem
      where elem ->> 'name' = v_pick_name;
    if v_subobj is null then
      raise exception 'unknown subclass: %', coalesce(v_pick_name, '');
    end if;
    v_subclass := v_pick_name;
    v_class := btrim(regexp_replace(v_char.class, '\s*\([^)]*\)', '', 'g'))
               || ' (' || v_pick_name || ')';
    -- Subclass features up to the character's current level land now:
    -- automatic names on the card, choice features as new owed rows.
    for v_feature in select * from jsonb_array_elements(coalesce(v_subobj -> 'features', '[]'::jsonb)) loop
      if coalesce((v_feature ->> 'level')::integer, 0) > v_char.level then
        continue;
      end if;
      if v_feature -> 'choice' is null or v_feature -> 'choice' = 'null'::jsonb
         or (v_feature -> 'choice' ->> 'type') = 'spells-always-prepared' then
        v_features := public.append_text_lines(v_features, array[v_feature ->> 'name']);
      else
        v_g := public.grants_at_level(v_cd, (v_feature ->> 'level')::integer, v_pick_name);
        for v_grant in select * from jsonb_array_elements(v_g -> 'grants') loop
          if (v_grant ->> 'feature') = (v_feature ->> 'name') then
            insert into public.character_owed_choices
              (character_id, level_granted, kind, grant_key, detail)
            values
              (p_character_id, (v_feature ->> 'level')::integer,
               v_grant ->> 'kind', v_grant ->> 'grant_key',
               jsonb_build_object(
                 'picks', coalesce((v_grant ->> 'picks')::integer, 1),
                 'feature', v_grant ->> 'feature',
                 'choice', coalesce(v_grant -> 'detail', '{}'::jsonb),
                 'source', 'subclass-pick'))
            on conflict (character_id, grant_key) do nothing;
          end if;
        end loop;
      end if;
    end loop;
    v_detail_out := 'Subclass chosen: ' || v_pick_name;

  elsif v_row.kind = 'expertise' then
    v_picks := p_payload -> 'picks';
    if v_picks is null or jsonb_typeof(v_picks) <> 'array'
       or jsonb_array_length(v_picks) <> v_want then
      raise exception 'expertise requires exactly % picks', v_want;
    end if;
    for v_pick in select * from jsonb_array_elements(v_picks) loop
      v_pick_name := v_pick #>> '{}';
      if not exists (
        select 1 from unnest(string_to_array(coalesce(v_skills, ''), E'\n')) s
        where btrim(s) = v_pick_name) then
        raise exception 'expertise pick % is not a proficient skill', v_pick_name;
      end if;
      if v_expertise ? v_pick_name then
        raise exception 'expertise pick % is already chosen', v_pick_name;
      end if;
      v_names := v_names || v_pick_name;
      v_expertise := v_expertise || to_jsonb(v_pick_name);
    end loop;
    -- Rebuild the mirror line from the structured list.
    v_features := (select coalesce(string_agg(line, E'\n'), '')
      from unnest(string_to_array(coalesce(v_features, ''), E'\n')) line
      where line !~* '^\s*Expertise\s*\(');
    v_features := public.append_text_lines(v_features, array[
      'Expertise (' || (select string_agg(x, ', ') from jsonb_array_elements_text(v_expertise) x) || ')']);
    v_detail_out := 'Expertise chosen: ' || array_to_string(v_names, ', ');

  elsif v_row.kind = 'skill-proficiency' then
    v_picks := p_payload -> 'picks';
    if v_picks is null or jsonb_typeof(v_picks) <> 'array'
       or jsonb_array_length(v_picks) <> v_want then
      raise exception 'skill proficiency requires exactly % picks', v_want;
    end if;
    for v_pick in select * from jsonb_array_elements(v_picks) loop
      v_pick_name := v_pick #>> '{}';
      if not exists (select 1 from public.skill_list where name = v_pick_name) then
        raise exception 'unknown skill: %', v_pick_name;
      end if;
      if exists (
        select 1 from unnest(string_to_array(coalesce(v_skills, ''), E'\n')) s
        where btrim(s) = v_pick_name) then
        raise exception 'already proficient in %', v_pick_name;
      end if;
      if v_pick_name = any(v_names) then
        raise exception 'duplicate pick % in the same choice', v_pick_name;
      end if;
      v_names := v_names || v_pick_name;
    end loop;
    v_skills := public.append_text_lines(v_skills, v_names);
    v_detail_out := 'Skill proficiencies chosen: ' || array_to_string(v_names, ', ');

  elsif v_row.kind = 'asi-or-feat' then
    if coalesce((v_row.detail ->> 'report_only')::boolean, false)
       and (p_payload ->> 'resolution') = 'already_applied' then
      v_detail_out := 'Ability Score Improvement confirmed: already applied';
    elsif p_payload ? 'feat' then
      v_pick_name := btrim(p_payload ->> 'feat');
      if v_pick_name = '' then
        raise exception 'feat name is required';
      end if;
      v_features := public.append_text_lines(v_features, array[v_pick_name]);
      v_detail_out := 'Feat taken: ' || v_pick_name;
    elsif p_payload ? 'increases' then
      v_total := 0;
      for v_ab, v_delta in select key, value::integer from jsonb_each_text(p_payload -> 'increases') loop
        if v_ab not in ('str', 'dex', 'con', 'int', 'wis', 'cha') then
          raise exception 'unknown ability: %', v_ab;
        end if;
        if v_delta not in (1, 2) then
          raise exception 'each increase must be 1 or 2';
        end if;
        if coalesce((v_abilities ->> v_ab)::integer, 0) + v_delta > 20 then
          raise exception 'ability % would exceed 20', v_ab;
        end if;
        v_total := v_total + v_delta;
        v_abilities := jsonb_set(v_abilities, array[v_ab],
          to_jsonb(coalesce((v_abilities ->> v_ab)::integer, 0) + v_delta));
        v_names := v_names || (upper(left(v_ab, 1)) || substring(v_ab from 2) || ' +' || v_delta);
      end loop;
      if v_total <> 2 then
        raise exception 'increases must total +2';
      end if;
      v_detail_out := 'Ability scores increased: ' || array_to_string(v_names, ', ');
    else
      raise exception 'asi-or-feat payload must carry increases, feat, or resolution';
    end if;

  elsif v_row.kind = 'spell-pick' then
    v_picks := p_payload -> 'picks';
    if v_picks is null or jsonb_typeof(v_picks) <> 'array'
       or jsonb_array_length(v_picks) <> v_want then
      raise exception 'spell pick requires exactly % spells', v_want;
    end if;
    v_max_slot := 0;
    for v_l in 1 .. 9 loop
      if public.spell_slot_total(v_char.class, v_char.level, v_l) is not null then
        v_max_slot := v_l;
      end if;
    end loop;
    for v_pick in select * from jsonb_array_elements(v_picks) loop
      v_pick_name := btrim(coalesce(v_pick ->> 'name', ''));
      v_l := coalesce((v_pick ->> 'level')::integer, 0);
      if v_pick_name = '' or v_l < 1 or v_l > v_max_slot then
        raise exception 'spell pick % needs a name and a level between 1 and %',
          coalesce(v_pick_name, ''), v_max_slot;
      end if;
      if v_pick_name = any(v_names) then
        raise exception 'duplicate pick % in the same choice', v_pick_name;
      end if;
      v_ord := case v_l when 1 then '1st' when 2 then '2nd' when 3 then '3rd'
               else v_l::text || 'th' end;
      v_lines := v_lines || (v_ord || ': ' || v_pick_name);
      v_names := v_names || v_pick_name;
    end loop;
    v_spells := public.append_text_lines(v_spells, v_lines);
    if v_spellbook is not null and btrim(v_spellbook) <> '' then
      v_spellbook := public.append_text_lines(v_spellbook, v_lines);
    end if;
    v_detail_out := 'Spells chosen: ' || array_to_string(v_names, ', ');

  elsif v_row.kind = 'cantrip-pick' then
    v_picks := p_payload -> 'picks';
    if v_picks is null or jsonb_typeof(v_picks) <> 'array'
       or jsonb_array_length(v_picks) <> v_want then
      raise exception 'cantrip pick requires exactly % cantrips', v_want;
    end if;
    for v_pick in select * from jsonb_array_elements(v_picks) loop
      v_pick_name := btrim(v_pick #>> '{}');
      if v_pick_name = '' then
        raise exception 'cantrip name is required';
      end if;
      if v_pick_name = any(v_names) then
        raise exception 'duplicate pick % in the same choice', v_pick_name;
      end if;
      v_lines := v_lines || ('Cantrip: ' || v_pick_name);
      v_names := v_names || v_pick_name;
    end loop;
    v_spells := public.append_text_lines(v_spells, v_lines);
    if v_spellbook is not null and btrim(v_spellbook) <> '' then
      v_spellbook := public.append_text_lines(v_spellbook, v_lines);
    end if;
    v_detail_out := 'Cantrips chosen: ' || array_to_string(v_names, ', ');

  else
    -- Generic choice kinds: the pick names land on the card as a
    -- feature line ("<Feature>: <picks>"), which is also how catch-up
    -- later recognises the choice as made.
    v_picks := p_payload -> 'picks';
    if v_picks is null or jsonb_typeof(v_picks) <> 'array'
       or jsonb_array_length(v_picks) <> v_want then
      raise exception 'choice requires exactly % picks', v_want;
    end if;
    for v_pick in select * from jsonb_array_elements(v_picks) loop
      v_pick_name := btrim(v_pick #>> '{}');
      if v_pick_name = '' then
        raise exception 'pick name is required';
      end if;
      if v_pick_name = any(v_names) then
        raise exception 'duplicate pick % in the same choice', v_pick_name;
      end if;
      v_names := v_names || v_pick_name;
    end loop;
    v_features := public.append_text_lines(v_features, array[
      coalesce(v_row.detail ->> 'feature', v_row.kind) || ': ' ||
      array_to_string(v_names, ', ')]);
    v_detail_out := coalesce(v_row.detail ->> 'feature', v_row.kind) ||
      ' chosen: ' || array_to_string(v_names, ', ');
  end if;

  perform set_config('app.levelup_choices', '1', true);
  update public.characters set
    str = (v_abilities ->> 'str')::integer,
    dex = (v_abilities ->> 'dex')::integer,
    con = (v_abilities ->> 'con')::integer,
    int = (v_abilities ->> 'int')::integer,
    wis = (v_abilities ->> 'wis')::integer,
    cha = (v_abilities ->> 'cha')::integer,
    skills = v_skills,
    spells = v_spells,
    spellbook = v_spellbook,
    features = v_features,
    class = v_class,
    subclass = v_subclass,
    expertise = v_expertise,
    updated_at = now()
    where id = p_character_id
    returning revision into v_new_rev;
  if not found then
    raise exception 'character update did not apply';
  end if;
  perform set_config('app.levelup_choices', '', true);

  update public.character_owed_choices
    set status = 'made', payload = p_payload, made_at = now()
    where id = p_choice_id;

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
  values
    (v_campaign, case when v_campaign is null then v_party end,
     p_character_id, 'levelup_choice', v_detail_out, null, 'app',
     jsonb_build_object('choice_id', p_choice_id, 'kind', v_row.kind,
                        'grant_key', v_row.grant_key, 'revision', v_new_rev));

  return jsonb_build_object(
    'choice_id', p_choice_id, 'kind', v_row.kind,
    'detail', v_detail_out, 'revision', v_new_rev);
end;
$function$

CREATE OR REPLACE FUNCTION public.apply_party_rest(p_proposal_id uuid, p_via text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  -- REST_FORCE_WAIT — 10 minutes, Nathan's number (2026-12-21).
  -- The client mirrors it as REST_FORCE_WAIT_MS in app.js;
  -- the two must agree.
  v_force_wait interval := interval '10 minutes';
  v_proposal public.rest_proposals;
  v_state jsonb;
begin
  if p_via is null or p_via not in ('dm', 'force') then
    raise exception 'via must be dm or force';
  end if;
  select * into v_proposal from public.rest_proposals
    where id = p_proposal_id for update;
  if not found then
    raise exception 'proposal not found';
  end if;
  if v_proposal.status <> 'open' then
    raise exception 'this proposal is no longer open';
  end if;

  if p_via = 'dm' then
    if not (public.is_party_dm(v_proposal.party_id) or public.is_admin()) then
      raise exception 'only a DM can start the rest on a majority';
    end if;
    v_state := public.rest_proposal_state(v_proposal);
    if not (v_state ->> 'majority')::boolean then
      raise exception 'the party is not mostly ready yet';
    end if;
  else
    if not (v_proposal.proposed_by = auth.uid()
            or public.is_party_dm(v_proposal.party_id)
            or public.is_admin()) then
      raise exception 'only the proposer or a DM can move the rest forward';
    end if;
    if now() - v_proposal.created_at < v_force_wait then
      raise exception 'the wait has not passed yet';
    end if;
  end if;

  return public.rest_apply_party(v_proposal, p_via);
end;
$function$

CREATE OR REPLACE FUNCTION public.audit_live_events_strict()
 RETURNS TABLE(evaluated integer, repaired_awards integer, failures integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ev record;
  v_awards jsonb;
  v_evaluated integer := 0;
  v_repaired integer := 0;
  v_failures integer := 0;
  v_first_failure text := null;
  v_hash text;
  -- SCOPE (sixteenth hold review, 2026-12-07): snapshot of the
  -- live-event set this audit covers, taken before the loop.
  v_live_count integer := 0;
  v_live_max_at timestamptz := null;
  v_live_max_id uuid := null;
begin
  select candidates_hash into v_hash
    from public.achievement_backfill_freeze where id = 1;
  if v_hash is null then
    raise exception 'live audit: no freeze seal row — run PART 0a (FREEZE) first.';
  end if;
  -- SCOPE SNAPSHOT (sixteenth hold review, 2026-12-07): count
  -- every live-origin event and take the (created_at, id)
  -- maximum — the newest live event this audit covers. These
  -- values are stored on the audit row; acceptance requires
  -- the live set to be unchanged (same count, same max) when
  -- Part 2 runs, so a live write after the audit is caught.
  select count(*) into v_live_count
    from public.achievement_events where origin = 'live';
  select created_at, id into v_live_max_at, v_live_max_id
    from public.achievement_events where origin = 'live'
   order by created_at desc, id desc limit 1;
  -- RECIPIENT ORDER (fifteenth hold review, 2026-12-07): walk
  -- live events in user_id, created_at, id order — the same
  -- recipient lock order live emitters and run_backfill_section
  -- use — not created_at, id. The audit calls the evaluator,
  -- which takes per-recipient advisory locks; walking in
  -- recipient order is what makes that path order-safe.
  for v_ev in
    select id from public.achievement_events
     where origin = 'live' order by user_id, created_at, id
  loop
    begin
      v_awards := public.evaluate_achievements(v_ev.id, true);
      v_evaluated := v_evaluated + 1;
      v_repaired := v_repaired + coalesce(jsonb_array_length(v_awards), 0);
    exception when others then
      -- One bad event must not abort the audit of the rest:
      -- count it, remember the first failure, keep going.
      -- The per-event subtransaction rolls back that event's
      -- partial awards, so a failed event repairs nothing
      -- silently — but repairs for events that PASSED before
      -- the failure are kept (see below).
      v_failures := v_failures + 1;
      if v_first_failure is null then
        v_first_failure := sqlerrm;
      end if;
    end;
  end loop;
  -- COMMITTED RESULT, NOT A RAISE (fifteenth hold review,
  -- 2026-12-07): the fourteenth-hold version inserted a
  -- 'failed' row and then RAISED — the raise rolled back the
  -- log row AND every award repair the call had made, so a
  -- probe expecting both a raised error and a persisted
  -- 'failed' row could never pass, and a passing repair was
  -- lost with the failure. Failures are now reported through
  -- the COMMITTED audit row (status 'failed', with the
  -- first_failure text) and the returned failures count; the
  -- function does NOT raise on a failed event. Part 2 refuses
  -- the seal unless the LATEST audit row for the seal hash is
  -- 'passed' — an older pass does not survive a later failed
  -- repeat audit. Fix the cause, re-run the audit, and the
  -- new (latest) row is what the gate reads.
  insert into public.achievement_live_audit_log
    (freeze_hash, evaluated, repaired_awards, failures, first_failure, status,
     live_event_count, live_event_max_at, live_event_max_id)
  values (v_hash, v_evaluated, v_repaired, v_failures, v_first_failure,
          case when v_failures = 0 then 'passed' else 'failed' end,
          v_live_count, v_live_max_at, v_live_max_id);
  return query select v_evaluated, v_repaired, v_failures;
end;
$function$

CREATE OR REPLACE FUNCTION public.auto_log_campaign_message()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_body text;
  v_is_dm boolean;
  v_text text;
  v_title text;
  v_first text;
  v_second text;
begin
  if new.campaign_id is null or new.body is null then
    return new;
  end if;

  -- Hidden mood tag (v312): strip a leading "[mood:<mood>] " before
  -- the prefix chain, so "[mood:town] [Decision] ..." still logs as a
  -- decision instead of falling through to the no-log branch.
  v_body := regexp_replace(new.body, '^\[mood:(opening|travel|combat|dungeon|town|rest)\]\s*', '');

  -- Decide whether this message is DM narration or a decision.
  -- DM narration is recognised by ROLE, never by name (copy-audit
  -- batch, 2026-12-21): the account that posted (messages.user_id,
  -- stamped by the app on every signed-in post) must be the
  -- campaign's owner, hold an owner/dm role in the campaign, or
  -- hold the DM role at the campaign's table -- any DM, co-DMs
  -- included. A post with no account stamp cannot be verified
  -- and does not log as narration.
  v_is_dm := new.user_id is not null and (
    exists (select 1 from public.campaigns c
            where c.id = new.campaign_id and c.owner_id = new.user_id)
    or exists (select 1 from public.campaign_members cm
               where cm.campaign_id = new.campaign_id
                 and cm.user_id = new.user_id and cm.role in ('owner', 'dm'))
    or exists (select 1 from public.campaigns c
               join public.party_members pm
                 on pm.party_id = c.party_id
                and pm.user_id = new.user_id and pm.role = 'dm'
               where c.id = new.campaign_id)
  );
  if v_body like '[AI chat] %' then
    if not v_is_dm then
      return new; -- a player speaking in AI chat, not DM narration
    end if;
    v_text := substr(v_body, length('[AI chat] ') + 1);
  elsif v_body like '[Decision] %' then
    v_text := substr(v_body, length('[Decision] ') + 1);
  elsif v_body like '[start of scene] %' then
    v_text := substr(v_body, length('[start of scene] ') + 1);
  elsif v_body like '[end of scene] %' then
    v_text := substr(v_body, length('[end of scene] ') + 1);
  elsif v_body not like '[%' and v_is_dm then
    v_text := v_body; -- plain DM board narration / answer
  else
    return new; -- [Question] and every other player post: no log row
  end if;

  -- The mood tag can also sit after the "[AI chat] " prefix
  -- ("[AI chat] [mood:town] ..."): strip it from the log text too.
  v_text := regexp_replace(v_text, '^\[mood:(opening|travel|combat|dungeon|town|rest)\]\s*', '');

  v_text := btrim(v_text);
  if v_text = '' then
    return new;
  end if;

  -- Title: first non-empty line, capped at 120 characters.
  v_first := split_part(v_text, chr(10), 1);
  if btrim(v_first) = '' then
    v_second := split_part(v_text, chr(10), 2);
    v_first := v_second;
  end if;
  v_title := left(btrim(v_first), 120);
  if v_title = '' then
    v_title := 'Campaign log';
  end if;

  begin
    -- Skip a near-duplicate: same body logged for this campaign in
    -- the last 10 minutes (narration posted twice in quick succession).
    if exists (
      select 1 from public.log_entries
      where campaign_id = new.campaign_id
        and body = v_text
        and created_at > now() - interval '10 minutes'
    ) then
      return new;
    end if;

    insert into public.log_entries
      (campaign_id, title, body, is_mechanics, source_message_id)
    values
      (new.campaign_id, v_title, v_text, false, new.id)
    on conflict (source_message_id)
      where source_message_id is not null
      do nothing;
  exception when others then
    -- Never block posting a message because the log write failed.
    return new;
  end;

  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.award_xp(p_character_id uuid, p_amount integer, p_detail text, p_source text DEFAULT 'app'::text, p_source_ref text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_party uuid;
  v_campaign uuid;
  v_ok boolean;
  v_xp_from integer;
  v_xp_to integer;
  v_level_from integer;
  v_target integer;
  v_level integer;
  v_cd jsonb;
  v_hit_die integer;
  v_con_mod integer;
  v_roll integer;
  v_delta integer;
  v_hp integer;
  v_max_hp integer;
  v_features text;
  v_step jsonb;
  v_grant jsonb;
  v_levels jsonb := '[]'::jsonb;
  v_owed jsonb := '[]'::jsonb;
  v_new_rev integer;
  v_i integer;
begin
  if p_amount is null or p_amount = 0 then
    raise exception 'amount must be a non-zero whole number';
  end if;
  if p_detail is null or btrim(p_detail) = '' then
    raise exception 'detail is required';
  end if;

  -- Party-first lock order, same protocol as apply_character_change.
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
  select * into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;
  if coalesce(v_char.dismissed, false) then
    raise exception 'character is dismissed';
  end if;

  v_ok := auth.uid() is not null
    and (public.is_admin()
         or (public.is_party_member(v_party) and public.is_party_dm(v_party)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  v_xp_from := coalesce(v_char.xp, 0);
  v_xp_to := greatest(0, v_xp_from + p_amount);
  v_level_from := coalesce(v_char.level, 1);
  v_target := greatest(v_level_from, public.level_for_xp(v_xp_to));
  v_target := least(v_target, 20);
  v_level := v_level_from;
  v_hp := coalesce(v_char.hp, 0);
  v_max_hp := coalesce(v_char.max_hp, 0);
  v_features := v_char.features;

  select data into v_cd from public.class_data
  where class_key = public.class_key_of(v_char.class);

  if v_target > v_level_from then
    if v_cd is null then
      raise exception 'no class data for class %', v_char.class;
    end if;
    v_hit_die := (v_cd ->> 'hitDie')::integer;
    v_con_mod := floor((coalesce(v_char.con, 10) - 10) / 2.0)::integer;

    while v_level < v_target loop
      v_level := v_level + 1;
      -- Ruling 3: the system rolls the hit die at the award moment
      -- and shows its work (character_level_ups + the change log).
      v_roll := 1 + floor(random() * v_hit_die)::integer;
      v_delta := greatest(1, v_roll + v_con_mod);
      v_hp := v_hp + v_delta;
      v_max_hp := v_max_hp + v_delta;

      v_step := public.grants_at_level(v_cd, v_level, v_char.subclass);
      v_features := public.append_text_lines(
        v_features,
        (select coalesce(array_agg(x), array[]::text[])
         from jsonb_array_elements_text(v_step -> 'automatic') x));

      insert into public.character_level_ups
        (character_id, campaign_id, party_id, from_level, to_level,
         hit_die, die_roll, con_modifier, hp_delta, xp_after,
         source, source_ref)
      values
        (p_character_id, v_campaign, v_party, v_level - 1, v_level,
         v_hit_die, v_roll, v_con_mod, v_delta, v_xp_to,
         'award_xp', p_source_ref);

      for v_grant in select * from jsonb_array_elements(v_step -> 'grants') loop
        insert into public.character_owed_choices
          (character_id, level_granted, kind, grant_key, detail)
        values
          (p_character_id, v_level, v_grant ->> 'kind',
           v_grant ->> 'grant_key',
           jsonb_build_object(
             'picks', coalesce((v_grant ->> 'picks')::integer, 1),
             'feature', v_grant ->> 'feature',
             'choice', coalesce(v_grant -> 'detail', '{}'::jsonb),
             'source', 'levelup'))
        on conflict (character_id, grant_key) do nothing;
        v_owed := v_owed || jsonb_build_array(v_grant ->> 'grant_key');
      end loop;

      v_levels := v_levels || jsonb_build_array(jsonb_build_object(
        'level', v_level, 'hit_die', v_hit_die, 'die_roll', v_roll,
        'con_modifier', v_con_mod, 'hp_delta', v_delta));
    end loop;
  end if;

  perform set_config('app.levelup_change', '1', true);
  update public.characters set
    xp = v_xp_to,
    level = v_level,
    hp = v_hp,
    max_hp = v_max_hp,
    features = v_features,
    updated_at = now()
    where id = p_character_id
    returning revision into v_new_rev;
  if not found then
    raise exception 'character update did not apply';
  end if;
  perform set_config('app.levelup_change', '', true);

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
  values
    (v_campaign, case when v_campaign is null then v_party end,
     p_character_id, 'xp', p_detail, p_amount, coalesce(p_source, 'app'),
     jsonb_build_object('xp_from', v_xp_from, 'xp_to', v_xp_to,
                        'revision', v_new_rev));

  -- One 'level' change row per level gained: this is the row kind
  -- the app's animation mapping plays the "Level up!" burst from,
  -- and its detail shows the hit-die roll's work in the log.
  for v_i in 1 .. jsonb_array_length(v_levels) loop
    v_step := v_levels -> (v_i - 1);
    insert into public.character_changes
      (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values
      (v_campaign, case when v_campaign is null then v_party end,
       p_character_id, 'level',
       'Level ' || (v_level_from + v_i - 1)::text || ' -> ' ||
         (v_level_from + v_i)::text ||
         ' — hit die d' || (v_step ->> 'hit_die') || ' rolled ' ||
         (v_step ->> 'die_roll') || ', ' ||
         (case when (v_step ->> 'con_modifier')::integer >= 0 then '+' else '' end) ||
         (v_step ->> 'con_modifier') || ' Con -> +' ||
         (v_step ->> 'hp_delta') || ' HP',
       v_level_from + v_i, 'auto',
       jsonb_build_object(
         'level_from', v_level_from + v_i - 1,
         'level_to', v_level_from + v_i,
         'hit_die', (v_step ->> 'hit_die')::integer,
         'die_roll', (v_step ->> 'die_roll')::integer,
         'con_modifier', (v_step ->> 'con_modifier')::integer,
         'hp_delta', (v_step ->> 'hp_delta')::integer,
         'revision', v_new_rev));
  end loop;

  return jsonb_build_object(
    'character_id', p_character_id,
    'xp_from', v_xp_from, 'xp_to', v_xp_to,
    'level_from', v_level_from, 'level_to', v_level,
    'levels', v_levels, 'owed', v_owed, 'revision', v_new_rev);
end;
$function$

CREATE OR REPLACE FUNCTION public.begin_backfill_run(p_run_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      -- FREEZE-ROW LOCK (sixteenth hold review, 2026-12-07):
      -- FOR UPDATE holds the seal row for this call, so a
      -- concurrent re-seal cannot slip between the hash check
      -- below and the run_log insert in THIS call. It does NOT
      -- protect across calls (each call is its own transaction,
      -- so the lock is released when begin returns) — the
      -- cross-call protection is still the pinned-values check
      -- in run_backfill_section, which refuses a run whose
      -- pinned seal no longer matches. Low risk, honestly scoped.
      select candidates_hash, candidate_count, frozen_at into v_hash, v_n, v_frozen_at
        from public.achievement_backfill_freeze where id = 1 for update;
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
    $function$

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
  if auth.uid() is null then
    return NEW;
  end if;
  if public.is_party_dm(OLD.party_id) or public.is_admin() then
    return NEW;
  end if;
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
  if current_setting('app.slot_change', true) = '1' then
    if (to_jsonb(NEW) - array['slots_used','revision','updated_at'])
       is distinct from
       (to_jsonb(OLD) - array['slots_used','revision','updated_at']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
  if current_setting('app.stabilize_change', true) = '1' then
    if (to_jsonb(NEW) - array['death_save_successes','revision','updated_at'])
       is distinct from
       (to_jsonb(OLD) - array['death_save_successes','revision','updated_at']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
  -- NEW (level-up system): the automatic award path. Only the
  -- columns award_xp writes may differ under this flag.
  if current_setting('app.levelup_change', true) = '1' then
    if (to_jsonb(NEW) - array['xp','level','hp','max_hp','features','revision','updated_at'])
       is distinct from
       (to_jsonb(OLD) - array['xp','level','hp','max_hp','features','revision','updated_at']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
  -- NEW (level-up system): the owner choice path. Only the columns
  -- a level-up choice may write may differ under this flag.
  if current_setting('app.levelup_choices', true) = '1' then
    if (to_jsonb(NEW) - array['str','dex','con','int','wis','cha','skills','spells','spellbook','features','class','subclass','expertise','revision','updated_at'])
       is distinct from
       (to_jsonb(OLD) - array['str','dex','con','int','wis','cha','skills','spells','spellbook','features','class','subclass','expertise','revision','updated_at']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
  if current_setting('app.rest_change', true) = '1' then
    if (to_jsonb(NEW) - array['hp','temp_hp','hit_dice_used','slots_used','conditions','concentration','death_save_successes','death_save_failures','revision','updated_at'])
       is distinct from
       (to_jsonb(OLD) - array['hp','temp_hp','hit_dice_used','slots_used','conditions','concentration','death_save_successes','death_save_failures','revision','updated_at']) then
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
  if current_setting('app.character_claim', true) = '1' then
    if (to_jsonb(NEW) - array['user_id','revision','updated_at'])
       is distinct from
       (to_jsonb(OLD) - array['user_id','revision','updated_at']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
  if (to_jsonb(NEW) - allowed) is distinct from (to_jsonb(OLD) - allowed) then
    raise exception 'Only the DM can change stats, XP, gold, or approval status.';
  end if;
  return NEW;
end;
$function$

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

CREATE OR REPLACE FUNCTION public.block_party_move()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
$function$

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
$function$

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

CREATE OR REPLACE FUNCTION public.campaign_has_password(p_campaign_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    return false;
  end if;
  return exists (
    select 1 from public.campaign_passwords where campaign_id = p_campaign_id
  );
end;
$function$

CREATE OR REPLACE FUNCTION public.campaign_password_matches(p_campaign_id uuid, p_password text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_hash text;
begin
  select password_hash into v_hash
  from public.campaign_passwords where campaign_id = p_campaign_id;
  if v_hash is null then
    return true;
  end if;
  if p_password is null then
    return false;
  end if;
  return extensions.crypt(p_password, v_hash) = v_hash;
end;
$function$

CREATE OR REPLACE FUNCTION public.can_be_dm(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select true;
$function$

CREATE OR REPLACE FUNCTION public.can_configure_discord(p_party_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select public.is_party_dm(p_party_id)
      or public.is_admin()
      or exists (
        select 1 from public.parties p
        where p.id = p_party_id and p.created_by = auth.uid()
      );
$function$

CREATE OR REPLACE FUNCTION public.can_control_ai_dm(p_campaign_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
           select 1 from public.campaigns c
           where c.id = p_campaign_id and c.owner_id = auth.uid()
         )
      or public.is_campaign_dm(p_campaign_id)
      or public.is_admin();
$function$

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

CREATE OR REPLACE FUNCTION public.cancel_party_rest(p_proposal_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_proposal public.rest_proposals;
begin
  select * into v_proposal from public.rest_proposals
    where id = p_proposal_id for update;
  if not found then
    raise exception 'proposal not found';
  end if;
  if v_proposal.status <> 'open' then
    return public.rest_proposal_state(v_proposal);
  end if;
  if not (v_proposal.proposed_by = auth.uid()
          or public.is_party_dm(v_proposal.party_id)
          or public.is_admin()) then
    raise exception 'not allowed';
  end if;
  update public.rest_proposals set status = 'cancelled'
    where id = p_proposal_id
    returning * into v_proposal;
  return public.rest_proposal_state(v_proposal);
end;
$function$

CREATE OR REPLACE FUNCTION public.cast_skip_vote(p_campaign_id uuid, p_voter text)
 RETURNS text[]
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_main_track text;
  v_row_id integer;
  v_row_track text;
  v_started_by text;
  v_voters text[] := array[]::text[];
begin
  if auth.uid() is null then
    raise exception 'cast_skip_vote requires a signed-in user.';
  end if;
  if p_voter is null or btrim(p_voter) = '' then
    raise exception 'A voter name is required.';
  end if;
  if not (public.is_campaign_member(p_campaign_id) or public.is_admin()) then
    raise exception 'You are not a member of this campaign.';
  end if;

  -- The track actually playing, per the shared main row (the
  -- campaign's music_state row that is not the skip-votes row).
  -- Read-only: this function never writes the main row.
  select track into v_main_track
  from public.music_state
  where campaign_id = p_campaign_id and mood <> 'skip-votes'
  order by id
  limit 1;
  if v_main_track is null then
    raise exception 'No track is playing to vote on.';
  end if;

  -- The campaign's skip-votes row, locked so two members voting at
  -- the same moment toggle one after the other instead of racing
  -- whole-list writes.
  select id, track, started_by into v_row_id, v_row_track, v_started_by
  from public.music_state
  where campaign_id = p_campaign_id and mood = 'skip-votes'
  order by id
  limit 1
  for update;

  if not found then
    v_row_id := public.skip_vote_row_id(p_campaign_id);
    -- The computed id must be free, or already this campaign's skip
    -- row (found above, so here it can only be a foreign row). Never
    -- touch another campaign's row.
    if exists (select 1 from public.music_state where id = v_row_id) then
      raise exception 'Skip-vote row is unavailable; vote not recorded.';
    end if;
    insert into public.music_state
      (id, campaign_id, mood, track, started_by, playing, updated_at)
    values
      (v_row_id, p_campaign_id, 'skip-votes', v_main_track, '[]', false, now());
    v_row_track := v_main_track;
    v_started_by := '[]';
  end if;

  -- Votes belong to the track they were cast on. Stored votes for a
  -- track that has ended are stale: reset before toggling, the same
  -- rule the app's read path applies.
  if v_row_track is distinct from v_main_track then
    v_voters := array[]::text[];
  else
    begin
      select coalesce(array_agg(value), array[]::text[])
        into v_voters
      from jsonb_array_elements_text(coalesce(nullif(btrim(v_started_by), ''), '[]')::jsonb);
    exception when others then
      v_voters := array[]::text[];
    end;
    if v_voters is null then
      v_voters := array[]::text[];
    end if;
  end if;

  -- Toggle the caller's vote: present withdraws, absent casts. The
  -- list stays a set, so one voter can never count twice.
  if p_voter = any (v_voters) then
    select coalesce(array_agg(x), array[]::text[]) into v_voters
    from unnest(v_voters) as x
    where x <> p_voter;
  else
    v_voters := v_voters || p_voter;
  end if;

  -- started_by is written in the app's own compact JSON form
  -- (JSON.stringify: no spaces). The app's skip claim compares the
  -- stored text for exact equality with its JSON.stringify of the
  -- votes it read, so the spaced rendering of a jsonb cast would
  -- silently break every claim; build the text element by element
  -- instead of casting a jsonb.
  update public.music_state
  set track = v_main_track,
      started_by = coalesce(
        (select '[' || string_agg(to_jsonb(u.x)::text, ',' order by u.n) || ']'
         from unnest(v_voters) with ordinality as u(x, n)),
        '[]'),
      updated_at = now()
  where id = v_row_id;

  return v_voters;
end;
$function$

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

CREATE OR REPLACE FUNCTION public.check_client_version()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$

CREATE OR REPLACE FUNCTION public.claim_character(p_character_id uuid)
 RETURNS TABLE(id uuid)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_row public.characters%rowtype;
  v_claimed uuid;
begin
  -- Not signed in: clean refusal. (Execute is authenticated-only
  -- below, so this is belt and braces.)
  if v_uid is null then
    return;
  end if;

  select * into v_row
    from public.characters c
   where c.id = p_character_id;
  if not found then
    return;  -- no such character
  end if;

  -- Guard 1: only an unlinked row can be claimed.
  if v_row.user_id is not null then
    return;
  end if;

  -- Guard 2: the client's candidate rules, mirrored.
  if left(coalesce(v_row.player, ''), 4) = 'npc_' then
    return;  -- NPC row (client: isNpcPlayer)
  end if;
  if v_row.join_mode = 'pending' then
    return;  -- pending row
  end if;
  if coalesce(v_row.dismissed, false) then
    return;  -- dismissed row
  end if;

  -- Guard 3: the caller must be a member of the row's party.
  if v_row.party_id is null or not public.is_party_member(v_row.party_id) then
    return;
  end if;

  -- Guard 4: no second active character at this party (mirrors the
  -- characters_party_owner_key unique index exactly).
  if exists (
    select 1
      from public.characters o
     where o.party_id = v_row.party_id
       and o.user_id = v_uid
       and not coalesce(o.dismissed, false)
  ) then
    return;
  end if;

  -- The claim itself. The IS NULL condition is repeated so two
  -- simultaneous claims cannot both land. The write goes through
  -- the trigger's sanctioned-flag door (app.character_claim, added
  -- below): block_character_stat_change otherwise refuses any
  -- non-DM change to user_id, exactly as it refuses stat changes.
  -- The flag is transaction-local, so it exists only for this call.
  perform set_config('app.character_claim', '1', true);
  begin
    update public.characters c
       set user_id = v_uid
     where c.id = p_character_id
       and c.user_id is null
    returning c.id into v_claimed;
  exception
    when unique_violation then
      return;  -- a second character landed first: clean refusal
  end;

  if v_claimed is null then
    return;  -- lost a simultaneous claim: clean refusal
  end if;

  id := v_claimed;
  return next;
  return;
end;
$function$

CREATE OR REPLACE FUNCTION public.class_key_of(p_class text)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v text := btrim(regexp_replace(coalesce(p_class, ''), '\s*\([^)]*\)', '', 'g'));
  v_tokens text[];
begin
  if v = '' then
    return '';
  end if;
  v_tokens := string_to_array(v, ' ');
  return lower(v_tokens[array_upper(v_tokens, 1)]);
end;
$function$

CREATE OR REPLACE FUNCTION public.clear_concentration_on_drop()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.hp is not null and new.hp <= 0 and old.hp is distinct from new.hp then
    new.concentration := null;
  end if;
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.clear_party_discord_webhook(p_party_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'clear_party_discord_webhook requires a signed-in user.';
  end if;
  if not public.can_configure_discord(p_party_id) then
    raise exception 'Only the table DM or the table creator can change the Discord webhook.';
  end if;
  -- The URL goes; the DM's toggle choices stay, so pasting a fresh
  -- webhook restores them. Bookkeeping resets with the connection.
  update public.party_discord_settings
     set webhook_url = null, consecutive_failures = 0, disabled_at = null,
         last_error = null, updated_by = auth.uid(), updated_at = now()
   where party_id = p_party_id;
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.complete_quest(p_quest_id uuid, p_payouts jsonb DEFAULT NULL::jsonb, p_pay_again boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign uuid;
  v_party uuid;
  v_quest record;
  v_pay boolean;
  v_paid_count integer := 0;
  v_entry_id uuid;
  v_body text;
  v_item jsonb;
  v_char record;
  v_gold integer;
  v_xp integer;
  v_campaign_completed boolean := false;
begin
  if auth.uid() is null then
    raise exception 'complete_quest requires a signed-in user.';
  end if;
  if p_payouts is not null and jsonb_typeof(p_payouts) <> 'array' then
    raise exception 'Payouts must be a list.';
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
  select * into v_quest from public.quests where id = p_quest_id for update;
  if not found then
    raise exception 'Quest not found.';
  end if;
  if v_quest.campaign_id is distinct from v_campaign then
    raise exception 'That quest just moved. Try again.';
  end if;
  if public.is_campaign_dm(v_campaign) is not true
     and public.is_admin() is not true then
    raise exception 'Only the DM can change quests.';
  end if;

  -- Exactly once (fix 184's rule, human path): a quest whose
  -- reward is already paid does not pay again unless the caller
  -- deliberately passes p_pay_again.
  v_pay := p_payouts is not null
           and jsonb_array_length(p_payouts) > 0
           and (v_quest.reward_paid_at is null or coalesce(p_pay_again, false));
  if v_pay then
    select count(*) into v_paid_count
      from jsonb_array_elements(p_payouts) e
      where coalesce((e->>'gold')::integer, 0) > 0
         or coalesce((e->>'xp')::integer, 0) > 0;
  end if;
  -- F2 guard (checker MINOR, fixed 2026-12-21): an array that
  -- pays nobody anything is not a payment. When every entry is
  -- 0 gold and 0 XP, the completion behaves as the
  -- without-paying call: the status flips, no paid stamp is
  -- written, and the Log body is the without-paying one. A
  -- negative amount anywhere in the array is still refused
  -- outright, exactly as the pay loop below refuses it — the
  -- guard must not reclassify a negative into a quiet
  -- completion.
  if v_pay and v_paid_count = 0 then
    if exists (
      select 1 from jsonb_array_elements(p_payouts) e
      where coalesce((e->>'gold')::integer, 0) < 0
         or coalesce((e->>'xp')::integer, 0) < 0
    ) then
      raise exception 'Reward amounts cannot be negative.';
    end if;
    v_pay := false;
  end if;

  perform set_config('app.quest_write', '1', true);
  update public.quests set status = 'Done' where id = p_quest_id;

  -- The Log entry comes first so the payout's effect rows can
  -- hang off it; the effects are records of what this same
  -- transaction applies below, never re-applied on load (the
  -- log_effects rule the AI path's entries follow too).
  if v_pay then
    v_body := 'Reward paid to ' || v_paid_count ||
      case when v_paid_count = 1 then ' character.' else ' characters.' end;
  elsif v_quest.reward_paid_at is not null then
    v_body := 'The reward for this quest was already paid.';
  else
    v_body := 'Marked done without paying the reward.';
  end if;
  if v_quest.giver is not null and btrim(v_quest.giver) <> '' then
    v_body := 'Given by ' || v_quest.giver || '. ' || v_body;
  end if;
  insert into public.log_entries (campaign_id, title, body)
  values (v_campaign, 'Quest complete: ' || v_quest.title, v_body)
  returning id into v_entry_id;

  if v_pay then
    for v_item in select * from jsonb_array_elements(p_payouts) loop
      v_gold := coalesce((v_item->>'gold')::integer, 0);
      v_xp := coalesce((v_item->>'xp')::integer, 0);
      if v_gold < 0 or v_xp < 0 then
        raise exception 'Reward amounts cannot be negative.';
      end if;
      if v_gold = 0 and v_xp = 0 then
        continue;
      end if;
      select * into v_char
        from public.characters
        where id = (v_item->>'character_id')::uuid;
      if not found then
        raise exception 'A payout names a character that does not exist.';
      end if;
      if v_party is not null and v_char.party_id is distinct from v_party then
        raise exception 'A payout names a character who is not at this table.';
      end if;
      if coalesce(v_char.dismissed, false)
         or coalesce(v_char.join_mode, '') = 'pending'
         or coalesce(v_char.status, 'approved') <> 'approved' then
        raise exception 'A payout names a character who cannot be paid.';
      end if;
      -- Gold first, through the guarded change door (its change
      -- row is the Recent-changes record, undoable like any
      -- other); then XP through award_xp, which applies any
      -- level-ups at the award moment. The reads above are under
      -- the party lock this function already holds, and both
      -- doors re-check the revision they are handed.
      if v_gold > 0 then
        perform public.apply_character_change(
          v_char.id,
          jsonb_build_object('gold', coalesce(v_char.gold, 0) + v_gold),
          v_char.revision, 'gold',
          'Quest reward: ' || v_quest.title, v_gold, 'quest');
      end if;
      if v_xp > 0 then
        perform public.award_xp(
          v_char.id, v_xp,
          'Quest reward: ' || v_quest.title, 'quest', p_quest_id::text);
      end if;
      if v_xp > 0 then
        insert into public.log_effects (log_id, campaign_id, target, kind, amount)
        values (v_entry_id, v_campaign, v_char.player, 'xp', v_xp);
      end if;
      if v_gold > 0 then
        insert into public.log_effects (log_id, campaign_id, target, kind, amount)
        values (v_entry_id, v_campaign, v_char.player, 'gold', v_gold);
      end if;
    end loop;
    update public.quests set reward_paid_at = now() where id = p_quest_id;
  end if;
  perform set_config('app.quest_write', '', true);

  -- The last-quest trigger has run by now (it fires on the
  -- status update above): say whether this completion finished
  -- the campaign, so the caller can tell the table.
  select completed_at is not null into v_campaign_completed
    from public.campaigns where id = v_campaign;

  return jsonb_build_object(
    'quest_id', p_quest_id,
    'paid', v_pay,
    'already_paid', v_quest.reward_paid_at is not null,
    'paid_count', v_paid_count,
    'log_entry_id', v_entry_id,
    'campaign_completed', coalesce(v_campaign_completed, false));
end;
$function$

CREATE OR REPLACE FUNCTION public.conditions_is_valid(p_conditions jsonb, p_concentration jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_el jsonb;
  v_id text;
  v_seen text[] := '{}';
begin
  if p_conditions is null or jsonb_typeof(p_conditions) <> 'array' then
    return false;
  end if;
  for v_el in select * from jsonb_array_elements(p_conditions) loop
    if jsonb_typeof(v_el) <> 'object' then return false; end if;
    v_id := v_el->>'id';
    if v_id is null or v_id not in
      ('blinded','charmed','deafened','frightened','grappled',
       'incapacitated','invisible','paralyzed','petrified','poisoned',
       'prone','restrained','stunned','unconscious','exhaustion') then
      return false;
    end if;
    if v_id = any(v_seen) then return false; end if;
    v_seen := v_seen || v_id;
    if v_id = 'exhaustion' then
      if jsonb_typeof(v_el->'level') <> 'number'
         or (v_el->>'level')::numeric % 1 <> 0
         or (v_el->>'level')::integer < 1
         or (v_el->>'level')::integer > 6 then
        return false;
      end if;
    elsif v_el ? 'level' then
      return false;
    end if;
  end loop;
  if p_concentration is not null and p_concentration <> 'null'::jsonb then
    if jsonb_typeof(p_concentration) <> 'object' then return false; end if;
    if coalesce(btrim(p_concentration->>'spell'), '') = '' then return false; end if;
    if length(p_concentration->>'spell') > 120 then return false; end if;
  end if;
  return true;
end;
$function$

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
$function$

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
  -- CHANGE (seventh hold review, 2026-12-06; TWO PHASES by the
  -- eighth, 2026-12-06) — canonical lock protocol (§5c), phase R:
  -- lock the OLD campaign row only, BEFORE any write that can
  -- emit. NO advisory lock is taken here: the new campaign row
  -- does not exist yet, so phase E (emitter lock + recipients)
  -- cannot run until after the INSERT below. The old single
  -- helper took phase E here with a NULL destination — emitter
  -- locks before the new row existed.
  perform public.achievement_pre_lock_story_switch_rows(
    v_old_campaign, null);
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
  -- CHANGE (eighth hold review, 2026-12-06) — MOVED: the INSERT
  -- runs BEFORE the old campaign's completed_at block below. In
  -- Phase B the completion UPDATE came first, so the completion
  -- emitter fired before the new campaign row existed. The INSERT
  -- takes the new row's lock, and the phase-R re-lock + phase-E
  -- calls below complete the canonical order before any emitter
  -- fires. (An exception in the block below rolls the whole
  -- transaction back, so the early INSERT persists nothing on
  -- failure.)
  insert into public.campaigns (name, owner_id, party_id, starter_id)
  values (btrim(p_name), auth.uid(), p_party_id, v_starter_id)
  returning id into v_new_id;
  -- CHANGE (eighth hold review, 2026-12-06) — canonical lock
  -- protocol (§5c), phase R for the new row + phase E: the new row
  -- now exists and is locked (this re-acquires its lock); then the
  -- emitter lock + the full recipient union (old campaign members
  -- + party members, ascending) BEFORE the completed_at UPDATE
  -- below (the first emitter in this transaction) and before the
  -- parties UPDATE at the end (the activation emitter).
  perform public.achievement_pre_lock_story_switch_rows(
    null, v_new_id);
  -- CHANGE (twelfth hold review, 2026-12-07) — MIRROR BEFORE
  -- PHASE E (§5c (3b)): the campaign_id mirror UPDATE moves
  -- here, after phase R and before phase E, so the switch locks
  -- every seated character row BEFORE taking any recipient
  -- advisory lock. It changes only campaign_id / updated_at
  -- (companions sit at the table, approved Q6: no copy), so the
  -- stats trigger emits nothing for it.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = v_new_id, updated_at = now()
  where party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  perform public.achievement_pre_lock_story_switch_emitters(
    v_old_campaign, p_party_id);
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
  insert into public.campaign_members (campaign_id, user_id, role)
  select v_new_id, user_id,
    case when role = 'dm' then 'owner' else 'player' end
  from public.party_members where party_id = p_party_id
  on conflict (campaign_id, user_id) do nothing;
  -- Companions sit at the table (approved Q6): no copy. Seated
  -- characters are already there; the campaign_id mirror moved
  -- above, before phase E (twelfth hold review, 2026-12-07).
  update public.parties set active_campaign_id = v_new_id where id = p_party_id;
  perform set_config('app.campaign_state_change', '', true);
  return v_new_id;
end;
$function$

CREATE OR REPLACE FUNCTION public.create_quest(p_campaign_id uuid, p_title text, p_description text DEFAULT NULL::text, p_giver text DEFAULT NULL::text, p_reward_gold integer DEFAULT NULL::integer, p_reward_xp integer DEFAULT NULL::integer)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  if coalesce(p_reward_gold, 0) < 0 or coalesce(p_reward_xp, 0) < 0 then
    raise exception 'Reward amounts cannot be negative.';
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
  insert into public.quests (campaign_id, title, description, status, giver, reward_gold, reward_xp)
  values (p_campaign_id, btrim(p_title),
          p_description, 'Active',
          nullif(btrim(coalesce(p_giver, '')), ''),
          p_reward_gold, p_reward_xp)
  returning id into v_id;
  perform set_config('app.quest_write', '', true);
  return v_id;
end;
$function$

CREATE OR REPLACE FUNCTION public.discord_record_send_failure(p_party_id uuid, p_error text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_failures integer;
begin
  update public.party_discord_settings
     set consecutive_failures = consecutive_failures + 1,
         last_error = left(coalesce(p_error, ''), 300),
         disabled_at = case when consecutive_failures + 1 >= 3
                            then now() else disabled_at end
   where party_id = p_party_id
  returning consecutive_failures into v_failures;
  return coalesce(v_failures, 0) >= 3;
end;
$function$

CREATE OR REPLACE FUNCTION public.discord_record_send_success(p_party_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  update public.party_discord_settings
     set consecutive_failures = 0,
         last_error = null,
         last_sent_at = now()
   where party_id = p_party_id;
$function$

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
$function$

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
$function$

CREATE OR REPLACE FUNCTION public.finish_backfill_run(p_run_id uuid, p_failed boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      -- sees the finished status and raises.
      -- REJECT UNKNOWN / NON-RUNNING IDS (ninth hold review,
      -- 2026-12-06): the old code locked nothing for a missing
      -- run row and let the distinct-section check raise for a
      -- complete path — but the mark-failed path UPDATEd
      -- ... WHERE status = 'running' and then printed a success
      -- NOTICE after updating ZERO rows, so a finish call
      -- against a typo'd or already-finished run id looked like
      -- a pass. A finish must name a run that exists AND is
      -- still 'running', or it raises here, before either
      -- branch runs.
      select status into v_status
        from public.achievement_backfill_run_log
       where run_id = p_run_id for update;
      if v_status is null then
        raise exception 'backfill: unknown run_id % — no such run was ever opened; call begin_backfill_run() with a fresh id first.', p_run_id;
      end if;
      if v_status <> 'running' then
        raise exception 'backfill: run % is % (not running) — finish can only close an open run.', p_run_id, v_status;
      end if;
      -- DISTINCT sections (seventh hold review, 2026-12-06): the old
      -- check counted ROWS, so eight rows for one section and none for
      -- another passed as complete. Count distinct sections, then
      -- prove the SET is exactly the eight expected ones — a duplicate
      -- section result cannot hide an omitted section any more (the
      -- unique index on (run_id, section) already prevents the
      -- duplicate row from existing; this is the belt).
      select count(distinct section)::integer into v_sections
        from public.achievement_backfill_runs where run_id = p_run_id;
      if p_failed then
        update public.achievement_backfill_run_log
           set status = 'failed', completed_at = now()
         where run_id = p_run_id and status = 'running';
        raise notice 'backfill run % marked failed (% distinct section rows). Re-run as a NEW run.', p_run_id, v_sections;
        return;
      end if;
      select string_agg(e.section, ', ' order by e.section) into v_missing
        from (values ('character_created'), ('level_snapshot'), ('gold_snapshot'),
                     ('story_published'), ('table_joined'),
                     ('invite_accepted'), ('review_submitted'), ('rating_received')) as e(section)
       where not exists (
         select 1 from public.achievement_backfill_runs r
          where r.run_id = p_run_id and r.section = e.section);
      if v_sections <> 8 or v_missing is not null then
        raise exception 'backfill run % has % distinct sections, expected 8; missing: % — it stopped halfway; mark it failed with finish_backfill_run(%, true) instead of completing it.', p_run_id, v_sections, coalesce(v_missing, '(none — duplicate rows?)'), p_run_id;
      end if;
      update public.achievement_backfill_run_log
         set status = 'complete', completed_at = now()
       where run_id = p_run_id and status = 'running';
      raise notice 'backfill run % complete (8 distinct sections).', p_run_id;
    end;
    $function$

CREATE OR REPLACE FUNCTION public.fire_battle_terminal_once(p_campaign_id uuid, p_battle_key text, p_result text, p_enemies_seen boolean DEFAULT false, p_party_down_seen boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_text text;
  v_effect text;
  v_event_id uuid;
  v_bs_id integer;
  v_marker text;
  v_enemy_standing integer;
  v_enemy_down integer;
  v_party_standing integer;
  v_party_present integer;
begin
  if auth.uid() is null
     or public.is_campaign_dm(p_campaign_id) is not true then
    raise exception 'not a DM of this campaign';
  end if;
  if p_result = 'victory' then
    v_text := 'Victory!'; v_effect := 'sparkle';
  elsif p_result = 'defeat' then
    v_text := 'Defeat!';  v_effect := 'down';
  else
    raise exception 'unknown result: %', p_result;
  end if;
  if p_battle_key is null or btrim(p_battle_key) = '' then
    raise exception 'battle key required';
  end if;

  -- The marker lives on the campaign's battle_state row. The client
  -- creates that row when the battle tab loads; create it here too
  -- so a missing row can never silently swallow a result.
  select id, terminal_battle_key into v_bs_id, v_marker
    from public.battle_state
    where campaign_id = p_campaign_id
    for update;
  if not found then
    insert into public.battle_state
      (id, campaign_id, current_combatant_id, round, area_map_url)
    values
      ((select coalesce(max(id), 0) + 1 from public.battle_state),
       p_campaign_id, null, 1, null)
    returning id, terminal_battle_key into v_bs_id, v_marker;
  end if;

  -- First terminal state wins: either result, once per battle.
  if v_marker = p_battle_key then
    return null;
  end if;

  -- Re-verify against the live tracker rows.
  select
    count(*) filter (where side = 'enemy' and hp > 0),
    count(*) filter (where side = 'enemy' and hp <= 0),
    count(*) filter (where side = 'party' and hp > 0),
    count(*) filter (where side = 'party')
    into v_enemy_standing, v_enemy_down, v_party_standing, v_party_present
    from public.combatants
    where campaign_id = p_campaign_id;

  if p_result = 'victory' then
    if v_enemy_standing > 0 then
      return null;  -- an enemy still stands: not a win
    end if;
    if v_enemy_down = 0 and not coalesce(p_enemies_seen, false) then
      return null;  -- no enemy body and none ever seen: not a battle
    end if;
    if v_party_standing = 0 then
      return null;  -- nobody standing to celebrate (a wipe is not a win)
    end if;
    -- A manual Victory! for this battle already celebrated it: take
    -- the marker so the automation never adds a second one.
    if p_battle_key ~ '^\d{4}-\d{2}-\d{2}[T ]'
       and exists (
         select 1 from public.dm_events
          where campaign_id = p_campaign_id
            and kind = 'custom' and effect = 'sparkle' and text = 'Victory!'
            and target_character is null
            and created_at >= p_battle_key::timestamptz
       ) then
      update public.battle_state
         set terminal_battle_key = p_battle_key,
             terminal_result = 'victory'
       where id = v_bs_id;
      return null;
    end if;
  else  -- defeat
    if v_enemy_standing = 0 then
      return null;  -- no enemy standing: not a defeat
    end if;
    if v_party_standing > 0 then
      return null;  -- someone is still up: the fight is not lost
    end if;
    if v_party_present = 0 and not coalesce(p_party_down_seen, false) then
      return null;  -- no party on the tracker and none seen down
    end if;
  end if;

  insert into public.dm_events
    (campaign_id, kind, text, effect, target_combatant, target_character, animation_id, created_by)
  values
    (p_campaign_id, 'custom', v_text, v_effect, null, null, null, auth.uid())
  returning id into v_event_id;

  update public.battle_state
     set terminal_battle_key = p_battle_key,
         terminal_result = p_result
   where id = v_bs_id;

  return v_event_id;
end;
$function$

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
$function$

CREATE OR REPLACE FUNCTION public.fire_dm_preset(p_campaign_id uuid, p_preset_key text, p_target_character_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_text text;
  v_effect text;
  v_event_id uuid;
begin
  if auth.uid() is null
     or public.is_campaign_dm(p_campaign_id) is not true then
    raise exception 'not a DM of this campaign';
  end if;
  case p_preset_key
    when 'levelup' then v_text := 'Level up!';        v_effect := 'levelup';
    when 'treasure' then v_text := 'Treasure found!'; v_effect := 'gold';
    when 'item'    then v_text := 'Item found!';      v_effect := 'item';
    when 'xp'      then v_text := 'XP gained!';       v_effect := 'xp';
    when 'heal'    then v_text := 'Healed!';          v_effect := 'heal';
    when 'damage'  then v_text := 'Damage!';          v_effect := 'damage';
    when 'down'    then v_text := 'Down!';            v_effect := 'down';
    when 'slot'    then v_text := 'Spell slot used!'; v_effect := 'slot';
    when 'victory' then v_text := 'Victory!';         v_effect := 'sparkle';
    when 'defeat'  then v_text := 'Defeat!';          v_effect := 'down';
    when 'turn'    then v_text := 'Your turn!';       v_effect := 'turn';
    else raise exception 'unknown preset';
  end case;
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
    (p_campaign_id, 'custom', v_text, v_effect, null, p_target_character_id, null, auth.uid())
  returning id into v_event_id;
  return v_event_id;
end;
$function$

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
$function$

CREATE OR REPLACE FUNCTION public.get_ai_dm_info(p_campaign_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_enabled boolean;
  v_books boolean;
begin
  if auth.uid() is null then
    raise exception 'get_ai_dm_info requires a signed-in user.';
  end if;
  if not (public.is_campaign_member(p_campaign_id) or public.is_admin()) then
    raise exception 'You are not a member of that campaign.';
  end if;
  select ai_dm_enabled, ai_dm_books_enabled into v_enabled, v_books
    from public.campaigns where id = p_campaign_id;
  if v_enabled is null and not found then
    raise exception 'That campaign does not exist.';
  end if;
  return jsonb_build_object(
    'enabled', coalesce(v_enabled, false),
    'books_enabled', coalesce(v_books, false),
    'has_snapshot', exists (
      select 1 from public.stories s where s.campaign_id = p_campaign_id
    ),
    'can_control', public.can_control_ai_dm(p_campaign_id)
  );
end;
$function$

CREATE OR REPLACE FUNCTION public.get_ai_dm_turn_audit(p_campaign_id uuid, p_turn_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_turns jsonb;
begin
  if auth.uid() is null then
    raise exception 'get_ai_dm_turn_audit requires a signed-in user.';
  end if;
  if not public.can_control_ai_dm(p_campaign_id) then
    raise exception 'Only the campaign DM or the host can read the AI DM audit.';
  end if;
  select coalesce(jsonb_agg(t order by t.created_at desc), '[]'::jsonb) into v_turns
    from (
      select jsonb_build_object(
        'id', id, 'round_id', round_id, 'actor_id', actor_id,
        'status', status, 'created_at', created_at, 'resolved_at', resolved_at,
        'input_message_ids', input_message_ids,
        'answers_snapshot', answers_snapshot,
        'sheet_revisions', sheet_revisions,
        'rules_extract_version', rules_extract_version,
        'roll_ids', roll_ids,
        'candidate_claims', candidate_claims,
        'check_ledger', check_ledger,
        'applied_effects', applied_effects,
        'quest_changes', quest_changes,
        'battle_effects', battle_effects,
        'deferred_effects', deferred_effects,
        'state_delta_applied', case when private_note ? 'state_delta' then
          (private_note -> 'state_delta')
          || jsonb_build_object(
               'retired_facts', coalesce(private_note -> 'state_retired_facts', '[]'::jsonb),
               'consolidation', private_note -> 'state_consolidation')
          else null end,
        'party_move', private_note -> 'party_move',
        'log_entry_id', log_entry_id,
        'narration_message_id', narration_message_id,
        'challenge', (
          select jsonb_build_object('id', ch.id, 'status', ch.status,
                                    'reason', ch.reason, 'raised_by', ch.raised_by,
                                    'ruling_note', ch.ruling_note,
                                    'created_at', ch.created_at, 'ruled_at', ch.ruled_at)
            from public.ai_dm_challenges ch
           where ch.turn_id = ai_dm_turns.id
           order by ch.created_at desc limit 1)
      ) as t, created_at
      from public.ai_dm_turns
      where campaign_id = p_campaign_id
        and (p_turn_id is null or id = p_turn_id)
      order by created_at desc
      limit greatest(1, least(coalesce(p_limit,20), 100))
    ) t;
  return jsonb_build_object('turns', v_turns);
end;
$function$

CREATE OR REPLACE FUNCTION public.get_campaign_state(p_campaign_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_row record;
  v_is_ai boolean;
  v_archive jsonb;
begin
  if auth.uid() is null then
    raise exception 'get_campaign_state requires a signed-in user.';
  end if;
  if not (public.is_campaign_member(p_campaign_id) or public.is_admin()) then
    raise exception 'You are not a member of that campaign.';
  end if;
  select ai_dm_enabled into v_is_ai from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'That campaign does not exist.';
  end if;
  select coalesce(jsonb_agg(a order by created_at asc), '[]'::jsonb)
    into v_archive
    from (
      select jsonb_build_object(
               'scene', scene_name,
               'date', to_char(created_at at time zone 'UTC', 'YYYY-MM-DD'),
               'facts', to_jsonb(facts_retired),
               'changes', case when changes is not null and changes <> ''
                               then jsonb_build_object('summary', changes)
                               else '{}'::jsonb end) as a,
             created_at
        from public.ai_dm_state_archive
       where campaign_id = p_campaign_id
       order by created_at asc
    ) s;
  select version, writer, writer_user_id, created_at, state
    into v_row
    from public.ai_dm_state_versions
   where campaign_id = p_campaign_id
   order by version desc
   limit 1;
  if not found then
    return jsonb_build_object(
      'found', false,
      'is_ai_dm', coalesce(v_is_ai, false),
      'version', null, 'writer', null, 'writer_user_id', null,
      'updated_at', null, 'state', null,
      'archive', coalesce(v_archive, '[]'::jsonb));
  end if;
  return jsonb_build_object(
    'found', true,
    'is_ai_dm', coalesce(v_is_ai, false),
    'version', v_row.version,
    'writer', v_row.writer,
    'writer_user_id', v_row.writer_user_id,
    'updated_at', v_row.created_at,
    'state', v_row.state,
    'archive', coalesce(v_archive, '[]'::jsonb));
end;
$function$

CREATE OR REPLACE FUNCTION public.get_campaign_state_history(p_campaign_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_versions jsonb;
  v_archive jsonb;
begin
  if auth.uid() is null then
    raise exception 'get_campaign_state_history requires a signed-in user.';
  end if;
  if not public.can_control_ai_dm(p_campaign_id) then
    raise exception 'Only the campaign DM or the host can read the State history.';
  end if;
  select coalesce(jsonb_agg(v order by version desc), '[]'::jsonb)
    into v_versions
    from (
      select jsonb_build_object(
               'version', version, 'writer', writer,
               'writer_user_id', writer_user_id,
               'created_at', created_at, 'note', note) as v,
             version
        from public.ai_dm_state_versions
       where campaign_id = p_campaign_id
       order by version desc
       limit 100
    ) s;
  select coalesce(jsonb_agg(a order by created_at desc), '[]'::jsonb)
    into v_archive
    from (
      select jsonb_build_object(
               'scene_name', scene_name, 'facts_retired', facts_retired,
               'changes', changes, 'created_at', created_at) as a,
             created_at
        from public.ai_dm_state_archive
       where campaign_id = p_campaign_id
       order by created_at desc
       limit 100
    ) s;
  return jsonb_build_object('versions', coalesce(v_versions, '[]'::jsonb),
                            'archive', coalesce(v_archive, '[]'::jsonb));
end;
$function$

CREATE OR REPLACE FUNCTION public.get_party_discord_status(p_party_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_row public.party_discord_settings%rowtype;
  v_found boolean;
begin
  if auth.uid() is null then
    raise exception 'get_party_discord_status requires a signed-in user.';
  end if;
  if not public.can_configure_discord(p_party_id) then
    raise exception 'Only the table DM or the table creator can see Discord settings.';
  end if;
  select * into v_row from public.party_discord_settings where party_id = p_party_id;
  v_found := found;
  return jsonb_build_object(
    'configured', v_found and v_row.webhook_url is not null,
    'disabled', v_found and v_row.disabled_at is not null,
    'last_error', case when v_found then v_row.last_error else null end,
    'last_sent_at', case when v_found then v_row.last_sent_at else null end,
    'toggles', jsonb_build_object(
      'board',    case when v_found then v_row.notify_board_posts else true end,
      'approvals', case when v_found then v_row.notify_approvals else true end,
      'story',    case when v_found then v_row.notify_story_start else false end,
      'music',    case when v_found then v_row.notify_music_start else false end
    )
  );
end;
$function$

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
    'user_id', pr.user_id,
    'display_name', pr.display_name,
    'bio', pr.bio,
    'looking_for', pr.looking_for,
    'completed_campaigns', coalesce((
      select jsonb_agg(jsonb_build_object('id', ca.id, 'name', ca.name, 'completed_at', ca.completed_at) order by ca.completed_at desc)
      from public.campaigns ca
      where ca.completed_at is not null
        and (v_is_owner or ca.is_public is true)
        and (exists (select 1 from public.campaign_members cm where cm.campaign_id = ca.id and cm.user_id = p_user_id)
          or exists (select 1 from public.campaign_players cp where cp.campaign_id = ca.id and cp.user_id = p_user_id))
    ), '[]'::jsonb),
    'characters', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', ch.id, 'name', ch.name, 'race', ch.race,
               'class', ch.class, 'level', ch.level,
               'image_url', ch.image_url,
               'seated', ch.party_id is not null,
               'party_id', case when v_is_owner or ca.is_public is true
                    or exists (select 1 from public.party_members pm
                               where pm.party_id = ch.party_id
                                 and pm.user_id = auth.uid())
                  then ch.party_id end,
               'campaign_id', case when v_is_owner or ca.is_public is true then ca.id end,
               'campaign_name', case when v_is_owner or ca.is_public is true then ca.name end)
             order by ch.level desc nulls last, ch.name)
      from public.characters ch
      left join public.campaigns ca on ca.id = ch.campaign_id
      where ch.user_id = p_user_id
        and (v_is_owner or (
              ch.status = 'approved'
              and coalesce(ch.dismissed, false) = false
              and left(ch.player, 4) is distinct from 'npc_'))
    ), '[]'::jsonb),
    'highest_level', (
      select max(ch.level)
      from public.characters ch
      where ch.user_id = p_user_id
        and ch.status = 'approved'
        and coalesce(ch.dismissed, false) = false
        and left(ch.player, 4) is distinct from 'npc_'
    ),
    'achievements', coalesce((
      select jsonb_agg(jsonb_build_object('key', a.key, 'tier', a.tier, 'earned_at', a.earned_at) order by a.earned_at)
      from public.user_achievements a where a.user_id = p_user_id
    ), '[]'::jsonb),
    'stats', jsonb_build_object(
      'highest_level', (
        select max(ch.level)
        from public.characters ch
        where ch.user_id = p_user_id
          and coalesce(ch.dismissed, false) = false
          and left(ch.player, 4) is distinct from 'npc_'
      ),
      'highest_character_name', (
        select ch.name
        from public.characters ch
        where ch.user_id = p_user_id
          and coalesce(ch.dismissed, false) = false
          and left(ch.player, 4) is distinct from 'npc_'
        order by ch.level desc nulls last, ch.name asc
        limit 1
      ),
      'characters_created', (
        select count(*)
        from public.characters ch
        where ch.user_id = p_user_id
          and coalesce(ch.dismissed, false) = false
          and left(ch.player, 4) is distinct from 'npc_'
      ),
      'classes_played', (
        select count(distinct nullif(btrim(regexp_replace(
          e.payload ->> 'class', '\s*\([^()]*\)\s*$', '')), ''))
        from public.achievement_events e
        where e.user_id = p_user_id
          and e.event_type = 'character_created'
          and e.payload ->> 'class' is not null
      ),
      'stories_completed', (
        select count(distinct ca.id)
        from public.campaigns ca
        where ca.completed_at is not null
          and (select count(*) from public.campaign_members cm2
               where cm2.campaign_id = ca.id) >= 2
          and (exists (select 1 from public.campaign_members cm
                       where cm.campaign_id = ca.id and cm.user_id = p_user_id)
            or exists (select 1 from public.campaign_players cp
                       where cp.campaign_id = ca.id and cp.user_id = p_user_id))
      ),
      'stories_published', (
        select count(*)
        from public.stories st
        where st.owner_id = p_user_id
          and st.shared is true
      ),
      'stories_dm', (
        select count(distinct ca.id)
        from public.campaigns ca
        where ca.completed_at is not null
          and (ca.owner_id = p_user_id
            or exists (select 1 from public.party_members pm
                       where pm.party_id = ca.party_id
                         and pm.user_id = p_user_id and pm.role = 'dm'))
          and (select count(*) from public.campaign_members cm
               where cm.campaign_id = ca.id) >= 2
      ),
      'stories_hosted', (
        select count(distinct ca.id)
        from public.campaigns ca
        where ca.completed_at is not null
          and (ca.owner_id = p_user_id
            or exists (select 1 from public.party_members pm
                       where pm.party_id = ca.party_id
                         and pm.user_id = p_user_id and pm.role = 'dm'))
      ),
      'quests_completed', (
        select count(*)
        from public.achievement_events e
        where e.user_id = p_user_id
          and e.event_type = 'quest_done'
      ),
      'friends', (
        select count(*)
        from public.friendships f
        where f.user_id = p_user_id
      ),
      'gold_earned', (
        select coalesce(sum(public.achievement_safe_int(e.payload, 'amount')), 0)
        from public.achievement_events e
        where e.user_id = p_user_id
          and e.event_type = 'gold_gained'
      ),
      'hp_healed', (
        select coalesce(sum(public.achievement_safe_int(e.payload, 'hp_healed')), 0)
        from public.achievement_events e
        where e.user_id = p_user_id
          and e.event_type = 'heal'
          and e.payload @> '{"attributed": true, "healed_other": true}'::jsonb
      )
    )
  ) into v_out
  from public.profiles pr where pr.user_id = p_user_id;
  return v_out;
end;
$function$

CREATE OR REPLACE FUNCTION public.grants_at_level(p_class_data jsonb, p_level integer, p_subclass text)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_grants jsonb := '[]'::jsonb;
  v_automatic jsonb := '[]'::jsonb;
  v_lvl jsonb;
  v_feature jsonb;
  v_choice jsonb;
  v_type text;
  v_sc jsonb;
  v_sub jsonb;
  v_delta integer;
  v_class_key text := lower(p_class_data ->> 'class');
  v_pick_caster boolean;
begin
  v_lvl := (p_class_data -> 'levels') -> (p_level - 1);
  if v_lvl is null then
    return jsonb_build_object('grants', v_grants, 'automatic', v_automatic);
  end if;

  -- Class features at this level.
  for v_feature in select * from jsonb_array_elements(coalesce(v_lvl -> 'features', '[]'::jsonb)) loop
    v_choice := v_feature -> 'choice';
    if v_choice is null or v_choice = 'null'::jsonb then
      v_automatic := v_automatic || jsonb_build_array(v_feature ->> 'name');
      continue;
    end if;
    v_type := v_choice ->> 'type';
    if v_type = 'subclass' then
      v_grants := v_grants || jsonb_build_array(jsonb_build_object(
        'grant_key', 'subclass@' || p_level, 'kind', 'subclass', 'picks', 1,
        'feature', v_feature ->> 'name', 'detail', v_choice));
    elsif v_type = 'expertise' then
      v_grants := v_grants || jsonb_build_array(jsonb_build_object(
        'grant_key', 'expertise@' || p_level, 'kind', 'expertise',
        'picks', coalesce((v_choice ->> 'picks')::integer, 1),
        'feature', v_feature ->> 'name', 'detail', v_choice));
    elsif v_type = 'asi-or-feat' then
      v_grants := v_grants || jsonb_build_array(jsonb_build_object(
        'grant_key', 'asi@' || p_level, 'kind', 'asi-or-feat', 'picks', 1,
        'feature', v_feature ->> 'name', 'detail', v_choice));
    elsif v_type = 'epic-boon-or-feat' then
      v_grants := v_grants || jsonb_build_array(jsonb_build_object(
        'grant_key', 'epic-boon@' || p_level, 'kind', 'epic-boon-or-feat', 'picks', 1,
        'feature', v_feature ->> 'name', 'detail', v_choice));
    elsif v_type = 'spells-always-prepared' then
      -- Automatic grant, not a pick: the feature name lands on the
      -- card; the spells themselves ride the feature's detail text.
      v_automatic := v_automatic || jsonb_build_array(v_feature ->> 'name');
    elsif v_type = 'invocations' then
      -- Handled by the invocationsKnown resource delta below.
      null;
    else
      v_grants := v_grants || jsonb_build_array(jsonb_build_object(
        'grant_key', v_type || '@' || p_level || ':' || (v_feature ->> 'name'),
        'kind', v_type,
        'picks', coalesce((v_choice ->> 'picks')::integer, 1),
        'feature', v_feature ->> 'name', 'detail', v_choice));
    end if;
  end loop;

  -- Spell progression deltas (level 2+; level 1 is creation).
  if p_level >= 2 then
    v_sc := p_class_data -> 'spellcasting';
    -- Third-casters (Eldritch Knight / Arcane Trickster) carry their
    -- spellcasting inside the subclass object.
    if (v_sc is null or v_sc = 'null'::jsonb) and p_subclass is not null then
      select elem into v_sub from jsonb_array_elements(coalesce(p_class_data -> 'subclasses', '[]'::jsonb)) as elem
      where elem ->> 'name' = p_subclass;
      if v_sub is not null then
        v_sc := v_sub -> 'spellcasting';
      end if;
    end if;
    if v_sc is not null and v_sc <> 'null'::jsonb then
      v_pick_caster := v_class_key in ('bard', 'sorcerer', 'warlock', 'ranger')
        or (v_sub is not null and (v_sub -> 'spellcasting') is not null);
      if v_pick_caster and (v_sc -> 'preparedSpells') is not null then
        v_delta := coalesce((v_sc -> 'preparedSpells' ->> (p_level - 1))::integer, 0)
                 - coalesce((v_sc -> 'preparedSpells' ->> (p_level - 2))::integer, 0);
        if v_delta > 0 then
          v_grants := v_grants || jsonb_build_array(jsonb_build_object(
            'grant_key', 'spell-pick@' || p_level, 'kind', 'spell-pick',
            'picks', v_delta, 'feature', 'Spellcasting',
            'detail', jsonb_build_object('source', 'preparedSpells delta')));
        end if;
      end if;
      if (v_sc -> 'cantripsKnown') is not null and (v_sc -> 'cantripsKnown') <> 'null'::jsonb then
        v_delta := coalesce((v_sc -> 'cantripsKnown' ->> (p_level - 1))::integer, 0)
                 - coalesce((v_sc -> 'cantripsKnown' ->> (p_level - 2))::integer, 0);
        if v_delta > 0 then
          v_grants := v_grants || jsonb_build_array(jsonb_build_object(
            'grant_key', 'cantrip-pick@' || p_level, 'kind', 'cantrip-pick',
            'picks', v_delta, 'feature', 'Spellcasting',
            'detail', jsonb_build_object('source', 'cantripsKnown delta')));
        end if;
      end if;
    end if;
    -- Warlock invocations grow by resource count, not by annotation.
    v_delta := coalesce((v_lvl -> 'resources' ->> 'invocationsKnown')::integer, 0)
             - coalesce(((p_class_data -> 'levels') -> (p_level - 2) -> 'resources' ->> 'invocationsKnown')::integer, 0);
    if v_delta > 0 then
      v_grants := v_grants || jsonb_build_array(jsonb_build_object(
        'grant_key', 'invocations@' || p_level, 'kind', 'invocations',
        'picks', v_delta, 'feature', 'Eldritch Invocations',
        'detail', jsonb_build_object('source', 'invocationsKnown delta')));
    end if;
  end if;

  -- Subclass features at this level (only the character's subclass).
  if p_subclass is not null then
    select elem into v_sub from jsonb_array_elements(coalesce(p_class_data -> 'subclasses', '[]'::jsonb)) as elem
    where elem ->> 'name' = p_subclass;
    if v_sub is not null then
      for v_feature in select * from jsonb_array_elements(coalesce(v_sub -> 'features', '[]'::jsonb)) loop
        if coalesce((v_feature ->> 'level')::integer, 0) <> p_level then
          continue;
        end if;
        v_choice := v_feature -> 'choice';
        if v_choice is null or v_choice = 'null'::jsonb
           or (v_choice ->> 'type') = 'spells-always-prepared' then
          v_automatic := v_automatic || jsonb_build_array(v_feature ->> 'name');
          continue;
        end if;
        v_type := v_choice ->> 'type';
        v_grants := v_grants || jsonb_build_array(jsonb_build_object(
          'grant_key', 'sub:' || p_subclass || ':' || v_type || '@' || p_level,
          'kind', v_type,
          'picks', coalesce((v_choice ->> 'picks')::integer, 1),
          'feature', v_feature ->> 'name',
          'detail', v_choice || jsonb_build_object('grants', coalesce(v_feature ->> 'grants', ''))));
      end loop;
    end if;
  end if;

  return jsonb_build_object('grants', v_grants, 'automatic', v_automatic);
end;
$function$

CREATE OR REPLACE FUNCTION public.guard_campaign_delete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform set_config('app.character_move', '1', true);
  update public.characters
     set campaign_id = null, updated_at = now()
   where id in (select id from public.characters
                 where campaign_id = old.id order by id for update);
  perform set_config('app.character_move', '', true);
  return old;
end;
$function$

CREATE OR REPLACE FUNCTION public.guard_cutover_gate_state()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$

CREATE OR REPLACE FUNCTION public.guard_party_delete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$

CREATE OR REPLACE FUNCTION public.guard_quest_activation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$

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

CREATE OR REPLACE FUNCTION public.join_campaign(p_campaign_id uuid, p_code text, p_password text DEFAULT NULL::text)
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
    -- Already in the room: heal a missing party row instead of
    -- failing. Split rows exist from the old app join path, which
    -- inserted campaign_members directly and never touched
    -- party_members, so a player could see a campaign (Mission
    -- Board / campaign member) while the table did not list them
    -- as a member. Only when this campaign is the party's current
    -- room (the Q5 rule above); a saved or standalone room stays
    -- room-only. The completed check above still applies, so a
    -- finished room is never healed into the party. No code check
    -- here: the caller is already a member of this campaign.
    if v_party is not null and v_party_active = p_campaign_id then
      insert into public.party_members (party_id, user_id, role)
      values (v_party, auth.uid(), 'player')
      on conflict (party_id, user_id) do nothing;
    end if;
    return true;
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
  -- Item 3: the campaign password, checked here on the server. It
  -- is asked only of someone who already passed the public/code
  -- gate above; members never reach this point (the already-member
  -- branch returned earlier), so nobody already in the room is
  -- ever challenged, and a changed password never locks them out.
  if not public.campaign_password_matches(p_campaign_id, p_password) then
    raise exception 'This campaign needs its password.';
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

CREATE OR REPLACE FUNCTION public.join_party(p_party_id uuid, p_code text, p_password text DEFAULT NULL::text)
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
  -- Item 3: when the table's current room is a live campaign with
  -- a password, the password gates the table join too, before any
  -- row is written. Party membership alone would let the joiner
  -- seat a character in that room (create_character_at_table asks
  -- only for party membership), so gating only the room join would
  -- leave a side door. A player who is already a member of that
  -- campaign is never re-challenged (the same rule join_campaign
  -- uses), and a finished room is never seated into, so it does
  -- not gate the table join either.
  if v_active_campaign is not null then
    select completed_at into v_completed
    from public.campaigns where id = v_active_campaign;
    if found and v_completed is null
       and not exists (
         select 1 from public.campaign_members
         where campaign_id = v_active_campaign and user_id = auth.uid()
       )
       and not public.campaign_password_matches(v_active_campaign, p_password) then
      raise exception 'This campaign needs its password.';
    end if;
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
$function$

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
          -- Co-DM (copy-audit batch, 2026-12-21): if another DM
          -- stays at the table, they are the primary (earliest-
          -- joined remaining DM) and nobody is promoted. Only
          -- when the leaver is the last DM does the role pass to
          -- the earliest-joined other member, as before.
          select user_id into v_new_party_dm
          from public.party_members
          where party_id = v_party and user_id <> auth.uid() and role = 'dm'
          order by joined_at asc nulls last, user_id asc
          limit 1;
          if v_new_party_dm is null then
            select user_id into v_new_party_dm
            from public.party_members
            where party_id = v_party and user_id <> auth.uid()
            order by joined_at asc nulls last, user_id asc
            limit 1;
            if v_new_party_dm is not null then
              update public.party_members
              set role = 'dm'
              where party_id = v_party and user_id = v_new_party_dm;
            end if;
          end if;
          if v_new_party_dm is not null then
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
$function$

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
  v_created_by uuid;
  v_new_host uuid;
begin
  if auth.uid() is null then
    raise exception 'leave_party requires a signed-in user.';
  end if;
  -- Lock the party row first, so a join landing in this instant
  -- serializes here instead of slipping in between the member
  -- count and the party delete (which would cascade-delete the
  -- new member). Same pattern as create_party_campaign.
  select id, active_campaign_id, created_by into v_party, v_current, v_created_by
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
    -- Co-DM (copy-audit batch, 2026-12-21): a table may have more
    -- than one DM. If another DM stays behind, the table keeps
    -- its DM and nobody is promoted; the earliest-joined
    -- remaining DM is the deterministic primary for the owner
    -- sync below. Only when the leaver is the last DM does the
    -- role pass, to the earliest-joined other member, as before
    -- (Nathan, 2026-12-04: no manual transfer first). The
    -- earliest-joined rule matches the owner handoff in
    -- leave_campaign. (The demote-first step the single-DM index
    -- once forced is gone with the index.)
    select user_id into v_new_dm
    from public.party_members
    where party_id = p_party_id and user_id <> auth.uid() and role = 'dm'
    order by joined_at asc nulls last, user_id asc
    limit 1;
    if v_new_dm is null then
      select user_id into v_new_dm
      from public.party_members
      where party_id = p_party_id and user_id <> auth.uid()
      order by joined_at asc nulls last, user_id asc
      limit 1;
      if v_new_dm is not null then
        update public.party_members
        set role = 'dm'
        where party_id = p_party_id and user_id = v_new_dm;
      end if;
    end if;
    if v_new_dm is not null then
      -- Owner sync, current room only, the same as
      -- transfer_party_dm: the primary DM is the DM of the room
      -- too, so the room's owner moves with the role when the
      -- departing DM held it. The departing DM's campaign
      -- membership is deleted below, so their owner row goes
      -- with it; but campaigns.owner_id must move, or it points
      -- at a non-member. (No demotion update for the leaver:
      -- their row is deleted, not kept.)
      update public.campaigns set owner_id = v_new_dm
      where id = v_current and owner_id = auth.uid();
      update public.campaign_members set role = 'owner'
      where user_id = v_new_dm and campaign_id = v_current;
    end if;
  end if;
  -- Table host succession (Nathan, 2026-12-12: "Give tables
  -- the same hand-off rule as campaigns"). The table host is
  -- parties.created_by (the app's isTableHost). When the host
  -- leaves and members remain, host-ship drops to the
  -- earliest-joined remaining member, the same rule and the
  -- same ordering (joined_at asc nulls last, user_id asc) as
  -- the campaign handoff in leave_campaign and the DM handoff
  -- above. Placed before the sole-member branch: this block
  -- requires members remaining, and the only party delete
  -- below is the sole-member path, so a rewrite here can never be
  -- followed by the party being deleted. A host who is also
  -- the departing DM picks the same successor twice over (same
  -- set, same ordering), so the two handoffs cannot disagree.
  if v_created_by = auth.uid() and v_member_count > 1 then
    select user_id into v_new_host
    from public.party_members
    where party_id = p_party_id and user_id <> auth.uid()
    order by joined_at asc nulls last, user_id asc
    limit 1;
    if v_new_host is not null then
      update public.parties
      set created_by = v_new_host
      where id = p_party_id;
    end if;
  end if;
  -- Sole member leaving: once they go the table is empty,
  -- so it is deleted -- whatever their role (Nathan,
  -- 2026-12-12: "a sole member's leave deletes the empty
  -- table"). As first staged this branch required the DM
  -- role, so a sole player or a sole non-DM host took the
  -- regular path and the empty party row stayed behind; the
  -- ruling makes this the strict campaign analogue (a sole
  -- owner's leave_campaign deletes the campaign). The
  -- branch body is unchanged: every character seated at the
  -- table is vaulted, the same all-characters handling
  -- leave_campaign's delete path uses.
  if v_member_count = 1 then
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
$function$

CREATE OR REPLACE FUNCTION public.leave_table_character(p_character_id uuid, p_exit_membership boolean DEFAULT true)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
  v_party uuid;
  v_locked_party uuid;
  v_active uuid;
  v_remaining integer;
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
  -- Full exit (fix-batch 102, Nathan's ruling): leaving with your
  -- last character at the table ends your membership, so the
  -- table no longer shows for you. Callers that must not end
  -- membership pass p_exit_membership = false: the character
  -- swap's send-to-vault step (swapping is the bring-in flow and
  -- never touches membership) and leave_party's own fallback in
  -- the app, which calls leave_party itself right after. The
  -- membership end itself is leave_party, reused whole -- the DM
  -- handoff, the table host succession (v459), and the
  -- sole-member table delete all live there and are not
  -- duplicated here. The party row is already locked FOR UPDATE
  -- by this transaction, so the nested call cannot deadlock
  -- against it.
  if p_exit_membership then
    select count(*) into v_remaining
    from public.characters
    where party_id = v_party and user_id = auth.uid();
    if v_remaining = 0 and exists (
      select 1 from public.party_members
      where party_id = v_party and user_id = auth.uid()
    ) then
      perform public.leave_party(v_party);
    end if;
  end if;
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.level_for_xp(p_xp integer)
 RETURNS integer
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select coalesce(max(level), 1) from public.xp_thresholds
  where xp <= greatest(coalesce(p_xp, 0), 0);
$function$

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
  -- CHANGE (tenth hold review, 2026-12-07) — lock the campaign
  -- row BEFORE the character row: the spell trigger (§5 above)
  -- calls achievement_pre_lock_campaign_chain() while processing
  -- the character_changes INSERT, but by then this RPC already
  -- holds the character row. A story switch holding party +
  -- campaign FOR UPDATE and waiting on that character while
  -- this RPC's trigger waits on the campaign is a deadlock the
  -- trigger-local lock cannot fix — the lock has to be taken
  -- here, before the character lock, in the same party-first
  -- order the switch takes: party FOR UPDATE (above), then
  -- campaign FOR UPDATE, then character FOR UPDATE. FOR UPDATE
  -- (not FOR NO KEY UPDATE) matches set_quest_status and the
  -- switch RPCs; the trigger's chain-helper call is a
  -- re-entrant no-op on these paths and a backstop for any
  -- other character_changes writer. Skipped when the table has
  -- no active campaign (v_campaign null): the log insert then
  -- carries campaign_id null and the trigger returns before
  -- locking anything.
  if v_campaign is not null then
    perform 1 from public.campaigns where id = v_campaign for update;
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
$function$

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
  -- CHANGE (tenth hold review, 2026-12-07) — lock the campaign
  -- row BEFORE the character row: the spell trigger (§5 above)
  -- calls achievement_pre_lock_campaign_chain() while processing
  -- the character_changes INSERT, but by then this RPC already
  -- holds the character row. A story switch holding party +
  -- campaign FOR UPDATE and waiting on that character while
  -- this RPC's trigger waits on the campaign is a deadlock the
  -- trigger-local lock cannot fix — the lock has to be taken
  -- here, before the character lock, in the same party-first
  -- order the switch takes: party FOR UPDATE (above), then
  -- campaign FOR UPDATE, then character FOR UPDATE. FOR UPDATE
  -- (not FOR NO KEY UPDATE) matches set_quest_status and the
  -- switch RPCs; the trigger's chain-helper call is a
  -- re-entrant no-op on these paths and a backstop for any
  -- other character_changes writer. Skipped when the table has
  -- no active campaign (v_campaign null): the log insert then
  -- carries campaign_id null and the trigger returns before
  -- locking anything.
  if v_campaign is not null then
    perform 1 from public.campaigns where id = v_campaign for update;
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
$function$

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
  -- Holding state (fix 188): when this completion lands, the
  -- table's pointer must not keep naming the finished campaign.
  -- The exists() guard keeps the write to campaigns this trigger
  -- actually completed (or that stand completed with a stale
  -- pointer, which the same rule clears).
  update public.parties p
  set active_campaign_id = null
  where p.active_campaign_id = v_campaign
    and exists (select 1 from public.campaigns c
                where c.id = v_campaign and c.completed_at is not null);
  perform set_config('app.campaign_state_change', coalesce(v_prev, ''), true);
  return coalesce(new, old);
end;
$function$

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
$function$

CREATE OR REPLACE FUNCTION public.npcs_fill_party_id()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.party_id is null and new.campaign_id is not null then
    select party_id into new.party_id
      from public.campaigns
     where id = new.campaign_id;
  end if;
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.parse_spell_counts(p_spells text)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_cantrips text[] := array[]::text[];
  v_leveled text[] := array[]::text[];
  v_line text;
  v_names text[];
  v_name text;
  v_is_cantrip boolean;
begin
  if p_spells is null or btrim(p_spells) = '' then
    return jsonb_build_object('cantrips', 0, 'leveled', 0,
      'cantrip_names', '[]'::jsonb, 'leveled_names', '[]'::jsonb);
  end if;
  foreach v_line in array string_to_array(p_spells, E'\n') loop
    if v_line ~* '^\s*cantrips?\s*:' then
      v_is_cantrip := true;
    elsif v_line ~* '^\s*[0-9]+(st|nd|rd|th)(\s+level)?\s*:' then
      v_is_cantrip := false;
    else
      continue;
    end if;
    v_names := string_to_array(split_part(v_line, ':', 2), ',');
    foreach v_name in array v_names loop
      v_name := btrim(v_name);
      if v_name = '' then
        continue;
      end if;
      if v_is_cantrip then
        if not (v_name = any (v_cantrips)) then
          v_cantrips := v_cantrips || v_name;
        end if;
      else
        if not (v_name = any (v_leveled)) then
          v_leveled := v_leveled || v_name;
        end if;
      end if;
    end loop;
  end loop;
  return jsonb_build_object(
    'cantrips', coalesce(array_length(v_cantrips, 1), 0),
    'leveled', coalesce(array_length(v_leveled, 1), 0),
    'cantrip_names', to_jsonb(v_cantrips),
    'leveled_names', to_jsonb(v_leveled));
end;
$function$

CREATE OR REPLACE FUNCTION public.propose_party_rest(p_campaign_id uuid, p_kind text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_proposal public.rest_proposals;
  v_party uuid;
  v_state jsonb;
begin
  if p_kind is null or p_kind not in ('short', 'long') then
    raise exception 'rest kind must be short or long';
  end if;
  select party_id into v_party from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'campaign not found';
  end if;
  if not (public.is_admin()
          or public.is_party_dm(v_party)
          or exists (select 1 from public.rest_pool(v_party) where user_id = auth.uid())) then
    raise exception 'not allowed';
  end if;
  if exists (select 1 from public.combatants where campaign_id = p_campaign_id) then
    raise exception 'a battle is under way; the party cannot rest now';
  end if;

  select * into v_proposal from public.rest_proposals
    where campaign_id = p_campaign_id and status = 'open';
  if found then
    return public.rest_proposal_state(v_proposal);
  end if;

  insert into public.rest_proposals (campaign_id, party_id, kind, proposed_by)
  values (p_campaign_id, v_party, p_kind, auth.uid())
  returning * into v_proposal;
  if exists (select 1 from public.rest_pool(v_party) where user_id = auth.uid()) then
    insert into public.rest_votes (proposal_id, user_id)
    values (v_proposal.id, auth.uid())
    on conflict do nothing;
  end if;

  v_state := public.rest_proposal_state(v_proposal);
  if (v_state ->> 'unanimous')::boolean then
    return public.rest_apply_party(v_proposal, 'unanimous');
  end if;
  return v_state || jsonb_build_object('applied', false);
end;
$function$

CREATE OR REPLACE FUNCTION public.push_notify_sweep()
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'net', 'vault'
AS $function$
declare
  v_base text;
  v_key text;
  v_request_id bigint;
begin
  select decrypted_secret into v_base
    from vault.decrypted_secrets where name = 'push_notify_base_url';
  select decrypted_secret into v_key
    from vault.decrypted_secrets where name = 'push_notify_service_key';
  if v_base is null or v_key is null then
    raise exception 'push_notify vault secrets are not set';
  end if;

  select net.http_post(
    url := v_base || '/functions/v1/push-notify',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || v_key,
      'apikey', v_key
    ),
    body := jsonb_build_object('action', 'sweep'),
    timeout_milliseconds := 30000
  ) into v_request_id;

  return v_request_id;
end;
$function$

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

CREATE OR REPLACE FUNCTION public.reassign_quest(p_quest_id uuid, p_campaign_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$

CREATE OR REPLACE FUNCTION public.recheck_achievements(p_days integer DEFAULT 7)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ev record;
  v_new jsonb := '[]'::jsonb;
  v_one jsonb;
  v_days integer := greatest(least(coalesce(p_days, 7), 30), 1);
begin
  if auth.uid() is null then
    raise exception 'recheck_achievements requires a signed-in user.';
  end if;
  for v_ev in
    select id from public.achievement_events
     where user_id = auth.uid()
       and created_at >= now() - make_interval(days => v_days)
     order by created_at asc
  loop
    v_one := public.evaluate_achievements(v_ev.id);
    v_new := v_new || v_one;
  end loop;
  return v_new;
end;
$function$

CREATE OR REPLACE FUNCTION public.record_achievement_event(p_user_id uuid, p_event_type text, p_campaign_id uuid, p_party_id uuid, p_character_id uuid, p_payload jsonb, p_idempotency_key text, p_created_at timestamp with time zone DEFAULT now(), p_origin text DEFAULT 'live'::text, p_strict boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_event_id uuid;
  v_new jsonb := '[]'::jsonb;
  v_payload jsonb;
begin
  if p_user_id is null then
    return jsonb_build_object('inserted', false, 'awards', '[]'::jsonb);
  end if;
  if p_event_type is null or btrim(p_event_type) = '' then
    raise exception 'record_achievement_event requires an event_type.';
  end if;
  -- Per-user serialization: concurrent events for one user cannot both
  -- miss a tier count (e.g. two quests finishing at once). Transaction
  -- scoped (released at commit/rollback); per-user only, no
  -- source-table locks.
  perform pg_advisory_xact_lock(hashtext('achievement:' || p_user_id::text));
  -- §5g (eleventh hold review, 2026-12-07): the parent ids travel
  -- in the PAYLOAD, not in the FK columns. The payload's own keys
  -- win (an existing payload campaign_id, e.g. campaign_completed,
  -- is never overwritten) and null ids are omitted, so no
  -- campaign_id/party_id key appears unless it names a real row.
  v_payload := coalesce(p_payload, '{}'::jsonb);
  if p_campaign_id is not null and not (v_payload ? 'campaign_id') then
    v_payload := v_payload || jsonb_build_object('campaign_id', p_campaign_id);
  end if;
  if p_party_id is not null and not (v_payload ? 'party_id') then
    v_payload := v_payload || jsonb_build_object('party_id', p_party_id);
  end if;
  insert into public.achievement_events
    (user_id, event_type, campaign_id, party_id, character_id, payload,
     idempotency_key, created_at, origin)
  values
    (p_user_id, p_event_type, null, null, p_character_id,
     v_payload, p_idempotency_key,
     coalesce(p_created_at, now()), coalesce(p_origin, 'live'))
  -- Partial unique index: the arbiter must name its predicate, or
  -- Postgres rejects the ON CONFLICT clause outright.
  on conflict (idempotency_key) where idempotency_key is not null do nothing
  returning id into v_event_id;
  if not found then
    -- Duplicate key: this moment was already recorded. No re-evaluation;
    -- the first recording already awarded anything due. This is safe
    -- for the backfill ONLY because a strict-mode failure aborts the
    -- whole section transaction (thirteenth hold review, 2026-12-07):
    -- a section that failed inserted nothing, so a rerun's duplicate
    -- skip can only ever cover events whose first recording evaluated
    -- successfully.
    return jsonb_build_object('inserted', false, 'awards', '[]'::jsonb);
  end if;
  v_new := public.evaluate_achievements(v_event_id, p_strict);
  return jsonb_build_object('inserted', true, 'awards', v_new);
end;
$function$

CREATE OR REPLACE FUNCTION public.record_combat_outcome(p_campaign_id uuid, p_battle_key text, p_anyone_dropped boolean, p_boss_defeated boolean, p_survivor_character_ids uuid[], p_participant_character_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_party uuid;
  v_participants uuid[];
  v_participant_users uuid[];
  v_survivors uuid[];
  v_survivor_users uuid[];
  v_enemy_count integer;
  v_boss_defeated boolean;
  v_flawless boolean;
  v_events integer := 0;
  v_awards jsonb := '[]'::jsonb;
  v_rec record;
  v_result jsonb;
begin
  if auth.uid() is null then
    raise exception 'record_combat_outcome requires a signed-in caller.';
  end if;
  if not (public.is_campaign_dm(p_campaign_id) or public.is_admin()) then
    raise exception 'record_combat_outcome: caller is not the campaign DM.';
  end if;
  if p_battle_key is null or btrim(p_battle_key) = '' then
    raise exception 'record_combat_outcome requires a battle key.';
  end if;
  select party_id into v_party
    from public.campaigns where id = p_campaign_id;
  if not found or v_party is null then
    raise exception 'record_combat_outcome: campaign % not found.', p_campaign_id;
  end if;

  -- Resolve the reported ids against the table: only real player
  -- characters seated at this campaign's party count. Companions
  -- (npc_* slots), dismissed and pending characters never earn.
  select coalesce(array_agg(id order by user_id), '{}'::uuid[]),
         coalesce(array_agg(user_id order by user_id), '{}'::uuid[])
    into v_participants, v_participant_users
    from public.characters
   where party_id = v_party
     and id = any (coalesce(p_participant_character_ids, '{}'::uuid[]))
     and user_id is not null
     and left(coalesce(player, ''), 4) <> 'npc_'
     and coalesce(dismissed, false) = false
     and coalesce(join_mode, '') <> 'pending';

  select coalesce(array_agg(id order by user_id), '{}'::uuid[]),
         coalesce(array_agg(user_id order by user_id), '{}'::uuid[])
    into v_survivors, v_survivor_users
    from public.characters
   where party_id = v_party
     and id = any (coalesce(p_survivor_character_ids, '{}'::uuid[]))
     and id = any (v_participants)
     and user_id is not null
     and left(coalesce(player, ''), 4) <> 'npc_'
     and coalesce(dismissed, false) = false
     and coalesce(join_mode, '') <> 'pending';

  if coalesce(array_length(v_participants, 1), 0) = 0 then
    return jsonb_build_object(
      'recorded', 0, 'awards', '[]'::jsonb,
      'note', 'no eligible participant player characters');
  end if;

  -- Server-side re-checks against the still-present combatants.
  select count(*) into v_enemy_count
    from public.combatants
   where campaign_id = p_campaign_id and side = 'enemy';

  v_boss_defeated := coalesce(p_boss_defeated, false);
  if v_boss_defeated and exists (
    select 1 from public.combatants
     where campaign_id = p_campaign_id
       and is_boss and hp > 0) then
    v_boss_defeated := false;
  end if;

  v_flawless := not coalesce(p_anyone_dropped, true)
    and v_enemy_count >= 1
    and coalesce(array_length(v_participants, 1), 0) >= 2;

  -- Multi-recipient emitter: emitter lock + full recipient list in
  -- ascending order before the first event (wave 1 lock protocol).
  perform public.achievement_acquire_emitter_lock();
  perform public.achievement_lock_recipients(v_survivor_users);

  for v_rec in
    select c.id as character_id, c.user_id
      from public.characters c
     where c.id = any (v_survivors)
     order by c.user_id
  loop
    v_result := public.record_achievement_event(
      v_rec.user_id, 'combat_ended',
      p_campaign_id, v_party, v_rec.character_id,
      jsonb_build_object(
        'anyone_dropped', coalesce(p_anyone_dropped, true),
        'boss_defeated', v_boss_defeated,
        'flawless', v_flawless,
        'last_one_standing',
          (coalesce(array_length(v_survivors, 1), 0) = 1
           and coalesce(array_length(v_participants, 1), 0) >= 2),
        'survivors', to_jsonb(v_survivor_users),
        'participants', coalesce(array_length(v_participants, 1), 0),
        'enemy_count', v_enemy_count),
      'combat:' || p_campaign_id::text
        || ':' || p_battle_key
        || ':' || v_rec.user_id::text);
    if coalesce((v_result ->> 'inserted')::boolean, false) then
      v_events := v_events + 1;
      v_awards := v_awards || coalesce(v_result -> 'awards', '[]'::jsonb);
    end if;
  end loop;

  return jsonb_build_object(
    'recorded', v_events,
    'participants', coalesce(array_length(v_participants, 1), 0),
    'survivors', coalesce(array_length(v_survivors, 1), 0),
    'boss_defeated', v_boss_defeated,
    'flawless', v_flawless,
    'awards', v_awards);
end;
$function$

CREATE OR REPLACE FUNCTION public.record_heal_attribution(p_target_character_id uuid, p_actor_character_id uuid, p_method text, p_hp_before integer, p_hp_after integer, p_battle_key text, p_seq integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$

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
$function$

CREATE OR REPLACE FUNCTION public.rename_party(p_party_id uuid, p_name text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_name text;
begin
  if auth.uid() is null then
    raise exception 'rename_party requires a signed-in user.';
  end if;
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can rename the party.';
  end if;
  v_name := btrim(coalesce(p_name, ''));
  if v_name = '' then
    raise exception 'Give the party a name.';
  end if;
  if char_length(v_name) > 60 then
    raise exception 'Party names are limited to 60 characters.';
  end if;
  update public.parties set name = v_name where id = p_party_id;
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.resolve_rest_prompts(p_character_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_n integer;
begin
  select id, party_id, user_id into v_char
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if not (public.is_admin()
          or (public.is_party_member(v_char.party_id)
              and (public.is_party_dm(v_char.party_id) or v_char.user_id = auth.uid()))) then
    raise exception 'not allowed';
  end if;
  update public.rest_prompts set resolved_at = now()
    where character_id = p_character_id and resolved_at is null;
  get diagnostics v_n = row_count;
  return jsonb_build_object('resolved', v_n);
end;
$function$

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
    -- The inviter must still be connected to the campaign.
    -- is_campaign_dm and is_party_dm check the caller, so the
    -- same rule is written out here for the inviter (v_from):
    -- the campaign owner, a campaign owner/dm role, the party
    -- DM, or (fix-batch 102, the friend-rejoin path) still
    -- seated at the table as a member.
    if not (v_owner = v_from
         or exists (select 1 from public.campaign_members
                    where campaign_id = v_campaign and user_id = v_from and role in ('owner', 'dm'))
         or (v_party is not null and exists (select 1 from public.party_members
                    where party_id = v_party and user_id = v_from and role = 'dm'))
         or (v_party is not null and exists (select 1 from public.party_members
                    where party_id = v_party and user_id = v_from))) then
      raise exception 'Whoever invited you is no longer at this table. Ask someone there to send a fresh invite.';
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

CREATE OR REPLACE FUNCTION public.rest_apply_finish(p_character_id uuid, v_kind text, v_source text, v_campaign uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_key text;
  v_lvl integer;
  v_hp_from integer;
  v_hp_to integer;
  v_temp_from integer;
  v_temp_to integer;
  v_dice_from integer;
  v_dice_to integer;
  v_dice_regained integer := 0;
  v_slots_from jsonb;
  v_slots_to jsonb;
  v_slots_restored integer := 0;
  v_conds_from jsonb;
  v_conds_to jsonb;
  v_conc_from jsonb;
  v_conc_to jsonb;
  v_pact_level integer;
  v_used_here integer;
  v_k text;
  v_new_rev integer;
  v_change_id uuid;
  v_detail text;
  v_bits text[] := array[]::text[];
begin
  select * into v_char from public.characters where id = p_character_id for update;
  if not found then
    raise exception 'character not found';
  end if;
  v_key := public.class_key_of(v_char.class);
  v_lvl := coalesce(v_char.level, 1);
  v_hp_from := coalesce(v_char.hp, 0); v_hp_to := v_hp_from;
  v_temp_from := coalesce(v_char.temp_hp, 0); v_temp_to := v_temp_from;
  v_dice_from := coalesce(v_char.hit_dice_used, 0); v_dice_to := v_dice_from;
  v_slots_from := coalesce(v_char.slots_used, '{}'::jsonb); v_slots_to := v_slots_from;
  v_conds_from := coalesce(v_char.conditions, '[]'::jsonb); v_conds_to := v_conds_from;
  v_conc_from := v_char.concentration; v_conc_to := v_conc_from;
  if v_kind = 'long' then
    v_hp_to := coalesce(v_char.max_hp, v_hp_from);
    v_temp_to := 0;
    -- All spell slots back: count what was spent, then empty the map.
    for v_k in select * from jsonb_object_keys(v_slots_from) loop
      v_slots_restored := v_slots_restored + coalesce((v_slots_from ->> v_k)::integer, 0);
    end loop;
    v_slots_to := '{}'::jsonb;
    -- Regain spent hit dice: up to half the total (minimum 1),
    -- never more than were spent.
    v_dice_regained := least(v_dice_from, greatest(1, floor(v_lvl / 2.0)::integer));
    v_dice_to := v_dice_from - v_dice_regained;
    v_conds_to := public.rest_conditions_after(v_conds_from);
    v_conc_to := null;
  elsif v_key = 'warlock' then
    -- Short rest: warlock pact slots return. The pact level follows
    -- spell_slot_total's own table.
    v_pact_level := case when v_lvl < 3 then 1 when v_lvl < 5 then 2
                         when v_lvl < 7 then 3 when v_lvl < 9 then 4 else 5 end;
    v_used_here := coalesce((v_slots_from ->> v_pact_level::text)::integer, 0);
    if v_used_here > 0 then
      v_slots_restored := v_used_here;
      v_slots_to := v_slots_from - v_pact_level::text;
    end if;
  end if;

  perform set_config('app.rest_change', '1', true);
  update public.characters set
    hp = v_hp_to,
    temp_hp = v_temp_to,
    hit_dice_used = v_dice_to,
    slots_used = v_slots_to,
    conditions = v_conds_to,
    concentration = v_conc_to,
    death_save_successes = case when v_hp_to > 0 then 0 else death_save_successes end,
    death_save_failures = case when v_hp_to > 0 then 0 else death_save_failures end,
    updated_at = now()
    where id = v_char.id
    returning revision into v_new_rev;
  if not found then
    raise exception 'character update did not apply';
  end if;
  perform set_config('app.rest_change', '', true);

  if v_hp_to <> v_hp_from then
    v_bits := array_append(v_bits, 'HP ' || v_hp_from || ' → ' || v_hp_to);
  end if;
  if v_slots_restored > 0 then
    v_bits := array_append(v_bits, v_slots_restored || ' spell slot' ||
      case when v_slots_restored = 1 then '' else 's' end || ' back');
  end if;
  if v_dice_regained > 0 then
    v_bits := array_append(v_bits, v_dice_regained || ' hit dice regained');
  end if;
  if v_kind = 'long' and v_conds_to is distinct from v_conds_from then
    v_bits := array_append(v_bits, 'conditions eased');
  end if;
  if v_kind = 'long' and v_conc_from is not null then
    v_bits := array_append(v_bits, 'concentration ended');
  end if;
  v_detail := case when v_kind = 'long' then 'Long rest' else 'Short rest' end ||
    case when array_length(v_bits, 1) is not null
         then ' — ' || array_to_string(v_bits, ', ') else '' end;

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
  values (
    v_campaign,
    case when v_campaign is null then v_char.party_id end,
    v_char.id,
    'rest', v_detail, null, v_source,
    jsonb_build_object(
      'rest_kind', v_kind,
      'hp_from', v_hp_from, 'hp_to', v_hp_to,
      'temp_hp_from', v_temp_from, 'temp_hp_to', v_temp_to,
      'hit_dice_from', v_dice_from, 'hit_dice_to', v_dice_to,
      'slots_from', v_slots_from, 'slots_to', v_slots_to,
      'conditions_from', v_conds_from, 'conditions_to', v_conds_to,
      'concentration_from', v_conc_from, 'concentration_to', v_conc_to,
      'ds_s_from', coalesce(v_char.death_save_successes, 0),
      'ds_s_to', case when v_hp_to > 0 then 0 else coalesce(v_char.death_save_successes, 0) end,
      'ds_f_from', coalesce(v_char.death_save_failures, 0),
      'ds_f_to', case when v_hp_to > 0 then 0 else coalesce(v_char.death_save_failures, 0) end,
      'revision', v_new_rev)
  ) returning id into v_change_id;

  return jsonb_build_object(
    'change_id', v_change_id, 'revision', v_new_rev,
    'character_id', v_char.id, 'player', v_char.player, 'name', v_char.name,
    'max_hp', v_char.max_hp,
    'hit_dice_to', v_dice_to, 'dice_left', v_lvl - v_dice_to,
    'hp_from', v_hp_from, 'hp_to', v_hp_to,
    'slots_restored', v_slots_restored,
    'dice_regained', v_dice_regained,
    'conditions_changed', v_conds_to is distinct from v_conds_from,
    'concentration_cleared', v_kind = 'long' and v_conc_from is not null);
end;
$function$

CREATE OR REPLACE FUNCTION public.rest_apply_party(v_proposal rest_proposals, v_via text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_row record;
  v_char record;
  v_summary jsonb;
  v_summaries jsonb := '[]'::jsonb;
  v_names text[] := array[]::text[];
  v_skipped text[] := array[]::text[];
  v_log_id uuid;
  v_body text;
  v_total_hp integer := 0;
  v_total_slots integer := 0;
  v_total_dice integer := 0;
  v_fx_count integer := 0;
begin
  -- A battle starting after the proposal blocks the rest, the same
  -- as it blocks a sheet rest.
  if exists (select 1 from public.combatants where campaign_id = v_proposal.campaign_id) then
    raise exception 'a battle is under way; the party cannot rest now';
  end if;

  for v_row in select * from public.rest_pool(v_proposal.party_id) loop
    select * into v_char from public.characters where id = v_row.character_id for update;
    if not found then continue; end if;
    if coalesce(v_char.hp, 0) < 1 then
      v_skipped := v_skipped || coalesce(v_char.name, 'A character');
      continue;
    end if;
    v_summary := public.rest_apply_finish(v_char.id, v_proposal.kind, 'party_rest', v_proposal.campaign_id);
    v_summaries := v_summaries || jsonb_build_array(v_summary);
    v_names := v_names || coalesce(v_char.name, 'A character');
    v_total_hp := v_total_hp + ((v_summary ->> 'hp_to')::integer - (v_summary ->> 'hp_from')::integer);
    v_total_slots := v_total_slots + (v_summary ->> 'slots_restored')::integer;
    v_total_dice := v_total_dice + (v_summary ->> 'dice_regained')::integer;
    -- After a party SHORT rest, each rested character's hit-dice
    -- prompt waits on their own sheet — but only where a roll could
    -- still do something (hurt, with dice left).
    if v_proposal.kind = 'short'
       and (v_summary ->> 'hp_to')::integer < coalesce((v_summary ->> 'max_hp')::integer, 0)
       and (v_summary ->> 'dice_left')::integer > 0 then
      insert into public.rest_prompts (campaign_id, character_id, proposal_id, kind)
      values (v_proposal.campaign_id, v_char.id, v_proposal.id, 'short');
    end if;
  end loop;

  update public.rest_proposals
    set status = 'applied', applied_via = v_via, applied_at = now()
    where id = v_proposal.id
    returning * into v_proposal;

  v_body := 'The party took a ' || v_proposal.kind || ' rest: ' ||
    case when array_length(v_names, 1) is not null
         then array_to_string(v_names, ', ') || '.'
         else 'no one was able to rest.' end;
  if v_total_hp > 0 then
    v_body := v_body || ' ' || v_total_hp || ' HP came back.';
  end if;
  if v_total_slots > 0 then
    v_body := v_body || ' ' || v_total_slots || ' spell slot' ||
      case when v_total_slots = 1 then '' else 's' end || ' came back.';
  end if;
  if v_total_dice > 0 then
    v_body := v_body || ' ' || v_total_dice || ' hit dice were regained.';
  end if;
  if array_length(v_skipped, 1) is not null then
    v_body := v_body || ' ' || array_to_string(v_skipped, ', ') ||
      ' could not rest (down, and needing healing first).';
  end if;

  insert into public.log_entries (campaign_id, title, body)
  values (v_proposal.campaign_id,
          case when v_proposal.kind = 'long' then 'Long rest' else 'Short rest' end,
          v_body)
  returning id into v_log_id;

  -- Effect rows: a record of what came back, never re-applied.
  for v_summary in select * from jsonb_array_elements(v_summaries) loop
    if (v_summary ->> 'hp_to')::integer > (v_summary ->> 'hp_from')::integer then
      insert into public.log_effects (log_id, campaign_id, target, kind, amount)
      values (v_log_id, v_proposal.campaign_id, v_summary ->> 'player', 'hp',
              (v_summary ->> 'hp_to')::integer - (v_summary ->> 'hp_from')::integer);
      v_fx_count := v_fx_count + 1;
    end if;
    if (v_summary ->> 'slots_restored')::integer > 0 then
      insert into public.log_effects (log_id, campaign_id, target, kind, amount)
      values (v_log_id, v_proposal.campaign_id, v_summary ->> 'player', 'slots',
              (v_summary ->> 'slots_restored')::integer);
      v_fx_count := v_fx_count + 1;
    end if;
    if (v_summary ->> 'dice_regained')::integer > 0 then
      insert into public.log_effects (log_id, campaign_id, target, kind, amount)
      values (v_log_id, v_proposal.campaign_id, v_summary ->> 'player', 'hit_dice',
              (v_summary ->> 'dice_regained')::integer);
      v_fx_count := v_fx_count + 1;
    end if;
  end loop;

  return jsonb_build_object('applied', true, 'via', v_via, 'log_id', v_log_id,
    'summaries', v_summaries) || public.rest_proposal_state(v_proposal);
end;
$function$

CREATE OR REPLACE FUNCTION public.rest_conditions_after(p_conditions jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(e order by ord), '[]'::jsonb)
  from (
    select ord,
      case when (elem ->> 'id') = 'exhaustion'
           then jsonb_build_object('id', 'exhaustion',
                'level', (elem ->> 'level')::integer - 1)
           else elem end as e
    from jsonb_array_elements(coalesce(p_conditions, '[]'::jsonb))
      with ordinality as t(elem, ord)
    where (elem ->> 'id') = 'petrified'
       or ((elem ->> 'id') = 'exhaustion'
           and coalesce((elem ->> 'level')::integer, 1) > 1)
  ) s;
$function$

CREATE OR REPLACE FUNCTION public.rest_hit_die(p_class text)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case public.class_key_of(p_class)
    when 'barbarian' then 12
    when 'fighter' then 10
    when 'paladin' then 10
    when 'ranger' then 10
    when 'sorcerer' then 6
    when 'wizard' then 6
    else 8
  end;
$function$

CREATE OR REPLACE FUNCTION public.rest_pool(p_party_id uuid)
 RETURNS TABLE(character_id uuid, user_id uuid, player text, name text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select c.id, c.user_id, c.player, c.name
  from public.characters c
  where c.party_id = p_party_id
    and c.status = 'approved'
    and coalesce(c.join_mode, '') <> 'pending'
    and not coalesce(c.dismissed, false)
    and c.player not like 'npc\_%' escape '\'
    and c.user_id is not null
  order by c.name;
$function$

CREATE OR REPLACE FUNCTION public.rest_proposal_state(v_proposal rest_proposals)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_pool uuid[] := array(select user_id from (select distinct user_id from public.rest_pool(v_proposal.party_id)) s);
  -- Only pool members' votes count (fixer, 2026-12-22, checker
  -- item 4): a proposer outside the pool (a DM with no character
  -- at the table, or an admin) may still have a vote row from
  -- before this fix or by any other path; it must never inflate
  -- ready_count, majority, or the unanimous test.
  v_votes uuid[] := array(select user_id from public.rest_votes
                          where proposal_id = v_proposal.id
                            and user_id = any (array(select user_id from (select distinct user_id from public.rest_pool(v_proposal.party_id)) s)));
  v_ready integer := coalesce(array_length(v_votes, 1), 0);
  v_total integer := coalesce(array_length(v_pool, 1), 0);
begin
  return jsonb_build_object(
    'id', v_proposal.id,
    'campaign_id', v_proposal.campaign_id,
    'kind', v_proposal.kind,
    'status', v_proposal.status,
    'applied_via', v_proposal.applied_via,
    'proposed_by', v_proposal.proposed_by,
    'created_at', v_proposal.created_at,
    'pool_count', v_total,
    'ready_count', v_ready,
    'pool', to_jsonb(v_pool),
    'votes', to_jsonb(v_votes),
    'majority', v_total > 0 and v_ready * 2 > v_total,
    'unanimous', v_total > 0 and v_ready >= v_total);
end;
$function$

CREATE OR REPLACE FUNCTION public.rest_spend_hit_die(p_character_id uuid, p_expected_revision integer, p_roll integer)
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
  v_die integer;
  v_conmod integer;
  v_total integer;
  v_used integer;
  v_heal integer;
  v_new_hp integer;
  v_new_rev integer;
  v_change_id uuid;
  v_detail text;
begin
  if p_roll is null then
    raise exception 'the roll is required';
  end if;
  if p_expected_revision is null then
    raise exception 'expected revision is required';
  end if;

  -- Party-first lock order (see spend_spell_slot).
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
  if v_campaign is not null then
    perform 1 from public.campaigns where id = v_campaign for update;
  end if;
  select * into v_char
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
  if v_char.revision is distinct from p_expected_revision then
    raise exception 'stale: this character has changed since you loaded it; reload and try again';
  end if;
  if coalesce(v_char.hp, 0) < 1 then
    raise exception 'a character at 0 HP cannot spend hit dice; they need healing first';
  end if;
  if v_campaign is not null and exists (
    select 1 from public.combatants
    where campaign_id = v_campaign and character_id = p_character_id) then
    raise exception 'in combat: hit dice are spent when the party rests, not during a fight';
  end if;

  v_die := public.rest_hit_die(v_char.class);
  if p_roll < 1 or p_roll > v_die then
    raise exception 'that roll is not a face of a d%', v_die;
  end if;
  v_total := coalesce(v_char.level, 1);
  v_used := coalesce(v_char.hit_dice_used, 0);
  if v_used >= v_total then
    raise exception 'no hit dice left';
  end if;
  v_conmod := floor((coalesce(v_char.con, 10) - 10) / 2.0)::integer;
  v_heal := greatest(p_roll + v_conmod, 0);
  v_new_hp := case when v_char.max_hp is null then coalesce(v_char.hp, 0) + v_heal
                   else least(v_char.max_hp, coalesce(v_char.hp, 0) + v_heal) end;

  perform set_config('app.rest_change', '1', true);
  update public.characters set
    hp = v_new_hp,
    hit_dice_used = v_used + 1,
    updated_at = now()
    where id = p_character_id
    returning revision into v_new_rev;
  if not found then
    raise exception 'character update did not apply';
  end if;
  perform set_config('app.rest_change', '', true);

  v_detail := 'Hit die (d' || v_die || '): rolled ' || p_roll ||
    case when v_conmod > 0 then ' + ' || v_conmod
         when v_conmod < 0 then ' - ' || abs(v_conmod)
         else '' end ||
    ' → HP ' || coalesce(v_char.hp, 0) || ' → ' || v_new_hp;
  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
  values (
    v_campaign,
    case when v_campaign is null then v_char.party_id end,
    p_character_id, 'hit_die', v_detail, v_new_hp - coalesce(v_char.hp, 0), 'rest',
    jsonb_build_object(
      'hp_from', coalesce(v_char.hp, 0), 'hp_to', v_new_hp,
      'hit_dice_from', v_used, 'hit_dice_to', v_used + 1,
      'roll', p_roll, 'die', v_die, 'con_mod', v_conmod,
      'revision', v_new_rev)
  ) returning id into v_change_id;

  return jsonb_build_object(
    'change_id', v_change_id, 'revision', v_new_rev,
    'hp', v_new_hp, 'healed', v_new_hp - coalesce(v_char.hp, 0),
    'roll', p_roll, 'die', v_die, 'con_mod', v_conmod,
    'dice_left', v_total - (v_used + 1));
end;
$function$

CREATE OR REPLACE FUNCTION public.restore_campaign_state(p_campaign_id uuid, p_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_target jsonb;
  v_current jsonb;
  v_prose jsonb;
  v_changes jsonb := '[]'::jsonb;
  v_key text;
  v_new_version integer;
  v_allowed text[] := array['location','situation','current_goal',
                            'open_threads','waiting_on','key_facts',
                            'canon_facts'];
begin
  if auth.uid() is null then
    raise exception 'restore_campaign_state requires a signed-in user.';
  end if;
  if not public.can_control_ai_dm(p_campaign_id) then
    raise exception 'Only the campaign DM or the host can restore the Campaign State.';
  end if;
  -- One-writer enforcement (design 6.3/5.1, fix pass F2): same
  -- ai_dm_enabled refusal as update_campaign_state.
  if not exists (select 1 from public.campaigns c
                  where c.id = p_campaign_id and c.ai_dm_enabled) then
    return jsonb_build_object('ok', false, 'reason',
      'The site AI is not DMing this campaign, so it keeps no Campaign State for it.');
  end if;
  select state into v_target
    from public.ai_dm_state_versions
   where campaign_id = p_campaign_id and version = p_version;
  if not found then
    raise exception 'That State version does not exist.';
  end if;
  select state into v_current
    from public.ai_dm_state_versions
   where campaign_id = p_campaign_id
   order by version desc
   limit 1;
  v_prose := jsonb_build_object(
    'location', coalesce(v_target -> 'location', '""'::jsonb),
    'situation', coalesce(v_target -> 'situation', '""'::jsonb),
    'current_goal', coalesce(v_target -> 'current_goal', '""'::jsonb),
    'open_threads', coalesce(v_target -> 'open_threads', '[]'::jsonb),
    'waiting_on', coalesce(v_target -> 'waiting_on', '""'::jsonb),
    'key_facts', coalesce(v_target -> 'key_facts', '[]'::jsonb),
    'canon_facts', coalesce(v_target -> 'canon_facts', '[]'::jsonb),
    'last_scene', coalesce(v_target -> 'last_scene', 'null'::jsonb));
  foreach v_key in array v_allowed loop
    if (v_prose -> v_key) is distinct from (v_current -> v_key) then
      v_changes := v_changes || jsonb_build_array(jsonb_build_object(
        'field', v_key,
        'old_text', v_current -> v_key,
        'new_text', v_prose -> v_key));
    end if;
  end loop;
  v_new_version := public.ai_dm_state_insert_version(
    p_campaign_id, v_prose, 'restore', auth.uid(), null,
    'Restored from version ' || p_version::text);
  insert into public.ai_dm_state (campaign_id) values (p_campaign_id)
    on conflict (campaign_id) do nothing;
  update public.ai_dm_state
     set correction_queue = correction_queue || jsonb_build_array(jsonb_build_object(
           'kind', 'state_restored',
           'corrected_by_person', true,
           'corrected_by', auth.uid(),
           'restored_from_version', p_version,
           'changes', v_changes,
           'state_version', v_new_version,
           'at', now()))
   where campaign_id = p_campaign_id;
  return jsonb_build_object('ok', true, 'version', v_new_version);
end;
$function$

CREATE OR REPLACE FUNCTION public.run_backfill_section(p_run_id uuid, p_section text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    $function$

CREATE OR REPLACE FUNCTION public.run_catchup(p_character_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_party uuid;
  v_campaign uuid;
  v_ok boolean;
  v_cd jsonb;
  v_level integer;
  v_subclass text;
  v_expertise jsonb;
  v_features text;
  v_changed boolean := false;
  v_seeded jsonb := '[]'::jsonb;
  v_appended text[] := array[]::text[];
  v_created jsonb := '[]'::jsonb;
  v_gk text;
  v_l integer;
  v_g jsonb;
  v_grant jsonb;
  v_auto text;
  v_kind text;
  v_covered integer;
  v_picks integer;
  v_m text;
  v_subobj jsonb;
  v_feature jsonb;
  v_granted_prof integer := 0;
  v_prof_grants jsonb := '[]'::jsonb;
  v_total_skills integer;
  v_baseline integer;
  v_made integer;
  v_take integer;
  v_sc jsonb;
  v_counts jsonb;
  v_expected integer;
  v_deficit integer;
begin
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is not null then
    select active_campaign_id into v_campaign
      from public.parties where id = v_party for update;
  end if;
  select * into v_char
    from public.characters where id = p_character_id for update;
  if not found then
    raise exception 'character not found';
  end if;

  v_ok := auth.uid() is not null
    and (public.is_admin()
         or v_char.user_id = auth.uid()
         or (v_party is not null and public.is_party_dm(v_party)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  select data into v_cd from public.class_data
  where class_key = public.class_key_of(v_char.class);
  if v_cd is null then
    raise exception 'no class data for class %', v_char.class;
  end if;
  v_level := coalesce(v_char.level, 1);
  v_features := v_char.features;
  v_subclass := v_char.subclass;
  v_expertise := coalesce(v_char.expertise, '[]'::jsonb);

  -- Backfill the structured subclass from the class string.
  if v_subclass is null then
    v_m := (regexp_match(v_char.class, '\(([^)]*)\)'))[1];
    if v_m is not null and btrim(v_m) <> '' then
      v_subclass := btrim(v_m);
      v_changed := true;
    end if;
  end if;

  -- Seed structured Expertise from the features mirror line.
  if jsonb_array_length(v_expertise) = 0 then
    v_m := (regexp_match(coalesce(v_features, ''), 'Expertise \(([^)]*)\)'))[1];
    if v_m is not null then
      v_expertise := (select coalesce(jsonb_agg(to_jsonb(btrim(x))), '[]'::jsonb)
                      from unnest(string_to_array(v_m, ',')) x
                      where btrim(x) <> '');
      v_seeded := v_expertise;
      v_changed := true;
    end if;
  end if;

  -- Per-level walk: automatic features land on the card; generic
  -- choice features become owed rows unless the card already shows
  -- them. Dedicated kinds are diffed separately below.
  for v_l in 1 .. v_level loop
    v_g := public.grants_at_level(v_cd, v_l, v_subclass);
    for v_auto in select * from jsonb_array_elements_text(v_g -> 'automatic') loop
      if position(v_auto in coalesce(v_features, '')) = 0 then
        v_features := public.append_text_lines(v_features, array[v_auto]);
        v_appended := v_appended || v_auto;
        v_changed := true;
      end if;
    end loop;
    for v_grant in select * from jsonb_array_elements(v_g -> 'grants') loop
      v_kind := v_grant ->> 'kind';
      if v_kind in ('expertise', 'subclass', 'asi-or-feat', 'spell-pick', 'cantrip-pick') then
        continue;
      end if;
      if v_kind = 'skill-proficiency'
         and (v_grant ->> 'grant_key') like 'sub:%' then
        continue;
      end if;
      if position(v_grant ->> 'feature' in coalesce(v_char.features, '')) > 0 then
        continue;
      end if;
      insert into public.character_owed_choices
        (character_id, level_granted, kind, grant_key, detail)
      values
        (p_character_id, v_l, v_kind, v_grant ->> 'grant_key',
         jsonb_build_object(
           'picks', coalesce((v_grant ->> 'picks')::integer, 1),
           'feature', v_grant ->> 'feature',
           'choice', coalesce(v_grant -> 'detail', '{}'::jsonb),
           'source', 'catchup'))
      on conflict (character_id, grant_key) do nothing
      returning grant_key into v_gk;
      if v_gk is not null then
        v_created := v_created || jsonb_build_array(v_gk);
      end if;
    end loop;
  end loop;

  -- Subclass owed.
  if v_level >= coalesce((v_cd ->> 'subclassLevel')::integer, 99)
     and v_subclass is null then
    insert into public.character_owed_choices
      (character_id, level_granted, kind, grant_key, detail)
    values
      (p_character_id, (v_cd ->> 'subclassLevel')::integer, 'subclass',
       'subclass@' || (v_cd ->> 'subclassLevel')::integer,
       jsonb_build_object('picks', 1, 'feature', (v_cd ->> 'class') || ' Subclass',
                          'source', 'catchup'))
    on conflict (character_id, grant_key) do nothing
    returning grant_key into v_gk;
    if v_gk is not null then
      v_created := v_created || jsonb_build_array(v_gk);
    end if;
  end if;

  -- Expertise diffing: grants in order, seeded picks cover them.
  v_covered := jsonb_array_length(v_expertise);
  for v_grant in select * from jsonb_array_elements(
    case when jsonb_typeof(v_cd -> 'expertiseGrants') = 'array'
         then v_cd -> 'expertiseGrants' else '[]'::jsonb end) loop
    if coalesce((v_grant ->> 'level')::integer, 0) > v_level then
      continue;
    end if;
    v_picks := coalesce((v_grant ->> 'picks')::integer, 0);
    if v_covered >= v_picks then
      v_covered := v_covered - v_picks;
    else
      insert into public.character_owed_choices
        (character_id, level_granted, kind, grant_key, detail)
      values
        (p_character_id, (v_grant ->> 'level')::integer, 'expertise',
         'expertise@' || (v_grant ->> 'level')::integer,
         jsonb_build_object('picks', v_picks - v_covered,
                            'feature', 'Expertise', 'source', 'catchup'))
      on conflict (character_id, grant_key) do nothing
      returning grant_key into v_gk;
      if v_gk is not null then
        v_created := v_created || jsonb_build_array(v_gk);
      end if;
      v_covered := 0;
    end if;
  end loop;

  -- ASI levels passed: report-only rows (never a silent re-grant).
  for v_l in select (x)::integer from jsonb_array_elements_text(
    case when jsonb_typeof(v_cd -> 'asiLevels') = 'array'
         then v_cd -> 'asiLevels' else '[]'::jsonb end) x loop
    if v_l > v_level then
      continue;
    end if;
    insert into public.character_owed_choices
      (character_id, level_granted, kind, grant_key, detail)
    values
      (p_character_id, v_l, 'asi-or-feat', 'asi@' || v_l,
       jsonb_build_object('picks', 1, 'feature', 'Ability Score Improvement',
                          'report_only', true, 'source', 'catchup'))
    on conflict (character_id, grant_key) do nothing
    returning grant_key into v_gk;
    if v_gk is not null then
      v_created := v_created || jsonb_build_array(v_gk);
    end if;
  end loop;

  -- Subclass skill-proficiency diffing (College of Lore and kin):
  -- skills on the card beyond the derivable baseline (class creation
  -- picks + background skills + Skill Versatility) are counted as
  -- picks already made against the grant.
  if v_subclass is not null then
    select elem into v_subobj
      from jsonb_array_elements(coalesce(v_cd -> 'subclasses', '[]'::jsonb)) as elem
      where elem ->> 'name' = v_subclass;
    if v_subobj is not null then
      for v_feature in select * from jsonb_array_elements(coalesce(v_subobj -> 'features', '[]'::jsonb)) loop
        if coalesce((v_feature ->> 'level')::integer, 0) <= v_level
           and (v_feature -> 'choice' ->> 'type') = 'skill-proficiency' then
          v_picks := coalesce((v_feature -> 'choice' ->> 'picks')::integer, 1);
          v_granted_prof := v_granted_prof + v_picks;
          v_prof_grants := v_prof_grants || jsonb_build_array(jsonb_build_object(
            'level', (v_feature ->> 'level')::integer, 'picks', v_picks,
            'feature', v_feature ->> 'name'));
        end if;
      end loop;
      if v_granted_prof > 0 then
        v_total_skills := (select count(*) from unnest(
          string_to_array(coalesce(v_char.skills, ''), E'\n')) s
          where btrim(s) <> '');
        v_baseline := coalesce((v_cd -> 'skillChoices' ->> 'count')::integer, 0)
          + coalesce((select array_length(skills, 1) from public.background_skills
                      where background = v_char.background), 0)
          + (case when position('Skill Versatility' in coalesce(v_features, '')) > 0
                  then 2 else 0 end);
        v_made := least(v_granted_prof, greatest(0, v_total_skills - v_baseline));
        for v_grant in select * from jsonb_array_elements(v_prof_grants) loop
          v_picks := (v_grant ->> 'picks')::integer;
          v_take := least(v_made, v_picks);
          v_made := v_made - v_take;
          if v_picks - v_take > 0 then
            insert into public.character_owed_choices
              (character_id, level_granted, kind, grant_key, detail)
            values
              (p_character_id, (v_grant ->> 'level')::integer, 'skill-proficiency',
               'sub:' || v_subclass || ':skill-proficiency@' || (v_grant ->> 'level')::integer,
               jsonb_build_object('picks', v_picks - v_take,
                                  'feature', v_grant ->> 'feature',
                                  'source', 'catchup'))
            on conflict (character_id, grant_key) do nothing
            returning grant_key into v_gk;
            if v_gk is not null then
              v_created := v_created || jsonb_build_array(v_gk);
            end if;
          end if;
        end loop;
      end if;
    end if;
  end if;

  -- Spell / cantrip count deficits for pick-casters.
  v_sc := v_cd -> 'spellcasting';
  if (v_sc is null or v_sc = 'null'::jsonb) and v_subclass is not null then
    select elem into v_subobj
      from jsonb_array_elements(coalesce(v_cd -> 'subclasses', '[]'::jsonb)) as elem
      where elem ->> 'name' = v_subclass;
    if v_subobj is not null then
      v_sc := v_subobj -> 'spellcasting';
    end if;
  end if;
  if v_sc is not null and v_sc <> 'null'::jsonb then
    v_counts := public.parse_spell_counts(v_char.spells);
    if (public.class_key_of(v_char.class) in ('bard', 'sorcerer', 'warlock', 'ranger')
        or (v_subobj is not null and (v_subobj -> 'spellcasting') is not null))
       and (v_sc -> 'preparedSpells') is not null then
      v_expected := coalesce((v_sc -> 'preparedSpells' ->> (v_level - 1))::integer, 0);
      v_deficit := v_expected - coalesce((v_counts ->> 'leveled')::integer, 0);
      if v_deficit > 0 then
        insert into public.character_owed_choices
          (character_id, level_granted, kind, grant_key, detail)
        values
          (p_character_id, v_level, 'spell-pick', 'spell-pick@catchup',
           jsonb_build_object('picks', v_deficit, 'feature', 'Spellcasting',
                              'source', 'catchup'))
        on conflict (character_id, grant_key) do nothing
        returning grant_key into v_gk;
        if v_gk is not null then
          v_created := v_created || jsonb_build_array(v_gk);
        end if;
      end if;
    end if;
    if (v_sc -> 'cantripsKnown') is not null
       and (v_sc -> 'cantripsKnown') <> 'null'::jsonb then
      v_expected := coalesce((v_sc -> 'cantripsKnown' ->> (v_level - 1))::integer, 0);
      v_deficit := v_expected - coalesce((v_counts ->> 'cantrips')::integer, 0);
      if v_deficit > 0 then
        insert into public.character_owed_choices
          (character_id, level_granted, kind, grant_key, detail)
        values
          (p_character_id, v_level, 'cantrip-pick', 'cantrip-pick@catchup',
           jsonb_build_object('picks', v_deficit, 'feature', 'Spellcasting',
                              'source', 'catchup'))
        on conflict (character_id, grant_key) do nothing
        returning grant_key into v_gk;
        if v_gk is not null then
          v_created := v_created || jsonb_build_array(v_gk);
        end if;
      end if;
    end if;
  end if;

  if v_changed then
    perform set_config('app.levelup_choices', '1', true);
    update public.characters set
      subclass = v_subclass,
      expertise = v_expertise,
      features = v_features,
      updated_at = now()
      where id = p_character_id;
    perform set_config('app.levelup_choices', '', true);
  end if;

  return jsonb_build_object(
    'character_id', p_character_id,
    'subclass', v_subclass,
    'seeded_expertise', v_seeded,
    'appended_features', to_jsonb(v_appended),
    'owed_created', v_created);
end;
$function$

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
  -- Who may invite: the campaign owner, a campaign owner/dm
  -- role, the party DM -- or any member seated at the campaign's
  -- table (fix-batch 102: the friend-rejoin path. A player who
  -- left a table gets back in when a friend still seated there
  -- invites them again; accepting seats them at the table.)
  if not (v_owner = auth.uid()
       or public.is_campaign_dm(p_campaign_id)
       or (v_party is not null and public.is_party_dm(v_party))
       or (v_party is not null and exists (select 1 from public.party_members
                    where party_id = v_party and user_id = auth.uid()))) then
    raise exception 'Only someone at this table can invite players to it.';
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

CREATE OR REPLACE FUNCTION public.set_ai_dm_books_enabled(p_campaign_id uuid, p_enabled boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_round uuid;
  v_campaign_found boolean := false;
begin
  if auth.uid() is null then
    raise exception 'set_ai_dm_books_enabled requires a signed-in user.';
  end if;
  if not public.can_control_ai_dm(p_campaign_id) then
    raise exception 'Only the campaign DM or the host can change the AI DM bookkeeping setting.';
  end if;
  if p_enabled then
    if not exists (select 1 from public.campaigns c where c.id = p_campaign_id and c.ai_dm_enabled) then
      raise exception 'Turn the AI DM on first: bookkeeping only runs while the site AI is DMing this campaign.';
    end if;
    update public.campaigns
       set ai_dm_books_enabled = true, ai_dm_books_explicit_off = false
     where id = p_campaign_id;
    v_campaign_found := found;
  else
    update public.campaigns
       set ai_dm_books_enabled = false, ai_dm_books_explicit_off = true
     where id = p_campaign_id;
    v_campaign_found := found;
    -- Retire the open round unresolved (design 13).
    select current_round_id into v_round
      from public.ai_dm_state where campaign_id = p_campaign_id;
    if v_round is not null then
      update public.ai_dm_collection_rounds
         set status = 'retired', version = version + 1
       where id = v_round and status in ('collecting','awaiting_rolls','paused_battle');
      update public.ai_dm_state
         set current_round_id = null
       where campaign_id = p_campaign_id;
    end if;
  end if;
  if not v_campaign_found then
    raise exception 'That campaign does not exist.';
  end if;
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.set_ai_dm_enabled(p_campaign_id uuid, p_enabled boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'set_ai_dm_enabled requires a signed-in user.';
  end if;
  if not public.can_control_ai_dm(p_campaign_id) then
    raise exception 'Only the campaign DM or the host can change who DMs this campaign.';
  end if;
  if p_enabled then
    if not exists (select 1 from public.stories s where s.campaign_id = p_campaign_id) then
      raise exception 'This campaign has no story framework saved, so the site AI has nothing to run yet. A framework is saved when a campaign is started from a story, or written for a starter when its table asks the site AI to run it.';
    end if;
    insert into public.ai_dm_state (campaign_id)
      values (p_campaign_id)
      on conflict (campaign_id) do nothing;
  end if;
  update public.campaigns
     set ai_dm_enabled = coalesce(p_enabled, false),
         ai_dm_books_enabled = case
           when coalesce(p_enabled, false)
                and not ai_dm_books_explicit_off
             then true
           else ai_dm_books_enabled
         end
   where id = p_campaign_id;
  if not found then
    raise exception 'That campaign does not exist.';
  end if;
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.set_ai_dm_start_choice(p_campaign_id uuid, p_ai_dm boolean, p_books boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'set_ai_dm_start_choice requires a signed-in user.';
  end if;
  if not public.can_control_ai_dm(p_campaign_id) then
    raise exception 'Only the campaign DM or the host can choose who DMs this campaign.';
  end if;
  perform public.set_ai_dm_enabled(p_campaign_id, coalesce(p_ai_dm, false));
  if p_books is not null then
    perform public.set_ai_dm_books_enabled(p_campaign_id, p_books);
  end if;
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.set_campaign_complete(p_campaign_id uuid, p_complete boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_party uuid;
  v_locked_party uuid;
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
  -- PARTY-FIRST lock order (tenth hold review, 2026-12-07), kept
  -- from the deployed body: lock the party row before the
  -- completed_at UPDATE so the campaign_completed trigger's
  -- chain-helper call stays a re-entrant no-op.
  select party_id into v_party from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for update;
    select party_id into v_locked_party from public.campaigns where id = p_campaign_id;
    if v_locked_party is distinct from v_party then
      raise exception 'That campaign just moved. Try again.';
    end if;
  end if;
  perform set_config('app.campaign_state_change', '1', true);
  update public.campaigns
  set completed_at = case when p_complete then coalesce(completed_at, now()) else null end
  where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  -- Holding state (fix 188): a completed campaign is never its
  -- table's active campaign. Completing clears the pointer in
  -- the same transaction. Reopening brings the pointer back
  -- ONLY when the table is holding (Nathan's F1 ruling,
  -- 2026-12-21): if the table has since placed another
  -- campaign, reopening just clears the completed mark and
  -- leaves the pointer where it is — the reopened campaign can
  -- be placed again through the switch door. Reopening only
  -- ever happens through this door, chosen by hand — nothing
  -- restores the pointer automatically.
  if v_party is not null then
    if p_complete then
      update public.parties
      set active_campaign_id = null
      where id = v_party and active_campaign_id = p_campaign_id;
    else
      update public.parties
      set active_campaign_id = p_campaign_id
      where id = v_party and active_campaign_id is null;
    end if;
  end if;
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.set_campaign_password(p_campaign_id uuid, p_password text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
begin
  if auth.uid() is null then
    raise exception 'set_campaign_password requires a signed-in user.';
  end if;
  select owner_id into v_owner
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if not (v_owner = auth.uid()
          or public.is_campaign_dm(p_campaign_id)
          or public.is_admin()) then
    raise exception 'Only the campaign host or DM can set its password.';
  end if;
  if p_password is null or btrim(p_password) = '' then
    delete from public.campaign_passwords where campaign_id = p_campaign_id;
    return false;
  end if;
  insert into public.campaign_passwords (campaign_id, password_hash, updated_at)
  values (p_campaign_id, extensions.crypt(p_password, extensions.gen_salt('bf')), now())
  on conflict (campaign_id) do update
    set password_hash = excluded.password_hash, updated_at = now();
  return true;
end;
$function$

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

CREATE OR REPLACE FUNCTION public.set_combatant_conditions(p_combatant_id uuid, p_conditions jsonb, p_concentration jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_cb record;
  v_ok boolean := false;
begin
  if auth.uid() is null then raise exception 'not allowed'; end if;
  select * into v_cb from public.combatants where id = p_combatant_id;
  if not found then raise exception 'combatant not found'; end if;
  if not public.conditions_is_valid(coalesce(p_conditions, '[]'::jsonb), p_concentration) then
    raise exception 'invalid conditions or concentration';
  end if;
  v_ok := public.is_admin() or public.is_campaign_dm(v_cb.campaign_id);
  if not v_ok and v_cb.character_id is not null then
    v_ok := public.is_campaign_member(v_cb.campaign_id)
      and exists (select 1 from public.characters ch
                  where ch.id = v_cb.character_id and ch.user_id = auth.uid());
  end if;
  if not v_ok then raise exception 'not allowed'; end if;
  update public.combatants set
    conditions = coalesce(p_conditions, '[]'::jsonb),
    concentration = case when p_concentration = 'null'::jsonb then null
                         else p_concentration end
    where id = p_combatant_id;
  return jsonb_build_object('ok', true);
end;
$function$

CREATE OR REPLACE FUNCTION public.set_party_active_campaign(p_party_id uuid, p_campaign_id uuid, p_old_action text, p_expected_active_id uuid DEFAULT '00000000-0000-0000-0000-000000000000'::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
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
  -- CHANGE (eighth hold review, 2026-12-06) — canonical lock
  -- protocol (§5c), destination CHECK BEFORE any destination
  -- lock: verify the supplied campaign belongs to this locked
  -- party and is not finished, with a plain read (no row lock).
  -- The seventh-hold helper locked the destination first and
  -- checked it after, so a switch to another party's campaign
  -- took a row lock outside this party's chain.
  perform public.achievement_check_story_switch_destination(
    p_campaign_id, p_party_id);
  -- CHANGE (eighth hold review, 2026-12-06) — canonical lock
  -- protocol (§5c), phase R: lock BOTH campaign rows (old + new).
  perform public.achievement_pre_lock_story_switch_rows(
    v_old_campaign, p_campaign_id);
  -- CHANGE (eighth hold review, 2026-12-06) — destination
  -- RE-CHECK under the lock: the row may have moved or finished
  -- between the plain read above and the lock. The second call
  -- reads the locked row, so a stale check cannot let a moved
  -- campaign through.
  perform public.achievement_check_story_switch_destination(
    p_campaign_id, p_party_id);
  -- CHANGE (twelfth hold review, 2026-12-07) — MIRROR BEFORE
  -- PHASE E (§5c (3b)): the campaign_id mirror UPDATE moves
  -- here, after phase R + the destination re-check and before
  -- phase E, so the switch locks every seated character row
  -- BEFORE taking any recipient advisory lock. It changes only
  -- campaign_id / updated_at, so the stats trigger emits
  -- nothing for it. (A later raise in this RPC rolls the whole
  -- transaction back, so a doomed mirror persists nothing.)
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_campaign_id, updated_at = now()
  where party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  -- CHANGE (eighth hold review, 2026-12-06) — canonical lock
  -- protocol (§5c), phase E: emitter lock + the full recipient
  -- union BEFORE the completed_at UPDATE below (the first emitter
  -- in this transaction) and before the parties UPDATE at the end
  -- (the activation emitter). The new campaign row is locked by
  -- phase R above, so the activation trigger's first_started_at
  -- UPDATE runs on an already-locked row.
  perform public.achievement_pre_lock_story_switch_emitters(
    v_old_campaign, p_party_id);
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
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.set_party_discord_toggles(p_party_id uuid, p_board boolean, p_approvals boolean, p_story boolean, p_music boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'set_party_discord_toggles requires a signed-in user.';
  end if;
  if not public.can_configure_discord(p_party_id) then
    raise exception 'Only the table DM or the table creator can change Discord notifications.';
  end if;
  insert into public.party_discord_settings as s
    (party_id, notify_board_posts, notify_approvals, notify_story_start, notify_music_start, updated_by, updated_at)
  values
    (p_party_id, coalesce(p_board, true), coalesce(p_approvals, true),
     coalesce(p_story, false), coalesce(p_music, false), auth.uid(), now())
  on conflict (party_id) do update
    set notify_board_posts  = coalesce(p_board, s.notify_board_posts),
        notify_approvals    = coalesce(p_approvals, s.notify_approvals),
        notify_story_start  = coalesce(p_story, s.notify_story_start),
        notify_music_start  = coalesce(p_music, s.notify_music_start),
        updated_by = excluded.updated_by,
        updated_at = now();
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.set_party_discord_webhook(p_party_id uuid, p_url text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_url text;
begin
  if auth.uid() is null then
    raise exception 'set_party_discord_webhook requires a signed-in user.';
  end if;
  if not public.can_configure_discord(p_party_id) then
    raise exception 'Only the table DM or the table creator can set the Discord webhook.';
  end if;
  v_url := nullif(btrim(coalesce(p_url, '')), '');
  if v_url is null then
    raise exception 'Paste the webhook URL from Discord first.';
  end if;
  v_url := replace(v_url, 'https://discordapp.com/api/webhooks/', 'https://discord.com/api/webhooks/');
  v_url := rtrim(v_url, '/');
  if v_url !~ '^https://discord\.com/api/webhooks/[0-9]+/[A-Za-z0-9._~%-]+$' then
    raise exception 'That does not look like a Discord webhook URL. In Discord: Edit Channel, Integrations, Webhooks, then copy the webhook URL.';
  end if;
  insert into public.party_discord_settings as s (party_id, webhook_url, consecutive_failures, disabled_at, last_error, updated_by, updated_at)
  values (p_party_id, v_url, 0, null, null, auth.uid(), now())
  on conflict (party_id) do update
    set webhook_url = excluded.webhook_url,
        consecutive_failures = 0,
        disabled_at = null,
        last_error = null,
        updated_by = excluded.updated_by,
        updated_at = now();
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.set_party_dm(p_party_id uuid, p_user_id uuid, p_make_dm boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_target_role text;
  v_dm_count integer;
  v_current uuid;
begin
  if auth.uid() is null then
    raise exception 'set_party_dm requires a signed-in user.';
  end if;
  -- Lock the party row first, the same lock leave_party takes, so
  -- a seat change and a leave serialize instead of racing.
  select active_campaign_id into v_current
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  -- The table's DM or its host manages the DM seats.
  if public.is_party_dm(p_party_id) is not true
     and not exists (
       select 1 from public.parties
       where id = p_party_id and created_by = auth.uid()
     ) then
    raise exception 'Only the table DM or host can change who is a DM.';
  end if;
  select role into v_target_role
  from public.party_members
  where party_id = p_party_id and user_id = p_user_id;
  if not found then
    raise exception 'That player is not in this party.';
  end if;
  if p_make_dm then
    if v_target_role = 'dm' then
      return true;
    end if;
    -- The same subscription gate transfer_party_dm applies: above
    -- two members the DM seat is a paying-member privilege
    -- (can_be_dm is a stub returning true until subscriptions).
    select count(*) into v_dm_count
    from public.party_members where party_id = p_party_id;
    if v_dm_count > 2 and not public.can_be_dm(p_user_id) then
      raise exception 'Only a paying subscriber can be the DM of a party with more than two players.';
    end if;
    -- Votes against the new DM go: the DM cannot be voted on
    -- (the same cleanup transfer_party_dm does).
    delete from public.party_kick_votes
    where party_id = p_party_id and target_user_id = p_user_id;
    update public.party_members set role = 'dm'
    where party_id = p_party_id and user_id = p_user_id;
    -- Room sync: a table DM is the current room's owner too --
    -- the mapping set_party_active_campaign applies when a room
    -- is activated. Only an existing membership row is raised;
    -- a member with no row in the room is mapped at activation.
    if v_current is not null then
      update public.campaign_members set role = 'owner'
      where campaign_id = v_current and user_id = p_user_id
        and role <> 'owner';
    end if;
  else
    if v_target_role <> 'dm' then
      return true;
    end if;
    -- A demotion must never leave a table with no DM (the same
    -- guard the leave/succession rules keep: a table with
    -- members always has a DM).
    select count(*) into v_dm_count
    from public.party_members
    where party_id = p_party_id and role = 'dm';
    if v_dm_count <= 1 then
      raise exception 'A table must keep at least one DM. Make another member a DM first.';
    end if;
    update public.party_members set role = 'player'
    where party_id = p_party_id and user_id = p_user_id;
    -- Room sync: the demoted member steps down in the current
    -- room too, UNLESS the room is theirs (campaigns.owner_id):
    -- owning a campaign is a separate fact from holding the
    -- table's DM seat, and a demotion is not a handover.
    if v_current is not null then
      update public.campaign_members set role = 'player'
      where campaign_id = v_current and user_id = p_user_id
        and role = 'owner'
        and not exists (
          select 1 from public.campaigns c
          where c.id = v_current and c.owner_id = p_user_id
        );
    end if;
  end if;
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.set_party_voice_url(p_party_id uuid, p_url text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_url text;
begin
  if auth.uid() is null then
    raise exception 'set_party_voice_url requires a signed-in user.';
  end if;
  if not public.can_configure_discord(p_party_id) then
    raise exception 'Only the table DM or the table creator can set the voice link.';
  end if;
  v_url := nullif(btrim(coalesce(p_url, '')), '');
  if v_url is not null then
    -- Normalise the legacy host, drop a trailing slash.
    v_url := replace(v_url, 'https://discordapp.com/', 'https://discord.com/');
    v_url := rtrim(v_url, '/');
    if v_url !~ '^https://(discord\.gg/[A-Za-z0-9_-]+|discord\.com/channels/[0-9]+/[0-9]+)$' then
      raise exception 'That does not look like a Discord voice link. In Discord, open the voice channel, choose Invite People, and paste that link here.';
    end if;
  end if;
  update public.parties set discord_voice_url = v_url where id = p_party_id;
  if not found then
    raise exception 'That table does not exist.';
  end if;
  return true;
end;
$function$

CREATE OR REPLACE FUNCTION public.set_quest_status(p_quest_id uuid, p_status text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$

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

CREATE OR REPLACE FUNCTION public.skip_vote_row_id(p_campaign_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  s text;
  h bigint := 0;
  i integer;
begin
  if p_campaign_id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d'::uuid then
    return 2;
  end if;
  s := p_campaign_id::text || ':skip';
  for i in 1 .. length(s) loop
    -- h = ((h << 5) - h + code) kept in signed 32-bit, as JS | 0 does.
    h := h * 31 + ascii(substr(s, i, 1));
    h := ((h % 4294967296) + 4294967296) % 4294967296;
    if h >= 2147483648 then
      h := h - 4294967296;
    end if;
  end loop;
  return (1000000 + (abs(h) % 1000000000))::integer;
end;
$function$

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

CREATE OR REPLACE FUNCTION public.spell_slot_total(p_class text, p_level integer, p_slot_level integer)
 RETURNS integer
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_key text := public.class_key_of(p_class);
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
  -- CHANGE (tenth hold review, 2026-12-07) — lock the campaign
  -- row BEFORE the character row: the spell trigger (§5 above)
  -- calls achievement_pre_lock_campaign_chain() while processing
  -- the character_changes INSERT, but by then this RPC already
  -- holds the character row. A story switch holding party +
  -- campaign FOR UPDATE and waiting on that character while
  -- this RPC's trigger waits on the campaign is a deadlock the
  -- trigger-local lock cannot fix — the lock has to be taken
  -- here, before the character lock, in the same party-first
  -- order the switch takes: party FOR UPDATE (above), then
  -- campaign FOR UPDATE, then character FOR UPDATE. FOR UPDATE
  -- (not FOR NO KEY UPDATE) matches set_quest_status and the
  -- switch RPCs; the trigger's chain-helper call is a
  -- re-entrant no-op on these paths and a backstop for any
  -- other character_changes writer. Skipped when the table has
  -- no active campaign (v_campaign null): the log insert then
  -- carries campaign_id null and the trigger returns before
  -- locking anything.
  if v_campaign is not null then
    perform 1 from public.campaigns where id = v_campaign for update;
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
$function$

CREATE OR REPLACE FUNCTION public.stabilize_character(p_target_character_id uuid, p_actor_character_id uuid, p_method text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$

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

CREATE OR REPLACE FUNCTION public.synth_character_change_log()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_campaign uuid;
begin
  if auth.uid() is not null then
    return NEW;
  end if;
  if current_setting('app.character_change', true) = '1'
     or current_setting('app.slot_change', true) = '1'
     or current_setting('app.stabilize_change', true) = '1'
     or current_setting('app.levelup_change', true) = '1'
     or current_setting('app.levelup_choices', true) = '1' then
    return NEW;
  end if;
  if current_setting('app.suppress_change_synth', true) = '1' then
    return NEW;
  end if;
  if NEW.party_id is null then
    return NEW;
  end if;

  select active_campaign_id into v_campaign
    from public.parties where id = NEW.party_id;

  if NEW.hp is distinct from OLD.hp then
    insert into public.character_changes
      (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values
      (v_campaign,
       case when v_campaign is null then NEW.party_id end,
       NEW.id, 'hp',
       'HP ' || coalesce(OLD.hp::text, '-') || ' -> ' ||
                coalesce(NEW.hp::text, '-') || ' (auto)',
       NEW.hp - OLD.hp,
       'auto',
       jsonb_build_object('hp_from', OLD.hp, 'hp_to', NEW.hp,
                          'revision', NEW.revision));
  end if;

  if NEW.xp is distinct from OLD.xp then
    insert into public.character_changes
      (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values
      (v_campaign,
       case when v_campaign is null then NEW.party_id end,
       NEW.id, 'xp',
       'XP ' || coalesce(OLD.xp::text, '-') || ' -> ' ||
                coalesce(NEW.xp::text, '-') || ' (auto)',
       NEW.xp - OLD.xp,
       'auto',
       jsonb_build_object('xp_from', OLD.xp, 'xp_to', NEW.xp,
                          'revision', NEW.revision));
  end if;

  if NEW.gold is distinct from OLD.gold then
    insert into public.character_changes
      (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values
      (v_campaign,
       case when v_campaign is null then NEW.party_id end,
       NEW.id, 'gold',
       'GP ' || coalesce(OLD.gold::text, '-') || ' -> ' ||
                coalesce(NEW.gold::text, '-') || ' (auto)',
       NEW.gold - OLD.gold,
       'auto',
       jsonb_build_object('gold_from', OLD.gold, 'gold_to', NEW.gold,
                          'revision', NEW.revision));
  end if;

  if NEW.level is distinct from OLD.level then
    insert into public.character_changes
      (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values
      (v_campaign,
       case when v_campaign is null then NEW.party_id end,
       NEW.id, 'level',
       'Level ' || coalesce(OLD.level::text, '-') || ' -> ' ||
                   coalesce(NEW.level::text, '-') || ' (auto)',
       NEW.level,
       'auto',
       jsonb_build_object('level_from', OLD.level, 'level_to', NEW.level,
                          'revision', NEW.revision));
  end if;

  return NEW;
end;
$function$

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

CREATE OR REPLACE FUNCTION public.trg_achievement_campaign_completed()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_member record;
  v_role text;
  v_member_count integer;
  v_member_ids jsonb;
  v_roles jsonb;
begin
  if old.completed_at is not null or new.completed_at is null then
    return new;
  end if;
  -- CHAIN PRE-LOCK (ninth hold review, 2026-12-06): party, then
  -- campaign, FOR NO KEY UPDATE, BEFORE the snapshot INSERT
  -- below — the snapshot references the party (KEY SHARE on the
  -- party row) and the events reference party + campaign, and
  -- this trigger fires on the manual-complete path too, where
  -- no quest trigger has locked anything yet. Without this call
  -- a manual completion racing a story switch could deadlock
  -- exactly the way the eighth-hold quest chain did.
  perform public.achievement_pre_lock_campaign_chain(new.id);
  select count(*)::integer into v_member_count
    from public.campaign_members where campaign_id = new.id;
  select coalesce(jsonb_agg(user_id order by user_id), '[]'::jsonb),
         coalesce(jsonb_object_agg(user_id::text,
                    case when role in ('owner', 'dm') then 'dm' else 'player' end),
                  '{}'::jsonb)
    into v_member_ids, v_roles
    from public.campaign_members where campaign_id = new.id;
  insert into public.campaign_completion_snapshots
    (campaign_id, party_id, completed_at, member_ids, roles, member_count)
  values
    (new.id, new.party_id, new.completed_at,
     coalesce(v_member_ids, '[]'::jsonb),
     coalesce(v_roles, '{}'::jsonb), v_member_count)
  on conflict (campaign_id) do nothing;
  -- Full recipient order BEFORE the first emitter acquires a lock
  -- (sixth hold review, 2026-12-06): emitter lock first, then
  -- every member, ascending. In the end-and-switch transaction
  -- this is the FIRST emitter; the activation emitter that follows
  -- in the same transaction re-acquires the emitter lock instead
  -- of taking per-user locks in a second, unknown order.
  perform public.achievement_lock_recipients(
    array(select user_id from public.campaign_members
           where campaign_id = new.id order by user_id));
  for v_member in
    select user_id, role from public.campaign_members
     where campaign_id = new.id
     order by user_id
  loop
    if v_member.role in ('owner', 'dm') then
      v_role := 'dm';
    else
      v_role := 'player';
    end if;
    perform public.record_achievement_event(
      v_member.user_id, 'campaign_completed',
      new.id, new.party_id, null,
      jsonb_build_object(
        'campaign_id', new.id, 'party_id', new.party_id, 'role', v_role,
        'member_count', v_member_count),
      'campaign-completed:' || new.id::text || ':' || v_member.user_id::text);
  end loop;
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_campaign_rating()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.record_achievement_event(
    new.user_id, 'review_submitted',
    new.campaign_id, null, null,
    jsonb_build_object('campaign_id', new.campaign_id, 'rating', new.rating),
    'review-campaign:' || new.campaign_id::text || ':' || new.user_id::text);
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_character_created()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.user_id is null then
    return new;
  end if;
  if left(coalesce(new.player, ''), 4) = 'npc_' then
    return new;
  end if;
  perform public.record_achievement_event(
    new.user_id, 'character_created',
    new.campaign_id, new.party_id, new.id,
    jsonb_build_object(
      -- Base class only (2026-12-11 fix): strip a trailing " (...)"
      -- subclass suffix so "Bard (College of Lore)" records as "Bard".
      'class',
      nullif(btrim(regexp_replace(
        coalesce(new.class, ''), '\s*\([^()]*\)\s*$', '')), ''),
      'gold', coalesce(new.gold, 0),
      'level', coalesce(new.level, 1)),
    'character:' || new.id::text);
  if coalesce(new.gold, 0) >= 500
     and coalesce(new.dismissed, false) = false then
    -- Created already holding 500+ GP: the gold balance counts from now.
    -- Eligibility-gated (fourth hold review, 2026-12-06): a dismissed
    -- character's balance is not an awardable balance. A dismissed
    -- character created holding 600 GP earns nothing until it is
    -- un-dismissed (the eligibility event in the stats trigger).
    perform public.record_achievement_event(
      new.user_id, 'gold_gained',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'amount', new.gold, 'gold_from', 0, 'gold_to', new.gold),
      'character-gold:' || new.id::text);
  end if;
  if coalesce(new.level, 1) >= 5 then
    -- DECISION (fourth hold review, 2026-12-06): creation at level
    -- 5+ DOES qualify for Seasoned Adventurer. A starting level is
    -- a level reached, not a level about to be reached — so creation
    -- emits a level_changed event (level_from null) under its own
    -- key, and the threshold evaluator awards tier 5 (and 10/15/20
    -- for a higher starting level) at creation. Without this the
    -- badge waited for a later level change that might never come.
    perform public.record_achievement_event(
      new.user_id, 'level_changed',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'level_from', null, 'level_to', new.level),
      'level-start:' || new.id::text);
  end if;
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_character_stats()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_eligible boolean;
  v_became_eligible boolean;
  v_gold_increased boolean;
begin
  if new.user_id is null then
    return new;
  end if;
  if left(coalesce(new.player, ''), 4) = 'npc_' then
    return new;
  end if;
  if new.level is distinct from old.level then
    perform public.record_achievement_event(
      new.user_id, 'level_changed',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'level_from', old.level, 'level_to', new.level),
      'level:' || new.id::text
        || ':' || coalesce(old.level, 0)::text
        || ':' || coalesce(new.level, 0)::text
        || ':' || txid_current()::text);
  end if;
  -- SINGLE gold decision (sixth hold review, 2026-12-06). Final-row
  -- eligibility, the same check the creation branch and the gain
  -- branch both use: this row is awardable only if it is owned,
  -- not in an npc_* slot, and not dismissed AFTER this update.
  -- (The early returns above already excluded a NULL owner and a
  -- NEW npc_* slot, so v_eligible here is just the dismissed
  -- check -- but it is written out so the npc-exit branch can no
  -- longer silently skip it.) v_became_eligible covers both ways
  -- eligibility is restored: undismissed, or moved out of an
  -- npc_* slot. At most ONE event follows, in this order:
  --   1. eligibility restored and the final row is eligible:
  --      ONE eligibility event, with gold_from = old balance and
  --      gold_to = new balance. An increase in the SAME update is
  --      inside this event (amount = the increase, or 0) -- it
  --      does NOT also fire the gain branch below.
  --   2. otherwise, gold increased while eligible: ONE gain event.
  --   3. otherwise: no gold event (increase while dismissed, or
  --      eligibility restored while the final row is still
  --      ineligible -- e.g. out of an npc_* slot but still
  --      dismissed -- or no increase at all while already eligible).
  -- The key carries the balance and the transaction id, not
  -- revision (fourth hold review, 2026-12-06): revision may not
  -- move on an undismiss, so a revision key could swallow a
  -- second eligibility event after the balance changed while
  -- dismissed (which itself records nothing).
  v_eligible := coalesce(new.dismissed, false) = false;
  v_became_eligible :=
    (coalesce(old.dismissed, false) is true
        and coalesce(new.dismissed, false) is false)
     or (left(coalesce(old.player, ''), 4) = 'npc_'
        and left(coalesce(new.player, ''), 4) <> 'npc_');
  v_gold_increased := coalesce(new.gold, 0) > coalesce(old.gold, 0);
  if v_became_eligible and v_eligible then
    perform public.record_achievement_event(
      new.user_id, 'gold_gained',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'amount', greatest(coalesce(new.gold, 0) - coalesce(old.gold, 0), 0),
        'gold_from', coalesce(old.gold, 0),
        'gold_to', coalesce(new.gold, 0),
        'snapshot', true),
      'gold-eligibility:' || new.id::text
        || ':' || coalesce(new.gold, 0)::text
        || ':' || txid_current()::text);
  elsif v_gold_increased and v_eligible then
    perform public.record_achievement_event(
      new.user_id, 'gold_gained',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'amount', coalesce(new.gold, 0) - coalesce(old.gold, 0),
        'gold_from', coalesce(old.gold, 0),
        'gold_to', coalesce(new.gold, 0)),
      'gold:' || new.id::text
        || ':' || coalesce(old.gold, 0)::text
        || ':' || coalesce(new.gold, 0)::text
        || ':' || txid_current()::text);
  end if;
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_death_save()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.user_id is null then
    return new;
  end if;
  if left(coalesce(new.player, ''), 4) = 'npc_' then
    return new;
  end if;
  if coalesce(new.dismissed, false) then
    return new;
  end if;
  if coalesce(new.death_save_successes, 0) >= 3
     and coalesce(new.death_save_failures, 0) >= 1
     and not (coalesce(old.death_save_successes, 0) >= 3
              and coalesce(old.death_save_failures, 0) >= 1) then
    perform public.record_achievement_event(
      new.user_id, 'death_save',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'successes', coalesce(new.death_save_successes, 0),
        'failures', coalesce(new.death_save_failures, 0),
        'stabilized', true),
      'death-save:' || new.id::text
        || ':' || coalesce(new.death_save_successes, 0)::text
        || ':' || coalesce(new.death_save_failures, 0)::text
        || ':' || txid_current()::text);
  end if;
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_heal()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_invite_accepted()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_party uuid;
begin
  if new.status is distinct from 'accepted' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status is not distinct from 'accepted' then
    return new;
  end if;
  if new.from_user_id = new.to_user_id then
    return new;
  end if;
  select party_id into v_party
    from public.campaigns where id = new.campaign_id;
  -- Membership proof (fourth hold review, 2026-12-06): the
  -- ACTUAL INSERT RESULT, not a timestamp comparison. The old
  -- joined_at >= responded_at check inferred "created by this
  -- acceptance" from two timestamps that happen to be equal
  -- inside one transaction (now() is the transaction start) —
  -- an inference a manually-set joined_at, a clock step, or a
  -- backdated row could all defeat, and one the trigger cannot
  -- distinguish from a real insert. respond_campaign_invite (§5b)
  -- now captures the party_members INSERT's row count with GET
  -- DIAGNOSTICS (ON CONFLICT DO NOTHING inserts 0 rows when the
  -- joiner was already a member) into
  -- campaign_invites.membership_created, and this trigger reads
  -- that flag: TRUE = this acceptance inserted the membership,
  -- FALSE/NULL = it did not (already a member, joined by code
  -- first, no party on the campaign, or an answer that bypassed
  -- the RPC). No flag, no award — fail closed. A party_members
  -- row merely existing proves nothing on its own; the flag is
  -- the proof. The backfill requires the same flag.
  if v_party is null
     or new.membership_created is not true then
    return new;
  end if;
  perform public.record_achievement_event(
    new.from_user_id, 'invite_accepted',
    new.campaign_id, v_party, null,
    jsonb_build_object(
      'joiner_id', new.to_user_id::text,
      'campaign_id', new.campaign_id,
      'party_id', v_party),
    'invite-accepted:' || new.id::text);
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_quest_done()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_member record;
begin
  if new.status is distinct from 'Done' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status is not distinct from 'Done' then
    return new;
  end if;
  -- SOURCE-ROW LOCKS FIRST (eighth hold review, 2026-12-06;
  -- party added by the ninth, 2026-12-06): party, then campaign,
  -- FOR NO KEY UPDATE, BEFORE any achievement lock is taken.
  -- The eighth-hold version locked only the campaign row, and
  -- the nested completion's snapshot/event INSERTs still needed
  -- a KEY SHARE lock on the PARTY row — which conflicts with a
  -- story switch holding the party FOR UPDATE. A switch waiting
  -- on the campaign row while the quest chain waited on the
  -- party KEY SHARE was the deadlock the eighth hold moved
  -- rather than removed. The chain helper locks the party first
  -- (same order as the switch: party, then campaign), so
  -- whichever transaction holds the party row first, the other
  -- waits before taking any advisory lock. The quest row itself
  -- is already locked by set_quest_status's UPDATE; the
  -- auto-complete UPDATE below re-locks the already-locked
  -- campaign row.
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  -- Full recipient order BEFORE the first emitter acquires a lock
  -- (sixth hold review, 2026-12-06): the emitter lock first, then
  -- every member, ascending. The nested campaign completion in this
  -- same transaction re-acquires the emitter lock (re-entrant) and
  -- the same members in the same order.
  perform public.achievement_lock_recipients(
    array(select user_id from public.campaign_members
           where campaign_id = new.campaign_id order by user_id));
  for v_member in
    select user_id from public.campaign_members
     where campaign_id = new.campaign_id
     order by user_id
  loop
    perform public.record_achievement_event(
      v_member.user_id, 'quest_done',
      new.campaign_id, null, null,
      jsonb_build_object('quest_id', new.id, 'title', new.title),
      'quest-done:' || new.id::text || ':' || v_member.user_id::text);
  end loop;
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_roll()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_party uuid;
  v_char record;
  v_matches int;
begin
  if new."natural" is null then
    return new;
  end if;
  select party_id into v_party
    from public.campaigns where id = new.campaign_id;
  if v_party is null then
    return new;
  end if;
  if new.character_id is not null then
    select id, user_id into v_char
      from public.characters
     where id = new.character_id
       and party_id = v_party
       and user_id is not null
       and left(coalesce(player, ''), 4) <> 'npc_';
    if not found then
      return new;
    end if;
  else
    select count(*) into v_matches
      from public.characters
     where party_id = v_party
       and user_id is not null
       and left(coalesce(player, ''), 4) <> 'npc_'
       and split_part(regexp_replace(btrim(name), '^Sister\s+', ''), ' ', 1) = new.roller;
    if v_matches <> 1 then
      return new;
    end if;
    select id, user_id into v_char
      from public.characters
     where party_id = v_party
       and user_id is not null
       and left(coalesce(player, ''), 4) <> 'npc_'
       and split_part(regexp_replace(btrim(name), '^Sister\s+', ''), ' ', 1) = new.roller
     limit 1;
    if not found then
      return new;
    end if;
  end if;
  -- Same chain backstop ordering as the spell-cast trigger (the
  -- recorder itself inserts NULL parent FKs; ids travel in payload).
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  perform public.record_achievement_event(
    v_char.user_id, 'roll',
    new.campaign_id, v_party, v_char.id,
    jsonb_build_object(
      'die', 20,
      'natural', new."natural",
      'label', new.label),
    'roll:' || new.id::text);
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_spell_cast()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid;
  v_player text;
begin
  if new.kind not in ('slot', 'cantrip', 'ritual') then
    return new;
  end if;
  select user_id, player into v_user, v_player
    from public.characters where id = new.character_id;
  if v_user is null then
    return new;
  end if;
  if left(coalesce(v_player, ''), 4) = 'npc_' then
    return new;
  end if;
  -- CHAIN PRE-LOCK (ninth hold review, 2026-12-06): the
  -- spell_cast event USED TO reference the campaign (KEY SHARE
  -- on the campaign row at the recorder's INSERT), and the
  -- recorder takes the caster's advisory lock BEFORE that
  -- INSERT — so a cast racing a story switch holding the
  -- campaign FOR UPDATE could hold the user lock the switch's
  -- phase E waits on while waiting on the campaign KEY SHARE.
  -- SUPERSEDED IN PART by §5g (eleventh hold review,
  -- 2026-12-07): the recorder now inserts NULL campaign /
  -- party FKs (ids in the payload), so the event INSERT takes
  -- no campaign KEY SHARE any more. The chain call stays as a
  -- backstop ordering (party, then campaign, FOR NO KEY
  -- UPDATE), before the recorder call takes any advisory lock.
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  perform public.record_achievement_event(
    v_user, 'spell_cast',
    new.campaign_id, null, new.character_id,
    jsonb_build_object(
      'spell', new.meta ->> 'spell',
      'kind', case new.kind when 'slot' then 'slot'
               when 'cantrip' then 'cantrip' else 'ritual' end,
      'level', new.amount),
    'change:' || new.id::text);
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_story_published()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.shared is not true or coalesce(old.shared, false) is true then
    return new;
  end if;
  -- CHAIN PRE-LOCK (ninth hold review, 2026-12-06): same shape
  -- as spell_cast — the story_published event references the
  -- campaign, and the recorder takes the owner's advisory lock
  -- before the INSERT that needs the campaign KEY SHARE. Lock
  -- the chain first, before any advisory lock.
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  perform public.record_achievement_event(
    new.owner_id, 'story_published',
    new.campaign_id, null, null,
    jsonb_build_object('story_id', new.id),
    'story-published:' || new.id::text);
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_story_rating()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_author uuid;
  v_author_event boolean := false;
begin
  -- rating_received only for a five-star. The insert consumed no
  -- five-star key when the rating was not 5, so a later 4 -> 5
  -- upgrade is caught by the UPDATE trigger below with the same key.
  if new.rating = 5 then
    select owner_id into v_author
      from public.stories where id = new.story_id;
    v_author_event := v_author is not null and v_author <> new.user_id;
  end if;
  -- LOCK ORDER (third hold review, 2026-12-06; emitter lock by the
  -- sixth, 2026-12-06): this trigger emits for TWO users in one
  -- transaction (rater + author), so the pair is locked in full,
  -- in ascending user_id order, BEFORE the first event is
  -- recorded -- the emitter lock first, then both recipients.
  -- A concurrent reciprocal rating -- the author rating the
  -- rater's story at the same time -- takes the same two advisory
  -- locks in the same order instead of deadlocking. The events
  -- themselves are unchanged; only their order is sorted.
  perform public.achievement_lock_recipients(array[v_author, new.user_id]);
  if v_author_event and v_author < new.user_id then
    perform public.record_achievement_event(
      v_author, 'rating_received',
      null, null, null,
      jsonb_build_object('story_id', new.story_id, 'rating', new.rating,
                         'rater_id', new.user_id::text),
      'rating-story-5:' || new.story_id::text || ':' || new.user_id::text);
  end if;
  perform public.record_achievement_event(
    new.user_id, 'review_submitted',
    null, null, null,
    jsonb_build_object('story_id', new.story_id, 'rating', new.rating),
    'review-story:' || new.story_id::text || ':' || new.user_id::text);
  if v_author_event and v_author > new.user_id then
    perform public.record_achievement_event(
      v_author, 'rating_received',
      null, null, null,
      jsonb_build_object('story_id', new.story_id, 'rating', new.rating,
                         'rater_id', new.user_id::text),
      'rating-story-5:' || new.story_id::text || ':' || new.user_id::text);
  end if;
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_story_rating_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_author uuid;
begin
  if new.rating = 5 and old.rating is distinct from 5 then
    select owner_id into v_author
      from public.stories where id = new.story_id;
    if v_author is not null and v_author <> new.user_id then
      perform public.record_achievement_event(
        v_author, 'rating_received',
        null, null, null,
        jsonb_build_object('story_id', new.story_id, 'rating', new.rating,
                           'rater_id', new.user_id::text),
        'rating-story-5:' || new.story_id::text || ':' || new.user_id::text);
    end if;
  end if;
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_story_started()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_rec record;
  v_key text;
  -- INITIATING account (sixth hold review, 2026-12-06): auth.uid()
  -- at activation time. campaigns.owner_id is the creator, NOT
  -- the initiator, and campaigns.starter_id is a catalog id --
  -- neither may go in the payload as starter_id: the evaluator
  -- compares payload starter_id against user ids to exclude
  -- self-starts, and a catalog id would never match, so an author
  -- starting their own story would wrongly earn
  -- a_story_worth_playing (fourth hold review, 2026-12-06).
  v_starter_user uuid;
  v_source uuid;
  v_author uuid;
  v_copy_count integer;
  v_pred uuid;
  v_pred_completed timestamptz;
  v_pred_members jsonb;
  v_pred_roles jsonb;
  v_new_members jsonb;
  v_overlap integer;
  v_already_started boolean;
  v_launched_at timestamptz;
  v_created_at timestamptz;
  v_ambiguous boolean;
begin
  if new.active_campaign_id is null then
    return new;
  end if;
  if old.active_campaign_id is not distinct from new.active_campaign_id then
    return new;
  end if;
  -- Resume check FIRST: a campaign that already started at this
  -- table is being switched back to. No event, no award.
  select exists (
    select 1 from public.campaigns
     where id = new.active_campaign_id
       and first_started_at is not null)
    into v_already_started;
  if coalesce(v_already_started, false) then
    return new;
  end if;
  -- Genuine start: mark it, so a later switch back is a resume.
  update public.campaigns
     set first_started_at = now()
   where id = new.active_campaign_id
     and first_started_at is null;
  -- AMBIGUOUS PRE-LAUNCH ACTIVATION (third hold review, 2026-12-06,
  -- extended by the fourth, 2026-12-06, to story_worth_playing):
  -- a campaign created before the tracker launched, with
  -- first_started_at still NULL (section 7 found no evidence for it),
  -- may already have started before launch. The write path cannot
  -- prove this activation is a genuine first start, so the
  -- predecessor lookup below is skipped for it AND the author is
  -- blanked: the start is still recorded (so the members'
  -- story_continues state is visible) but with NO predecessor, so
  -- the_story_continues cannot fire from it.
  -- a_story_worth_playing is deferred outright (seventh hold
  -- review, 2026-12-06) and earns from no activation at all.
  -- Only a post-launch campaign, whose first activation this
  -- trigger witnesses, gets a predecessor. A missing launch
  -- marker fails closed (ambiguous).
  select launched_at into v_launched_at
    from public.achievement_tracker_launch where id = 1;
  select created_at into v_created_at
    from public.campaigns where id = new.active_campaign_id;
  v_ambiguous := v_launched_at is null
    or v_created_at is null
    or v_created_at < v_launched_at;
  -- Initiating account: the session user who caused this activation.
  -- NULL when the activation was made with no session (diagnostic
  -- SQL): the author award fails closed, the roster events do not.
  v_starter_user := auth.uid();
  -- Source resolution -- deterministic, never LIMIT 1 (sixth hold
  -- review, 2026-12-06). Exactly one copy row proves the source;
  -- zero means no board start; more than one means the source is
  -- ambiguous and no author event may fire from this activation.
  -- Skipped entirely for an ambiguous pre-launch activation: the
  -- author is blanked there regardless of what the copy rows say.
  v_source := null;
  v_author := null;
  if not v_ambiguous then
    select count(*)::integer into v_copy_count
      from public.stories
     where campaign_id = new.active_campaign_id
       and source_story_id is not null;
    if v_copy_count = 1 then
      select source_story_id into v_source
        from public.stories
       where campaign_id = new.active_campaign_id
         and source_story_id is not null;
      select owner_id into v_author
        from public.stories where id = v_source;
    elsif v_copy_count > 1 then
      raise warning 'achievements: % copy rows for campaign %; author left unrecorded (ambiguous source; badge deferred).',
        v_copy_count, new.active_campaign_id;
    end if;
  end if;
  -- The audit row records no author for a self-start or an
  -- unprovable starter: the author starting their own story is not
  -- "other people starting your story", and a NULL starter cannot
  -- prove the starter is someone else. No award rides on this row
  -- in wave 1 — the badge is deferred — but the audit row keeps
  -- the association honest for when it returns.
  if v_author is not null
     and (v_starter_user is null or v_author = v_starter_user) then
    v_author := null;
  end if;
  -- The predecessor is the campaign active immediately before this
  -- switch. Anything else is not "the story we just finished".
  -- Skipped entirely for an ambiguous pre-launch activation (above):
  -- v_pred stays null and the_story_continues cannot fire.
  v_pred := null;
  v_pred_members := '[]'::jsonb;
  v_pred_roles := '{}'::jsonb;
  v_overlap := 0;
  if not v_ambiguous then
  v_pred := old.active_campaign_id;
  if v_pred is not null and v_pred <> new.active_campaign_id then
    select completed_at into v_pred_completed
      from public.campaigns where id = v_pred;
    if v_pred_completed is not null then
      select member_ids, roles into v_pred_members, v_pred_roles
        from public.campaign_completion_snapshots
       where campaign_id = v_pred;
      if not found then
        -- Completed before the tracker existed: no snapshot, so no
        -- provable roster. The start below is still recorded, but
        -- the predecessor fields stay empty and
        -- the_story_continues cannot fire.
        v_pred := null;
        v_pred_members := '[]'::jsonb;
        v_pred_roles := '{}'::jsonb;
      end if;
    else
      -- The previous story was saved, not finished: no eligible
      -- predecessor. The start is still recorded; story_continues
      -- cannot fire.
      v_pred := null;
    end if;
  else
    v_pred := null;
  end if;
  end if;
  -- New roster at start time, from party_members (correct on both
  -- start paths -- see the header comment above).
  select coalesce(jsonb_agg(user_id order by user_id), '[]'::jsonb)
    into v_new_members
    from public.party_members
   where party_id = new.id;
  if v_pred is not null then
    -- Overlap counts PEOPLE at the table, DM included: a duo of
    -- player + DM must be able to earn it. Roster intersection is
    -- snapshot (predecessor) against live-at-start (new roster).
    select count(*)::integer into v_overlap
      from jsonb_array_elements_text(v_pred_members) as pm(uid)
     where pm.uid in (
       select user_id::text from public.party_members
        where party_id = new.id);
  end if;
  -- Server-recorded association (sixth hold review, 2026-12-06;
      -- AUDIT ONLY since the seventh, 2026-12-06): one row per
      -- campaign, written here at genuine first activation. No trigger
      -- reads starter_user_id from this row to emit anything any more
      -- (the copy trigger is removed); the row is the audit trail of
      -- what the activation looked like, for the day the deferred
      -- badge returns with a start-flow binding. On conflict (a row
      -- already exists -- cannot happen on a genuine first start, the
      -- resume check returns first) the existing row is left alone,
      -- never overwritten.
      insert into public.achievement_story_activations
        (campaign_id, party_id, starter_user_id, activated_at,
         source_story_id, author_id)
      values
        (new.active_campaign_id, new.id, v_starter_user, now(),
         v_source, v_author)
      on conflict (campaign_id) do nothing;
      -- LOCK ORDER (seventh hold review, 2026-12-06): the roster is
      -- the whole recipient list — there is no author event any more
      -- (deferred). Emitter lock first, then every roster member
      -- ascending, BEFORE the first event is recorded. In the
      -- end-and-switch transaction the completion emitter already
      -- holds the emitter lock, so this re-acquires it (re-entrant).
      perform public.achievement_lock_recipients(
        array(select user_id from public.party_members
               where party_id = new.id order by user_id));
      -- ROSTER ONLY (seventh hold review, 2026-12-06). Every roster
      -- member gets one roster event (author_id NULL — the roster
      -- event is for the_story_continues only). The author — on the
      -- roster or off it — gets NO event: a_story_worth_playing is
      -- deferred, and no copy row proves the initiator selected that
      -- story. An on-roster author therefore gets exactly the same
      -- single roster event as everyone else.
      for v_rec in
        select user_id from public.party_members
         where party_id = new.id
         order by user_id
      loop
        v_key := 'story-start:' || new.id::text
          || ':' || new.active_campaign_id::text
          || ':' || v_rec.user_id::text;
        perform public.record_achievement_event(
          v_rec.user_id, 'story_started',
          new.active_campaign_id, new.id, null,
          jsonb_build_object(
            'campaign_id', new.active_campaign_id,
            'party_id', new.id,
            'predecessor_campaign_id', v_pred,
            'predecessor_members', v_pred_members,
            'predecessor_roles', v_pred_roles,
            'new_members', v_new_members,
            'overlap', v_overlap,
            'starter_id', v_starter_user::text,
            'author_id', null::text,
            'source_story_id', v_source),
          v_key);
      end loop;
      return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_achievement_table_joined()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.record_achievement_event(
    new.user_id, 'table_joined',
    null, new.party_id, null,
    jsonb_build_object('party_id', new.party_id),
    'table-joined:' || new.party_id::text || ':' || new.user_id::text);
  return new;
end;
$function$

CREATE OR REPLACE FUNCTION public.trg_validate_achievement_definition()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  -- Validate NEW, not the stored rows: on INSERT the new row is not
  -- in the table yet, and on UPDATE the stored row is the OLD one.
  perform public.validate_achievement_definition_row(new);
  return new;
end;
$function$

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
  elsif v_ch.kind in ('item', 'slot', 'cantrip', 'spell', 'ritual', 'conditions', 'hit_die', 'rest') then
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
  elsif v_ch.kind = 'conditions' then
    if not (v_ch.meta ? 'conditions_from' and v_ch.meta ? 'conditions_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'hit_die' then
    if not (v_ch.meta ? 'hp_from' and v_ch.meta ? 'hp_to'
        and v_ch.meta ? 'hit_dice_from' and v_ch.meta ? 'hit_dice_to'
        and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'rest' then
    if not (v_ch.meta ? 'hp_from' and v_ch.meta ? 'hp_to'
        and v_ch.meta ? 'temp_hp_from' and v_ch.meta ? 'temp_hp_to'
        and v_ch.meta ? 'hit_dice_from' and v_ch.meta ? 'hit_dice_to'
        and v_ch.meta ? 'slots_from' and v_ch.meta ? 'slots_to'
        and v_ch.meta ? 'conditions_from' and v_ch.meta ? 'conditions_to'
        and v_ch.meta ? 'concentration_from' and v_ch.meta ? 'concentration_to'
        and v_ch.meta ? 'ds_s_from' and v_ch.meta ? 'ds_s_to'
        and v_ch.meta ? 'ds_f_from' and v_ch.meta ? 'ds_f_to'
        and v_ch.meta ? 'revision') then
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
  v_flag := case when v_ch.kind = 'slot' then 'app.slot_change'
                 when v_ch.kind in ('hit_die', 'rest') then 'app.rest_change'
                 else 'app.character_change' end;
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
    when 'conditions' then
      if v_char.conditions is distinct from (v_ch.meta->'conditions_to') then
        raise exception 'stale: conditions have changed since';
      end if;
      if (v_ch.meta ? 'concentration_to')
         -- The recorded to-value for a cleared concentration is the
         -- jsonb null value (jsonb_build_object stores SQL NULL that
         -- way), while the column reads back as SQL NULL; normalise
         -- the column side so a clear does not read as "changed
         -- since" (second half of the checker Note 1 fix: undoing a
         -- concentration clear failed here once the meta was
         -- complete).
         and coalesce(v_char.concentration, 'null'::jsonb) is distinct from (v_ch.meta->'concentration_to') then
        raise exception 'stale: concentration has changed since';
      end if;
      update public.characters set
        conditions = v_ch.meta->'conditions_from',
        concentration = case when v_ch.meta ? 'concentration_from'
          then case when v_ch.meta->'concentration_from' = 'null'::jsonb then null
                    else v_ch.meta->'concentration_from' end
          else concentration end,
        updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'hit_die' then
      if v_char.hp is distinct from (v_ch.meta->>'hp_to')::integer then
        raise exception 'stale: HP has changed since';
      end if;
      if coalesce(v_char.hit_dice_used, 0) is distinct from (v_ch.meta->>'hit_dice_to')::integer then
        raise exception 'stale: hit dice have changed since';
      end if;
      update public.characters set
        hp = (v_ch.meta->>'hp_from')::integer,
        hit_dice_used = (v_ch.meta->>'hit_dice_from')::integer,
        updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'rest' then
      if v_char.hp is distinct from (v_ch.meta->>'hp_to')::integer then
        raise exception 'stale: HP has changed since';
      end if;
      if coalesce(v_char.temp_hp, 0) is distinct from (v_ch.meta->>'temp_hp_to')::integer then
        raise exception 'stale: temp HP has changed since';
      end if;
      if coalesce(v_char.hit_dice_used, 0) is distinct from (v_ch.meta->>'hit_dice_to')::integer then
        raise exception 'stale: hit dice have changed since';
      end if;
      if coalesce(v_char.slots_used, '{}'::jsonb) is distinct from (v_ch.meta->'slots_to') then
        raise exception 'stale: spell slots have changed since';
      end if;
      if coalesce(v_char.conditions, '[]'::jsonb) is distinct from (v_ch.meta->'conditions_to') then
        raise exception 'stale: conditions have changed since';
      end if;
      if coalesce(v_char.concentration, 'null'::jsonb) is distinct from (v_ch.meta->'concentration_to') then
        raise exception 'stale: concentration has changed since';
      end if;
      if coalesce(v_char.death_save_successes, 0) is distinct from (v_ch.meta->>'ds_s_to')::integer then
        raise exception 'stale: death saves have changed since';
      end if;
      if coalesce(v_char.death_save_failures, 0) is distinct from (v_ch.meta->>'ds_f_to')::integer then
        raise exception 'stale: death saves have changed since';
      end if;
      update public.characters set
        hp = (v_ch.meta->>'hp_from')::integer,
        temp_hp = (v_ch.meta->>'temp_hp_from')::integer,
        hit_dice_used = (v_ch.meta->>'hit_dice_from')::integer,
        slots_used = v_ch.meta->'slots_from',
        conditions = v_ch.meta->'conditions_from',
        concentration = case when v_ch.meta->'concentration_from' = 'null'::jsonb then null
                             else v_ch.meta->'concentration_from' end,
        death_save_successes = (v_ch.meta->>'ds_s_from')::integer,
        death_save_failures = (v_ch.meta->>'ds_f_from')::integer,
        updated_at = now()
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

CREATE OR REPLACE FUNCTION public.update_campaign_state(p_campaign_id uuid, p_fields jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_current jsonb;
  v_prose jsonb;
  v_changes jsonb := '[]'::jsonb;
  v_key text;
  v_version integer;
  v_allowed text[] := array['location','situation','current_goal',
                            'open_threads','waiting_on','key_facts',
                            'canon_facts'];
begin
  if auth.uid() is null then
    raise exception 'update_campaign_state requires a signed-in user.';
  end if;
  if not public.can_control_ai_dm(p_campaign_id) then
    raise exception 'Only the campaign DM or the host can correct the Campaign State.';
  end if;
  -- One-writer enforcement (design 6.3/5.1, fix pass F2): the
  -- site AI keeps a Campaign State only for a campaign it is
  -- DMing. With ai_dm_enabled off this RPC refuses, so no State
  -- is ever written for a campaign the site AI is not running.
  if not exists (select 1 from public.campaigns c
                  where c.id = p_campaign_id and c.ai_dm_enabled) then
    return jsonb_build_object('ok', false, 'reason',
      'The site AI is not DMing this campaign, so it keeps no Campaign State for it.');
  end if;
  if p_fields is null or jsonb_typeof(p_fields) <> 'object' then
    raise exception 'Nothing to save.';
  end if;
  select state into v_current
    from public.ai_dm_state_versions
   where campaign_id = p_campaign_id
   order by version desc
   limit 1;
  if not found then
    raise exception 'There is no Campaign State to correct yet.';
  end if;
  -- Start from the current prose, overlay the allowlisted edits,
  -- and record old -> new for every field that actually changed.
  v_prose := jsonb_build_object(
    'location', coalesce(v_current -> 'location', '""'::jsonb),
    'situation', coalesce(v_current -> 'situation', '""'::jsonb),
    'current_goal', coalesce(v_current -> 'current_goal', '""'::jsonb),
    'open_threads', coalesce(v_current -> 'open_threads', '[]'::jsonb),
    'waiting_on', coalesce(v_current -> 'waiting_on', '""'::jsonb),
    'key_facts', coalesce(v_current -> 'key_facts', '[]'::jsonb),
    'canon_facts', coalesce(v_current -> 'canon_facts', '[]'::jsonb),
    'last_scene', coalesce(v_current -> 'last_scene', 'null'::jsonb));
  foreach v_key in array v_allowed loop
    if p_fields ? v_key
       and (p_fields -> v_key) is distinct from (v_prose -> v_key) then
      v_changes := v_changes || jsonb_build_array(jsonb_build_object(
        'field', v_key,
        'old_text', v_prose -> v_key,
        'new_text', p_fields -> v_key));
      v_prose := v_prose || jsonb_build_object(v_key, p_fields -> v_key);
    end if;
  end loop;
  if jsonb_array_length(v_changes) = 0 then
    return jsonb_build_object('ok', true, 'version',
      (select max(version) from public.ai_dm_state_versions
        where campaign_id = p_campaign_id),
      'changed', false);
  end if;
  v_version := public.ai_dm_state_insert_version(
    p_campaign_id, v_prose, 'dm_edit', auth.uid(), null,
    'Corrected by the DM');
  insert into public.ai_dm_state (campaign_id) values (p_campaign_id)
    on conflict (campaign_id) do nothing;
  update public.ai_dm_state
     set correction_queue = correction_queue || jsonb_build_array(jsonb_build_object(
           'kind', 'state_corrected',
           'corrected_by_person', true,
           'corrected_by', auth.uid(),
           'changes', v_changes,
           'state_version', v_version,
           'at', now()))
   where campaign_id = p_campaign_id;
  return jsonb_build_object('ok', true, 'version', v_version, 'changed', true);
end;
$function$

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
$function$

CREATE OR REPLACE FUNCTION public.validate_achievement_definitions()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_def public.achievement_definitions;
begin
  for v_def in select * from public.achievement_definitions loop
    perform public.validate_achievement_definition_row(v_def);
  end loop;
end;
$function$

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
$function$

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

CREATE OR REPLACE FUNCTION public.verify_backfill_acceptance(p_first_run uuid, p_rerun uuid, p_audit_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  -- SCOPE / ATTESTATION (sixteenth hold review, 2026-12-07)
  v_audit_count integer;
  v_audit_max_at timestamptz;
  v_audit_max_id uuid;
  v_live_count_now integer;
  v_live_max_at_now timestamptz;
  v_live_max_id_now uuid;
  v_first_started2 timestamptz;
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
$function$

CREATE OR REPLACE FUNCTION public.vote_party_rest(p_proposal_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_proposal public.rest_proposals;
  v_state jsonb;
begin
  select * into v_proposal from public.rest_proposals
    where id = p_proposal_id for update;
  if not found then
    raise exception 'proposal not found';
  end if;
  if v_proposal.status <> 'open' then
    return public.rest_proposal_state(v_proposal) || jsonb_build_object('applied', false);
  end if;
  if not exists (select 1 from public.rest_pool(v_proposal.party_id) where user_id = auth.uid()) then
    raise exception 'not allowed';
  end if;
  insert into public.rest_votes (proposal_id, user_id)
  values (p_proposal_id, auth.uid())
  on conflict do nothing;

  v_state := public.rest_proposal_state(v_proposal);
  if (v_state ->> 'unanimous')::boolean then
    return public.rest_apply_party(v_proposal, 'unanimous');
  end if;
  return v_state || jsonb_build_object('applied', false);
end;
$function$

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


-- ===== TRIGGERS (73) =====
CREATE TRIGGER "ai-dm-collection-answers" AFTER INSERT OR DELETE OR UPDATE ON public.ai_dm_collection_answers FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/gemini-ai', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '10000')
CREATE TRIGGER "ai-dm-messages" AFTER INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/gemini-ai', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '10000')
CREATE TRIGGER "discord-characters" AFTER INSERT OR UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/discord-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '5000')
CREATE TRIGGER "discord-messages" AFTER INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/discord-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '5000')
CREATE TRIGGER "discord-music" AFTER UPDATE ON public.music_state FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/discord-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '5000')
CREATE TRIGGER "discord-parties" AFTER UPDATE ON public.parties FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/discord-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '5000')
CREATE TRIGGER "push-badges" AFTER INSERT ON public.user_achievements FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/push-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '10000')
CREATE TRIGGER "push-campaign-invites" AFTER INSERT OR UPDATE ON public.campaign_invites FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/push-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '10000')
CREATE TRIGGER "push-characters" AFTER INSERT OR UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/push-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '10000')
CREATE TRIGGER "push-friend-requests" AFTER INSERT OR UPDATE ON public.friend_requests FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/push-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '10000')
CREATE TRIGGER "push-levelups" AFTER INSERT ON public.character_level_ups FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/push-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '10000')
CREATE TRIGGER "push-messages" AFTER INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/push-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '10000')
CREATE TRIGGER "push-music" AFTER UPDATE ON public.music_state FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/push-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '10000')
CREATE TRIGGER "push-party-members" AFTER DELETE ON public.party_members FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/push-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '10000')
CREATE TRIGGER "push-quests" AFTER UPDATE ON public.quests FOR EACH ROW EXECUTE FUNCTION supabase_functions.http_request('https://lstaouwvgalwceswnwvi.supabase.co/functions/v1/push-notify', 'POST', '{"Content-type":"application/json","Authorization":"Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxzdGFvdXd2Z2Fsd2Nlc3dud3ZpIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5NTIzMDYyNSwiZXhwIjoyMTEwODA2NjI1fQ.8hPJe2iMcIfDcCNwmvruZgi0WcKxbl_JyOo85LfpYQw"}', '{}', '10000')
CREATE TRIGGER achievements_campaign_completed AFTER UPDATE OF completed_at ON public.campaigns FOR EACH ROW EXECUTE FUNCTION trg_achievement_campaign_completed()
CREATE TRIGGER achievements_campaign_rating AFTER INSERT ON public.campaign_ratings FOR EACH ROW EXECUTE FUNCTION trg_achievement_campaign_rating()
CREATE TRIGGER achievements_character_created AFTER INSERT ON public.characters FOR EACH ROW EXECUTE FUNCTION trg_achievement_character_created()
CREATE TRIGGER achievements_character_stats AFTER UPDATE OF level, gold, dismissed, player ON public.characters FOR EACH ROW EXECUTE FUNCTION trg_achievement_character_stats()
CREATE TRIGGER achievements_death_save AFTER UPDATE OF death_save_successes, death_save_failures ON public.characters FOR EACH ROW EXECUTE FUNCTION trg_achievement_death_save()
CREATE TRIGGER achievements_heal AFTER INSERT ON public.character_changes FOR EACH ROW EXECUTE FUNCTION trg_achievement_heal()
CREATE TRIGGER achievements_invite_accepted AFTER INSERT OR UPDATE OF status ON public.campaign_invites FOR EACH ROW EXECUTE FUNCTION trg_achievement_invite_accepted()
CREATE TRIGGER achievements_quest_done AFTER INSERT OR UPDATE OF status ON public.quests FOR EACH ROW EXECUTE FUNCTION trg_achievement_quest_done()
CREATE TRIGGER achievements_roll AFTER INSERT ON public.rolls FOR EACH ROW EXECUTE FUNCTION trg_achievement_roll()
CREATE TRIGGER achievements_spell_cast AFTER INSERT ON public.character_changes FOR EACH ROW EXECUTE FUNCTION trg_achievement_spell_cast()
CREATE TRIGGER achievements_story_published AFTER UPDATE OF shared ON public.stories FOR EACH ROW EXECUTE FUNCTION trg_achievement_story_published()
CREATE TRIGGER achievements_story_rating AFTER INSERT ON public.story_ratings FOR EACH ROW EXECUTE FUNCTION trg_achievement_story_rating()
CREATE TRIGGER achievements_story_rating_update AFTER UPDATE OF rating ON public.story_ratings FOR EACH ROW EXECUTE FUNCTION trg_achievement_story_rating_update()
CREATE TRIGGER achievements_story_started AFTER UPDATE OF active_campaign_id ON public.parties FOR EACH ROW EXECUTE FUNCTION trg_achievement_story_started()
CREATE TRIGGER achievements_table_joined AFTER INSERT ON public.party_members FOR EACH ROW EXECUTE FUNCTION trg_achievement_table_joined()
CREATE TRIGGER ai_connections_updated_at BEFORE UPDATE ON public.ai_connections FOR EACH ROW EXECUTE FUNCTION set_updated_at()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.area_markers FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.battle_state FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.character_changes FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.combatants FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.log_effects FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.log_entries FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.map_cells FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.map_markers FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.maps FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.messages FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.music_state FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.npcs FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.party_locations FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.push_subscriptions FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.quests FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.rolls FOR EACH ROW EXECUTE FUNCTION block_campaign_move()
CREATE TRIGGER block_last_owner_leave BEFORE DELETE ON public.campaign_members FOR EACH ROW EXECUTE FUNCTION block_last_owner_leave()
CREATE TRIGGER block_party_move BEFORE UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION block_party_move()
CREATE TRIGGER campaign_members_sync_players AFTER INSERT OR DELETE ON public.campaign_members FOR EACH ROW EXECUTE FUNCTION sync_campaign_players()
CREATE TRIGGER campaign_ratings_updated_at BEFORE UPDATE ON public.campaign_ratings FOR EACH ROW EXECUTE FUNCTION set_campaign_rating_updated_at()
CREATE TRIGGER campaigns_block_direct_state_change BEFORE INSERT OR UPDATE ON public.campaigns FOR EACH ROW EXECUTE FUNCTION block_direct_campaign_state_change()
CREATE TRIGGER characters_block_stat_change BEFORE UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION block_character_stat_change()
CREATE TRIGGER characters_bump_revision BEFORE UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION bump_character_revision()
CREATE TRIGGER characters_concentration_drop BEFORE UPDATE OF hp ON public.characters FOR EACH ROW EXECUTE FUNCTION clear_concentration_on_drop()
CREATE TRIGGER characters_force_pending BEFORE INSERT ON public.characters FOR EACH ROW EXECUTE FUNCTION force_character_pending()
CREATE TRIGGER characters_synth_change_log AFTER UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION synth_character_change_log()
CREATE TRIGGER combatants_character_campaign BEFORE INSERT OR UPDATE OF character_id, campaign_id ON public.combatants FOR EACH ROW EXECUTE FUNCTION validate_combatant_character()
CREATE TRIGGER combatants_concentration_drop BEFORE UPDATE OF hp ON public.combatants FOR EACH ROW EXECUTE FUNCTION clear_concentration_on_drop()
CREATE TRIGGER guard_campaign_delete BEFORE DELETE ON public.campaigns FOR EACH ROW EXECUTE FUNCTION guard_campaign_delete()
CREATE TRIGGER guard_cutover_gate_state BEFORE DELETE OR UPDATE ON public.cutover_gate_state FOR EACH ROW EXECUTE FUNCTION guard_cutover_gate_state()
CREATE TRIGGER guard_party_delete BEFORE DELETE ON public.parties FOR EACH ROW EXECUTE FUNCTION guard_party_delete()
CREATE TRIGGER guard_quest_activation BEFORE INSERT OR UPDATE OF status, campaign_id ON public.quests FOR EACH ROW EXECUTE FUNCTION guard_quest_activation()
CREATE TRIGGER npcs_fill_party_id_trg BEFORE INSERT OR UPDATE OF campaign_id, party_id ON public.npcs FOR EACH ROW EXECUTE FUNCTION npcs_fill_party_id()
CREATE TRIGGER quests_auto_complete_campaign AFTER INSERT OR UPDATE OF status ON public.quests FOR EACH ROW EXECUTE FUNCTION maybe_auto_complete_campaign()
CREATE TRIGGER site_settings_updated_at BEFORE UPDATE ON public.site_settings FOR EACH ROW EXECUTE FUNCTION set_updated_at()
CREATE TRIGGER starter_ratings_updated_at BEFORE UPDATE ON public.starter_ratings FOR EACH ROW EXECUTE FUNCTION set_starter_rating_updated_at()
CREATE TRIGGER stories_block_direct_share BEFORE UPDATE OF shared, shared_at ON public.stories FOR EACH ROW EXECUTE FUNCTION block_direct_share_change()
CREATE TRIGGER stories_updated_at BEFORE UPDATE ON public.stories FOR EACH ROW EXECUTE FUNCTION set_updated_at()
CREATE TRIGGER story_ratings_updated_at BEFORE UPDATE ON public.story_ratings FOR EACH ROW EXECUTE FUNCTION set_updated_at()
CREATE TRIGGER trg_auto_log_campaign_message AFTER INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION auto_log_campaign_message()
CREATE TRIGGER validate_achievement_definition BEFORE INSERT OR UPDATE ON public.achievement_definitions FOR EACH ROW EXECUTE FUNCTION trg_validate_achievement_definition()

-- ===== ROW LEVEL SECURITY FLAGS (80) =====
-- achievement_backfill_candidates: RLS ENABLED, FORCE off
-- achievement_backfill_freeze: RLS ENABLED, FORCE off
-- achievement_backfill_freeze_sections: RLS ENABLED, FORCE off
-- achievement_backfill_run_log: RLS ENABLED, FORCE off
-- achievement_backfill_runs: RLS ENABLED, FORCE off
-- achievement_definitions: RLS ENABLED, FORCE off
-- achievement_events: RLS ENABLED, FORCE off
-- achievement_live_audit_log: RLS ENABLED, FORCE off
-- achievement_story_activations: RLS ENABLED, FORCE off
-- achievement_tracker_launch: RLS ENABLED, FORCE off
-- achievement_writer_pause_attestation: RLS ENABLED, FORCE off
-- admins: RLS ENABLED, FORCE off
-- ai_connections: RLS ENABLED, FORCE off
-- ai_dm_battle_heal_keys: RLS ENABLED, FORCE off
-- ai_dm_challenges: RLS ENABLED, FORCE off
-- ai_dm_collection_answers: RLS ENABLED, FORCE off
-- ai_dm_collection_rounds: RLS ENABLED, FORCE off
-- ai_dm_roll_requests: RLS ENABLED, FORCE off
-- ai_dm_state: RLS ENABLED, FORCE off
-- ai_dm_state_archive: RLS ENABLED, FORCE off
-- ai_dm_state_versions: RLS ENABLED, FORCE off
-- ai_dm_turns: RLS ENABLED, FORCE off
-- ai_usage_log: RLS ENABLED, FORCE off
-- area_markers: RLS ENABLED, FORCE off
-- background_skills: RLS ENABLED, FORCE off
-- battle_state: RLS ENABLED, FORCE off
-- campaign_completion_snapshots: RLS ENABLED, FORCE off
-- campaign_invites: RLS ENABLED, FORCE off
-- campaign_members: RLS ENABLED, FORCE off
-- campaign_passwords: RLS ENABLED, FORCE off
-- campaign_players: RLS ENABLED, FORCE off
-- campaign_ratings: RLS ENABLED, FORCE off
-- campaigns: RLS ENABLED, FORCE off
-- character_changes: RLS ENABLED, FORCE off
-- character_level_ups: RLS ENABLED, FORCE off
-- character_map_knowledge: RLS ENABLED, FORCE off
-- character_owed_choices: RLS ENABLED, FORCE off
-- characters: RLS ENABLED, FORCE off
-- class_data: RLS ENABLED, FORCE off
-- combatants: RLS ENABLED, FORCE off
-- cr_xp: RLS ENABLED, FORCE off
-- cutover_gate_state: RLS ENABLED, FORCE off
-- cutover_smoke_identities: RLS ENABLED, FORCE off
-- dm_animations: RLS ENABLED, FORCE off
-- dm_events: RLS ENABLED, FORCE off
-- encounter_budgets_2024: RLS ENABLED, FORCE off
-- friend_requests: RLS ENABLED, FORCE off
-- friendships: RLS ENABLED, FORCE off
-- log_effects: RLS ENABLED, FORCE off
-- log_entries: RLS ENABLED, FORCE off
-- map_cells: RLS ENABLED, FORCE off
-- map_markers: RLS ENABLED, FORCE off
-- maps: RLS ENABLED, FORCE off
-- messages: RLS ENABLED, FORCE off
-- music_state: RLS ENABLED, FORCE off
-- npcs: RLS ENABLED, FORCE off
-- parties: RLS ENABLED, FORCE off
-- party_discord_settings: RLS ENABLED, FORCE off
-- party_kick_votes: RLS ENABLED, FORCE off
-- party_locations: RLS ENABLED, FORCE off
-- party_members: RLS ENABLED, FORCE off
-- profiles: RLS ENABLED, FORCE off
-- push_deliveries: RLS ENABLED, FORCE off
-- push_sender_config: RLS ENABLED, FORCE off
-- push_subscriptions: RLS ENABLED, FORCE off
-- push_sweep_heartbeat: RLS ENABLED, FORCE off
-- quests: RLS ENABLED, FORCE off
-- rest_prompts: RLS ENABLED, FORCE off
-- rest_proposals: RLS ENABLED, FORCE off
-- rest_votes: RLS ENABLED, FORCE off
-- rolls: RLS ENABLED, FORCE off
-- site_settings: RLS ENABLED, FORCE off
-- skill_list: RLS ENABLED, FORCE off
-- starter_ratings: RLS ENABLED, FORCE off
-- starters: RLS ENABLED, FORCE off
-- stories: RLS ENABLED, FORCE off
-- story_ratings: RLS ENABLED, FORCE off
-- table_saved_maps: RLS ENABLED, FORCE off
-- user_achievements: RLS ENABLED, FORCE off
-- xp_thresholds: RLS ENABLED, FORCE off

-- ===== RLS POLICIES (139) =====
CREATE POLICY "Definitions read" ON public.achievement_definitions AS PERMISSIVE FOR SELECT TO public USING ((auth.uid() IS NOT NULL));
CREATE POLICY "Own events read" ON public.achievement_events AS PERMISSIVE FOR SELECT TO public USING ((user_id = auth.uid()));
CREATE POLICY "Admins readable by admins" ON public.admins AS PERMISSIVE FOR SELECT TO public USING (is_admin());
CREATE POLICY "owner all" ON public.ai_connections AS PERMISSIVE FOR ALL TO authenticated USING ((auth.uid() = owner_id)) WITH CHECK ((auth.uid() = owner_id));
CREATE POLICY ai_dm_challenges_member_read ON public.ai_dm_challenges AS PERMISSIVE FOR SELECT TO authenticated USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY ai_dm_answers_member_read ON public.ai_dm_collection_answers AS PERMISSIVE FOR SELECT TO authenticated USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY ai_dm_answers_self_delete ON public.ai_dm_collection_answers AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = auth.uid()) AND is_campaign_member(campaign_id) AND (EXISTS ( SELECT 1
   FROM ai_dm_collection_rounds r
  WHERE ((r.id = ai_dm_collection_answers.round_id) AND (r.campaign_id = ai_dm_collection_answers.campaign_id) AND (r.status = 'collecting'::text))))));
CREATE POLICY ai_dm_answers_self_insert ON public.ai_dm_collection_answers AS PERMISSIVE FOR INSERT TO authenticated USING (true) WITH CHECK (((user_id = auth.uid()) AND is_campaign_member(campaign_id) AND (answer_type = ANY (ARRAY['endorse'::text, 'follow'::text])) AND (EXISTS ( SELECT 1
   FROM ai_dm_collection_rounds r
  WHERE ((r.id = ai_dm_collection_answers.round_id) AND (r.campaign_id = ai_dm_collection_answers.campaign_id) AND (r.status = 'collecting'::text) AND (r.participants @> jsonb_build_array(jsonb_build_object('user_id', auth.uid()))))))));
CREATE POLICY ai_dm_answers_self_update ON public.ai_dm_collection_answers AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM ai_dm_collection_rounds r
  WHERE ((r.id = ai_dm_collection_answers.round_id) AND (r.campaign_id = ai_dm_collection_answers.campaign_id) AND (r.status = 'collecting'::text)))))) WITH CHECK (((user_id = auth.uid()) AND is_campaign_member(campaign_id) AND (answer_type = ANY (ARRAY['endorse'::text, 'follow'::text])) AND (EXISTS ( SELECT 1
   FROM ai_dm_collection_rounds r
  WHERE ((r.id = ai_dm_collection_answers.round_id) AND (r.campaign_id = ai_dm_collection_answers.campaign_id) AND (r.status = 'collecting'::text))))));
CREATE POLICY ai_dm_rounds_member_read ON public.ai_dm_collection_rounds AS PERMISSIVE FOR SELECT TO authenticated USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY ai_dm_roll_requests_member_read ON public.ai_dm_roll_requests AS PERMISSIVE FOR SELECT TO authenticated USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "DM delete" ON public.area_markers AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM insert" ON public.area_markers AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.area_markers AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.area_markers AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Reference read" ON public.background_skills AS PERMISSIVE FOR SELECT TO authenticated USING (true);
CREATE POLICY "DM delete" ON public.battle_state AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM insert" ON public.battle_state AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.battle_state AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members insert" ON public.battle_state AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.battle_state AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Own invites read" ON public.campaign_invites AS PERMISSIVE FOR SELECT TO public USING (((from_user_id = auth.uid()) OR (to_user_id = auth.uid())));
CREATE POLICY "Join or invite" ON public.campaign_members AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((((user_id = auth.uid()) AND (role = 'owner'::text) AND (EXISTS ( SELECT 1
   FROM campaigns
  WHERE ((campaigns.id = campaign_members.campaign_id) AND (campaigns.owner_id = auth.uid()))))) OR (is_campaign_owner(campaign_id) AND (role = ANY (ARRAY['player'::text, 'dm'::text]))) OR (is_campaign_dm(campaign_id) AND (role = 'player'::text)) OR is_admin()));
CREATE POLICY "Members read roster" ON public.campaign_members AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Owner update role" ON public.campaign_members AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_owner(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_owner(campaign_id) OR is_admin()));
CREATE POLICY "Remove or leave" ON public.campaign_members AS PERMISSIVE FOR DELETE TO public USING (((user_id = auth.uid()) OR is_campaign_owner(campaign_id) OR is_admin() OR (is_campaign_dm(campaign_id) AND (role = 'player'::text))));
CREATE POLICY "Players read" ON public.campaign_players AS PERMISSIVE FOR SELECT TO public USING ((auth.uid() IS NOT NULL));
CREATE POLICY "Own rating delete" ON public.campaign_ratings AS PERMISSIVE FOR DELETE TO public USING ((user_id = auth.uid()));
CREATE POLICY "Own rating update" ON public.campaign_ratings AS PERMISSIVE FOR UPDATE TO public USING (((user_id = auth.uid()) AND can_rate_campaign(campaign_id))) WITH CHECK (((user_id = auth.uid()) AND can_rate_campaign(campaign_id)));
CREATE POLICY "Own rating write" ON public.campaign_ratings AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK (((user_id = auth.uid()) AND can_rate_campaign(campaign_id)));
CREATE POLICY "Ratings read" ON public.campaign_ratings AS PERMISSIVE FOR SELECT TO public USING ((auth.uid() IS NOT NULL));
CREATE POLICY "Owner update" ON public.campaigns AS PERMISSIVE FOR UPDATE TO public USING (((owner_id = auth.uid()) OR is_admin())) WITH CHECK (((owner_id = auth.uid()) OR is_admin()));
CREATE POLICY "Public campaigns readable" ON public.campaigns AS PERMISSIVE FOR SELECT TO public USING (((is_public = true) OR is_campaign_member(id) OR is_admin() OR (owner_id = auth.uid())));
CREATE POLICY "Signed-in create" ON public.campaigns AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK (((auth.uid() IS NOT NULL) AND ((owner_id = auth.uid()) OR is_admin())));
CREATE POLICY "Members read" ON public.character_changes AS PERMISSIVE FOR SELECT TO public USING ((((campaign_id IS NOT NULL) AND is_campaign_member(campaign_id)) OR ((campaign_id IS NULL) AND is_party_member(party_id)) OR is_admin()));
CREATE POLICY "Table reads level-ups" ON public.character_level_ups AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM characters c
  WHERE ((c.id = character_level_ups.character_id) AND ((c.user_id = auth.uid()) OR is_party_member(c.party_id) OR is_admin())))));
CREATE POLICY "Knowledge delete" ON public.character_map_knowledge AS PERMISSIVE FOR DELETE TO public USING ((EXISTS ( SELECT 1
   FROM characters c
  WHERE ((c.id = character_map_knowledge.character_id) AND ((c.user_id = auth.uid()) OR is_admin())))));
CREATE POLICY "Knowledge insert" ON public.character_map_knowledge AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((EXISTS ( SELECT 1
   FROM characters c
  WHERE ((c.id = character_map_knowledge.character_id) AND ((c.user_id = auth.uid()) OR is_party_dm(c.party_id) OR is_admin())))));
CREATE POLICY "Knowledge read" ON public.character_map_knowledge AS PERMISSIVE FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM characters c
  WHERE ((c.id = character_map_knowledge.character_id) AND ((c.user_id = auth.uid()) OR is_party_member(c.party_id) OR is_party_dm(c.party_id) OR is_admin())))));
CREATE POLICY "Knowledge update" ON public.character_map_knowledge AS PERMISSIVE FOR UPDATE TO public USING ((EXISTS ( SELECT 1
   FROM characters c
  WHERE ((c.id = character_map_knowledge.character_id) AND ((c.user_id = auth.uid()) OR is_party_dm(c.party_id) OR is_admin()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM characters c
  WHERE ((c.id = character_map_knowledge.character_id) AND ((c.user_id = auth.uid()) OR is_party_dm(c.party_id) OR is_admin())))));
CREATE POLICY "Table reads owed choices" ON public.character_owed_choices AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM characters c
  WHERE ((c.id = character_owed_choices.character_id) AND ((c.user_id = auth.uid()) OR is_party_member(c.party_id) OR is_admin())))));
CREATE POLICY "Members read" ON public.characters AS PERMISSIVE FOR SELECT TO public USING ((((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())) OR is_party_member(party_id) OR is_admin()));
CREATE POLICY "Own insert" ON public.characters AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK (((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())));
CREATE POLICY "Own update" ON public.characters AS PERMISSIVE FOR UPDATE TO public USING ((((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())) OR (is_party_member(party_id) AND (user_id = auth.uid())) OR is_party_dm(party_id) OR is_admin())) WITH CHECK ((((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())) OR (is_party_member(party_id) AND (user_id = auth.uid())) OR is_party_dm(party_id) OR is_admin()));
CREATE POLICY "Vault delete" ON public.characters AS PERMISSIVE FOR DELETE TO public USING (((party_id IS NULL) AND (campaign_id IS NULL) AND ((user_id = auth.uid()) OR is_admin())));
CREATE POLICY "Reference read" ON public.class_data AS PERMISSIVE FOR SELECT TO authenticated USING (true);
CREATE POLICY "DM delete" ON public.combatants AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM insert" ON public.combatants AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.combatants AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.combatants AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Reference read" ON public.cr_xp AS PERMISSIVE FOR SELECT TO authenticated USING (true);
CREATE POLICY "Owner delete" ON public.dm_animations AS PERMISSIVE FOR DELETE TO public USING (((owner_id = auth.uid()) AND is_campaign_dm(campaign_id)));
CREATE POLICY "Owner insert" ON public.dm_animations AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_dm(campaign_id) AND (owner_id = auth.uid())));
CREATE POLICY "Owner read" ON public.dm_animations AS PERMISSIVE FOR SELECT TO public USING (((owner_id = auth.uid()) OR is_admin()));
CREATE POLICY "Owner update" ON public.dm_animations AS PERMISSIVE FOR UPDATE TO public USING (((owner_id = auth.uid()) AND is_campaign_dm(campaign_id))) WITH CHECK (((owner_id = auth.uid()) AND is_campaign_dm(campaign_id)));
CREATE POLICY "Members read" ON public.dm_events AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Reference read" ON public.encounter_budgets_2024 AS PERMISSIVE FOR SELECT TO authenticated USING (true);
CREATE POLICY "Cancel own pending request" ON public.friend_requests AS PERMISSIVE FOR DELETE TO public USING (((from_user_id = auth.uid()) AND (status = 'pending'::text)));
CREATE POLICY "Own requests read" ON public.friend_requests AS PERMISSIVE FOR SELECT TO public USING (((from_user_id = auth.uid()) OR (to_user_id = auth.uid())));
CREATE POLICY "Own friendships read" ON public.friendships AS PERMISSIVE FOR SELECT TO public USING ((user_id = auth.uid()));
CREATE POLICY "DM delete" ON public.log_effects AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM insert" ON public.log_effects AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.log_effects AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.log_effects AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "DM delete" ON public.log_entries AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM insert" ON public.log_entries AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.log_entries AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.log_entries AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "DM delete" ON public.map_cells AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM insert" ON public.map_cells AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.map_cells AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.map_cells AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "DM delete" ON public.map_markers AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM insert" ON public.map_markers AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.map_markers AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.map_markers AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "DM delete" ON public.maps AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM insert" ON public.maps AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.maps AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.maps AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "DM delete" ON public.messages AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.messages AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members insert" ON public.messages AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.messages AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "DM delete" ON public.music_state AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM insert" ON public.music_state AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.music_state AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members insert" ON public.music_state AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.music_state AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Members update" ON public.music_state AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_member(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Table DM delete" ON public.npcs AS PERMISSIVE FOR DELETE TO public USING ((is_party_dm(party_id) OR is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Table DM insert" ON public.npcs AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_party_dm(party_id) OR is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Table DM update" ON public.npcs AS PERMISSIVE FOR UPDATE TO public USING ((is_party_dm(party_id) OR is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_party_dm(party_id) OR is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Table members read" ON public.npcs AS PERMISSIVE FOR SELECT TO public USING ((is_party_member(party_id) OR is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Party members read" ON public.parties AS PERMISSIVE FOR SELECT TO public USING (is_party_member(id));
CREATE POLICY "Party members read kick votes" ON public.party_kick_votes AS PERMISSIVE FOR SELECT TO public USING (is_party_member(party_id));
CREATE POLICY "Voter manages own kick vote" ON public.party_kick_votes AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK (((voter_user_id = auth.uid()) AND is_party_member(party_id)));
CREATE POLICY "Voter removes own kick vote" ON public.party_kick_votes AS PERMISSIVE FOR DELETE TO public USING ((voter_user_id = auth.uid()));
CREATE POLICY "DM delete" ON public.party_locations AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM insert" ON public.party_locations AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.party_locations AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.party_locations AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Party members read" ON public.party_members AS PERMISSIVE FOR SELECT TO public USING (((user_id = auth.uid()) OR is_party_member(party_id)));
CREATE POLICY "Own profile delete" ON public.profiles AS PERMISSIVE FOR DELETE TO public USING ((user_id = auth.uid()));
CREATE POLICY "Own profile update" ON public.profiles AS PERMISSIVE FOR UPDATE TO public USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));
CREATE POLICY "Own profile write" ON public.profiles AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((user_id = auth.uid()));
CREATE POLICY "Profiles read" ON public.profiles AS PERMISSIVE FOR SELECT TO public USING ((auth.uid() IS NOT NULL));
CREATE POLICY "owner all" ON public.push_subscriptions AS PERMISSIVE FOR ALL TO public USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));
CREATE POLICY "DM delete" ON public.quests AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM insert" ON public.quests AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.quests AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.quests AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY rest_prompts_member_read ON public.rest_prompts AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY rest_proposals_member_read ON public.rest_proposals AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY rest_votes_member_read ON public.rest_votes AS PERMISSIVE FOR SELECT TO public USING ((EXISTS ( SELECT 1
   FROM rest_proposals p
  WHERE ((p.id = rest_votes.proposal_id) AND (is_campaign_member(p.campaign_id) OR is_admin())))));
CREATE POLICY "DM delete" ON public.rolls AS PERMISSIVE FOR DELETE TO public USING ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "DM update" ON public.rolls AS PERMISSIVE FOR UPDATE TO public USING ((is_campaign_dm(campaign_id) OR is_admin())) WITH CHECK ((is_campaign_dm(campaign_id) OR is_admin()));
CREATE POLICY "Members insert" ON public.rolls AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Members read" ON public.rolls AS PERMISSIVE FOR SELECT TO public USING ((is_campaign_member(campaign_id) OR is_admin()));
CREATE POLICY "Admins update site settings" ON public.site_settings AS PERMISSIVE FOR UPDATE TO public USING (is_admin()) WITH CHECK (is_admin());
CREATE POLICY "Admins write site settings" ON public.site_settings AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK (is_admin());
CREATE POLICY "Signed-in read site settings" ON public.site_settings AS PERMISSIVE FOR SELECT TO public USING (((auth.uid() IS NOT NULL) AND (key = ANY (ARRAY['ai_chat_start'::text, 'ai_chat_end'::text]))));
CREATE POLICY "Reference read" ON public.skill_list AS PERMISSIVE FOR SELECT TO authenticated USING (true);
CREATE POLICY "Own rating delete" ON public.starter_ratings AS PERMISSIVE FOR DELETE TO public USING ((user_id = auth.uid()));
CREATE POLICY "Own rating update" ON public.starter_ratings AS PERMISSIVE FOR UPDATE TO public USING (((user_id = auth.uid()) AND can_rate_starter(starter_id))) WITH CHECK (((user_id = auth.uid()) AND can_rate_starter(starter_id)));
CREATE POLICY "Own rating write" ON public.starter_ratings AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK (((user_id = auth.uid()) AND can_rate_starter(starter_id)));
CREATE POLICY "Ratings read" ON public.starter_ratings AS PERMISSIVE FOR SELECT TO public USING ((auth.uid() IS NOT NULL));
CREATE POLICY "Starters read" ON public.starters AS PERMISSIVE FOR SELECT TO public USING (true);
CREATE POLICY "Campaign DM and admin read attached story" ON public.stories AS PERMISSIVE FOR SELECT TO authenticated USING (((campaign_id IS NOT NULL) AND (is_campaign_dm(campaign_id) OR is_admin())));
CREATE POLICY "owner all" ON public.stories AS PERMISSIVE FOR ALL TO authenticated USING ((auth.uid() = owner_id)) WITH CHECK (((auth.uid() = owner_id) AND ((campaign_id IS NULL) OR is_campaign_owner(campaign_id)) AND ((source_story_id IS NULL) OR is_my_story(source_story_id))));
CREATE POLICY "Own story rating delete" ON public.story_ratings AS PERMISSIVE FOR DELETE TO public USING ((user_id = auth.uid()));
CREATE POLICY "Own story rating insert" ON public.story_ratings AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK (((user_id = auth.uid()) AND can_rate_story(story_id)));
CREATE POLICY "Own story rating update" ON public.story_ratings AS PERMISSIVE FOR UPDATE TO public USING (((user_id = auth.uid()) AND can_rate_story(story_id))) WITH CHECK (((user_id = auth.uid()) AND can_rate_story(story_id)));
CREATE POLICY "Story ratings read" ON public.story_ratings AS PERMISSIVE FOR SELECT TO public USING ((user_id = auth.uid()));
CREATE POLICY "DM delete" ON public.table_saved_maps AS PERMISSIVE FOR DELETE TO public USING ((is_party_dm(party_id) OR is_admin()));
CREATE POLICY "DM insert" ON public.table_saved_maps AS PERMISSIVE FOR INSERT TO public USING (true) WITH CHECK ((is_party_dm(party_id) OR is_admin()));
CREATE POLICY "Members read" ON public.table_saved_maps AS PERMISSIVE FOR SELECT TO public USING ((is_party_member(party_id) OR is_admin()));
CREATE POLICY "Achievements read" ON public.user_achievements AS PERMISSIVE FOR SELECT TO public USING ((auth.uid() IS NOT NULL));
CREATE POLICY "Reference read" ON public.xp_thresholds AS PERMISSIVE FOR SELECT TO authenticated USING (true);
