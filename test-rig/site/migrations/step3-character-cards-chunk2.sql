-- Step 3: character cards auto-update. CHUNK 2 of 2.
-- Run this after chunk 1 has succeeded.
-- What it does: the four RPCs (apply_character_change,
-- spend_spell_slot, undo_character_change, log_cantrip_cast) with
-- EXECUTE granted only to authenticated. Full design notes are in
-- step3-character-cards.sql.
-- Run once. Expected: Success. No rows returned.
begin;
-- 5. Writes go through these functions. All are SECURITY DEFINER with
-- an empty search_path (same pattern as is_campaign_dm), EXECUTE
-- revoked from public/anon and granted only to authenticated.
-- SECURITY DEFINER does not disable triggers: the character updates
-- below still pass through block_character_stat_change, which is why
-- they set the app.character_change flag first. All four return jsonb
-- so the app can keep its cached revision current after a successful
-- call (a rapid second tap must not look stale).

-- Apply a character change and record it in one transaction.
-- The browser supplies the desired new values and the revision it
-- read with the character; the from values come from the locked row
-- and the to values and the revision come back from UPDATE ...
-- RETURNING, so the log records what the database actually stored.
-- Allowed fields are defined per kind, and an empty patch is rejected
-- (a required field per kind). slots_used is not here: slot spends go
-- through spend_spell_slot, which increments from the row's current
-- value instead of replacing an object the browser read earlier.
create or replace function public.apply_character_change(
  p_character_id uuid,
  p_patch jsonb,
  p_expected_revision integer,
  p_kind text,
  p_detail text,
  p_amount integer default null,
  p_source text default 'app'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
$$;

revoke execute on function public.apply_character_change(uuid, jsonb, integer, text, text, integer, text) from public, anon;
grant execute on function public.apply_character_change(uuid, jsonb, integer, text, text, integer, text) to authenticated;

-- Spend one spell slot, atomically: the used count is read from the
-- row inside this function (under the row lock), not from a value the
-- browser read earlier, so two taps cannot spend the same last slot.
-- p_total is the slot total for this level from the app's 2024 table;
-- the function enforces used < total as a bound but does not verify
-- the table itself: capacity is a UI rule in v1 (see the header).
create or replace function public.spend_spell_slot(
  p_character_id uuid,
  p_level integer,
  p_total integer,
  p_spell text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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

  select id, campaign_id, user_id, slots_used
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

  v_used := coalesce((v_char.slots_used->>p_level::text)::integer, 0);
  if v_used < 0 then
    raise exception 'corrupt slot count';
  end if;
  if v_used >= p_total then
    raise exception 'no slots left at this level';
  end if;
  v_new_used := v_used + 1;

  perform set_config('app.character_change', '1', true);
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
  perform set_config('app.character_change', '', true);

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
$$;

revoke execute on function public.spend_spell_slot(uuid, integer, integer, text) from public, anon;
grant execute on function public.spend_spell_slot(uuid, integer, integer, text) to authenticated;

-- Undo one log entry, atomically: the reversal and the undone flag
-- change together, under row locks, so two undo requests for the same
-- entry cannot both change the character (the second sees undone and
-- is rejected). Rejects an entry whose character is currently in a
-- different campaign, and a stale reversal: the revision guard catches
-- any change since the entry, including a move away and back, and a
-- change that returned a field to its old value. Missing or malformed
-- undo data is rejected outright rather than left to the comparisons.
-- Lock order is character first, then log, matching a cascading
-- character delete, so the two cannot deadlock.
create or replace function public.undo_character_change(p_change_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
  elsif v_ch.kind in ('item', 'slot', 'cantrip') then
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
  end if;

  -- Every entry records the revision it was made at. A cantrip records
  -- the current revision, so the same rule covers it: a move away and
  -- back, or any other change since, rejects the undo.
  if (v_ch.meta->>'revision')::integer is distinct from v_char.revision then
    raise exception 'stale: this character has changed since';
  end if;

  perform set_config('app.character_change', '1', true);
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
  end case;
  perform set_config('app.character_change', '', true);

  select revision into v_new_rev from public.characters where id = v_char.id;
  update public.character_changes set undone = true where id = p_change_id;
  return jsonb_build_object('undone', true, 'revision', v_new_rev);
end;
$$;

revoke execute on function public.undo_character_change(uuid) from public, anon;
grant execute on function public.undo_character_change(uuid) to authenticated;

-- Log a cantrip cast. The signature is deliberately narrow: only a
-- character id and a spell name. Kind, detail, source, and metadata
-- are derived on the server, and the entry records the character's
-- current revision so the move rule applies to it like any other
-- entry. No character state changes.
create or replace function public.log_cantrip_cast(
  p_character_id uuid,
  p_spell text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
$$;

revoke execute on function public.log_cantrip_cast(uuid, text) from public, anon;
grant execute on function public.log_cantrip_cast(uuid, text) to authenticated;

commit;
